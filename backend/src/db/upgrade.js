'use strict';

// Brings data saved by an older version of the API up to date. It runs on
// every start, after the data is loaded, and only changes documents that are
// missing a newer field, so running it again does nothing.

const store = require('./store');

// payment_status (unpaid, paid, refunded) arrived after orders were already
// saved. An older order takes it from its payments: a completed payment means
// paid, a refunded one refunded, none unpaid.
async function addPaymentStatus() {
  const orders = store.collection('orders');
  const missing = await orders.find((order) => !order.payment_status);
  if (!missing.length) return 0;
  const payments = await store.collection('payments').find();
  for (const order of missing) {
    const own = payments.filter((payment) => payment.order_id === order.id);
    let status = 'unpaid';
    if (own.some((payment) => payment.status === 'completed')) status = 'paid';
    else if (own.some((payment) => payment.status === 'refunded')) status = 'refunded';
    await orders.updateById(order.id, { payment_status: status });
  }
  return missing.length;
}

async function upgradeData() {
  const orders = await addPaymentStatus();
  return { orders };
}

module.exports = { upgradeData };
