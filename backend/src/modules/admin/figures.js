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

// This calendar month: the period of the dashboard figures.
function thisMonth(now = new Date()) {
  return { name: 'thisMonth', from: time.startOfMonth(now), to: time.startOfMonth(now, -1) };
}

// The stretch of the period before `range` that matches the part of `range`
// that has passed, so a figure is never compared with a longer stretch: on
// 20 December, this month (1 to 20 December) compares with 1 to 20 November,
// and today until now with yesterday until the same time. A calendar month
// compares with the month before it, any other range with the same number of
// days right before it.
function previousStretch(range, now = new Date()) {
  const passed = Math.max(0, Math.min(range.to.getTime(), now.getTime()) - range.from.getTime());
  const from = range.name === 'thisMonth'
    ? time.startOfMonth(range.from, 1)
    : new Date(range.from.getTime() - (range.to.getTime() - range.from.getTime()));
  return { from, to: new Date(Math.min(from.getTime() + passed, range.from.getTime())) };
}

// How far `current` moved from `previous`, as a percentage with one decimal.
// null when there is nothing to compare with.
function percentChange(current, previous) {
  if (!previous) return null;
  return roundTo1(((current - previous) / previous) * 100);
}

// GET /api/admin/stats, and `stats` inside a report. With a range, only
// total_orders and total_revenue are limited to it. The period figures at the
// end (new_users to revenue_change) cover the range, or this month when there
// is no range.
async function stats({ range, now = new Date() } = {}) {
  const [users, orders, payments, pendingVerifications, openDisputes, pendingWithdrawals, pendingReports] =
    await Promise.all([
      currentAccounts(),
      store.collection('orders').find(),
      store.collection('payments').find(),
      store.collection('verifications').count({ status: 'pending' }),
      store.collection('disputes').count({ status: 'open' }),
      store.collection('withdrawals').count({ status: 'pending' }),
      store.collection('content_reports').count({ status: 'pending' }),
    ]);
  const tailors = users.filter((user) => user.role === 'tailor');
  const rated = tailors.filter((tailor) => tailor.review_count > 0);
  const lastMonth = { from: time.startOfMonth(now, 1), to: time.startOfMonth(now) };
  const period = range ?? thisMonth(now);
  const before = previousStretch(period, now);
  const ordersIn = (stretch) => orders.filter((order) => within(order.created_at, stretch)).length;
  const joinedIn = (accounts) => accounts.filter((account) => within(account.created_at, period)).length;

  return {
    total_users: users.length,
    total_orders: orders.filter((order) => within(order.created_at, range)).length,
    total_revenue: completedRevenue(payments, range),
    active_orders: orders.filter((order) => ACTIVE_STATUSES.has(order.status)).length,
    pending_verifications: pendingVerifications,
    registered_tailors: tailors.length,
    open_disputes: openDisputes,
    pending_withdrawals: pendingWithdrawals,
    pending_reports: pendingReports,
    this_month_revenue: completedRevenue(payments, thisMonth(now)),
    last_month_revenue: completedRevenue(payments, lastMonth),
    average_tailor_rating: rated.length ? roundTo1(sumOf(rated, 'rating') / rated.length) : 0,
    new_users: joinedIn(users),
    new_tailors: joinedIn(tailors),
    new_orders: ordersIn(period),
    orders_change: percentChange(ordersIn(period), ordersIn(before)),
    revenue_change: percentChange(completedRevenue(payments, period), completedRevenue(payments, before)),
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
  return thisMonth(now);
}

module.exports = {
  ORDER_STATUSES,
  DONE_STATUSES,
  within,
  completedRevenue,
  thisMonth,
  previousStretch,
  percentChange,
  stats,
  monthlyRevenue,
  topTailors,
  revenueByCategory,
  orderStatusDistribution,
  reportRange,
};
