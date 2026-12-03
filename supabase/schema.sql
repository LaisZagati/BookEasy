-- ==========================================================================
-- BookEasy – Supabase database setup
-- Run this ONCE in a new Supabase project: Dashboard → SQL Editor → New query →
-- paste everything → Run. It creates the tables, security rules (RLS), the
-- server functions used by the booking page and customer accounts, and
-- enables live updates for the owner dashboard.
--
-- Multi-business: anyone can create an owner account and set up their own
-- business. Every row carries business_id and the security rules (RLS) only
-- ever show an owner their own business. Each business gets its own booking
-- link (book.html?b=<slug>). Safe to run again on an existing project.
-- ==========================================================================
create extension if not exists pgcrypto;

-- -------------------------------------------------------------- Tables
create table if not exists public.businesses (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  slug text not null unique default 'main',
  settings jsonb not null default '{}'::jsonb,
  availability jsonb not null default '{}'::jsonb,
  private_data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists businesses_owner_id_idx on public.businesses(owner_id);
do $$ begin
  alter table public.businesses add constraint businesses_slug_format check (slug ~ '^[a-z0-9][a-z0-9-]{1,39}$');
exception when duplicate_object then null; end $$;

create table if not exists public.services (
  business_id uuid not null references public.businesses(id) on delete cascade,
  id text not null,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (business_id, id)
);

create table if not exists public.clients (
  business_id uuid not null references public.businesses(id) on delete cascade,
  id text not null,
  user_id uuid references auth.users(id) on delete set null,
  email text,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (business_id, id)
);
create index if not exists clients_user_id_idx on public.clients(user_id);
create index if not exists clients_business_email_idx on public.clients(business_id, email);

create table if not exists public.appointments (
  business_id uuid not null references public.businesses(id) on delete cascade,
  id text not null,
  client_id text,
  service_id text,
  date date not null,
  start_time text not null check (start_time ~ '^\d{2}:\d{2}$'),
  duration int not null check (duration between 5 and 720),
  buffer int not null default 0 check (buffer between 0 and 240),
  status text not null check (status in ('pending','confirmed','completed','cancelled','noshow')),
  ref text,
  customer_id uuid references auth.users(id) on delete set null,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now(),
  primary key (business_id, id)
);
create index if not exists appointments_business_date_idx on public.appointments(business_id, date);
create index if not exists appointments_customer_idx on public.appointments(customer_id);
create index if not exists appointments_client_idx on public.appointments(business_id, client_id);

-- -------------------------------------------------------------- Helpers
CREATE OR REPLACE FUNCTION public.be_min(t text)
 RETURNS integer LANGUAGE sql IMMUTABLE SET search_path TO 'public'
AS $function$
  select split_part(t, ':', 1)::int * 60 + split_part(t, ':', 2)::int
$function$;

CREATE OR REPLACE FUNCTION public.be_is_owner(bid uuid)
 RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.businesses where id = bid and owner_id = (select auth.uid()))
$function$;

CREATE OR REPLACE FUNCTION public.be_ref_code()
 RETURNS text LANGUAGE plpgsql SET search_path TO 'public'
AS $function$
declare r text := ''; i int;
begin
  for i in 1..6 loop r := r || substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', 1 + floor(random() * 32)::int, 1); end loop;
  return r;
end $function$;

-- Prevent double bookings on every path (dashboard sync, online bookings, reschedules)
CREATE OR REPLACE FUNCTION public.be_no_overlap()
 RETURNS trigger LANGUAGE plpgsql SET search_path TO 'public'
AS $function$
begin
  if new.status in ('pending','confirmed','completed','noshow') then
    perform pg_advisory_xact_lock(hashtext(new.business_id::text || new.date::text));
    if exists (
      select 1 from public.appointments a
      where a.business_id = new.business_id and a.date = new.date and a.id <> new.id
        and a.status in ('pending','confirmed','completed','noshow')
        and public.be_min(new.start_time) < public.be_min(a.start_time) + a.duration + a.buffer
        and public.be_min(a.start_time) < public.be_min(new.start_time) + new.duration + new.buffer
    ) then
      raise exception 'BE_OVERLAP: This time overlaps another appointment.' using errcode = 'P0001';
    end if;
  end if;
  new.updated_at := now();
  return new;
end $function$;

drop trigger if exists appointments_no_overlap on public.appointments;
create trigger appointments_no_overlap before insert or update on public.appointments
  for each row execute function public.be_no_overlap();

CREATE OR REPLACE FUNCTION public.be_business(p_slug text)
 RETURNS businesses LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
  -- With a slug: that business. Without one: only when the project has exactly one business.
  select * from public.businesses
  where case when coalesce(p_slug, '') = '' then (select count(*) from public.businesses) = 1 else slug = lower(trim(p_slug)) end
  order by created_at limit 1
$function$;

CREATE OR REPLACE FUNCTION public.be_slugify(p text)
 RETURNS text LANGUAGE sql IMMUTABLE SET search_path TO 'public'
AS $function$
  select left(trim(both '-' from regexp_replace(lower(translate(coalesce(p, ''),
    'áàâãäåçéèêëíìîïñóòôõöúùûüýÿÁÀÂÃÄÅÇÉÈÊËÍÌÎÏÑÓÒÔÕÖÚÙÛÜÝ',
    'aaaaaaceeeeiiiinooooouuuuyyAAAAAACEEEEIIIINOOOOOUUUUY')), '[^a-z0-9]+', '-', 'g')), 30)
$function$;

CREATE OR REPLACE FUNCTION public.be_confirmed_email()
 RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'public', 'auth'
AS $function$
  select lower(email) from auth.users where id = (select auth.uid()) and email_confirmed_at is not null
$function$;

-- Slot validation (mirrors the app's availability engine)
CREATE OR REPLACE FUNCTION public.be_check_slot(b businesses, p_date date, p_start integer, p_dur integer, p_buf integer, p_ignore text, p_enforce_advance boolean DEFAULT true)
 RETURNS text LANGUAGE plpgsql STABLE SET search_path TO 'public'
AS $function$
declare
  av jsonb := coalesce(b.availability, '{}'::jsonb);
  bk jsonb := coalesce(b.settings->'booking', '{}'::jsonb);
  tz text := coalesce(nullif(b.settings->'business'->>'timezone', ''), 'UTC');
  now_local timestamp := now() at time zone tz;
  wk jsonb; ex jsonb; x jsonb;
  opn boolean; s int; e int;
begin
  if p_date + make_interval(mins => p_start) <= now_local then return 'past'; end if;
  if p_enforce_advance then
    if p_date + make_interval(mins => p_start) < now_local + make_interval(hours => coalesce((bk->>'minAdvanceHours')::int, 0)) then return 'too_soon'; end if;
    if p_date > now_local::date + coalesce((bk->>'maxAdvanceDays')::int, 60) then return 'too_far'; end if;
  end if;
  wk := av->'weekly'->(extract(dow from p_date)::int::text);
  opn := coalesce((wk->>'enabled')::boolean, false);
  s := public.be_min(coalesce(wk->>'start', '09:00'));
  e := public.be_min(coalesce(wk->>'end', '17:00'));
  select y into ex from jsonb_array_elements(coalesce(av->'exceptions', '[]'::jsonb)) y
    where y->>'type' = 'hours' and p_date between (y->>'from')::date and coalesce(nullif(y->>'to', ''), y->>'from')::date limit 1;
  if ex is not null then opn := true; s := public.be_min(ex->>'start'); e := public.be_min(ex->>'end'); end if;
  if exists (select 1 from jsonb_array_elements(coalesce(av->'exceptions', '[]'::jsonb)) y
      where y->>'type' = 'closed' and p_date between (y->>'from')::date and coalesce(nullif(y->>'to', ''), y->>'from')::date) then return 'closed'; end if;
  if not opn then return 'closed'; end if;
  if p_start < s or p_start + p_dur > e then return 'outside_hours'; end if;
  if ex is null then
    for x in select * from jsonb_array_elements(coalesce(wk->'breaks', '[]'::jsonb)) loop
      if p_start < public.be_min(x->>'end') and public.be_min(x->>'start') < p_start + p_dur then return 'break'; end if;
    end loop;
  end if;
  for x in select * from jsonb_array_elements(coalesce(av->'blocks', '[]'::jsonb)) loop
    if (x->>'date')::date = p_date and p_start < public.be_min(x->>'end') and public.be_min(x->>'start') < p_start + p_dur then return 'blocked'; end if;
  end loop;
  if exists (select 1 from public.appointments a
      where a.business_id = b.id and a.date = p_date and a.status in ('pending','confirmed','completed','noshow')
        and a.id is distinct from p_ignore
        and p_start < public.be_min(a.start_time) + a.duration + a.buffer
        and public.be_min(a.start_time) < p_start + p_dur + p_buf) then return 'taken'; end if;
  return null;
end $function$;

-- Does the signed-in customer own this appointment?
CREATE OR REPLACE FUNCTION public.be_customer_owns(a appointments)
 RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare uid uuid := auth.uid(); em text := public.be_confirmed_email();
begin
  if uid is null then return false; end if;
  if a.customer_id = uid then return true; end if;
  if a.client_id is not null and exists (select 1 from public.clients c where c.business_id = a.business_id and c.id = a.client_id
       and (c.user_id = uid or (em is not null and lower(c.email) = em))) then return true; end if;
  if a.client_id is null and em is not null and lower(a.data->'guest'->>'email') = em then return true; end if;
  return false;
end $function$;

CREATE OR REPLACE FUNCTION public.be_customer_appt(p_id text, p_slug text)
 RETURNS appointments LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare b public.businesses; a public.appointments; tz text; notice int;
begin
  if auth.uid() is null then raise exception 'BE_AUTH: Please sign in.'; end if;
  b := public.be_business(p_slug);
  if b.id is null then raise exception 'BE_SETUP: Please open the booking link you received from the business.'; end if;
  select * into a from public.appointments where business_id = b.id and id = p_id;
  if a.id is null or not public.be_customer_owns(a) then raise exception 'BE_NOTFOUND: Booking not found.'; end if;
  if a.status not in ('pending','confirmed') then raise exception 'BE_STATE: This booking can no longer be changed.'; end if;
  if (b.settings->'booking'->>'allowCustomerChanges') = 'false' then raise exception 'BE_POLICY: Online changes are switched off. Please contact us to change your booking.'; end if;
  tz := coalesce(nullif(b.settings->'business'->>'timezone', ''), 'UTC');
  notice := coalesce(nullif(b.settings->'booking'->>'cancelNoticeHours', '')::int, 24);
  if a.date + make_interval(mins => public.be_min(a.start_time)) < (now() at time zone tz) + make_interval(hours => notice) then
    raise exception 'BE_NOTICE: Changes are only possible up to % hours before your appointment. Please contact us directly.', notice;
  end if;
  return a;
end $function$;

-- Find or create the client record linked to the signed-in customer
CREATE OR REPLACE FUNCTION public.be_customer_client(bid uuid, p_first text, p_last text, p_phone text)
 RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare uid uuid := auth.uid(); em text := public.be_confirmed_email(); cid text; raw_email text;
begin
  if uid is null then return null; end if;
  select id into cid from public.clients where business_id = bid and user_id = uid limit 1;
  if cid is null and em is not null then
    select id into cid from public.clients where business_id = bid and lower(email) = em and user_id is null limit 1;
    if cid is not null then update public.clients set user_id = uid where business_id = bid and id = cid; end if;
  end if;
  if cid is null then
    select lower(email) into raw_email from auth.users where id = uid;
    cid := 'cli_' || replace(gen_random_uuid()::text, '-', '');
    insert into public.clients (business_id, id, user_id, email, data) values (bid, cid, uid, raw_email,
      jsonb_build_object('id', cid, 'firstName', coalesce(nullif(trim(p_first), ''), split_part(raw_email, '@', 1)), 'lastName', coalesce(trim(p_last), ''),
        'email', raw_email, 'phone', coalesce(trim(p_phone), ''), 'notes', '', 'createdAt', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'), 'source', 'customer-account'));
  end if;
  return cid;
end $function$;

-- In-app notification for the owner
CREATE OR REPLACE FUNCTION public.be_notify(bid uuid, p_type text, p_title text, p_body text, p_link text)
 RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare pref text;
begin
  pref := case p_type when 'booking' then 'newBooking' when 'cancelled' then 'cancelled' when 'rescheduled' then 'rescheduled' else null end;
  if pref is not null and (select settings->'notifications'->>pref from public.businesses where id = bid) = 'false' then return; end if;
  update public.businesses set private_data = jsonb_set(coalesce(private_data, '{}'::jsonb), '{notifications}',
    jsonb_build_array(jsonb_build_object('id', 'ntf_' || replace(gen_random_uuid()::text, '-', ''), 'type', p_type, 'title', p_title, 'body', p_body,
      'link', p_link, 'createdAt', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'), 'read', false))
    || coalesce(private_data->'notifications', '[]'::jsonb), true)
  where id = bid;
end $function$;

-- -------------------------------------------------------------- Owner
CREATE OR REPLACE FUNCTION public.create_business(p_settings jsonb, p_availability jsonb)
 RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare bid uuid; base text; sl text;
begin
  if auth.uid() is null then raise exception 'BE_AUTH: Please sign in first.'; end if;
  select id into bid from public.businesses where owner_id = auth.uid() limit 1;
  if bid is not null then return bid; end if;   -- one business per owner account
  base := public.be_slugify(p_settings->'business'->>'name');
  if length(base) < 3 or base in ('my-business', 'business') then base := 'studio'; end if;
  sl := base;
  while exists (select 1 from public.businesses where slug = sl) loop
    sl := base || '-' || substr(md5(random()::text), 1, 4);
  end loop;
  insert into public.businesses (owner_id, slug, settings, availability) values (auth.uid(), sl, coalesce(p_settings, '{}'::jsonb), coalesce(p_availability, '{}'::jsonb)) returning id into bid;
  return bid;
end $function$;

-- Owner changes their booking link name (book.html?b=<slug>)
CREATE OR REPLACE FUNCTION public.set_business_slug(p_slug text)
 RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare sl text := public.be_slugify(p_slug); bid uuid;
begin
  if auth.uid() is null then raise exception 'BE_AUTH: Please sign in first.'; end if;
  select id into bid from public.businesses where owner_id = auth.uid() limit 1;
  if bid is null then raise exception 'BE_SETUP: Set up your business first.'; end if;
  if length(sl) < 3 then raise exception 'BE_INPUT: Use at least 3 letters or numbers.'; end if;
  if sl in ('admin','api','app','book','booking','account','login','signup','www','help','support','bookeasy','icons') then
    raise exception 'BE_INPUT: That name is reserved. Please choose another one.';
  end if;
  if exists (select 1 from public.businesses where slug = sl and id <> bid) then
    raise exception 'BE_TAKEN: That link name is already taken. Please choose another one.';
  end if;
  update public.businesses set slug = sl, updated_at = now() where id = bid;
  return sl;
end $function$;

-- Used by the email function (api/notify.js) to find where to send a booking
-- alert. Only answers for a booking made or changed in the last 20 minutes.
CREATE OR REPLACE FUNCTION public.be_alert_target(p_slug text, p_ref text)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'auth'
AS $function$
declare b public.businesses; em text;
begin
  b := public.be_business(p_slug);
  if b.id is null or coalesce(p_ref, '') = '' then return null; end if;
  if not exists (select 1 from public.appointments where business_id = b.id and ref = p_ref and updated_at > now() - interval '20 minutes') then return null; end if;
  em := nullif(trim(b.settings->'business'->>'email'), '');
  if em is null then select email into em from auth.users where id = b.owner_id; end if;
  return jsonb_build_object('email', em, 'name', coalesce(nullif(b.settings->'business'->>'name', ''), 'BookEasy'));
end $function$;

-- -------------------------------------------------------------- Public booking page
CREATE OR REPLACE FUNCTION public.get_public_business(p_slug text DEFAULT NULL::text)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare b public.businesses; tz text; today date;
begin
  b := public.be_business(p_slug);
  if b.id is null then return null; end if;
  tz := coalesce(nullif(b.settings->'business'->>'timezone', ''), 'UTC');
  today := (now() at time zone tz)::date;
  return jsonb_build_object(
    'id', b.id, 'slug', b.slug,
    'settings', jsonb_build_object(
      'business', coalesce((select jsonb_object_agg(k, b.settings->'business'->k) from unnest(array['name','description','email','phone','address','website','timezone','logo','currency','weekStartsOn']) as k where b.settings->'business' ? k), '{}'::jsonb),
      'booking', coalesce((select jsonb_object_agg(k, b.settings->'booking'->k) from unnest(array['enabled','minAdvanceHours','maxAdvanceDays','slotInterval','bufferMinutes','cancellationPolicy','confirmation','cancelNoticeHours','allowCustomerChanges']) as k where b.settings->'booking' ? k), '{}'::jsonb),
      'appearance', coalesce(b.settings->'appearance', '{}'::jsonb)),
    'availability', jsonb_build_object(
      'weekly', coalesce(b.availability->'weekly', '{}'::jsonb),
      'exceptions', (select coalesce(jsonb_agg(jsonb_build_object('id', x->'id', 'from', x->'from', 'to', x->'to', 'type', x->'type', 'start', x->'start', 'end', x->'end', 'kind', x->'kind')), '[]'::jsonb) from jsonb_array_elements(coalesce(b.availability->'exceptions', '[]'::jsonb)) x),
      'blocks', (select coalesce(jsonb_agg(jsonb_build_object('id', x->'id', 'date', x->'date', 'start', x->'start', 'end', x->'end')), '[]'::jsonb) from jsonb_array_elements(coalesce(b.availability->'blocks', '[]'::jsonb)) x where (x->>'date')::date >= today)),
    'services', (select coalesce(jsonb_agg((s.data - 'isSample') || jsonb_build_object('id', s.id) order by (s.data->>'order')::numeric nulls last), '[]'::jsonb)
                 from public.services s where s.business_id = b.id and coalesce((s.data->>'active')::boolean, true) and coalesce((s.data->>'bookable')::boolean, true)),
    'busy', (select coalesce(jsonb_agg(jsonb_build_object('id', a.id, 'date', a.date, 'start', a.start_time, 'duration', a.duration, 'buffer', a.buffer)), '[]'::jsonb)
             from public.appointments a where a.business_id = b.id and a.date >= today and a.status in ('pending','confirmed','completed','noshow'))
  );
end $function$;

CREATE OR REPLACE FUNCTION public.book_appointment(p_service text, p_date date, p_start text, p_name text, p_email text, p_phone text, p_message text DEFAULT ''::text, p_slug text DEFAULT NULL::text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare
  b public.businesses; s public.services; dur int; buf int; reason text; cid text; uid uuid := auth.uid();
  auto boolean; st text; aid text; rf text; svc_name text; nm text := trim(coalesce(p_name, ''));
begin
  b := public.be_business(p_slug);
  if b.id is null then raise exception 'BE_SETUP: Online booking is not set up yet.'; end if;
  if (b.settings->'booking'->>'enabled') = 'false' then raise exception 'BE_PAUSED: Online booking is paused. Please contact us directly.'; end if;
  if length(nm) < 2 or length(nm) > 80 then raise exception 'BE_INPUT: Please enter your full name.'; end if;
  if p_email !~* '^[^\s@]+@[^\s@]+\.[^\s@]{2,}$' or length(p_email) > 120 then raise exception 'BE_INPUT: Please enter a valid email address.'; end if;
  if length(regexp_replace(coalesce(p_phone, ''), '\D', '', 'g')) < 7 or length(p_phone) > 30 then raise exception 'BE_INPUT: Please enter a valid phone number.'; end if;
  if p_start !~ '^\d{2}:\d{2}$' then raise exception 'BE_INPUT: Invalid time.'; end if;
  select * into s from public.services where business_id = b.id and id = p_service
    and coalesce((data->>'active')::boolean, true) and coalesce((data->>'bookable')::boolean, true);
  if not found then raise exception 'BE_SERVICE: This service is no longer available.'; end if;
  dur := (s.data->>'duration')::int;
  buf := coalesce(nullif(s.data->>'buffer', '')::int, nullif(b.settings->'booking'->>'bufferMinutes', '')::int, 0);
  svc_name := s.data->>'name';
  perform pg_advisory_xact_lock(hashtext(b.id::text || p_date::text));
  reason := public.be_check_slot(b, p_date, public.be_min(p_start), dur, buf, null, true);
  if reason is not null then raise exception 'BE_SLOT: Sorry, that time is no longer available. Please choose another time.'; end if;
  if uid is not null then
    cid := public.be_customer_client(b.id, split_part(nm, ' ', 1), nullif(trim(substr(nm, length(split_part(nm, ' ', 1)) + 1)), ''), p_phone);
  end if;
  auto := (b.settings->'booking'->>'confirmation') = 'auto';
  st := case when auto then 'confirmed' else 'pending' end;
  aid := 'apt_' || replace(gen_random_uuid()::text, '-', '');
  rf := 'BE-' || public.be_ref_code();
  insert into public.appointments (business_id, id, client_id, service_id, date, start_time, duration, buffer, status, ref, customer_id, data)
  values (b.id, aid, cid, p_service, p_date, p_start, dur, buf, st, rf, uid, jsonb_build_object(
    'id', aid, 'ref', rf, 'clientId', cid, 'serviceId', p_service, 'date', p_date, 'start', p_start, 'duration', dur, 'buffer', buf,
    'price', coalesce((s.data->>'price')::numeric, 0), 'status', st, 'source', 'online',
    'guest', jsonb_build_object('name', nm, 'email', trim(p_email), 'phone', trim(p_phone)),
    'notes', case when coalesce(trim(p_message), '') <> '' then 'Customer message: ' || left(trim(p_message), 500) else '' end,
    'createdAt', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'), 'customerId', uid));
  perform public.be_notify(b.id, 'booking', case when auto then 'New booking' else 'New booking request' end,
    nm || ' ' || case when auto then 'booked ' else 'requested ' end || svc_name || ' on ' || to_char(p_date, 'Dy DD Mon') || ' at ' || p_start || ' (' || rf || ').', '#/requests');
  return jsonb_build_object('id', aid, 'ref', rf, 'status', st, 'date', p_date, 'start', p_start, 'duration', dur, 'serviceId', p_service, 'serviceName', svc_name);
end $function$;

-- -------------------------------------------------------------- Customer account
CREATE OR REPLACE FUNCTION public.customer_profile(p_slug text DEFAULT NULL::text)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public', 'auth'
AS $function$
declare b public.businesses; c public.clients; uid uuid := auth.uid(); em text; is_owner boolean;
begin
  if uid is null then return null; end if;
  b := public.be_business(p_slug);
  select lower(email) into em from auth.users where id = uid;
  is_owner := b.id is not null and b.owner_id = uid;
  select * into c from public.clients where business_id = b.id and user_id = uid limit 1;
  if c.id is null and public.be_confirmed_email() is not null then
    select * into c from public.clients where business_id = b.id and lower(email) = public.be_confirmed_email() limit 1;
  end if;
  return jsonb_build_object('email', em, 'isOwner', is_owner, 'emailConfirmed', public.be_confirmed_email() is not null,
    'firstName', coalesce(c.data->>'firstName', ''), 'lastName', coalesce(c.data->>'lastName', ''), 'phone', coalesce(c.data->>'phone', ''));
end $function$;

CREATE OR REPLACE FUNCTION public.customer_update_profile(p_first text, p_last text, p_phone text, p_slug text DEFAULT NULL::text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare b public.businesses; cid text;
begin
  if auth.uid() is null then raise exception 'BE_AUTH: Please sign in.'; end if;
  if length(trim(coalesce(p_first, ''))) < 1 or length(p_first) > 60 or length(coalesce(p_last, '')) > 60 then raise exception 'BE_INPUT: Please enter your name.'; end if;
  if coalesce(p_phone, '') <> '' and (length(regexp_replace(p_phone, '\D', '', 'g')) < 7 or length(p_phone) > 30) then raise exception 'BE_INPUT: Please enter a valid phone number.'; end if;
  b := public.be_business(p_slug);
  if b.id is null then raise exception 'BE_SETUP: Please open the booking link you received from the business.'; end if;
  cid := public.be_customer_client(b.id, p_first, p_last, p_phone);
  update public.clients set data = data || jsonb_build_object('firstName', trim(p_first), 'lastName', trim(coalesce(p_last, '')), 'phone', trim(coalesce(p_phone, ''))), updated_at = now()
    where business_id = b.id and id = cid;
  return public.customer_profile(p_slug);
end $function$;

CREATE OR REPLACE FUNCTION public.my_bookings(p_slug text DEFAULT NULL::text)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare b public.businesses; tz text; now_local timestamp; notice int; allow boolean;
begin
  if auth.uid() is null then return '[]'::jsonb; end if;
  b := public.be_business(p_slug);
  if b.id is null then return '[]'::jsonb; end if;
  tz := coalesce(nullif(b.settings->'business'->>'timezone', ''), 'UTC');
  now_local := now() at time zone tz;
  notice := coalesce(nullif(b.settings->'booking'->>'cancelNoticeHours', '')::int, 24);
  allow := coalesce((b.settings->'booking'->>'allowCustomerChanges')::boolean, true);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'id', a.id, 'ref', a.ref, 'date', a.date, 'start', a.start_time, 'duration', a.duration, 'status', a.status,
      'price', a.data->'price', 'serviceId', a.service_id, 'serviceName', coalesce(s.data->>'name', 'Appointment'),
      'canChange', allow and a.status in ('pending','confirmed') and a.date + make_interval(mins => public.be_min(a.start_time)) >= now_local + make_interval(hours => notice),
      'upcoming', a.date + make_interval(mins => public.be_min(a.start_time)) >= now_local and a.status in ('pending','confirmed'))
      order by a.date desc, a.start_time desc)
    from public.appointments a left join public.services s on s.business_id = a.business_id and s.id = a.service_id
    where a.business_id = b.id and public.be_customer_owns(a)), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.customer_cancel(p_id text, p_slug text DEFAULT NULL::text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare a public.appointments; nm text; svc text;
begin
  a := public.be_customer_appt(p_id, p_slug);
  update public.appointments set status = 'cancelled',
    data = data || jsonb_build_object('status', 'cancelled', 'cancelledBy', 'customer', 'updatedAt', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'))
    where business_id = a.business_id and id = a.id;
  select coalesce(c.data->>'firstName', '') || ' ' || coalesce(c.data->>'lastName', '') into nm from public.clients c where c.business_id = a.business_id and c.id = a.client_id;
  nm := coalesce(nullif(trim(nm), ''), a.data->'guest'->>'name', 'A customer');
  select data->>'name' into svc from public.services where business_id = a.business_id and id = a.service_id;
  perform public.be_notify(a.business_id, 'cancelled', 'Cancelled by customer', nm || ' cancelled ' || coalesce(svc, 'their appointment') || ' on ' || to_char(a.date, 'Dy DD Mon') || ' at ' || a.start_time || ' (' || a.ref || ').', '#/calendar?date=' || a.date || '&appt=' || a.id);
  return jsonb_build_object('ok', true, 'ref', a.ref, 'name', nm, 'service', svc, 'date', a.date, 'start', a.start_time);
end $function$;

CREATE OR REPLACE FUNCTION public.customer_reschedule(p_id text, p_date date, p_start text, p_slug text DEFAULT NULL::text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public'
AS $function$
declare a public.appointments; b public.businesses; reason text; st text; nm text; svc text;
begin
  a := public.be_customer_appt(p_id, p_slug);
  b := public.be_business(p_slug);
  if p_start !~ '^\d{2}:\d{2}$' then raise exception 'BE_INPUT: Invalid time.'; end if;
  perform pg_advisory_xact_lock(hashtext(b.id::text || p_date::text));
  reason := public.be_check_slot(b, p_date, public.be_min(p_start), a.duration, a.buffer, a.id, true);
  if reason is not null then raise exception 'BE_SLOT: Sorry, that time is not available. Please choose another time.'; end if;
  st := case when (b.settings->'booking'->>'confirmation') = 'auto' then 'confirmed' else 'pending' end;
  update public.appointments set date = p_date, start_time = p_start, status = st,
    data = data || jsonb_build_object('date', p_date, 'start', p_start, 'status', st, 'rescheduledBy', 'customer', 'previous', a.date::text || ' ' || a.start_time, 'updatedAt', to_char(now() at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'))
    where business_id = a.business_id and id = a.id;
  select coalesce(c.data->>'firstName', '') || ' ' || coalesce(c.data->>'lastName', '') into nm from public.clients c where c.business_id = a.business_id and c.id = a.client_id;
  nm := coalesce(nullif(trim(nm), ''), a.data->'guest'->>'name', 'A customer');
  select data->>'name' into svc from public.services where business_id = a.business_id and id = a.service_id;
  perform public.be_notify(a.business_id, 'rescheduled', 'Rescheduled by customer', nm || ' moved ' || coalesce(svc, 'their appointment') || ' from ' || to_char(a.date, 'Dy DD Mon') || ' ' || a.start_time || ' to ' || to_char(p_date, 'Dy DD Mon') || ' ' || p_start || case when st = 'pending' then ' – please confirm.' else '.' end || ' (' || a.ref || ')', '#/calendar?date=' || p_date || '&appt=' || a.id);
  return jsonb_build_object('ok', true, 'ref', a.ref, 'status', st, 'name', nm, 'service', svc, 'date', p_date, 'start', p_start, 'previous', a.date::text || ' ' || a.start_time);
end $function$;

-- -------------------------------------------------------------- Row level security (owner only; customers use the functions above)
alter table public.businesses enable row level security;
alter table public.services enable row level security;
alter table public.clients enable row level security;
alter table public.appointments enable row level security;

drop policy if exists "owner reads business" on public.businesses;
drop policy if exists "owner updates business" on public.businesses;
drop policy if exists "owner manages services" on public.services;
drop policy if exists "owner manages clients" on public.clients;
drop policy if exists "owner manages appointments" on public.appointments;
create policy "owner reads business" on public.businesses for select to authenticated using (owner_id = (select auth.uid()));
create policy "owner updates business" on public.businesses for update to authenticated using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));
create policy "owner manages services" on public.services for all to authenticated using (public.be_is_owner(business_id)) with check (public.be_is_owner(business_id));
create policy "owner manages clients" on public.clients for all to authenticated using (public.be_is_owner(business_id)) with check (public.be_is_owner(business_id));
create policy "owner manages appointments" on public.appointments for all to authenticated using (public.be_is_owner(business_id)) with check (public.be_is_owner(business_id));

revoke all on public.businesses, public.services, public.clients, public.appointments from anon;

-- -------------------------------------------------------------- Function permissions
revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function public.be_min(text) to anon, authenticated;
grant execute on function public.be_is_owner(uuid) to authenticated;
grant execute on function public.get_public_business(text) to anon, authenticated;
grant execute on function public.book_appointment(text, date, text, text, text, text, text, text) to anon, authenticated;
grant execute on function public.create_business(jsonb, jsonb) to authenticated;
grant execute on function public.set_business_slug(text) to authenticated;
grant execute on function public.be_alert_target(text, text) to anon, authenticated;
grant execute on function public.customer_profile(text) to authenticated;
grant execute on function public.customer_update_profile(text, text, text, text) to authenticated;
grant execute on function public.my_bookings(text) to authenticated;
grant execute on function public.customer_cancel(text, text) to authenticated;
grant execute on function public.customer_reschedule(text, date, text, text) to authenticated;

-- -------------------------------------------------------------- Live updates for the owner dashboard
do $$ begin
  alter publication supabase_realtime add table public.appointments, public.clients, public.services, public.businesses;
exception when duplicate_object then null; end $$;
