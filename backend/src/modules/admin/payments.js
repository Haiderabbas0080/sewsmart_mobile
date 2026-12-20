'use strict';

// M8 Payments (docs/API.md 4.7). Each row is the mobile payment object plus
// the customer's and the tailor's names.

const store = require('../../db/store');
const validate = require('../../common/validate');
const figures = require('./figures');
const { displayName, loadUsers } = require('../../common/people');
const { newestFirst, sumOf } = require('../../common/lists');

const payments = store.collection('payments');
const METHODS = ['jazzCash', 'easyPaisa', 'bank', 'card'];
const STATUSES = ['pending', 'completed', 'failed', 'refunded'];

function paymentRow(payment, usersById) {
  const customer = usersById.get(payment.customer_id);
  return {
    id: payment.id,
    transaction_id: payment.transaction_id,
    order_id: payment.order_id,
    customer_id: payment.customer_id,
    tailor_id: payment.tailor_id,
    customer_name: customer ? customer.name : 'Deleted account',
    tailor_name: displayName(usersById.get(payment.tailor_id)),
    amount: payment.amount,
    method: payment.method,
    status: payment.status,
    created_at: payment.created_at,
  };
}

// GET /api/admin/payments?method=&status=
async function listPayments(req, res) {
  const method = validate.oneOf(req.query.method, 'method', METHODS, { required: false });
  const status = validate.oneOf(req.query.status, 'status', STATUSES, { required: false });
  const [usersById, found] = await Promise.all([loadUsers(), payments.find({ method, status })]);
  res.json(found.sort(newestFirst()).map((payment) => paymentRow(payment, usersById)));
}

// GET /api/admin/payments/summary
// this_month_change compares this month so far with the same days of last
// month, as the dashboard does (4.3).
async function getSummary(req, res) {
  const all = await payments.find();
  const withStatus = (status) => all.filter((payment) => payment.status === status);
  const now = new Date();
  const month = figures.thisMonth(now);
  const thisMonth = figures.completedRevenue(all, month);
  res.json({
    total_revenue: sumOf(withStatus('completed')),
    this_month: thisMonth,
    this_month_change: figures.percentChange(thisMonth, figures.completedRevenue(all, figures.previousStretch(month, now))),
    pending: sumOf(withStatus('pending')),
    refunded: sumOf(withStatus('refunded')),
  });
}

module.exports = { listPayments, getSummary };
