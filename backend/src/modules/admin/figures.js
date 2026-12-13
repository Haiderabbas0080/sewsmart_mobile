'use strict';

// The numbers behind the dashboard (docs/API.md 4.3) and the reports (4.9).
// Revenue is the gross amount of `completed` payments, before commission
// (decision 5). Calendar days, weeks and months follow TIMEZONE_OFFSET_MINUTES.

const store = require('../../db/store');
const time = require('../../common/time');
const validate = require('../../common/validate');
const { badRequest } = require('../../common/errors');
const { displayName } = require('../../common/people');
const { sumOf } = require('../../common/lists');

const ORDER_STATUSES = [
  'pending', 'accepted', 'rejected', 'inProgress', 'qualityCheck',
  'readyForDelivery', 'delivered', 'completed', 'cancelled',
];
const ACTIVE_STATUSES = new Set(['accepted', 'inProgress', 'qualityCheck', 'readyForDelivery']);
// The admin Completed tab shows both, so both count as done.
const DONE_STATUSES = new Set(['delivered', 'completed']);
const FINISHED_STATUSES = new Set([...DONE_STATUSES, 'cancelled', 'rejected']);

const roundTo1 = (value) => Math.round(value * 10) / 10;

// A range is { from, to } with `to` not included. No range means all time.
function within(iso, range) {
  if (!range) return true;
  const moment = Date.parse(iso);
  return moment >= range.from.getTime() && moment < range.to.getTime();
}

const completedRevenue = (payments, range) =>
  sumOf(payments.filter((payment) => payment.status === 'completed' && within(payment.created_at, range)));

const currentAccounts = () => store.collection('users').find((user) => !user.deleted_at);

// GET /api/admin/stats, and `stats` inside a report. With a range, only
// total_orders and total_revenue are limited to it.
async function stats({ range, now = new Date() } = {}) {
  const [users, orders, payments, pendingVerifications, openDisputes] = await Promise.all([
    currentAccounts(),
    store.collection('orders').find(),
    store.collection('payments').find(),
    store.collection('verifications').count({ status: 'pending' }),
    store.collection('disputes').count({ status: 'open' }),
  ]);
  const tailors = users.filter((user) => user.role === 'tailor');
  const rated = tailors.filter((tailor) => tailor.review_count > 0);
  const thisMonth = { from: time.startOfMonth(now), to: time.startOfMonth(now, -1) };
  const lastMonth = { from: time.startOfMonth(now, 1), to: time.startOfMonth(now) };

  return {
    total_users: users.length,
    total_orders: orders.filter((order) => within(order.created_at, range)).length,
    total_revenue: completedRevenue(payments, range),
    active_orders: orders.filter((order) => ACTIVE_STATUSES.has(order.status)).length,
    pending_verifications: pendingVerifications,
    registered_tailors: tailors.length,
    active_riders: users.filter((user) => user.role === 'rider' && user.status === 'active').length,
    open_disputes: openDisputes,
    this_month_revenue: completedRevenue(payments, thisMonth),
    last_month_revenue: completedRevenue(payments, lastMonth),
    average_tailor_rating: rated.length ? roundTo1(sumOf(rated, 'rating') / rated.length) : 0,
  };
}

// GET /api/admin/revenue/monthly. Oldest month first, as the chart draws it.
async function monthlyRevenue({ months = 6, now = new Date() } = {}) {
  const payments = await store.collection('payments').find({ status: 'completed' });
  const result = [];
  for (let back = months - 1; back >= 0; back -= 1) {
    const range = { from: time.startOfMonth(now, back), to: time.startOfMonth(now, back - 1) };
    result.push({ month: time.monthKey(range.from), revenue: completedRevenue(payments, range) });
  }
  return result;
}

// GET /api/admin/tailors/top. Highest revenue first. Tailors without orders
// in the range are left out.
async function topTailors({ limit = 5, range } = {}) {
  const [users, orders, payments] = await Promise.all([
    currentAccounts(),
    store.collection('orders').find((order) => within(order.created_at, range)),
    store.collection('payments').find((payment) => payment.status === 'completed' && within(payment.created_at, range)),
  ]);

  return users
    .filter((user) => user.role === 'tailor')
    .map((tailor) => {
      const own = orders.filter((order) => order.tailor_id === tailor.id);
      const finished = own.filter((order) => FINISHED_STATUSES.has(order.status));
      const done = finished.filter((order) => DONE_STATUSES.has(order.status));
      return {
        id: tailor.id,
        name: displayName(tailor),
        city: tailor.city,
        total_orders: own.length,
        rating: tailor.rating ?? 0,
        revenue: sumOf(payments.filter((payment) => payment.tailor_id === tailor.id)),
        // Done orders out of finished ones (done, cancelled or rejected), as a percentage.
        completion_rate: finished.length ? roundTo1((done.length / finished.length) * 100) : 0,
      };
    })
    .filter((row) => row.total_orders > 0)
    .sort((a, b) => b.revenue - a.revenue || b.total_orders - a.total_orders || a.name.localeCompare(b.name))
    .slice(0, limit);
}

// Completed payments grouped by the tailor's main category, largest first.
async function revenueByCategory(range) {
  const [users, payments] = await Promise.all([
    store.collection('users').find({ role: 'tailor' }),
    store.collection('payments').find((payment) => payment.status === 'completed' && within(payment.created_at, range)),
  ]);
  const categoryOf = new Map(users.map((tailor) => [tailor.id, tailor.category || 'Other']));
  const totals = new Map();
  for (const payment of payments) {
    const category = categoryOf.get(payment.tailor_id) || 'Other';
    totals.set(category, (totals.get(category) || 0) + payment.amount);
  }
  return [...totals]
    .map(([category, amount]) => ({ category, amount }))
    .sort((a, b) => b.amount - a.amount || a.category.localeCompare(b.category));
}

// Number of orders in each of the nine statuses, zeros included.
async function orderStatusDistribution(range) {
  const orders = await store.collection('orders').find((order) => within(order.created_at, range));
  const counts = Object.fromEntries(ORDER_STATUSES.map((status) => [status, 0]));
  for (const order of orders) counts[order.status] += 1;
  return counts;
}

// The `range` query parameter of GET /api/admin/reports, as { name, from, to }.
// Today, this week and this month cover the whole day, week or month.
function reportRange(query, now = new Date()) {
  const name = validate.oneOf(query.range, 'range', ['today', 'thisWeek', 'thisMonth', 'custom'], {
    required: false,
    fallback: 'thisMonth',
  });

  if (name === 'custom') {
    const from = time.parseLocalDate(query.from);
    const to = time.parseLocalDate(query.to);
    if (!from || !to) throw badRequest('A custom range needs from and to as YYYY-MM-DD');
    if (from > to) throw badRequest('from must not be after to');
    return { name, from, to: new Date(to.getTime() + time.DAY_MS) };
  }
  if (name === 'today') {
    const from = time.startOfDay(now);
    return { name, from, to: new Date(from.getTime() + time.DAY_MS) };
  }
  if (name === 'thisWeek') {
    const from = time.startOfWeek(now);
    return { name, from, to: new Date(from.getTime() + 7 * time.DAY_MS) };
  }
  return { name, from: time.startOfMonth(now), to: time.startOfMonth(now, -1) };
}

module.exports = {
  ORDER_STATUSES,
  DONE_STATUSES,
  stats,
  monthlyRevenue,
  topTailors,
  revenueByCategory,
  orderStatusDistribution,
  reportRange,
};
