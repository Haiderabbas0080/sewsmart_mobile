'use strict';

// Reports that users sent about a design, a review or a tailor's profile.
// reported_item is the text the admin reads. The API writes it when a report
// is sent, so it stays readable after the item is removed. The seed fills in
// reporter_name from reporter_id.

module.exports = [
  {
    id: 'CR001', reporter_id: 'C007', target_type: 'design', target_id: 'PF007',
    reported_item: 'Design "Men\'s Casual Wear" by Raza Tailoring Works',
    reason: 'Inappropriate image', details: '', days_ago: 5,
  },
  {
    id: 'CR002', reporter_id: 'C005', target_type: 'review', target_id: 'REV006',
    reported_item: 'Review by Amna Butt on Nadia Creations',
    reason: 'Fake or misleading', details: 'This review was posted before the dress was delivered.', days_ago: 2,
  },
  {
    id: 'CR003', reporter_id: 'C002', target_type: 'profile', target_id: 'T006',
    reported_item: 'Profile: Raza Tailoring Works',
    reason: 'Scam or fraud', details: 'Took an advance and stopped replying.',
    status: 'resolved', action: 'warn', days_ago: 30,
  },
];
