/* ==========================================================================
   BookEasy – api/notify.js  (Vercel Serverless Function, no dependencies)

   Sends emails through Resend (https://resend.com). It does nothing until
   these Environment Variables are set in Vercel → Project → Settings:

     RESEND_API_KEY  Your Resend API key (starts with re_)
     EMAIL_FROM      Sender, e.g.  Luma Wellness <bookings@yourdomain.com>
                     (the domain must be verified in Resend)
   WITH THE ONLINE DATABASE (several businesses, each with their own account):
     SUPABASE_URL              Your Supabase Project URL
     SUPABASE_PUBLISHABLE_KEY  Your Supabase publishable key (the same one as
                               in bookeasy-config.js – it is safe to use here)
     → Each signed-in owner can email THEIR OWN clients (no send key needed),
       and booking alerts go to each business's own email (Business profile).

   WITHOUT THE DATABASE (one business, browser-only):
     NOTIFY_TOKEN    A long password you make up. Paste the same value in
                     BookEasy → Settings → Notifications → "Dashboard send key".
     OWNER_EMAIL     (optional) Where new online booking requests are sent.

   GET  /api/notify  → { configured, ownerAlerts, accounts }   (no secrets returned)
   POST /api/notify  { type: 'client', to, subject, text, fromName, replyTo }
                     needs  Authorization: Bearer <owner sign-in>  (database)
                     or     x-bookeasy-key = NOTIFY_TOKEN           (no database)
   POST /api/notify  { type: 'owner-request', slug, request: {...} }
                     public, but only emails the business the booking belongs to
   ========================================================================== */
const crypto = require('crypto');

const esc = (s) => String(s == null ? '' : s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const clip = (s, n) => String(s == null ? '' : s).slice(0, n);
const isEmail = (e) => /^[^\s@<>,;]+@[^\s@<>,;]+\.[^\s@<>,;]{2,}$/.test(String(e || '').trim());
const safeEqual = (a, b) => {
  const x = Buffer.from(String(a || '')), y = Buffer.from(String(b || ''));
  return x.length === y.length && x.length > 0 && crypto.timingSafeEqual(x, y);
};
const htmlEmail = (title, text) => `<!doctype html><html><body style="margin:0;background:#FAF6F0;font-family:-apple-system,Segoe UI,Roboto,Arial,sans-serif;color:#2A1F2D">
<div style="max-width:560px;margin:0 auto;padding:28px 18px">
<div style="background:#FFFDF9;border:1px solid #ECE4D8;border-radius:18px;padding:26px 24px">
<h1 style="font-family:Georgia,serif;font-weight:500;font-size:22px;color:#4A2545;margin:0 0 16px">${esc(title)}</h1>
<div style="font-size:15px;line-height:1.6;white-space:pre-wrap">${esc(text)}</div>
</div><p style="text-align:center;font-size:12px;color:#8A7F8C;margin-top:18px">Sent with BookEasy</p></div></body></html>`;

/* ---- Online database (Supabase) helpers ---- */
const sbUrl = () => String(process.env.SUPABASE_URL || '').replace(/\/+$/, '');
const sbKey = () => process.env.SUPABASE_PUBLISHABLE_KEY || process.env.SUPABASE_ANON_KEY || '';
async function sb(path, { token, method = 'GET', body } = {}) {
  const res = await fetch(sbUrl() + path, {
    method,
    headers: { apikey: sbKey(), Authorization: `Bearer ${token || sbKey()}`, 'Content-Type': 'application/json' },
    body: body ? JSON.stringify(body) : undefined,
  });
  const j = await res.json().catch(() => null);
  return res.ok ? j : null;
}
/** The signed-in owner's business (checked with their own sign-in, so the database rules apply). */
async function ownerFromToken(authHeader) {
  const token = (String(authHeader || '').match(/^Bearer\s+(.+)$/i) || [])[1];
  if (!token) return null;
  const user = await sb('/auth/v1/user', { token });
  if (!user || !user.id) return null;
  const rows = await sb('/rest/v1/businesses?select=id,settings&limit=1', { token });
  const biz = Array.isArray(rows) && rows[0];
  return biz ? { token, user, biz } : null;
}

async function sendViaResend({ from, to, subject, text, replyTo }) {
  const res = await fetch('https://api.resend.com/emails', {
    method: 'POST',
    headers: { Authorization: `Bearer ${process.env.RESEND_API_KEY}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ from, to: [to], subject, text, html: htmlEmail(subject, text), reply_to: replyTo && isEmail(replyTo) ? replyTo : undefined }),
  });
  const j = await res.json().catch(() => ({}));
  if (!res.ok) throw new Error(j.message || `Resend error ${res.status}`);
  return j;
}

module.exports = async function handler(req, res) {
  res.setHeader('Cache-Control', 'no-store');
  const { RESEND_API_KEY, EMAIL_FROM, NOTIFY_TOKEN, OWNER_EMAIL } = process.env;
  const accounts = !!(sbUrl() && sbKey());
  const configured = !!(RESEND_API_KEY && EMAIL_FROM && (NOTIFY_TOKEN || accounts));
  const ownerAlerts = !!(RESEND_API_KEY && EMAIL_FROM && (accounts || OWNER_EMAIL));

  if (req.method === 'GET') return res.status(200).json({ configured, ownerAlerts, accounts });
  if (req.method !== 'POST') return res.status(405).json({ ok: false, error: 'Method not allowed' });

  let body = req.body;
  if (typeof body === 'string') { try { body = JSON.parse(body); } catch (e) { body = {}; } }
  body = body || {};

  try {
    if (body.type === 'client') {
      if (!configured) return res.status(503).json({ ok: false, error: 'Email is not configured on the server.' });
      if (!isEmail(body.to)) return res.status(400).json({ ok: false, error: 'Invalid recipient email.' });
      const to = body.to.trim().toLowerCase();
      if (accounts && req.headers.authorization) {
        // Online accounts: only a signed-in owner, and only to their own clients (or themselves)
        const o = await ownerFromToken(req.headers.authorization);
        if (!o) return res.status(401).json({ ok: false, error: 'Please sign in again to send emails.' });
        const own = [String(o.user.email || '').toLowerCase(), String(((o.biz.settings || {}).business || {}).email || '').toLowerCase()];
        if (!own.includes(to)) {
          const hit = await sb(`/rest/v1/clients?select=id&business_id=eq.${encodeURIComponent(o.biz.id)}&email=ilike.${encodeURIComponent(to.replace(/[%_*]/g, ''))}&limit=1`, { token: o.token });
          if (!Array.isArray(hit) || !hit.length) return res.status(403).json({ ok: false, error: 'You can only email your own clients. Add this email to the client first.' });
        }
      } else if (!NOTIFY_TOKEN || !safeEqual(req.headers['x-bookeasy-key'], NOTIFY_TOKEN)) {
        return res.status(401).json({ ok: false, error: 'Wrong dashboard send key. Check Settings › Notifications.' });
      }
      const subject = clip(body.subject, 200).replace(/[\r\n]+/g, ' ');
      const text = clip(body.text, 5000);
      if (!subject || !text) return res.status(400).json({ ok: false, error: 'Missing subject or message.' });
      // Use the business name as the display name, keep the verified address
      const addr = (EMAIL_FROM.match(/<([^>]+)>/) || [null, EMAIL_FROM])[1];
      const name = clip(body.fromName, 80).replace(/["<>\r\n]/g, '').trim();
      const from = name ? `${name} <${addr}>` : EMAIL_FROM;
      await sendViaResend({ from, to, subject, text, replyTo: body.replyTo });
      return res.status(200).json({ ok: true });
    }

    if (body.type === 'owner-request') {
      if (!ownerAlerts) return res.status(503).json({ ok: false, error: 'Owner alerts are not configured.' });
      const r = body.request || {};
      // Who gets the alert: with the database, the business this booking belongs to
      // (only answered for a booking made or changed in the last 20 minutes).
      let alertTo = OWNER_EMAIL, alertName = '';
      if (accounts) {
        const t = await sb('/rest/v1/rpc/be_alert_target', { method: 'POST', body: { p_slug: clip(body.slug, 40) || null, p_ref: clip(r.ref, 20) } });
        if (!t || !isEmail(t.email)) return res.status(404).json({ ok: false, error: 'Booking not found.' });
        alertTo = t.email; alertName = t.name || '';
      }
      const f = (k, n = 200) => clip(r[k], n).replace(/[\r]/g, '');
      const confirmed = r.status === 'confirmed';
      const kind = ['cancelled', 'rescheduled'].includes(r.kind) ? r.kind : 'new';
      const head = kind === 'cancelled' ? 'Booking cancelled by customer' : kind === 'rescheduled' ? (confirmed ? 'Booking moved by customer' : 'Customer asked for a new time') : confirmed ? 'New booking' : 'New booking request';
      const subject = `${head} ${f('ref', 20)} – ${f('service', 80)}`.replace(/\n/g, ' ');
      const intro = kind === 'cancelled' ? 'A customer cancelled their booking online' : kind === 'rescheduled' ? `A customer moved their booking online${r.previous ? ' (previously ' + f('previous', 60) + ')' : ''}${confirmed ? '' : ' – please confirm the new time in your dashboard'}` : confirmed ? 'A new booking was made and confirmed automatically' : 'You have a new booking request';
      const text = `${intro}:\n\nService: ${f('service', 80)}\nDate: ${f('when', 80)}\nName: ${f('name', 80)}\nEmail: ${f('email', 120)}\nPhone: ${f('phone', 40)}\n${r.message ? 'Message: ' + f('message', 500) + '\n' : ''}Reference: ${f('ref', 20)}\n${r.code ? `\nIf it doesn't appear in your BookEasy dashboard, open Requests › Import request code and paste:\n\n${f('code', 3000)}\n` : ''}`;
      const addr = (EMAIL_FROM.match(/<([^>]+)>/) || [null, EMAIL_FROM])[1];
      const from = alertName ? `${clip(alertName, 60).replace(/["<>\r\n]/g, '')} via BookEasy <${addr}>` : EMAIL_FROM;
      await sendViaResend({ from, to: alertTo, subject, text, replyTo: isEmail(r.email) ? r.email : undefined });
      return res.status(200).json({ ok: true });
    }

    return res.status(400).json({ ok: false, error: 'Unknown request type.' });
  } catch (e) {
    return res.status(502).json({ ok: false, error: e.message || 'Email could not be sent.' });
  }
};
