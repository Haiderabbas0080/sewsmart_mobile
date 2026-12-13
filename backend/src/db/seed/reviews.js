'use strict';

// Customer reviews of finished orders, one per order. The customer and the
// tailor are taken from the order. Status is `published` unless set.

module.exports = [
  { id: 'REV001', order_id: 'ORD-1012', rating: 5, comment: 'Amazing bridal work! Exactly as I imagined.', days_ago: 46 },
  { id: 'REV002', order_id: 'ORD-1015', rating: 4, comment: 'Very professional and on-time delivery.', days_ago: 68 },
  { id: 'REV003', order_id: 'ORD-1005', rating: 4, comment: 'Good quality, will order again.', days_ago: 8 },
  { id: 'REV004', order_id: 'ORD-1006', rating: 2, comment: 'The fitting was off and I had to send it back.', days_ago: 24 },
  { id: 'REV005', order_id: 'ORD-1011', rating: 5, comment: 'Beautiful kurti, perfect fit.', days_ago: 38 },
  { id: 'REV006', order_id: 'ORD-1017', rating: 5, comment: 'Perfect bridal dress! Received so many compliments at the wedding.', status: 'flagged', days_ago: 88 },
  { id: 'REV007', order_id: 'ORD-1014', rating: 1, comment: 'Worst experience. Do not recommend.', days_ago: 61 },
  { id: 'REV008', order_id: 'ORD-1013', rating: 5, comment: 'Lovely anarkali, great finishing.', days_ago: 53 },
  { id: 'REV009', order_id: 'ORD-1020', rating: 4, comment: 'Lovely maxi, delivery took a little longer.', days_ago: 120 },
  { id: 'REV010', order_id: 'ORD-1022', rating: 5, comment: 'Neat stitching and quick delivery.', days_ago: 148 },
];
