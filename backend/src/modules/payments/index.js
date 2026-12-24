'use strict';

// Payments and earnings, issue #19 (docs/API.md 3.1, 3.7 and 3.12).
//   POST /api/payments                     { order_id, method } the customer pays for an order
//   /api/payment-methods                   methods.js
//   GET /api/tailors/:id/earnings          earnings.js
//   /api/payout-accounts, /api/withdrawals payouts.js
//
// There is no payment gateway yet, so a payment succeeds as soon as it is sent.

const { Router } = require('express');

const store = require('../../db/store');
const validate = require('../../common/validate');
const { notFound, conflict } = require('../../common/errors');
const { nextId, defineIdKind } = require('../../common/ids');
const { nowIso } = require('../../common/time');
const { displayName } = require('../../common/people');
const { notify } = require('../../common/notify');
const { requireRole } = require('../../middleware/auth');

defineIdKind('paymentMethod', { collection: 'payment_methods', prefix: 'PM' });
defineIdKind('payoutAccount', { collection: 'payout_accounts', prefix: 'PA' });
defineIdKind('withdrawal', { collection: 'withdrawals', prefix: 'WD' });

const router = Router();
const payments = store.collection('payments');
const orders = store.collection('orders');
const users = store.collection('users');

// Cash on delivery can be saved but not paid with yet (decision 8).
const METHODS = ['jazzCash', 'easyPaisa', 'bank', 'card'];
const UNPAYABLE = ['rejected', 'cancelled'];

function paymentView(payment) {
  return {
    id: payment.id,
    transaction_id: payment.transaction_id,
    order_id: payment.order_id,
    customer_id: payment.customer_id,
    tailor_id: payment.tailor_id,
    amount: payment.amount,
    method: payment.method,
    status: payment.status,
    created_at: payment.created_at,
  };
}

// POST /api/payments
// The amount is the order's. A payment still pending for the order is
// completed instead of adding a second one.
router.post('/payments', requireRole('customer'), async (req, res) => {
  const body = validate.body(req);
  const orderId = validate.text(body.order_id, 'order_id', { max: 20 });
  const method = validate.oneOf(body.method, 'method', METHODS);

  const order = await orders.findById(orderId);
  if (!order || order.customer_id !== req.user.id) throw notFound('Order not found');
  if (UNPAYABLE.includes(order.status)) throw conflict(`Order ${order.id} is ${order.status}, so it cannot be paid`);
  const existing = await payments.find({ order_id: order.id });
  if (existing.some((payment) => payment.status === 'completed')) throw conflict(`Order ${order.id} is already paid`);

  const settings = await store.collection('settings').findById('platform');
  const paid = {
    amount: order.amount,
    method,
    status: 'completed',
    commission_rate: settings ? settings.commission_rate : 0,
    created_at: nowIso(),
  };
  const waiting = existing.find((payment) => payment.status === 'pending');
  const payment = waiting
    ? await payments.updateById(waiting.id, paid)
    : await payments.insert({
      id: nextId('payment'),
      transaction_id: nextId('transaction'),
      order_id: order.id,
      customer_id: order.customer_id,
      tailor_id: order.tailor_id,
      ...paid,
    });

  await orders.updateById(order.id, { payment_status: 'paid' });

  const customer = await users.findById(req.user.id);
  await notify(order.tailor_id, {
    type: 'payment',
    title: 'Payment received',
    body: `${displayName(customer)} paid Rs ${payment.amount} for order ${order.id}.`,
    order_id: order.id,
  });
  await notify(order.customer_id, {
    type: 'payment',
    title: 'Payment successful',
    body: `Rs ${payment.amount} paid for order ${order.id}. Transaction ${payment.transaction_id}.`,
    order_id: order.id,
  });
  res.status(201).json(paymentView(payment));
});

router.use(require('./methods'));
router.use(require('./earnings').router);
router.use(require('./payouts'));

module.exports = router;
