'use strict';

// M7 Orders (docs/API.md 4.6). Each row is the mobile order object plus the
// customer's city.

const store = require('../../db/store');
const validate = require('../../common/validate');
const { notFound, conflict } = require('../../common/errors');
const { displayName, loadUsers } = require('../../common/people');
const { newestFirst } = require('../../common/lists');
const { notify } = require('../../common/notify');
const { refundOrder } = require('../../common/refunds');
const { nowIso } = require('../../common/time');
const { ORDER_STATUSES } = require('./figures');

const orders = store.collection('orders');
const CLOSED_STATUSES = ['delivered', 'completed', 'rejected', 'cancelled'];

function orderRow(order, usersById) {
  const customer = usersById.get(order.customer_id);
  const tailor = usersById.get(order.tailor_id);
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
    created_at: order.created_at,
    updated_at: order.updated_at ?? order.created_at,
    // When each step happened, for the timeline in the order details. null for
    // a step the order has not reached, or one that was skipped.
    accepted_at: order.accepted_at ?? null,
    started_at: order.started_at ?? null,
    checked_at: order.checked_at ?? null,
    ready_at: order.delivery_schedule?.requested_at ?? null,
    delivered_at: order.delivered_at ?? null,
    completed_at: order.completed_at ?? null,
    rejection_reason: order.rejection_reason ?? null,
    cancelled_by: order.cancelled_by ?? null,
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
// A paid order is refunded in full at once (decision 4).
async function cancelOrder(req, res) {
  const order = await orders.findById(req.params.id);
  if (!order) throw notFound('Order not found');
  if (CLOSED_STATUSES.includes(order.status)) {
    throw conflict(`Order ${order.id} is already ${order.status} and cannot be cancelled`);
  }

  const refunded = await refundOrder(order.id);
  const updated = await orders.updateById(order.id, {
    status: 'cancelled',
    cancelled_by: 'admin',
    updated_at: nowIso(),
  });
  const message = (refundText) => ({
    type: 'order',
    title: 'Order cancelled',
    body: `Order ${order.id} was cancelled by SewSmart support.${refunded ? refundText : ''}`,
    order_id: order.id,
  });
  await Promise.all([
    notify(order.customer_id, message(` Rs ${refunded} is refunded in full.`)),
    notify(order.tailor_id, message(" The customer's payment is refunded in full.")),
  ]);

  res.json(orderRow(updated, await loadUsers()));
}

module.exports = { listOrders, cancelOrder, orderRow };
