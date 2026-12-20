'use strict';

// M14 Notification bell (docs/API.md 4.13). What waits for the admin and what
// happened today, counted when the bell asks. Withdrawals to pay and content
// reports to review always show. The notification settings (4.11) switch the
// other kinds on and off, so a setting the admin turns off also leaves the bell.
// Kinds with nothing to show are left out.

const store = require('../../db/store');
const time = require('../../common/time');
const { sumOf } = require('../../common/lists');

// GET /api/admin/notifications
async function getNotifications(req, res) {
  const startOfToday = time.startOfDay(new Date()).getTime();
  const today = (iso) => Boolean(iso) && Date.parse(iso) >= startOfToday;
  const [settings, verifications, disputes, withdrawals, reports, orders, payments, liveStreams] = await Promise.all([
    store.collection('settings').findById('platform'),
    store.collection('verifications').count({ status: 'pending' }),
    store.collection('disputes').count({ status: 'open' }),
    store.collection('withdrawals').find({ status: 'pending' }),
    store.collection('content_reports').count({ status: 'pending' }),
    store.collection('orders').find(),
    store.collection('payments').find({ status: 'completed' }),
    store.collection('streams').count({ status: 'live' }),
  ]);
  const on = (setting) => Boolean(settings && settings[setting]);
  const paidToday = payments.filter((payment) => today(payment.created_at));

  const kinds = [
    { type: 'verifications', count: verifications, show: on('notify_new_verification') },
    { type: 'disputes', count: disputes, show: on('notify_dispute') },
    { type: 'withdrawals', count: withdrawals.length, amount: sumOf(withdrawals), show: true },
    { type: 'content_reports', count: reports, show: true },
    {
      type: 'new_orders',
      count: orders.filter((order) => today(order.created_at)).length,
      show: on('notify_new_order'),
    },
    {
      type: 'completed_orders',
      count: orders.filter((order) => order.status === 'completed' && today(order.completed_at)).length,
      show: on('notify_order_complete'),
    },
    { type: 'payments', count: paidToday.length, amount: sumOf(paidToday), show: on('notify_payment') },
    { type: 'live_streams', count: liveStreams, show: on('notify_marketing') },
  ];

  const items = kinds.filter((kind) => kind.show && kind.count > 0).map(({ show, ...item }) => item);
  res.json({ total: sumOf(items, 'count'), items });
}

module.exports = { getNotifications };
