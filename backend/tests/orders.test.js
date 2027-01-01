'use strict';

// Orders, issue #17 (docs/API.md 3.1, 3.5, 3.6 and 3.20).

const { describe, it, beforeEach } = require('node:test');
const assert = require('node:assert/strict');

const { request, store, createApp, freshData, tokenFor, bearer, FILES } = require('./helpers');

const app = createApp();
const as = (id) => bearer(tokenFor(id));
const get = (url, id) => request(app).get(url).set(as(id));
const post = (url, id, body = {}) => request(app).post(url).set(as(id)).send(body);
const put = (url, id, body = {}) => request(app).put(url).set(as(id)).send(body);
const del = (url, id) => request(app).delete(url).set(as(id));
const lastNotification = async (userId) => {
  const list = await store.collection('notifications').find({ user_id: userId });
  return list.sort((a, b) => b.id.localeCompare(a.id, 'en', { numeric: true }))[0];
};
const order = (body = {}) => ({ tailor_id: 'T001', garment_type: 'Shalwar Kameez', measurements: 'C:36 W:30 H:38', ...body });

const ORDER_KEYS = [
  'amount', 'coupon_code', 'created_at', 'customer_id', 'customer_name', 'delivery_schedule', 'design_ref_url',
  'discount', 'garment_type', 'has_design_ref', 'id', 'measurements', 'notes', 'payment_status', 'status', 'subtotal',
  'tailor_id', 'tailor_name', 'updated_at',
];

beforeEach(async () => {
  await freshData();
});

describe('O2 order lists', () => {
  it("gives a customer their own orders, newest first, with the fields OrderModel reads", async () => {
    const res = await get('/api/orders?customerId=C001', 'C001');
    assert.equal(res.status, 200);
    assert.deepEqual(res.body.map((o) => o.id), ['ORD-1010', 'ORD-1001', 'ORD-1002', 'ORD-1018']);
    const lehenga = res.body[1];
    assert.deepEqual(Object.keys(lehenga).sort(), ORDER_KEYS);
    assert.equal(lehenga.customer_name, 'Ayesha Khan');
    assert.equal(lehenga.tailor_name, "Sana's Couture");
    assert.equal(lehenga.subtotal, 18500);
    assert.equal(lehenga.discount, 0);
  });

  it("gives a tailor their orders, optionally by status", async () => {
    const all = await get('/api/orders?tailorId=T001', 'T001');
    assert.equal(all.body.length, 7);
    assert.ok(all.body.every((o) => o.tailor_id === 'T001'));
    const pending = await get('/api/orders?tailorId=T001&status=pending', 'T001');
    assert.deepEqual(pending.body.map((o) => o.id), ['ORD-1003']);
  });

  it("narrows a customer's list to one tailor", async () => {
    const res = await get('/api/orders?tailorId=T002', 'C001');
    assert.deepEqual(res.body.map((o) => o.id), ['ORD-1002']);
  });

  it("refuses someone else's ID and an unknown status", async () => {
    assert.equal((await get('/api/orders?customerId=C002', 'C001')).status, 403);
    assert.equal((await get('/api/orders?tailorId=T002', 'T001')).status, 403);
    const bad = await get('/api/orders?status=shipped', 'C001');
    assert.equal(bad.status, 400);
    assert.match(bad.body.message, /status must be one of/);
  });

  it('shows one order to its customer and its tailor only', async () => {
    assert.equal((await get('/api/orders/ORD-1003', 'C002')).body.id, 'ORD-1003');
    assert.equal((await get('/api/orders/ORD-1003', 'T001')).status, 200);
    assert.equal((await get('/api/orders/ORD-1003', 'C001')).status, 404);
    assert.equal((await get('/api/orders/ORD-1003', 'T002')).status, 404);
    assert.equal((await get('/api/orders/ORD-9999', 'C001')).status, 404);
  });

  it('needs a customer or tailor token', async () => {
    assert.equal((await request(app).get('/api/orders')).status, 401);
  });
});

describe('O1 place order', () => {
  it("prices the order from the tailor's own list and tells the tailor", async () => {
    const res = await post('/api/orders', 'C001', order({ garment_type: 'shalwar kameez', amount: 1, notes: 'Short sleeves' }));
    assert.equal(res.status, 201);
    assert.equal(res.body.id, 'ORD-1025');
    assert.equal(res.body.status, 'pending');
    assert.equal(res.body.garment_type, 'Shalwar Kameez');
    assert.equal(res.body.amount, 1800, 'the amount sent by the app is ignored');
    assert.equal(res.body.customer_id, 'C001');
    assert.equal(res.body.notes, 'Short sleeves');
    assert.equal(res.body.has_design_ref, false);
    assert.equal(res.body.delivery_schedule, null);

    const note = await lastNotification('T001');
    assert.equal(note.type, 'new_order');
    assert.match(note.body, /Ayesha Khan ordered a Shalwar Kameez for Rs 1800\. Order ORD-1025\./);
  });

  it('applies a coupon again on the server', async () => {
    const res = await post('/api/orders', 'C001', order({ coupon_code: 'sana15' }));
    assert.equal(res.status, 201);
    assert.equal(res.body.subtotal, 1800);
    assert.equal(res.body.discount, 270);
    assert.equal(res.body.amount, 1530);
    assert.equal(res.body.coupon_code, 'SANA15');
  });

  it('refuses a coupon that does not apply', async () => {
    const other = await post('/api/orders', 'C001', order({ tailor_id: 'T002', garment_type: 'Lawn Suit', coupon_code: 'SANA15' }));
    assert.equal(other.status, 400);
    assert.equal(other.body.message, 'This coupon is for another tailor');
    const small = await post('/api/orders', 'C001', order({ coupon_code: 'EID20' }));
    assert.equal(small.body.message, 'This coupon needs an order of at least Rs 2000');
    const expired = await post('/api/orders', 'C001', order({ coupon_code: 'SUMMER25' }));
    assert.equal(expired.body.message, 'This coupon has expired');
    assert.equal(await store.collection('orders').count(), 24);
  });

  it("refuses a garment the tailor does not make, a hidden tailor and missing fields", async () => {
    const garment = await post('/api/orders', 'C001', order({ garment_type: 'Tuxedo' }));
    assert.equal(garment.status, 400);
    assert.equal(garment.body.message, "Sana's Couture does not make Tuxedo");
    assert.equal((await post('/api/orders', 'C001', order({ tailor_id: 'T006' }))).status, 404);
    assert.equal((await post('/api/orders', 'C001', order({ tailor_id: 'C002' }))).status, 404);
    const missing = await post('/api/orders', 'C001', order({ measurements: '' }));
    assert.equal(missing.status, 400);
    assert.equal(missing.body.message, 'measurements is required');
    const flag = await post('/api/orders', 'C001', order({ has_design_ref: 'yes' }));
    assert.equal(flag.body.message, 'has_design_ref must be true or false');
  });

  it('lets only customers order', async () => {
    assert.equal((await post('/api/orders', 'T002', order())).status, 403);
  });

  it('takes a design picture as multipart form data', async () => {
    const res = await request(app)
      .post('/api/orders')
      .set(as('C002'))
      .field('tailor_id', 'T001')
      .field('garment_type', 'Bridal Lehenga')
      .field('measurements', '34-28-36')
      .attach('designRef', FILES.png, 'design.png');
    assert.equal(res.status, 201);
    assert.equal(res.body.has_design_ref, true);
    assert.match(res.body.design_ref_url, /\/uploads\/design-refs\/.+\.png$/);
    assert.equal(res.body.amount, 18500);
  });

  it('keeps has_design_ref when the app sends only the flag', async () => {
    const res = await post('/api/orders', 'C001', order({ has_design_ref: true }));
    assert.equal(res.body.has_design_ref, true);
    assert.equal(res.body.design_ref_url, null);
  });
});

describe('O3 accept or reject', () => {
  it('lets the tailor accept a pending order and tells the customer', async () => {
    const res = await put('/api/orders/ORD-1003/accept', 'T001');
    assert.equal(res.status, 200);
    assert.equal(res.body.status, 'accepted');
    const note = await lastNotification('C002');
    assert.equal(note.type, 'order');
    assert.equal(note.title, 'Order accepted');
    assert.equal((await put('/api/orders/ORD-1003/accept', 'T001')).status, 409);
  });

  it("keeps other people's orders out of reach", async () => {
    assert.equal((await put('/api/orders/ORD-1003/accept', 'T002')).status, 404);
    assert.equal((await put('/api/orders/ORD-1003/accept', 'C002')).status, 403);
    assert.equal((await put('/api/orders/ORD-1003/reject', 'T002')).status, 404);
  });

  it('refunds a paid order the tailor rejects', async () => {
    const placed = await post('/api/orders', 'C001', order());
    await store.collection('payments').insert({
      id: 'PAY-2001', transaction_id: 'TXN-9001', order_id: placed.body.id, customer_id: 'C001', tailor_id: 'T001',
      amount: 1800, method: 'card', status: 'completed', created_at: new Date().toISOString(),
    });
    const res = await put(`/api/orders/${placed.body.id}/reject`, 'T001', { reason: 'Fully booked this month.' });
    assert.equal(res.status, 200);
    assert.equal(res.body.status, 'rejected');
    assert.equal((await store.collection('payments').findById('PAY-2001')).status, 'refunded');
    const note = await lastNotification('C001');
    assert.equal(note.title, 'Order rejected');
    assert.match(note.body, /Fully booked this month\. Your payment will be refunded\./);
  });

  it('leaves an unpaid payment alone', async () => {
    const res = await put('/api/orders/ORD-1010/reject', 'T004');
    assert.equal(res.status, 200);
    const [payment] = await store.collection('payments').find({ order_id: 'ORD-1010' });
    assert.equal(payment.status, 'pending');
    assert.doesNotMatch((await lastNotification('C001')).body, /refunded/);
    assert.equal((await put('/api/orders/ORD-1008/reject', 'T001')).status, 409);
  });
});

describe('O4 status updates', () => {
  it('moves an order through the working steps and tells the customer', async () => {
    const started = await put('/api/orders/ORD-1008/status', 'T001', { status: 'inProgress' });
    assert.equal(started.status, 200);
    assert.equal(started.body.status, 'inProgress');
    assert.match((await lastNotification('C007')).body, /Mehndi Outfit \(order ORD-1008\) is being stitched/);
    const checked = await put('/api/orders/ORD-1008/status', 'T001', { status: 'qualityCheck' });
    assert.equal(checked.body.status, 'qualityCheck');
    const same = await put('/api/orders/ORD-1008/status', 'T001', { status: 'qualityCheck' });
    assert.equal(same.status, 200);
  });

  it('does not go back or skip the delivery request', async () => {
    const back = await put('/api/orders/ORD-1007/status', 'T004', { status: 'inProgress' });
    assert.equal(back.status, 409);
    assert.equal(back.body.message, 'Order ORD-1007 is qualityCheck, so it cannot move to inProgress');
    const ready = await put('/api/orders/ORD-1007/status', 'T004', { status: 'readyForDelivery' });
    assert.equal(ready.status, 400);
    assert.equal(ready.body.message, 'Send a delivery request to mark the order ready for delivery');
    assert.equal((await put('/api/orders/ORD-1007/status', 'T004', { status: 'accepted' })).status, 400);
    assert.equal((await put('/api/orders/ORD-1007/status', 'T004', { status: 'delivered' })).status, 409);
    assert.equal((await put('/api/orders/ORD-1007/status', 'T004', { status: 'cancelled' })).status, 400);
    assert.equal((await put('/api/orders/ORD-1007/status', 'T004', {})).status, 400);
  });

  it('lets the tailor mark a ready order delivered', async () => {
    const res = await put('/api/orders/ORD-1004/status', 'T003', { status: 'delivered' });
    assert.equal(res.status, 200);
    assert.equal(res.body.status, 'delivered');
    const note = await lastNotification('C002');
    assert.equal(note.type, 'delivery');
    assert.equal(note.title, 'Order delivered');
  });

  it('delivers an order only once it is paid, and takes the payment at any step', async () => {
    await store.collection('orders').updateById('ORD-1004', { payment_status: 'unpaid' });
    await store.collection('payments').deleteMany({ order_id: 'ORD-1004' });
    const refused = await put('/api/orders/ORD-1004/status', 'T003', { status: 'delivered' });
    assert.equal(refused.status, 409);
    assert.match(refused.body.message, /not paid yet/);
    assert.equal((await post('/api/payments', 'C002', { order_id: 'ORD-1004', method: 'jazzCash' })).status, 201);
    assert.equal((await put('/api/orders/ORD-1004/status', 'T003', { status: 'delivered' })).status, 200);
  });

  it('lets the customer complete a delivered order', async () => {
    assert.equal((await put('/api/orders/ORD-1005/status', 'T002', { status: 'completed' })).status, 403);
    const res = await put('/api/orders/ORD-1005/status', 'C003', { status: 'completed' });
    assert.equal(res.status, 200);
    assert.equal(res.body.status, 'completed');
    assert.match((await lastNotification('T002')).body, /Hina Malik confirmed receiving the Shalwar Kameez of order ORD-1005/);
    assert.equal((await put('/api/orders/ORD-1001/status', 'C001', { status: 'qualityCheck' })).status, 403);
    assert.equal((await put('/api/orders/ORD-1001/status', 'C001', { status: 'completed' })).status, 409);
  });
});

describe('O5 coupons', () => {
  const validate = (body, id = 'C001') => post('/api/coupons/validate', id, body);

  it('works out the discount for a valid code', async () => {
    const res = await validate({ code: 'eid20', amount: 2500 });
    assert.equal(res.status, 200);
    assert.deepEqual(res.body, {
      code: 'EID20', valid: true, discount_percent: 20, discount_amount: 500, message: '20% discount applied!',
    });
  });

  it('answers valid false with a message the app can show', async () => {
    const unknown = await validate({ code: 'NOPE', amount: 2500 });
    assert.equal(unknown.status, 200);
    assert.equal(unknown.body.valid, false);
    assert.equal(unknown.body.message, 'Invalid coupon code');
    assert.equal(unknown.body.discount_amount, 0);
    assert.equal((await validate({ code: 'SUMMER25', amount: 2500 })).body.message, 'This coupon has expired');
    assert.equal((await validate({ code: 'EID20', amount: 1999 })).body.valid, false);
    assert.equal((await validate({ code: 'SANA15', amount: 3000, tailor_id: 'T002' })).body.message, 'This coupon is for another tailor');
    assert.equal((await validate({ code: 'SANA15', amount: 3000 })).body.message, 'This coupon is for one tailor only');
    assert.equal((await validate({ code: 'SANA15', amount: 3000, tailor_id: 'T001' })).body.discount_amount, 450);
  });

  it('checks the input and the role', async () => {
    assert.equal((await validate({ code: 'EID20' })).status, 400);
    assert.equal((await validate({ amount: 100 })).status, 400);
    assert.equal((await validate({ code: 'EID20', amount: 2500 }, 'T001')).status, 403);
  });
});

describe('O6 measurements', () => {
  const full = {
    unit: 'in', height: 64, weight: 58.5, chest: 35, waist: 29, hips: 38,
    shoulder: 15, arm_length: 23, inseam: 28, neck: 13.5, wrist: 6,
  };

  it('reads the saved set', async () => {
    const res = await get('/api/measurements', 'C001');
    assert.equal(res.status, 200);
    assert.deepEqual(Object.keys(res.body).sort(), [
      'arm_length', 'chest', 'height', 'hips', 'inseam', 'neck', 'shoulder', 'unit', 'updated_at', 'waist', 'weight', 'wrist',
    ]);
    assert.equal(res.body.unit, 'cm');
    assert.equal((await get('/api/measurements', 'C002')).status, 404);
  });

  it('saves a new set and replaces it later', async () => {
    const saved = await put('/api/measurements', 'C002', full);
    assert.equal(saved.status, 200);
    assert.equal(saved.body.weight, 58.5);
    assert.equal((await get('/api/measurements', 'C002')).body.neck, 13.5);
    const again = await put('/api/measurements', 'C002', { ...full, unit: 'cm', chest: 89 });
    assert.equal(again.body.chest, 89);
    assert.equal(await store.collection('measurements').count(), 2);
  });

  it('checks every value', async () => {
    assert.equal((await put('/api/measurements', 'C002', { ...full, unit: 'mm' })).status, 400);
    const missing = await put('/api/measurements', 'C002', { ...full, wrist: undefined });
    assert.equal(missing.status, 400);
    assert.equal(missing.body.message, 'wrist is required');
    assert.equal((await put('/api/measurements', 'C002', { ...full, chest: 0 })).status, 400);
    assert.equal((await put('/api/measurements', 'T001', full)).status, 403);
  });
});

describe('O7 addresses', () => {
  const home = { label: 'home', street: 'House 9, Street 2', area: 'F-7', city: 'Islamabad', phone: '03335551234' };

  it('lists the default address first', async () => {
    const res = await get('/api/addresses', 'C001');
    assert.equal(res.status, 200);
    assert.deepEqual(res.body.map((a) => a.id), ['ADR001', 'ADR002']);
    assert.deepEqual(Object.keys(res.body[0]).sort(), ['area', 'city', 'id', 'is_default', 'label', 'landmark', 'phone', 'street']);
    assert.deepEqual((await get('/api/addresses', 'C003')).body, []);
  });

  it('makes the first address the default and tidies the phone number', async () => {
    const first = await post('/api/addresses', 'C003', home);
    assert.equal(first.status, 201);
    assert.equal(first.body.id, 'ADR004');
    assert.equal(first.body.is_default, true);
    assert.equal(first.body.phone, '0333-5551234');
    assert.equal(first.body.landmark, null);
    const second = await post('/api/addresses', 'C003', { ...home, label: 'work' });
    assert.equal(second.body.is_default, false);
  });

  it('edits an address and moves the default', async () => {
    const edited = await put('/api/addresses/ADR002', 'C001', { ...home, label: 'other', landmark: 'Near the park' });
    assert.equal(edited.status, 200);
    assert.equal(edited.body.label, 'other');
    assert.equal(edited.body.is_default, false);
    const moved = await put('/api/addresses/ADR002/default', 'C001');
    assert.equal(moved.body.is_default, true);
    const list = (await get('/api/addresses', 'C001')).body;
    assert.deepEqual(list.map((a) => [a.id, a.is_default]), [['ADR002', true], ['ADR001', false]]);
  });

  it('keeps the default until another one is chosen', async () => {
    const res = await del('/api/addresses/ADR001', 'C001');
    assert.equal(res.status, 409);
    assert.equal((await del('/api/addresses/ADR002', 'C001')).status, 204);
    assert.equal((await del('/api/addresses/ADR001', 'C001')).status, 204);
    assert.deepEqual((await get('/api/addresses', 'C001')).body, []);
  });

  it("checks the input and keeps other customers' addresses out of reach", async () => {
    assert.equal((await post('/api/addresses', 'C001', { ...home, label: 'office' })).status, 400);
    assert.equal((await post('/api/addresses', 'C001', { ...home, phone: '12345' })).status, 400);
    assert.equal((await post('/api/addresses', 'C001', { ...home, city: '' })).status, 400);
    assert.equal((await put('/api/addresses/ADR003', 'C001', home)).status, 404);
    assert.equal((await del('/api/addresses/ADR003', 'C001')).status, 404);
    assert.equal((await get('/api/addresses', 'T001')).status, 403);
  });
});

describe('O payment status and customer cancel', () => {
  it('starts unpaid, becomes paid after payment, and tells the customer the order was placed', async () => {
    const placed = await post('/api/orders', 'C001', order());
    assert.equal(placed.status, 201);
    assert.equal(placed.body.payment_status, 'unpaid');
    const notice = await lastNotification('C001');
    assert.equal(notice.title, 'Order placed');
    assert.equal(notice.order_id, placed.body.id);
    assert.equal((await post('/api/payments', 'C001', { order_id: placed.body.id, method: 'card' })).status, 201);
    assert.equal((await get(`/api/orders/${placed.body.id}`, 'C001')).body.payment_status, 'paid');
  });

  it('lets the customer cancel a pending order and refunds a payment', async () => {
    const placed = await post('/api/orders', 'C001', order());
    await post('/api/payments', 'C001', { order_id: placed.body.id, method: 'jazzCash' });
    assert.equal((await put(`/api/orders/${placed.body.id}/cancel`, 'T001')).status, 403);
    const cancelled = await put(`/api/orders/${placed.body.id}/cancel`, 'C001');
    assert.equal(cancelled.status, 200);
    assert.equal(cancelled.body.status, 'cancelled');
    assert.equal(cancelled.body.payment_status, 'refunded');
    assert.equal((await lastNotification('T001')).title, 'Order cancelled');
    const refund = await lastNotification('C001');
    assert.equal(refund.title, 'Refund on its way');
    assert.equal(refund.order_id, placed.body.id);
    assert.equal((await put(`/api/orders/${placed.body.id}/cancel`, 'C001')).status, 409);
  });

  it('does not cancel an order the tailor accepted', async () => {
    const placed = await post('/api/orders', 'C001', order());
    await put(`/api/orders/${placed.body.id}/accept`, 'T001');
    assert.equal((await put(`/api/orders/${placed.body.id}/cancel`, 'C001')).status, 409);
  });
});
