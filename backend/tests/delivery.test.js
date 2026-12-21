'use strict';

// Delivery scheduling, issue #18 (docs/API.md 3.1). The tailor delivers.

const { describe, it, beforeEach } = require('node:test');
const assert = require('node:assert/strict');

const { request, config, store, createApp, freshData, tokenFor, bearer } = require('./helpers');

const app = createApp();
const as = (id) => bearer(tokenFor(id));
const post = (url, id, body = {}) => request(app).post(url).set(as(id)).send(body);
const put = (url, id, body = {}) => request(app).put(url).set(as(id)).send(body);
const lastNotification = async (userId) => {
  const list = await store.collection('notifications').find({ user_id: userId });
  return list.sort((a, b) => b.id.localeCompare(a.id, 'en', { numeric: true }))[0];
};

// A calendar date `days` from today, Pakistan time, as YYYY-MM-DD.
const day = (days) => {
  const local = Date.now() + config.timezoneOffsetMinutes * 60 * 1000 + days * 24 * 60 * 60 * 1000;
  return new Date(local).toISOString().slice(0, 10);
};
const schedule = (body = {}) => ({
  pickup_date: day(1), delivery_date: day(2), pickup_slot: '9:00 AM - 11:00 AM', delivery_slot: '2:00 PM - 4:00 PM', ...body,
});

beforeEach(async () => {
  await freshData();
});

describe('D1 delivery request', () => {
  it('marks the order ready and asks the customer for a time', async () => {
    const res = await post('/api/orders/ORD-1007/delivery-request', 'T004');
    assert.equal(res.status, 200);
    assert.equal(res.body.status, 'readyForDelivery');
    assert.equal(res.body.delivery_schedule.status, 'pending_reply');
    assert.equal(res.body.delivery_schedule.delivery_date, null);
    const note = await lastNotification('C006');
    assert.equal(note.type, 'delivery');
    assert.equal(note.title, 'Your order is ready');
    assert.match(note.body, /Nadia Creations finished your Nikah Dress \(order ORD-1007\)/);
  });

  it('works from accepted and in progress too', async () => {
    assert.equal((await post('/api/orders/ORD-1008/delivery-request', 'T001')).status, 200);
    assert.equal((await post('/api/orders/ORD-1001/delivery-request', 'T001')).status, 200);
  });

  it('refuses a pending, ready or finished order', async () => {
    const pending = await post('/api/orders/ORD-1003/delivery-request', 'T001');
    assert.equal(pending.status, 409);
    assert.equal(pending.body.message, 'Order ORD-1003 is pending, so a delivery request cannot be sent');
    assert.equal((await post('/api/orders/ORD-1004/delivery-request', 'T003')).status, 409);
    assert.equal((await post('/api/orders/ORD-1002/delivery-request', 'T002')).status, 409);
  });

  it("keeps other people's orders out of reach", async () => {
    assert.equal((await post('/api/orders/ORD-1007/delivery-request', 'T001')).status, 404);
    assert.equal((await post('/api/orders/ORD-1007/delivery-request', 'C006')).status, 403);
  });
});

describe('D1 delivery schedule', () => {
  it('starts with the request in the demo data', async () => {
    const res = await request(app).get('/api/orders/ORD-1004').set(as('C002'));
    assert.equal(res.body.delivery_schedule.status, 'pending_reply');
  });

  it("saves the customer's choice with the default address and tells the tailor", async () => {
    const res = await put('/api/orders/ORD-1004/delivery-schedule', 'C002', schedule());
    assert.equal(res.status, 200);
    assert.equal(res.body.status, 'readyForDelivery');
    const saved = res.body.delivery_schedule;
    assert.equal(saved.status, 'confirmed');
    assert.equal(saved.pickup_date, day(1));
    assert.equal(saved.delivery_date, day(2));
    assert.equal(saved.delivery_slot, '2:00 PM - 4:00 PM');
    assert.equal(saved.address.id, 'ADR003');
    assert.equal(saved.address.city, 'Karachi');
    assert.ok(saved.requested_at);

    const note = await lastNotification('T003');
    assert.equal(note.type, 'delivery');
    assert.equal(note.title, 'Delivery scheduled');
    assert.equal(note.body, `Sara Ahmed chose ${day(2)}, 2:00 PM - 4:00 PM for order ORD-1004, at Clifton, Karachi.`);
  });

  it('marks a second choice as rescheduled', async () => {
    await put('/api/orders/ORD-1004/delivery-schedule', 'C002', schedule());
    const again = await put('/api/orders/ORD-1004/delivery-schedule', 'C002', schedule({ delivery_date: day(3) }));
    assert.equal(again.body.delivery_schedule.status, 'rescheduled');
    assert.equal((await lastNotification('T003')).title, 'Delivery rescheduled');
  });

  it('delivers to another saved address when one is chosen', async () => {
    await store.collection('addresses').insert({
      id: 'ADR010', customer_id: 'C002', label: 'work', street: 'Plot 3', area: 'Saddar', city: 'Karachi',
      phone: '0301-2345678', landmark: null, is_default: false, created_at: new Date().toISOString(),
    });
    const res = await put('/api/orders/ORD-1004/delivery-schedule', 'C002', schedule({ address_id: 'ADR010' }));
    assert.equal(res.body.delivery_schedule.address.area, 'Saddar');
    assert.equal((await put('/api/orders/ORD-1004/delivery-schedule', 'C002', schedule({ address_id: 'ADR001' }))).status, 404);
  });

  it('needs an address', async () => {
    await store.collection('addresses').deleteById('ADR003');
    const res = await put('/api/orders/ORD-1004/delivery-schedule', 'C002', schedule());
    assert.equal(res.status, 409);
    assert.equal(res.body.message, 'Add a delivery address first');
  });

  it('checks the dates and the time slots', async () => {
    const send = (body) => put('/api/orders/ORD-1004/delivery-schedule', 'C002', schedule(body));
    assert.equal((await send({ pickup_date: '20-12-2026' })).body.message, 'pickup_date must be a date such as 2026-12-20');
    assert.equal((await send({ pickup_date: '2026-02-30' })).status, 400);
    assert.equal((await send({ pickup_date: day(-1) })).body.message, 'pickup_date cannot be in the past');
    assert.equal((await send({ delivery_date: day(31) })).body.message, 'delivery_date must be within the next 30 days');
    assert.equal((await send({ pickup_date: day(3) })).body.message, 'delivery_date cannot be before pickup_date');
    assert.equal((await send({ delivery_slot: '1:00 AM - 2:00 AM' })).status, 400);
    assert.equal((await send({ pickup_slot: undefined })).body.message, 'pickup_slot is required');
    assert.equal((await send({ pickup_date: day(0), delivery_date: day(0) })).status, 200, 'today is allowed');
  });

  it('waits for the delivery request', async () => {
    const res = await put('/api/orders/ORD-1001/delivery-schedule', 'C001', schedule());
    assert.equal(res.status, 409);
    assert.equal(res.body.message, 'Order ORD-1001 is inProgress, so its delivery cannot be scheduled');
  });

  it('is for the customer of the order only', async () => {
    assert.equal((await put('/api/orders/ORD-1004/delivery-schedule', 'C001', schedule())).status, 404);
    assert.equal((await put('/api/orders/ORD-1004/delivery-schedule', 'T003', schedule())).status, 403);
  });

  it('runs the whole delivery: request, schedule, delivered, completed', async () => {
    await post('/api/orders/ORD-1007/delivery-request', 'T004');
    await store.collection('addresses').insert({
      id: 'ADR011', customer_id: 'C006', label: 'home', street: 'House 4', area: 'DHA Phase 5', city: 'Lahore',
      phone: '0302-4445566', landmark: null, is_default: true, created_at: new Date().toISOString(),
    });
    assert.equal((await put('/api/orders/ORD-1007/delivery-schedule', 'C006', schedule())).status, 200);
    assert.equal((await put('/api/orders/ORD-1007/status', 'T004', { status: 'delivered' })).body.status, 'delivered');
    const done = await put('/api/orders/ORD-1007/status', 'C006', { status: 'completed' });
    assert.equal(done.body.status, 'completed');
    assert.equal(done.body.delivery_schedule.status, 'confirmed');
    assert.equal((await put('/api/orders/ORD-1007/delivery-schedule', 'C006', schedule())).status, 409);
  });
});

describe('D1 delivery slots', () => {
  it('lists the five slots the schedule accepts', async () => {
    const res = await request(app).get('/api/delivery-slots').set(as('C001'));
    assert.equal(res.status, 200);
    assert.deepEqual(res.body, ['9:00 AM - 11:00 AM', '11:00 AM - 1:00 PM', '2:00 PM - 4:00 PM', '4:00 PM - 6:00 PM', '6:00 PM - 8:00 PM']);
    assert.equal((await request(app).get('/api/delivery-slots')).status, 401);
  });
});
