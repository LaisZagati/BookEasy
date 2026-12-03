# BookEasy

*Less admin. More business.* — Created by **Digital Studio Co.**

BookEasy is an appointment management web app for small businesses, freelancers and independent service providers (salons, barbers, massage therapists, Pilates and yoga instructors, personal trainers, coaches, therapists). It is plain HTML, CSS and JavaScript: **no build step, no framework, no backend required**. It opens straight from the folder and deploys to any static host. An optional email function for Vercel is included.

---

## Quick start

- **`index.html`** is the business dashboard, **`book.html`** the customer booking page and **`account.html`** the customer account page. Each is a single file with all of its CSS and JavaScript inside, so there's no build step.
- **Deploy:** upload *all* files and folders in this package to the root of a GitHub repository (or drag the folder into Vercel), then import it in Vercel with Framework "Other" and leave Build Command empty.
- `manifest.webmanifest`, `sw.js` and `icons/` add the installable-app and offline features. `api/notify.js` adds the optional automatic emails (section 9). The pages also work without them.
- **Online database:** `bookeasy-config.js` connects to your Supabase project. Finish the setup in section 5 (website address, email settings, then create the owner account).
- To try it locally, double-click `index.html`.

## 1. What's included

```
├── index.html              ← Business dashboard (single file: HTML + CSS + JS)
├── book.html               ← Public customer booking page (single file)
├── account.html            ← Customer account page (single file, online mode)
├── bookeasy-config.js      ← Supabase connection (leave empty for browser-only mode)
├── supabase/schema.sql     ← Database setup for a new Supabase project
├── api/notify.js           ← Optional automatic emails (Vercel function + Resend)
├── manifest.webmanifest    ← PWA manifest for the dashboard (installable app)
├── manifest-booking.webmanifest ← PWA manifest for customers (booking & account pages)
├── sw.js                   ← Service worker (offline support)
├── vercel.json             ← Vercel headers config
├── README.md
└── icons/                  ← App icons, Apple touch icon, favicon
```

## 2. Features

- **Dashboard**: today's overview (today, completed, upcoming, cancelled, new requests, total clients), quick actions, today's schedule, upcoming list, weekly bar chart, status breakdown, revenue overview, recent activity. Every number comes from your saved records and updates as soon as anything changes.
- **Appointments**: create, edit, reschedule, cancel, delete, mark as completed or no-show, plus notes, client, service, duration, price, date and time. There are five statuses (Pending, Confirmed, Completed, Cancelled, No-show), each with its own icon and colour.
- **Double-booking prevention**: overlaps (including buffer time) are blocked. Booking outside working hours, during breaks or in blocked time asks for confirmation first.
- **Calendar**: day, week, month and agenda views. Click a free slot to book, click an appointment to view or edit it, and drag and drop with mouse or pen to reschedule (with Undo). Services are colour-coded and closed, break and blocked times are shaded. A swipeable day strip appears on phones.
- **Clients (CRM)**: profiles show contact details, date added, private notes (auto-saved), appointment history, total appointments, total spending (from completed appointments), last appointment and upcoming appointments. You can search, filter, sort, add, edit and delete clients, and duplicates are detected by email, phone or name.
- **Services**: name, description, category, duration, price, optional image, buffer time, active/inactive, show on booking page, display order and calendar colour. You can add as many services as you need.
- **Availability**: different hours per weekday, multiple breaks per day (lunch etc.), "copy to all", days off, holidays, unavailable date ranges, special opening hours and blocked time slots. A live slot preview shows exactly what customers will see.
- **Booking requests**: requests come in from the public page with a unique reference (e.g. `BE-7KQ2MX`). You can confirm (a client is matched or created automatically) or decline, and auto-confirm is optional.
- **Public booking page**: service → date → time → details → review → on-screen confirmation, with an *Add to calendar* (.ics) download. It is branded with your logo, colours, welcome message, description and contact details. Only genuinely available times are shown, and no private data is exposed.
- **Notifications centre**: new requests, upcoming appointments, cancellations, reschedules and new clients, each with on/off settings.
- **Reports**: totals, completed, cancelled, no-show rate, new vs returning clients, popular services, revenue from completed appointments, and monthly and weekly trends. You can filter by date range and export CSV.
- **Settings**: business profile and timezone, booking rules (minimum/maximum advance, buffer, slot interval, cancellation policy, confirmation mode), appearance and data management (JSON backup and restore, CSV exports, import sample data, reset demo, clear all).
- **Demo mode**: 12 clients, 5 services and 20 appointments with mixed statuses, generated relative to today. Sample records are marked with a **Sample** label and can be removed without touching real records.
- **Mobile and PWA**: mobile-first layout, bottom navigation with a create button, large touch targets, bottom-sheet dialogs and iPhone safe-area spacing. It is installable (manifest, icons, Apple touch icon, service worker) and works offline after the first visit.

## 3. Run it locally

**Quickest:** double-click `index.html`. Everything works except offline mode and the published booking snapshot, because browsers only allow those over `http(s)`.

**Recommended:** serve the folder so the service worker works too:

```bash
cd bookeasy
python3 -m http.server 8080
# open http://localhost:8080
```

(Any static server works: VS Code "Live Server", `npx serve`, etc.)

## 4. Deploy to GitHub and Vercel

1. Create a new GitHub repository and upload **everything in this package** (drag the files *and* the `icons` and `api` folders into *Add file → Upload files*), so `index.html` sits at the repository root, not inside a subfolder.
2. Go to [vercel.com](https://vercel.com) → **Add New… → Project** → import the repository.
3. Framework preset: **Other**. Leave the build command and output directory **empty** (there is no build).
4. Click **Deploy**. Your app is live at `https://your-project.vercel.app/` and the booking page at `/book.html`.
5. Optional: add your own domain in Vercel → Project → Settings → Domains.

**After each update**, change `VERSION` at the top of `sw.js` (for example `bookeasy-v1.0.1`) so installed apps download the new files.

Other static hosts (Netlify, GitHub Pages, Cloudflare Pages, normal web hosting) work the same way. Just upload the files.

## 5. Online database, owner login and customer accounts (Supabase)

When `bookeasy-config.js` contains a Supabase URL and publishable key, BookEasy switches to **online mode**. Online mode is **multi-business**: any number of businesses can create their own owner account on the same website, and each one only ever sees its own clients, services and appointments.

- **One account per business:** each owner signs up on the dashboard (`index.html`), chooses *Explore with sample data* or *Start with my business*, and gets a private space. The database's security rules (RLS) make sure an owner can never read or change another business's data.
- **Each business has its own links:** `book.html?b=<link-name>` for booking and `account.html?b=<link-name>` for customer accounts. The link name is created from the business name and can be changed in *Settings › Booking page › Link name*. Copy the full links from there.
- **Owner login:** the dashboard asks you to sign in. Your data is saved in the database and syncs across your phone, laptop and tablet.
- **Live bookings:** bookings from any device appear in your dashboard straight away, with no request codes or `booking-config.json`.
- **Customer accounts (`account.html`):** customers sign up or sign in (with a password or an email link). They can see upcoming and past bookings, book again with their details already filled in, cancel or reschedule online, and update their details.
- **Your rules apply:** in *Settings › Booking settings*, choose whether customers can change bookings online and up to how many hours before (default 24). Closer than that, they're asked to contact you. In manual-confirmation mode, a rescheduled booking goes back to *Pending* for you to confirm.
- **Checks run on the server:** free times, double bookings, the notice period and privacy are all enforced by the database. Customers only ever see their own bookings, never other clients or your private notes.
- **You're told about every change:** customer cancellations and reschedules appear in Notifications. If automatic emails are set up (section 9), they're also emailed to you.

### A. Your BookEasy project (already set up)

The Supabase project **BookEasy** (region Paris) is ready, and `bookeasy-config.js` already contains its address and publishable key. To finish:

1. **Upload all files to GitHub**, including `account.html`, `bookeasy-config.js` and the `supabase` folder, and let Vercel deploy.
2. **Set your website address in Supabase.** Go to *Authentication → URL Configuration*:
   - **Site URL:** your Vercel address, e.g. `https://bookeasy-yourname.vercel.app`
   - **Redirect URLs:** add `https://bookeasy-yourname.vercel.app/**`

   Without this, confirmation and password-reset links open the wrong page.
3. **Email confirmation:** go to *Authentication → Sign In / Providers → Email*.
   - **While testing,** you can turn **Confirm email** off, so new accounts work immediately.
   - **Turn it back on before real customers use it.** It protects customers: earlier bookings made with an email address only appear in an account once that email is confirmed.
4. **Login emails:** Supabase's built-in email sender only allows a few emails per hour. For real use, go to *Authentication → Emails → SMTP Settings*, enable custom SMTP and use Resend:
   - Host: `smtp.resend.com`
   - Port: `465`
   - Username: `resend`
   - Password: a Resend API key
   - Sender email: an address on your verified domain
5. **Open your website and create your owner account** (*Create owner account*). Choose *Explore with sample data* or *Start with my business*. Every other business does the same with their own email: each gets its own private space.
6. **Share your links:** copy your booking link and customer account link from *Settings › Booking page*. They end in `?b=<your link name>`, which tells the page which business to show. A plain `/book.html` with no link name only works while there is just one business; otherwise it asks the customer to use the business's link.
7. **Customers** sign up on the account page they reach from a business's link. One customer account can book with several businesses; each business only sees its own bookings.

Moving data from the browser-only version: export a backup from the old version (*Settings › Data management › Full backup*), then restore it in online mode. It's uploaded to the database.

### B. Setting up a new project (for buyers or another business)

1. Create a free project at [supabase.com](https://supabase.com) (region close to the business).
2. Go to *SQL Editor → New query*, paste the whole of `supabase/schema.sql` and click **Run**.
3. Go to *Project Settings → API*. Copy the **Project URL** and the **publishable** key (it starts with `sb_publishable_`) into `bookeasy-config.js`. Never use the secret / service_role key.
4. Follow steps 1 to 6 above.

To run BookEasy **without** a database, leave both values in `bookeasy-config.js` empty (`''`). Everything then works offline in one browser, as described in section 6.

## 6. Browser-only mode: how data works without a database

BookEasy saves everything in the browser's **localStorage**, on the device where it is used.

- Data survives refreshes and restarts, but it is **not synchronised between devices** and is removed if the browser's site data is cleared. **Settings → Data management → Full backup** exports everything as JSON. **Restore from backup** brings it back on any device.
- **Booking page on the same browser as the dashboard:** requests appear in *Requests* instantly. This is ideal for demos, or for a tablet at the front desk.
- **Booking page on a customer's own phone:** without a server, a customer's browser cannot write into yours. BookEasy handles this honestly:
  1. In **Settings → Booking page**, click **Download booking-config.json** and add the file next to `book.html` in your repository, then redeploy. It contains only public info: profile, bookable services, hours and *anonymous* busy times. It never includes client names, contacts or notes.
  2. Customers then see your services and free times. When they finish, they tap **Send request by email**, which opens their email app with the details and a request code addressed to you.
  3. In **Requests → Import request code**, paste the email and the request appears ready to confirm.
  4. Re-publish the snapshot whenever your hours change or your calendar fills up.
- iPhone note: data in the installed home-screen app is kept separately from Safari. Use backup/restore if you switch.

## 7. Customising for a client business

- **Business name, logo, colours, welcome message, timezone, currency:** set these in the app's Settings. No code is needed.
- **App design tokens** (colours, radii, fonts) are in `:root` at the top of `css/styles.css`.
- **Service colour palette:** `BE.SERVICE_COLORS` in `js/core.js`. It was checked for colour-blind separation, and service colours always appear next to service names.
- **Demo content:** `BE.demo.build()` in `js/core.js`.
- **Branding text** ("Created by Digital Studio Co.") is in `js/app.js`, `js/booking.js` and this README.

## 8. Running it for many businesses (SaaS)

Online mode already works for many businesses (section 5):

- Every database row carries a `business_id`, and all security rules are per business. Owners can only reach their own data, and customers only their own bookings.
- `create_business` gives each new owner one business with a unique link name; `set_business_slug` lets them change it.
- Home-screen apps: when a customer adds a business's booking page to their phone, the small file `api/manifest.js` makes the icon open that business's page.

Still to add if you charge for it:

1. Subscription billing (for example Stripe), and a way to switch off a business that stops paying.
2. Terms of use and a privacy policy: you host your users' customer data, so you are responsible for it (e.g. GDPR).
3. Scheduled reminder emails with a Supabase scheduled job or a Vercel Cron job.

## 9. Messaging clients

### Message client buttons (work straight away, no setup)

After you **confirm, cancel, decline or reschedule** an appointment, BookEasy opens a ready-written message for the client. The text includes the service, date, time, address, booking reference and your cancellation policy, and you can edit it before sending. Tap **WhatsApp**, **Email** or **SMS** and the message opens in your own app, ready to send. Tap **Copy** to paste it anywhere.

- The same button appears in every appointment (**Message client**), on each booking request, and next to upcoming appointments in Notifications (**Send reminder**).
- Templates available: booking confirmed, rescheduled, cancelled, request declined, request received and reminder.
- Set a **default country code** (e.g. `+34`) in *Settings › Notifications* so numbers saved without one still work with WhatsApp.
- Prefer not to see the pop-up? Switch off *Offer to message the client after changes*. A **Message client** button appears instead.

### Automatic emails (optional, free with Resend)

With this set up, clients are emailed automatically when you confirm, cancel, decline or reschedule. You also get an email, including the importable request code, for every booking made on your booking page, whichever device it's made on. This uses the small server file `api/notify.js`, which Vercel runs for you. You don't need Node.js on your computer.

1. **Create a Resend account** at [resend.com](https://resend.com) (the free plan includes 3,000 emails a month).
2. **Verify your domain** in Resend → *Domains* (e.g. `digitalstudio-co.com`). Add the DNS records it shows at your domain provider and wait until it says *Verified*. Without a verified domain, Resend only sends test emails to your own address.
3. **Create an API key** in Resend → *API Keys*. Copy it, but **never** put it in the app files or paste it into chats.
4. In **Vercel → your project → Settings → Environment Variables**, add:

   **With the online database (several businesses):**

   | Name | Value |
   |---|---|
   | `RESEND_API_KEY` | your Resend key (starts with `re_`) |
   | `EMAIL_FROM` | e.g. `BookEasy <bookings@yourdomain.com>` (must use the verified domain) |
   | `SUPABASE_URL` | your Supabase Project URL (same as in `bookeasy-config.js`) |
   | `SUPABASE_PUBLISHABLE_KEY` | your Supabase publishable key (same as in `bookeasy-config.js`) |

   **Without the database (browser-only, one business):**

   | Name | Value |
   |---|---|
   | `RESEND_API_KEY` | your Resend key (starts with `re_`) |
   | `EMAIL_FROM` | e.g. `Luma Wellness <bookings@yourdomain.com>` (must use the verified domain) |
   | `NOTIFY_TOKEN` | a long password you make up, e.g. `bloom-7Hq2-pX91-studio` |
   | `OWNER_EMAIL` | where online booking requests should be emailed to you |

5. **Redeploy** (Vercel → *Deployments* → ⋯ → *Redeploy*), so the new variables are used.
6. In BookEasy, go to **Settings › Notifications › Automatic emails**, turn on **Email clients automatically**, save, and press **Send test email**. With the database, no key is needed: each owner is recognised by their sign-in. Without it, first paste your `NOTIFY_TOKEN` as the **Dashboard send key**. The status badge shows *Connected* when everything works.

Each business's emails show its own name as the sender name (e.g. *Bella Nails <bookings@yourdomain.com>*), with replies going to the business's email. Booking alerts go to the email in each business's *Business profile* (or their login email if that's empty).

Security notes:
- The Resend key lives only in Vercel. The app never sees it.
- With the database, a signed-in owner can only email **their own clients** (and themselves). Strangers can't use your function to send email.
- The public booking page can only alert the business the booking was made with, and only for a booking made or changed in the last 20 minutes.

### What's still not automatic

- **Timed reminders** (e.g. "your appointment is tomorrow") aren't built yet. With the online database they can be added as a scheduled job (section 8). Use **Send reminder** in Notifications for now.
- **Automatic SMS** needs a paid provider such as Twilio. The SMS button sends from your own phone at no cost.

## 10. Tested workflows

These were tested end to end in Chromium at desktop and iPhone sizes (Europe/Madrid timezone):

- creating, editing, rescheduling (form and drag & drop), cancelling, completing, marking no-show and deleting appointments
- double-booking prevention, including buffer time, and outside-hours warnings
- creating, editing, deleting and duplicate-checking clients
- adding services, with validation
- changing working hours, breaks, blocked time and holidays, and generating available slots
- the full public booking flow, with the request appearing in the dashboard, then confirmed
- importing request codes
- filtering and searching appointments and clients
- reports with date ranges
- CSV exports (appointments, clients, report) and JSON backup/restore
- data persisting after a browser refresh
- importing, clearing and resetting demo data, and clearing all data

## 11. Browser support

Current Safari (iOS 15+), Chrome, Edge, Firefox and Samsung Internet. Fonts (Fraunces and Plus Jakarta Sans) load from Google Fonts, with system fonts as a fallback offline.

---

**BookEasy** · *Less admin. More business.* · Created by Digital Studio Co.
