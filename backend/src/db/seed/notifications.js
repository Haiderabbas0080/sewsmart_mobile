'use strict';

// A few notifications, from the mobile app's mock data.

module.exports = [
  { id: 'N001', user_id: 'C001', title: 'Order Update', body: 'Your bridal lehenga is In Progress!', type: 'order', days_ago: 0.01 },
  { id: 'N002', user_id: 'C001', title: 'Payment Confirmed', body: 'Rs 18,500 payment received for ORD-1001', type: 'payment', days_ago: 3 },
  { id: 'N003', user_id: 'C001', title: 'New Message', body: "Sana's Couture sent you a message", type: 'chat', is_read: true, days_ago: 0.2 },
  { id: 'N004', user_id: 'C002', title: 'Delivery Request', body: 'Your order ORD-1004 is ready. Set delivery schedule.', type: 'delivery', days_ago: 0.05 },
];
