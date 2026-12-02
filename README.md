# BookEasy

*Less admin. More business.* — Created by **Digital Studio Co.**

BookEasy is an appointment management web app for small businesses, freelancers and independent service providers (salons, barbers, massage therapists, Pilates and yoga instructors, personal trainers, coaches, therapists). It is plain HTML, CSS and JavaScript: there is **no build step, no framework and no backend**. It opens straight from the folder and deploys to any static host.

---

## Quick start

- **`index.html`** is the business dashboard and **`book.html`** is the customer booking page. Each is a single file with all of its CSS and JavaScript inside, so there's no build step and no extra folders.
- **Deploy:** upload *all* the files in this folder to the root of a GitHub repository (or drag the folder into Vercel), then import it in Vercel with Framework "Other" and leave Build Command empty.
- `manifest.webmanifest`, `sw.js` and `icons/` add the installable-app and offline features. The pages still work without them.
- To try it locally, double-click `index.html`.

## 1. What's included

```
├── index.html              ← Business dashboard (single file: HTML + CSS + JS)
├── book.html               ← Public customer booking page (single file)
├── manifest.webmanifest    ← PWA manifest (installable app)
├── sw.js                   ← Service worker (offline support)
├── vercel.json             ← Vercel headers config
├── README.md
└── icons/                  ← App icons, Apple touch icon, favicon
```

The editable source code, split into modules (`css/styles.css`, `js/core.js`, `js/app.js` etc.), is in the separate **source** package if you want to customise the code.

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

1. Create a new GitHub repository and upload **all the files in this folder** (drag them into *Add file → Upload files*), so `index.html` sits at the repository root, not inside a subfolder.
2. Go to [vercel.com](https://vercel.com) → **Add New… → Project** → import the repository.
3. Framework preset: **Other**. Leave the build command and output directory **empty** (there is no build).
4. Click **Deploy**. Your app is live at `https://your-project.vercel.app/` and the booking page at `/book.html`.
5. Optional: add your own domain in Vercel → Project → Settings → Domains.

**After each update**, change `VERSION` at the top of `sw.js` (for example `bookeasy-v1.0.1`) so installed apps download the new files.

Other static hosts (Netlify, GitHub Pages, Cloudflare Pages, normal web hosting) work the same way. Just upload the files.

## 5. Important: how data works in this version

BookEasy saves everything in the browser's **localStorage**, on the device where it is used.

- Data survives refreshes and restarts, but it is **not synchronised between devices** and is removed if the browser's site data is cleared. **Settings → Data management → Full backup** exports everything as JSON. **Restore from backup** brings it back on any device.
- **Booking page on the same browser as the dashboard:** requests appear in *Requests* instantly. This is ideal for demos, or for a tablet at the front desk.
- **Booking page on a customer's own phone:** without a server, a customer's browser cannot write into yours. BookEasy handles this honestly:
  1. In **Settings → Booking page**, click **Download booking-config.json** and add the file next to `book.html` in your repository, then redeploy. It contains only public info: profile, bookable services, hours and *anonymous* busy times. It never includes client names, contacts or notes.
  2. Customers then see your services and free times. When they finish, they tap **Send request by email**, which opens their email app with the details and a request code addressed to you.
  3. In **Requests → Import request code**, paste the email and the request appears ready to confirm.
  4. Re-publish the snapshot whenever your hours change or your calendar fills up.
- iPhone note: data in the installed home-screen app is kept separately from Safari. Use backup/restore if you switch.

## 6. Customising for a client business

- **Business name, logo, colours, welcome message, timezone, currency:** set these in the app's Settings. No code is needed.
- **App design tokens** (colours, radii, fonts) are in `:root` at the top of `css/styles.css`.
- **Service colour palette:** `BE.SERVICE_COLORS` in `js/core.js`. It was checked for colour-blind separation, and service colours always appear next to service names.
- **Demo content:** `BE.demo.build()` in `js/core.js`.
- **Branding text** ("Created by Digital Studio Co.") is in `js/app.js`, `js/booking.js` and this README.

## 7. Adding a backend later (SaaS path)

The frontend never touches storage directly. All reads and writes go through `BE.store`, which uses a storage **adapter**:

```js
// js/core.js
class LocalStorageAdapter { load() {...} save(data) {...} clear() {...} }
BE.store.init(adapter)
```

To move to a real database (Supabase, Firebase, or your own API):

1. Implement an adapter with the same `load / save / clear` methods that talks to your API, then pass it to `BE.store.init()` in `js/app.js` and `js/booking.js`.
2. For multi-user SaaS, move the business logic in `BE.repo` (create request, conflict check, slot calculation in `BE.avail`) to the server so it is validated there. The function signatures can stay the same.
3. Replace the booking snapshot and email hand-off with a `POST /api/requests` endpoint. `BE.repo.createRequest()` is the single place to change.
4. Add authentication for the dashboard. The booking page stays public.

## 8. Integrations (email and SMS)

No email or SMS is sent in this version, and the app says so wherever it matters (**Settings → Notifications** shows "Not connected"). The integration points are in `js/core.js`:

```js
BE.integrations.email.isConfigured() // → false
BE.integrations.email.send({ to, subject, html }) // → { ok: false, reason }
BE.integrations.sms.send(...)
```

Connect them through a backend endpoint (for example a Vercel Serverless Function using Resend, Postmark, SendGrid or Twilio). API keys must never be put in frontend code.

## 9. Tested workflows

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

## 10. Browser support

Current Safari (iOS 15+), Chrome, Edge, Firefox and Samsung Internet. Fonts (Fraunces and Plus Jakarta Sans) load from Google Fonts, with system fonts as a fallback offline.

---

**BookEasy** · *Less admin. More business.* · Created by Digital Studio Co.
