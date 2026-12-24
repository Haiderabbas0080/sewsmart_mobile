'use strict';

// Disputes, M9 (issue #24). The customer or the tailor of an order reports a
// problem (docs/API.md 3.23), and the admin resolves it (4.8).
//   POST /api/disputes                         report a problem with an order
//   GET  /api/disputes                         disputes on the signed-in user's orders
//   GET  /api/admin/disputes?status=           the admin's list
//   PUT  /api/admin/disputes/:id/resolve       refund, warning or dismiss

const { Router } = require('express');

const store = require('../../db/store');
const validate = require('../../common/validate');
const { conflict, forbidden, notFound } = require('../../common/errors');
const { requireRole, requireAdmin } = require('../../middleware/auth');
const { nextId } = require('../../common/ids');
const { newestFirst } = require('../../common/lists');
const { displayName, loadUsers } = require('../../common/people');
const { notify } = require('../../common/notify');
const { nowIso } = require('../../common/time');

const router = Router();
const disputes = store.collection('disputes');
const orders = store.collection('orders');

// The choices on the Report a Problem screen.
const REASONS = {
  customer: [
    'Wrong measurements', 'Poor stitching quality', 'Late delivery', 'Damaged or stained',
    'Not as described', 'Payment or refund', 'Other',
  ],
  tailor: [
    'Customer not responding', 'Delivery refused', 'Wrong measurements given', 'Payment problem',
    'Abusive behaviour', 'Other',
  ],
};
const RESOLUTIONS = ['refund', 'warning', 'dismiss'];
const RESOLUTION_TEXT = {
  refund: 'the order amount will be refunded',
  warning: 'a warning was issued',
  dismiss: 'no further action was needed',
};

function mobileView(dispute) {
  return {
    id: dispute.id,
    order_id: dispute.order_id,
    reason: dispute.reason,
    details: dispute.details,
    status: dispute.status,
    resolution: dispute.resolution,
    resolution_notes: dispute.resolution_notes,
    created_at: dispute.created_at,
  };
}

function adminRow(dispute, order, usersById) {
  const customer = order ? usersById.get(order.customer_id) : null;
  const tailor = order ? usersById.get(order.tailor_id) : null;
  return {
    id: dispute.id,
    order_id: dispute.order_id,
    customer_name: displayName(customer),
    tailor_name: displayName(tailor),
    // The reason and the details the user sent, joined.
    issue: dispute.details ? `${dispute.reason}: ${dispute.details}` : dispute.reason,
    amount: order ? order.amount : 0,
    created_at: dispute.created_at,
    status: dispute.status,
    resolution: dispute.resolution,
    resolution_notes: dispute.resolution_notes,
    raised_by_role: dispute.raised_by_role,
  };
}

// POST /api/disputes
router.post('/disputes', requireRole('customer', 'tailor'), async (req, res) => {
  const body = validate.body(req);
  const orderId = validate.text(body.order_id, 'order_id', { max: 40 });
  const reason = validate.oneOf(body.reason, 'reason', REASONS[req.user.role]);
  const details = validate.text(body.details, 'details', { min: 20, max: 2000 });

  const order = await orders.findById(orderId);
  if (!order) throw notFound('Order not found');
  if (order.customer_id !== req.user.id && order.tailor_id !== req.user.id) {
    throw forbidden('You can only report a problem with your own orders');
  }
  if (await disputes.findOne({ order_id: order.id, status: 'open' })) {
    throw conflict('This order already has an open dispute');
  }

  const dispute = await disputes.insert({
    id: nextId('dispute'),
    order_id: order.id,
    raised_by: req.user.id,
    raised_by_role: req.user.role,
    reason,
    details,
    status: 'open',
    resolution: null,
    resolution_notes: null,
    created_at: nowIso(),
    resolved_at: null,
  });
  res.status(201).json(mobileView(dispute));
});

// GET /api/disputes
// For a customer, disputes on their orders. For a tailor, disputes on the
// orders placed with them. Whoever raised them.
router.get('/disputes', requireRole('customer', 'tailor'), async (req, res) => {
  const field = req.user.role === 'customer' ? 'customer_id' : 'tailor_id';
  const mine = new Set((await orders.find({ [field]: req.user.id })).map((order) => order.id));
  const found = await disputes.find((dispute) => mine.has(dispute.order_id));
  res.json(found.sort(newestFirst()).map(mobileView));
});

// GET /api/admin/disputes?status=
router.get('/admin/disputes', requireAdmin, async (req, res) => {
  const status = validate.oneOf(req.query.status, 'status', ['open', 'resolved'], { required: false });
  const [usersById, allOrders, found] = await Promise.all([loadUsers(), orders.find(), disputes.find({ status })]);
  const ordersById = new Map(allOrders.map((order) => [order.id, order]));
  res.json(found.sort(newestFirst()).map((dispute) => adminRow(dispute, ordersById.get(dispute.order_id), usersById)));
});

// PUT /api/admin/disputes/:id/resolve
// A refund refunds the order's full payment (decision 4).
router.put('/admin/disputes/:id/resolve', requireAdmin, async (req, res) => {
  const body = validate.body(req);
  const resolution = validate.oneOf(body.resolution, 'resolution', RESOLUTIONS);
  const notes = validate.text(body.notes, 'notes', { required: false, max: 2000 });

  const dispute = await disputes.findById(req.params.id);
  if (!dispute) throw notFound('Dispute not found');
  if (dispute.status === 'resolved') throw conflict('This dispute is already resolved');

  const updated = await disputes.updateById(dispute.id, {
    status: 'resolved',
    resolution,
    resolution_notes: notes,
    resolved_at: nowIso(),
  });

  const order = await orders.findById(dispute.order_id);
  if (resolution === 'refund') {
    const payments = store.collection('payments');
    const paid = await payments.find({ order_id: dispute.order_id, status: 'completed' });
    await Promise.all(paid.map((payment) => payments.updateById(payment.id, { status: 'refunded', refunded_at: nowIso() })));
  }
  if (order) {
    const message = {
      type: 'issue_resolved',
      title: 'Dispute resolved',
      body: `The problem reported on order ${order.id} was resolved: ${RESOLUTION_TEXT[resolution]}.${notes ? ` ${notes}` : ''}`,
      order_id: order.id,
    };
    await Promise.all([notify(order.customer_id, message), notify(order.tailor_id, message)]);
  }

  res.json(adminRow(updated, order, await loadUsers()));
});

module.exports = router;
