'use strict';

// Refunds everything paid for an order and returns the amount, 0 when nothing
// was paid (docs/API.md decision 4). No payment gateway is connected yet, so
// this records the refund and moves no money.

const store = require('../db/store');
const { nowIso } = require('./time');

async function refundOrder(orderId) {
  const payments = store.collection('payments');
  const paid = await payments.find({ order_id: orderId, status: 'completed' });
  if (!paid.length) return 0;
  const now = nowIso();
  for (const payment of paid) await payments.updateById(payment.id, { status: 'refunded', refunded_at: now });
  await store.collection('orders').updateById(orderId, { payment_status: 'refunded' });
  return paid.reduce((sum, payment) => sum + payment.amount, 0);
}

module.exports = { refundOrder };
