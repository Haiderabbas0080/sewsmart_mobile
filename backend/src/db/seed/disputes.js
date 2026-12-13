'use strict';

// Problems that customers and tailors reported on an order. `raised_by` is the
// user who sent it.

module.exports = [
  {
    id: 'DIS-1001', order_id: 'ORD-1009', raised_by: 'C008', reason: 'Payment or refund',
    details: 'The order was cancelled after I paid and the refund has not arrived yet.', days_ago: 32,
  },
  {
    id: 'DIS-1002', order_id: 'ORD-1006', raised_by: 'C005', reason: 'Wrong measurements',
    details: 'The waist is two inches tighter than the measurements I sent.', days_ago: 25,
    status: 'resolved', resolution: 'warning', resolution_notes: 'Tailor warned and asked to alter the dress at no cost.',
  },
  {
    id: 'DIS-1003', order_id: 'ORD-1004', raised_by: 'C002', reason: 'Late delivery',
    details: 'The dress was promised in five days and it is still not with me after a week.', days_ago: 1,
  },
  {
    id: 'DIS-1004', order_id: 'ORD-1007', raised_by: 'T004', reason: 'Customer not responding',
    details: 'The customer has not answered my calls about the final fitting for four days.', days_ago: 4,
  },
  {
    id: 'DIS-1005', order_id: 'ORD-1015', raised_by: 'C008', reason: 'Poor stitching quality',
    details: 'Some seams on the sharara opened after the first wear.', days_ago: 66,
    status: 'resolved', resolution: 'dismiss', resolution_notes: 'Photos showed normal wear. The customer agreed after a call.',
  },
];
