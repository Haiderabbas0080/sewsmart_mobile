'use strict';

// M8 Payments (docs/API.md 4.7). Each row is the mobile payment object plus
// the customer's and the tailor's names.

const store = require('../../db/store');
const time = require('../../common/time');
const validate = require('../../common/validate');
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
async function getSummary(req, res) {
  const all = await payments.find();
  const withStatus = (status) => all.filter((payment) => payment.status === status);
  const monthStart = time.startOfMonth(new Date()).getTime();
  const completed = withStatus('completed');

  res.json({
    total_revenue: sumOf(completed),
    this_month: sumOf(completed.filter((payment) => Date.parse(payment.created_at) >= monthStart)),
    pending: sumOf(withStatus('pending')),
    refunded: sumOf(withStatus('refunded')),
  });
}

module.exports = { listPayments, getSummary };
