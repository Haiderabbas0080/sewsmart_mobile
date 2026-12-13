'use strict';

// M7 Orders (docs/API.md 4.6). Each row is the mobile order object plus the
// customer's city.

const store = require('../../db/store');
const validate = require('../../common/validate');
const { notFound, conflict } = require('../../common/errors');
const { displayName, loadUsers } = require('../../common/people');
const { newestFirst } = require('../../common/lists');
const { notify } = require('../../common/notify');
const { nowIso } = require('../../common/time');
const { ORDER_STATUSES } = require('./figures');

const orders = store.collection('orders');
const CLOSED_STATUSES = ['delivered', 'completed', 'rejected', 'cancelled'];

function orderRow(order, usersById) {
  const customer = usersById.get(order.customer_id);
  const tailor = usersById.get(order.tailor_id);
  const rider = order.rider_id ? usersById.get(order.rider_id) : null;
  return {
    id: order.id,
    customer_id: order.customer_id,
    customer_name: customer ? customer.name : 'Deleted account',
    tailor_id: order.tailor_id,
    tailor_name: displayName(tailor),
    garment_type: order.garment_type,
    amount: order.amount,
    status: order.status,
    measurements: order.measurements ?? '',
    notes: order.notes ?? null,
    has_design_ref: Boolean(order.has_design_ref),
    rider_id: order.rider_id ?? null,
    rider_name: rider ? rider.name : null,
    created_at: order.created_at,
    city: customer ? customer.city : null,
  };
}

// GET /api/admin/orders?status=&limit=
async function listOrders(req, res) {
  const status = validate.oneOf(req.query.status, 'status', ORDER_STATUSES, { required: false });
  const limit = validate.integer(req.query.limit, 'limit', { min: 1, max: 1000 });
  const [usersById, found] = await Promise.all([loadUsers(), orders.find({ status })]);
  const rows = found.sort(newestFirst()).slice(0, limit ?? found.length);
  res.json(rows.map((order) => orderRow(order, usersById)));
}

// PUT /api/admin/orders/:id/cancel
// Cancelling a paid order does not refund it (decision 4).
async function cancelOrder(req, res) {
  const order = await orders.findById(req.params.id);
  if (!order) throw notFound('Order not found');
  if (CLOSED_STATUSES.includes(order.status)) {
    throw conflict(`Order ${order.id} is already ${order.status} and cannot be cancelled`);
  }

  const updated = await orders.updateById(order.id, {
    status: 'cancelled',
    cancelled_by: 'admin',
    updated_at: nowIso(),
  });
  const message = {
    type: 'order',
    title: 'Order cancelled',
    body: `Order ${order.id} was cancelled by SewSmart support.`,
  };
  await Promise.all([notify(order.customer_id, message), notify(order.tailor_id, message)]);

  res.json(orderRow(updated, await loadUsers()));
}

module.exports = { listOrders, cancelOrder, orderRow };
