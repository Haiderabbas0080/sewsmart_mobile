'use strict';

// P3 Tailor earnings, issue #19 (docs/API.md 3.1).
//   GET /api/tailors/:id/earnings
//
// A tailor earns an order's payment minus the platform commission (decision 2)
// once the customer completes the order. Paid orders that are still open are
// "pending". Gifts from live streams (3.16) are added in full. Withdrawals
// come out of the balance.

const { Router } = require('express');

const store = require('../../db/store');
const { forbidden } = require('../../common/errors');
const { startOfMonth, monthKey } = require('../../common/time');
const { sumOf } = require('../../common/lists');
const { requireRole } = require('../../middleware/auth');
const { settleWithdrawals } = require('./settle');

const router = Router();
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const OPEN_STATUSES = new Set(['pending', 'accepted', 'inProgress', 'qualityCheck', 'readyForDelivery', 'delivered']);

// The tailor's share of a payment, in whole rupees.
const share = (payment, rate) => Math.round((payment.amount * (100 - (payment.commission_rate ?? rate))) / 100);

// Everything the earnings screen and a withdrawal need for one tailor.
async function tailorBalance(tailorId, now = new Date()) {
  await settleWithdrawals(tailorId, now);
  const [settings, orders, payments, gifts, withdrawals] = await Promise.all([
    store.collection('settings').findById('platform'),
    store.collection('orders').find({ tailor_id: tailorId }),
    store.collection('payments').find({ tailor_id: tailorId, status: 'completed' }),
    store.collection('stream_gifts').find({ tailor_id: tailorId }),
    store.collection('withdrawals').find({ user_id: tailorId }),
  ]);
  const rate = settings ? settings.commission_rate : 0;
  const ordersById = new Map(orders.map((order) => [order.id, order]));

  // One entry per rupee earned: completed orders and gifts, with the day they count.
  const earned = [];
  let pending = 0;
  for (const payment of payments) {
    const order = ordersById.get(payment.order_id);
    if (!order) continue;
    if (order.status === 'completed') {
      earned.push({ amount: share(payment, rate), at: order.completed_at || order.updated_at || order.created_at, order: true });
    } else if (OPEN_STATUSES.has(order.status)) {
      pending += share(payment, rate);
    }
  }
  for (const gift of gifts) earned.push({ amount: gift.amount, at: gift.created_at, order: false });

  const thisMonth = startOfMonth(now);
  const monthly = [];
  for (let back = 5; back >= 0; back -= 1) {
    const from = startOfMonth(now, back);
    const to = startOfMonth(now, back - 1);
    const inMonth = earned.filter((item) => Date.parse(item.at) >= from.getTime() && Date.parse(item.at) < to.getTime());
    monthly.push({
      month: monthKey(from),
      label: MONTHS[Number(monthKey(from).slice(5)) - 1],
      amount: sumOf(inMonth),
      orders: inMonth.filter((item) => item.order).length,
    });
  }

  const total = sumOf(earned);
  const withdrawn = sumOf(withdrawals.filter((item) => item.status === 'paid'));
  const requested = sumOf(withdrawals.filter((item) => item.status === 'pending'));
  return {
    total,
    this_month: sumOf(earned.filter((item) => Date.parse(item.at) >= thisMonth.getTime())),
    pending,
    withdrawn,
    requested,
    available: Math.max(0, total - withdrawn - requested),
    commission_rate: rate,
    monthly,
  };
}

// GET /api/tailors/:id/earnings — a tailor's own figures only (decision 6).
router.get('/tailors/:id/earnings', requireRole('tailor'), async (req, res) => {
  if (req.params.id !== req.user.id) throw forbidden('You can only see your own earnings');
  res.json(await tailorBalance(req.user.id));
});

module.exports = { router, tailorBalance };
