/* ==========================================================================
   BookEasy – api/notify.js  (Vercel Serverless Function, no dependencies)

   Sends emails through Resend (https://resend.com). It does nothing until
   these Environment Variables are set in Vercel → Project → Settings:

     RESEND_API_KEY  Your Resend API key (starts with re_)
     EMAIL_FROM      Sender, e.g.  Luma Wellness <bookings@yourdomain.com>
                     (the domain must be verified in Resend)
     NOTIFY_TOKEN    A long password you make up. Paste the same value in
                     BookEasy → Settings → Notifications → "Dashboard send key".
     OWNER_EMAIL     (optional) Where new online booking requests are sent.

   GET  /api/notify  → { configured, ownerAlerts }   (no secrets returned)
   POST /api/notify  { type: 'client', to, subject, text, fromName, replyTo }
                     needs header x-bookeasy-key = NOTIFY_TOKEN
   POST /api/notify  { type: 'owner-request', request: {...} }
                     public, but only ever emails OWNER_EMAIL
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
  const configured = !!(RESEND_API_KEY && EMAIL_FROM && NOTIFY_TOKEN);
  const ownerAlerts = !!(RESEND_API_KEY && EMAIL_FROM && OWNER_EMAIL);

  if (req.method === 'GET') return res.status(200).json({ configured, ownerAlerts });
  if (req.method !== 'POST') return res.status(405).json({ ok: false, error: 'Method not allowed' });

  let body = req.body;
  if (typeof body === 'string') { try { body = JSON.parse(body); } catch (e) { body = {}; } }
  body = body || {};

  try {
    if (body.type === 'client') {
      if (!configured) return res.status(503).json({ ok: false, error: 'Email is not configured on the server.' });
      if (!safeEqual(req.headers['x-bookeasy-key'], NOTIFY_TOKEN)) return res.status(401).json({ ok: false, error: 'Wrong dashboard send key. Check Settings › Notifications.' });
      if (!isEmail(body.to)) return res.status(400).json({ ok: false, error: 'Invalid recipient email.' });
      const subject = clip(body.subject, 200).replace(/[\r\n]+/g, ' ');
      const text = clip(body.text, 5000);
      if (!subject || !text) return res.status(400).json({ ok: false, error: 'Missing subject or message.' });
      // Use the business name as the display name, keep the verified address
      const addr = (EMAIL_FROM.match(/<([^>]+)>/) || [null, EMAIL_FROM])[1];
      const name = clip(body.fromName, 80).replace(/["<>\r\n]/g, '').trim();
      const from = name ? `${name} <${addr}>` : EMAIL_FROM;
      await sendViaResend({ from, to: body.to.trim(), subject, text, replyTo: body.replyTo });
      return res.status(200).json({ ok: true });
    }

    if (body.type === 'owner-request') {
      if (!ownerAlerts) return res.status(503).json({ ok: false, error: 'Owner alerts are not configured.' });
      const r = body.request || {};
      const f = (k, n = 200) => clip(r[k], n).replace(/[\r]/g, '');
      const confirmed = r.status === 'confirmed';
      const kind = ['cancelled', 'rescheduled'].includes(r.kind) ? r.kind : 'new';
      const head = kind === 'cancelled' ? 'Booking cancelled by customer' : kind === 'rescheduled' ? (confirmed ? 'Booking moved by customer' : 'Customer asked for a new time') : confirmed ? 'New booking' : 'New booking request';
      const subject = `${head} ${f('ref', 20)} – ${f('service', 80)}`.replace(/\n/g, ' ');
      const intro = kind === 'cancelled' ? 'A customer cancelled their booking online' : kind === 'rescheduled' ? `A customer moved their booking online${r.previous ? ' (previously ' + f('previous', 60) + ')' : ''}${confirmed ? '' : ' – please confirm the new time in your dashboard'}` : confirmed ? 'A new booking was made and confirmed automatically' : 'You have a new booking request';
      const text = `${intro}:\n\nService: ${f('service', 80)}\nDate: ${f('when', 80)}\nName: ${f('name', 80)}\nEmail: ${f('email', 120)}\nPhone: ${f('phone', 40)}\n${r.message ? 'Message: ' + f('message', 500) + '\n' : ''}Reference: ${f('ref', 20)}\n${r.code ? `\nIf it doesn't appear in your BookEasy dashboard, open Requests › Import request code and paste:\n\n${f('code', 3000)}\n` : ''}`;
      await sendViaResend({ from: EMAIL_FROM, to: OWNER_EMAIL, subject, text, replyTo: isEmail(r.email) ? r.email : undefined });
      return res.status(200).json({ ok: true });
    }

    return res.status(400).json({ ok: false, error: 'Unknown request type.' });
  } catch (e) {
    return res.status(502).json({ ok: false, error: e.message || 'Email could not be sent.' });
  }
};
