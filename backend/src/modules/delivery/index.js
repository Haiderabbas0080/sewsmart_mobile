'use strict';

// Delivery scheduling, issue #18 (docs/API.md 3.1). The tailor delivers the
// order (decision 15), so there are no riders.
//   POST /api/orders/:id/delivery-request    the tailor says the order is ready
//   PUT  /api/orders/:id/delivery-schedule   { pickup_date, delivery_date, pickup_slot, delivery_slot, address_id? }
//
// The schedule is kept on the order as `delivery_schedule`:
//   pending_reply  the tailor asked and the customer has not chosen yet
//   confirmed      the customer chose a date and a time slot
//   rescheduled    the customer changed them later

const { Router } = require('express');

const store = require('../../db/store');
const validate = require('../../common/validate');
const { badRequest, notFound, conflict } = require('../../common/errors');
const { nowIso, startOfDay, parseLocalDate, DAY_MS } = require('../../common/time');
const { displayName } = require('../../common/people');
const { notify } = require('../../common/notify');
const { requireRole } = require('../../middleware/auth');
const { sendOrder, findOwnOrder } = require('../orders/view');

const router = Router();
const orders = store.collection('orders');
const users = store.collection('users');
const addresses = store.collection('addresses');

// The slots the order tracking screen offers (MockData.timeSlots).
const TIME_SLOTS = ['9:00 AM - 11:00 AM', '11:00 AM - 1:00 PM', '2:00 PM - 4:00 PM', '4:00 PM - 6:00 PM', '6:00 PM - 8:00 PM'];
const READY_FROM = ['accepted', 'inProgress', 'qualityCheck'];
const LATEST_DAYS = 30;

// A date such as 2026-12-20, from today up to 30 days ahead, Pakistan time.
function dateField(value, field) {
  const text = validate.text(value, field, { max: 10 });
  const date = parseLocalDate(text);
  if (!date) throw badRequest(`${field} must be a date such as 2026-12-20`);
  const today = startOfDay(new Date());
  if (date < today) throw badRequest(`${field} cannot be in the past`);
  if (date.getTime() > today.getTime() + LATEST_DAYS * DAY_MS) {
    throw badRequest(`${field} must be within the next ${LATEST_DAYS} days`);
  }
  return { text, date };
}

// The address the tailor delivers to: the one chosen, or the default.
async function deliveryAddress(customerId, addressId) {
  const list = await addresses.find({ customer_id: customerId });
  const address = addressId ? list.find((item) => item.id === addressId) : list.find((item) => item.is_default);
  if (addressId && !address) throw notFound('Address not found');
  if (!address) throw conflict('Add a delivery address first');
  const { id, label, street, area, city, phone, landmark } = address;
  return { id, label, street, area, city, phone, landmark: landmark ?? null };
}

// POST /api/orders/:id/delivery-request
router.post('/orders/:id/delivery-request', requireRole('tailor'), async (req, res) => {
  const order = await findOwnOrder(req);
  if (order.tailor_id !== req.user.id) throw notFound('Order not found');
  if (!READY_FROM.includes(order.status)) {
    throw conflict(`Order ${order.id} is ${order.status}, so a delivery request cannot be sent`);
  }

  const now = nowIso();
  const updated = await orders.updateById(order.id, {
    status: 'readyForDelivery',
    delivery_schedule: {
      status: 'pending_reply',
      requested_at: now,
      pickup_date: null,
      delivery_date: null,
      pickup_slot: null,
      delivery_slot: null,
      address: null,
      updated_at: now,
    },
    updated_at: now,
  });
  const tailor = await users.findById(req.user.id);
  await notify(order.customer_id, {
    type: 'delivery',
    title: 'Your order is ready',
    body: `${displayName(tailor)} finished your ${order.garment_type} (order ${order.id}). Choose a delivery date and time.${order.payment_status === 'unpaid' ? ' Pay for the order so it can be delivered.' : ''}`,
    order_id: order.id,
  });
  await sendOrder(res, updated);
});

// GET /api/delivery-slots — the time slots a customer can choose for pickup
// and delivery, in the order the app shows them.
router.get('/delivery-slots', requireRole('customer', 'tailor'), (req, res) => {
  res.json(TIME_SLOTS);
});

// PUT /api/orders/:id/delivery-schedule
// Allowed while the order is readyForDelivery, so the customer can change the
// time until the tailor marks the order delivered.
router.put('/orders/:id/delivery-schedule', requireRole('customer'), async (req, res) => {
  const order = await findOwnOrder(req);
  if (order.customer_id !== req.user.id) throw notFound('Order not found');
  const body = validate.body(req);
  const pickup = dateField(body.pickup_date, 'pickup_date');
  const delivery = dateField(body.delivery_date, 'delivery_date');
  if (delivery.date < pickup.date) throw badRequest('delivery_date cannot be before pickup_date');
  const pickupSlot = validate.oneOf(body.pickup_slot, 'pickup_slot', TIME_SLOTS);
  const deliverySlot = validate.oneOf(body.delivery_slot, 'delivery_slot', TIME_SLOTS);
  const addressId = validate.text(body.address_id, 'address_id', { required: false, max: 20 });
  if (order.status !== 'readyForDelivery') {
    throw conflict(`Order ${order.id} is ${order.status}, so its delivery cannot be scheduled`);
  }
  const address = await deliveryAddress(req.user.id, addressId);

  const previous = order.delivery_schedule;
  const changed = previous && previous.status !== 'pending_reply';
  const now = nowIso();
  const updated = await orders.updateById(order.id, {
    delivery_schedule: {
      status: changed ? 'rescheduled' : 'confirmed',
      requested_at: previous ? previous.requested_at : null,
      pickup_date: pickup.text,
      delivery_date: delivery.text,
      pickup_slot: pickupSlot,
      delivery_slot: deliverySlot,
      address,
      updated_at: now,
    },
    updated_at: now,
  });
  const customer = await users.findById(req.user.id);
  await notify(order.tailor_id, {
    type: 'delivery',
    title: changed ? 'Delivery rescheduled' : 'Delivery scheduled',
    body: `${displayName(customer)} chose ${delivery.text}, ${deliverySlot} for order ${order.id}, at ${address.area}, ${address.city}.`,
    order_id: order.id,
  });
  await sendOrder(res, updated);
});

module.exports = router;
