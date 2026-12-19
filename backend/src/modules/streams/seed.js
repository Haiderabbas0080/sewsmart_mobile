'use strict';

// Demo data for issue #23: two tailors are live, as in the mobile mock, and an
// earlier stream of Sana's Couture has ended.

const MINUTE = 1 / (24 * 60);

module.exports = async ({ store, at }) => {
  await store.collection('streams').insertMany([
    {
      id: 'LIVE1001', tailor_id: 'T004', title: 'Bridal embroidery Q&A', category: 'Q&A Session', status: 'live',
      gifts_enabled: true, viewers: 268, peak_viewers: 301, likes: 2140, earnings: 650,
      pinned_garment_id: 'G020', started_at: at(42 * MINUTE), ended_at: null,
    },
    {
      id: 'LIVE1002', tailor_id: 'T002', title: 'Eid party wear, stitched live', category: 'Design Showcase', status: 'live',
      gifts_enabled: true, viewers: 134, peak_viewers: 160, likes: 820, earnings: 0,
      pinned_garment_id: 'G009', started_at: at(18 * MINUTE), ended_at: null,
    },
    {
      id: 'LIVE1003', tailor_id: 'T001', title: 'Bridal Lehenga Live Stitching Session', category: 'Bridal Work', status: 'ended',
      gifts_enabled: true, viewers: 0, peak_viewers: 212, likes: 1840, earnings: 0,
      pinned_garment_id: 'G006', started_at: at(3), ended_at: at(3 - 21 * MINUTE),
    },
  ]);

  // Gifts in LIVE1001 add up to its earnings: 1 Crown and 3 Roses.
  const gift = (id, viewer, name, amount, minutesAgo) => ({
    id, stream_id: 'LIVE1001', tailor_id: 'T004', viewer_id: viewer, gift: name, amount,
    payment_method_id: null, created_at: at(minutesAgo * MINUTE),
  });
  await store.collection('stream_gifts').insertMany([
    gift('SG001', 'C006', 'Crown', 500, 30),
    gift('SG002', 'C007', 'Rose', 50, 25),
    gift('SG003', 'C003', 'Rose', 50, 12),
    gift('SG004', 'C002', 'Rose', 50, 5),
  ]);

  const line = (id, viewerName, text, minutesAgo) => ({
    id, stream_id: 'LIVE1001', user_id: null, viewer_name: viewerName, text, created_at: at(minutesAgo * MINUTE),
  });
  await store.collection('stream_messages').insertMany([
    line('LM001', 'Zara S.', 'Assalam o Alaikum! Love this embroidery', 35),
    line('LM002', 'Amna B.', 'Which thread do you use for the dabka?', 28),
    line('LM003', 'Nadia Creations', 'Mostly gold zari, with a little silver for the borders.', 27),
    line('LM004', 'Hina M.', 'Can you make this in maroon?', 10),
  ]);
};
