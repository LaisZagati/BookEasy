/* ==========================================================================
   BookEasy – api/manifest.js  (Vercel Serverless Function, no setup needed)

   Home-screen app settings for ONE business's booking page, so that when a
   customer adds the booking page to their phone it always opens that
   business:   /api/manifest?b=<link-name>&n=<business name>
   ========================================================================== */
module.exports = function handler(req, res) {
  const q = req.query || {};
  const slug = String(q.b || '').toLowerCase().replace(/[^a-z0-9-]/g, '').slice(0, 40);
  const name = String(q.n || '').replace(/[<>"\r\n]/g, '').trim().slice(0, 40);
  const page = q.p === 'account' ? 'account.html' : 'book.html';
  const start = slug ? `/${page}?b=${slug}` : `/${page}`;
  const manifest = {
    name: name ? `Book with ${name}` : 'Book an appointment',
    short_name: (name || 'Book').slice(0, 12),
    description: 'Book, view and manage your appointments.',
    id: slug ? `/book.html?b=${slug}` : '/book.html',
    start_url: start,
    scope: '/',
    display: 'standalone',
    orientation: 'any',
    background_color: '#FAF6F0',
    theme_color: '#FAF6F0',
    icons: [
      { src: '/icons/icon-192.png', sizes: '192x192', type: 'image/png', purpose: 'any' },
      { src: '/icons/icon-512.png', sizes: '512x512', type: 'image/png', purpose: 'any' },
      { src: '/icons/icon-maskable-512.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' },
    ],
    shortcuts: [{ name: 'My bookings', url: slug ? `/account.html?b=${slug}` : '/account.html', icons: [{ src: '/icons/icon-192.png', sizes: '192x192' }] }],
  };
  res.setHeader('Content-Type', 'application/manifest+json; charset=utf-8');
  res.setHeader('Cache-Control', 'public, max-age=300');
  res.status(200).send(JSON.stringify(manifest));
};
