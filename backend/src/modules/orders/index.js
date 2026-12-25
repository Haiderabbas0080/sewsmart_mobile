'use strict';

// Orders, issue #17 (docs/API.md 3.1, 3.5, 3.6 and 3.20).
//   GET  /api/orders?customerId=&tailorId=&status=   the signed-in user's orders, newest first
//   GET  /api/orders/:id                              one order of the customer or the tailor
//   POST /api/orders                                  the customer places an order (JSON, or multipart with designRef)
//   PUT  /api/orders/:id/accept                       the tailor accepts a pending order
//   PUT  /api/orders/:id/reject                       { reason? } the tailor rejects a pending order
//   PUT  /api/orders/:id/status                       { status } the next step of the order
//   PUT  /api/orders/:id/cancel                       the customer cancels a pending order (refunded if paid)
//   POST /api/coupons/validate                        { code, amount, tailor_id? }
//   GET/PUT /api/measurements                         measurements.js
//   /api/addresses                                    addresses.js
//
// The order steps:
//   pending -> accepted -> inProgress -> qualityCheck -> readyForDelivery -> delivered -> completed
//   pending -> rejected (tailor), and the admin can cancel an open order (4.6).
// readyForDelivery is set by the delivery request of issue #18.

const { Router } = require('express');

const store = require('../../db/store');
const validate = require('../../common/validate');
const { badRequest, notFound, forbidden, conflict } = require('../../common/errors');
const { nextId } = require('../../common/ids');
const { nowIso } = require('../../common/time');
const { displayName, loadUsers } = require('../../common/people');
const { newestFirst } = require('../../common/lists');
const { notify } = require('../../common/notify');
const { requireRole } = require('../../middleware/auth');
const { createUpload, checkFiles, fileUrl } = require('../../middleware/upload');
const { orderView, sendOrder, findOwnOrder } = require('./view');
const { checkCoupon } = require('./coupons');

const router = Router();
const orders = store.collection('orders');
const users = store.collection('users');
const garments = store.collection('garments');
const payments = store.collection('payments');
const signedIn = requireRole('customer', 'tailor');
const customersOnly = requireRole('customer');
const tailorsOnly = requireRole('tailor');
const upload = createUpload({ folder: 'design-refs', allow: 'images', maxFiles: 1 });

const ORDER_STATUSES = [
  'pending', 'accepted', 'rejected', 'inProgress', 'qualityCheck',
  'readyForDelivery', 'delivered', 'completed', 'cancelled',
];

// The steps PUT /api/orders/:id/status can make: who makes the step and the
// statuses it can start from. A tailor may skip a working step.
const STEPS = {
  inProgress: { by: 'tailor', from: ['accepted'], stamp: 'started_at', text: 'is being stitched' },
  qualityCheck: { by: 'tailor', from: ['accepted', 'inProgress'], stamp: 'checked_at', text: 'is in quality check' },
  delivered: { by: 'tailor', from: ['readyForDelivery'], stamp: 'delivered_at', text: 'was delivered' },
  completed: { by: 'customer', from: ['delivered'], stamp: 'completed_at', text: 'is completed' },
};

// The other statuses have their own action.
const OWN_ACTION = {
  accepted: 'Accept the order instead',
  rejected: 'Reject the order instead',
  readyForDelivery: 'Send a delivery request to mark the order ready for delivery',
  pending: 'An order cannot go back to pending',
  cancelled: 'Only the admin can cancel an order',
};

// true or false, also as text, because multipart sends every field as text.
function flag(value, field) {
  if (value === undefined || value === null || value === '') return false;
  if (value === true || value === 'true') return true;
  if (value === false || value === 'false') return false;
  throw badRequest(`${field} must be true or false`);
}

async function findTailor(id) {
  const tailor = await users.findById(id);
  if (!tailor || tailor.role !== 'tailor' || tailor.deleted_at || tailor.status !== 'active') {
    throw notFound('Tailor not found');
  }
  return tailor;
}

// GET /api/orders?customerId=&tailorId=&status=
// The user comes from the token (decision 6): a customer gets their orders and
// a tailor theirs. Their own ID may be sent and anyone else's gets 403. The
// other ID narrows the list, for example a customer's orders with one tailor.
router.get('/orders', signedIn, async (req, res) => {
  const customerId = validate.text(req.query.customerId, 'customerId', { required: false, max: 20 });
  const tailorId = validate.text(req.query.tailorId, 'tailorId', { required: false, max: 20 });
  const status = validate.oneOf(req.query.status, 'status', ORDER_STATUSES, { required: false });
  const isCustomer = req.user.role === 'customer';
  const ownId = isCustomer ? customerId : tailorId;
  if (ownId && ownId !== req.user.id) throw forbidden('You can only see your own orders');

  const filter = isCustomer
    ? { customer_id: req.user.id, tailor_id: tailorId || undefined, status }
    : { tailor_id: req.user.id, customer_id: customerId || undefined, status };
  const [usersById, found] = await Promise.all([loadUsers(), orders.find(filter)]);
  res.json(found.sort(newestFirst()).map((order) => orderView(order, usersById)));
});

// GET /api/orders/:id
router.get('/orders/:id', signedIn, async (req, res) => {
  await sendOrder(res, await findOwnOrder(req));
});

// POST /api/orders
// JSON, or multipart/form-data when a design picture is sent as designRef.
// The price comes from the tailor's own price list (decision 9) and the coupon
// is checked again (3.5), so an amount sent by the app is ignored.
router.post('/orders', customersOnly, upload.single('designRef'), checkFiles, async (req, res) => {
  const body = validate.body(req);
  const tailor = await findTailor(validate.text(body.tailor_id, 'tailor_id', { max: 20 }));
  const garmentType = validate.text(body.garment_type, 'garment_type', { max: 60 });
  const measurements = validate.text(body.measurements, 'measurements', { max: 200 });
  const notes = validate.text(body.notes, 'notes', { required: false, max: 500 }) || null;
  const couponCode = validate.text(body.coupon_code, 'coupon_code', { required: false, max: 30 });
  const hasDesignRef = Boolean(req.file) || flag(body.has_design_ref, 'has_design_ref');

  const priceList = await garments.find({ tailor_id: tailor.id });
  const garment = priceList.find((item) => item.garment.toLowerCase() === garmentType.toLowerCase());
  if (!garment) throw badRequest(`${displayName(tailor)} does not make ${garmentType}`);

  let discount = 0;
  let coupon = null;
  if (couponCode) {
    const result = await checkCoupon(couponCode, garment.price, tailor.id);
    if (!result.valid) throw badRequest(result.message);
    discount = result.discount_amount;
    coupon = result.code;
  }

  const now = nowIso();
  const order = await orders.insert({
    id: nextId('order'),
    customer_id: req.user.id,
    tailor_id: tailor.id,
    garment_type: garment.garment,
    subtotal: garment.price,
    discount,
    coupon_code: coupon,
    amount: garment.price - discount,
    status: 'pending',
    measurements,
    notes,
    has_design_ref: hasDesignRef,
    design_ref_url: req.file ? fileUrl(req, req.file) : null,
    delivery_schedule: null,
    // unpaid until POST /api/payments, then paid; refunded when a paid order
    // is rejected or cancelled.
    payment_status: 'unpaid',
    created_at: now,
    updated_at: now,
  });

  const customer = await users.findById(req.user.id);
  await notify(tailor.id, {
    type: 'new_order',
    title: 'New order',
    body: `${displayName(customer)} ordered a ${order.garment_type} for Rs ${order.amount}. Order ${order.id}.`,
    order_id: order.id,
  });
  await notify(order.customer_id, {
    type: 'order',
    title: 'Order placed',
    body: `Your ${order.garment_type} order ${order.id} with ${displayName(tailor)} was placed. Pay Rs ${order.amount} to confirm it.`,
    order_id: order.id,
  });
  await sendOrder(res, order, 201);
});

// The order of the signed-in tailor.
async function tailorOrder(req) {
  const order = await findOwnOrder(req);
  if (order.tailor_id !== req.user.id) throw notFound('Order not found');
  return order;
}

// PUT /api/orders/:id/accept
router.put('/orders/:id/accept', tailorsOnly, async (req, res) => {
  const order = await tailorOrder(req);
  if (order.status !== 'pending') throw conflict(`Order ${order.id} is ${order.status}, so it cannot be accepted`);
  const updated = await orders.updateById(order.id, { status: 'accepted', accepted_at: nowIso(), updated_at: nowIso() });
  const tailor = await users.findById(req.user.id);
  await notify(order.customer_id, {
    type: 'order',
    title: 'Order accepted',
    body: `${displayName(tailor)} accepted your ${order.garment_type} order ${order.id}.`,
    order_id: order.id,
  });
  await sendOrder(res, updated);
});

// PUT /api/orders/:id/reject
// A payment already made for the order is refunded in full (decision 19).
router.put('/orders/:id/reject', tailorsOnly, async (req, res) => {
  const order = await tailorOrder(req);
  const reason = validate.text(validate.body(req).reason, 'reason', { required: false, max: 300 });
  if (order.status !== 'pending') throw conflict(`Order ${order.id} is ${order.status}, so it cannot be rejected`);

  const now = nowIso();
  const updated = await orders.updateById(order.id, {
    status: 'rejected',
    rejection_reason: reason || null,
    updated_at: now,
  });
  const paid = await payments.find({ order_id: order.id, status: 'completed' });
  for (const payment of paid) await payments.updateById(payment.id, { status: 'refunded', refunded_at: now });
  if (paid.length) await orders.updateById(order.id, { payment_status: 'refunded' });

  const tailor = await users.findById(req.user.id);
  const refundText = paid.length ? ' Your payment will be refunded.' : '';
  await notify(order.customer_id, {
    type: 'order',
    title: 'Order rejected',
    body: `${displayName(tailor)} could not take your ${order.garment_type} order ${order.id}.${reason ? ` ${reason}` : ''}${refundText}`,
    order_id: order.id,
  });
  await sendOrder(res, updated);
});

// PUT /api/orders/:id/cancel
// The customer cancels an order the tailor has not accepted yet. A payment
// already made is refunded in full, as when the tailor rejects (decision 19).
router.put('/orders/:id/cancel', customersOnly, async (req, res) => {
  const order = await findOwnOrder(req);
  if (order.customer_id !== req.user.id) throw notFound('Order not found');
  if (order.status !== 'pending') {
    throw conflict(`Order ${order.id} is ${order.status}. Only an order the tailor has not accepted can be cancelled`);
  }
  const now = nowIso();
  const paid = await payments.find({ order_id: order.id, status: 'completed' });
  for (const payment of paid) await payments.updateById(payment.id, { status: 'refunded', refunded_at: now });
  const updated = await orders.updateById(order.id, {
    status: 'cancelled',
    cancelled_at: now,
    updated_at: now,
    ...(paid.length ? { payment_status: 'refunded' } : {}),
  });
  const customer = await users.findById(req.user.id);
  await notify(order.tailor_id, {
    type: 'order',
    title: 'Order cancelled',
    body: `${displayName(customer)} cancelled order ${order.id} (${order.garment_type}).`,
    order_id: order.id,
  });
  // A paid order: the customer keeps a record that the money comes back.
  if (paid.length) {
    const amount = paid.reduce((sum, payment) => sum + payment.amount, 0);
    await notify(order.customer_id, {
      type: 'payment',
      title: 'Refund on its way',
      body: `Order ${order.id} was cancelled. Rs ${amount} is refunded in full.`,
      order_id: order.id,
    });
  }
  await sendOrder(res, updated);
});

// PUT /api/orders/:id/status
// Sending the status the order already has changes nothing.
router.put('/orders/:id/status', signedIn, async (req, res) => {
  const order = await findOwnOrder(req);
  const status = validate.oneOf(validate.body(req).status, 'status', ORDER_STATUSES);
  if (status === order.status) return sendOrder(res, order);
  if (OWN_ACTION[status]) throw badRequest(OWN_ACTION[status]);

  const step = STEPS[status];
  if (req.user.role !== step.by) {
    throw forbidden(step.by === 'tailor' ? 'Only the tailor can set this status' : 'Only the customer can complete the order');
  }
  if (!step.from.includes(order.status)) {
    throw conflict(`Order ${order.id} is ${order.status}, so it cannot move to ${status}`);
  }

  const now = nowIso();
  const updated = await orders.updateById(order.id, { status, [step.stamp]: now, updated_at: now });
  const actor = await users.findById(req.user.id);
  if (step.by === 'tailor') {
    await notify(order.customer_id, {
      type: status === 'delivered' ? 'delivery' : 'order',
      title: status === 'delivered' ? 'Order delivered' : 'Order update',
      body: `Your ${order.garment_type} (order ${order.id}) ${step.text}.`,
      order_id: order.id,
    });
  } else {
    await notify(order.tailor_id, {
      type: 'order',
      title: 'Order completed',
      body: `${displayName(actor)} confirmed receiving the ${order.garment_type} of order ${order.id}.`,
      order_id: order.id,
    });
  }
  await sendOrder(res, updated);
});

// POST /api/coupons/validate — 200 with valid false for a code that does not
// apply, so the app can show the message.
router.post('/coupons/validate', customersOnly, async (req, res) => {
  const body = validate.body(req);
  const code = validate.text(body.code, 'code', { max: 30 });
  const amount = validate.number(body.amount, 'amount', { min: 1, max: 1_000_000 });
  const tailorId = validate.text(body.tailor_id, 'tailor_id', { required: false, max: 20 }) || null;
  res.json(await checkCoupon(code, amount, tailorId));
});

router.use(require('./measurements'));
router.use(require('./addresses'));

module.exports = router;
