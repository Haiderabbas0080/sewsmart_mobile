'use strict';

// Admin panel API, docs/API.md section 4 (issue #24).

const { describe, it, beforeEach } = require('node:test');
const assert = require('node:assert/strict');

const { request, store, createApp, freshData, tokenFor, bearer, ADMIN } = require('./helpers');
const time = require('../src/common/time');
const totp = require('../src/common/totp');
const figures = require('../src/modules/admin/figures');

const app = createApp();
const asAdmin = () => bearer(tokenFor('AD001'));
const get = (path) => request(app).get(path).set(asAdmin());
const put = (path, body) => request(app).put(path).set(asAdmin()).send(body);
const del = (path) => request(app).delete(path).set(asAdmin());
const post = (path, body) => request(app).post(path).set(asAdmin()).send(body);
const login = (body) => request(app).post('/api/admin/auth/login').send(body);

const sum = (items) => items.reduce((total, item) => total + item.amount, 0);

beforeEach(async () => {
  await freshData();
});

describe('M1 admin sign-in', () => {
  it('signs in and returns the token and the admin', async () => {
    const res = await request(app).post('/api/admin/auth/login').send({ email: 'Admin@SewSmart.com ', password: ADMIN.password });
    assert.equal(res.status, 200);
    assert.deepEqual(res.body.admin, { id: 'AD001', name: 'Admin', email: 'admin@sewsmart.com' });
    const stats = await request(app).get('/api/admin/stats').set(bearer(res.body.token));
    assert.equal(stats.status, 200);
  });

  it('refuses a wrong password or an unknown email with the same message', async () => {
    const wrong = await request(app).post('/api/admin/auth/login').send({ email: ADMIN.email, password: 'nope-nope' });
    const unknown = await request(app).post('/api/admin/auth/login').send({ email: 'who@sewsmart.com', password: 'nope-nope' });
    assert.equal(wrong.status, 401);
    assert.equal(unknown.status, 401);
    assert.equal(wrong.body.message, unknown.body.message);
  });

  it('asks for both fields', async () => {
    const res = await request(app).post('/api/admin/auth/login').send({ email: ADMIN.email });
    assert.equal(res.status, 400);
    assert.equal(res.body.message, 'password is required');
  });

  it('keeps every other admin route closed without an admin token', async () => {
    assert.equal((await request(app).get('/api/admin/stats')).status, 401);
    assert.equal((await request(app).get('/api/admin/stats').set(bearer(tokenFor('T001')))).status, 403);
  });

  it('signs out', async () => {
    const { body } = await request(app).post('/api/admin/auth/login').send(ADMIN);
    const out = await request(app).post('/api/admin/auth/logout').set(bearer(body.token));
    assert.equal(out.status, 204);
    assert.equal((await request(app).get('/api/admin/stats').set(bearer(body.token))).status, 401);
  });

  it('changes the password', async () => {
    const wrong = await put('/api/admin/auth/password', { current_password: 'wrong-one', new_password: 'new-password-1' });
    assert.equal(wrong.status, 400);
    assert.equal(wrong.body.message, 'The current password is wrong');

    const short = await put('/api/admin/auth/password', { current_password: ADMIN.password, new_password: 'short' });
    assert.equal(short.status, 400);

    const ok = await put('/api/admin/auth/password', { current_password: ADMIN.password, new_password: 'new-password-1' });
    assert.equal(ok.status, 204);
    assert.equal((await request(app).post('/api/admin/auth/login').send(ADMIN)).status, 401);
    const again = await request(app).post('/api/admin/auth/login').send({ email: ADMIN.email, password: 'new-password-1' });
    assert.equal(again.status, 200);
  });
});

describe('M2 dashboard', () => {
  it('counts the platform totals', async () => {
    const res = await get('/api/admin/stats');
    assert.equal(res.status, 200);
    const payments = await store.collection('payments').find({ status: 'completed' });
    const users = (await store.collection('users').find()).filter((user) => !user.deleted_at);
    const orders = await store.collection('orders').find();
    const now = Date.now();
    const monthStart = time.startOfMonth(new Date()).getTime();
    const lastMonthStart = time.startOfMonth(new Date(), 1).getTime();
    // This month so far, and the same stretch of last month.
    const lastMonthCut = Math.min(lastMonthStart + (now - monthStart), monthStart);
    const thisMonth = (iso) => Date.parse(iso) >= monthStart;
    const lastMonth = (iso) => Date.parse(iso) >= lastMonthStart && Date.parse(iso) < monthStart;
    const lastStretch = (iso) => Date.parse(iso) >= lastMonthStart && Date.parse(iso) < lastMonthCut;
    const change = (current, previous) => (previous ? Math.round(((current - previous) / previous) * 1000) / 10 : null);
    const ordersNow = orders.filter((order) => thisMonth(order.created_at)).length;
    const revenueNow = sum(payments.filter((p) => thisMonth(p.created_at)));
    assert.deepEqual(res.body, {
      total_users: 16,
      total_orders: 24,
      total_revenue: 164900,
      active_orders: 4,
      pending_verifications: 2,
      registered_tailors: 8,
      open_disputes: 3,
      pending_withdrawals: 0,
      pending_reports: 2,
      this_month_revenue: revenueNow,
      last_month_revenue: sum(payments.filter((p) => lastMonth(p.created_at))),
      average_tailor_rating: 3.6,
      new_users: users.filter((user) => thisMonth(user.created_at)).length,
      new_tailors: users.filter((user) => user.role === 'tailor' && thisMonth(user.created_at)).length,
      new_orders: ordersNow,
      orders_change: change(ordersNow, orders.filter((order) => lastStretch(order.created_at)).length),
      revenue_change: change(revenueNow, sum(payments.filter((p) => lastStretch(p.created_at)))),
    });
  });

  it('compares a period with the same stretch of the period before', () => {
    const now = new Date('2026-12-20T10:00:00Z'); // 15:00 in Pakistan
    const iso = (range) => [range.from.toISOString(), range.to.toISOString()];
    // 1 to 20 December so far, against 1 to 20 November until the same time.
    assert.deepEqual(iso(figures.previousStretch(figures.thisMonth(now), now)), ['2026-10-31T19:00:00.000Z', '2026-11-20T10:00:00.000Z']);
    // On 31 March, February ends first.
    const march = new Date('2027-03-31T12:00:00Z');
    assert.deepEqual(iso(figures.previousStretch(figures.thisMonth(march), march)), ['2027-01-31T19:00:00.000Z', '2027-02-28T19:00:00.000Z']);
    // Today until now, against yesterday until the same time.
    const today = figures.reportRange({ range: 'today' }, now);
    assert.deepEqual(iso(figures.previousStretch(today, now)), ['2026-12-18T19:00:00.000Z', '2026-12-19T10:00:00.000Z']);
    // A past custom range, against the same number of days right before it.
    const november = figures.reportRange({ range: 'custom', from: '2026-11-01', to: '2026-11-30' }, now);
    assert.deepEqual(iso(figures.previousStretch(november, now)), ['2026-10-01T19:00:00.000Z', '2026-10-31T19:00:00.000Z']);

    assert.equal(figures.percentChange(150, 100), 50);
    assert.equal(figures.percentChange(2, 3), -33.3);
    assert.equal(figures.percentChange(0, 4), -100);
    assert.equal(figures.percentChange(5, 0), null);
  });

  it('gives six months of revenue, oldest first, ending this month', async () => {
    const res = await get('/api/admin/revenue/monthly');
    assert.equal(res.status, 200);
    assert.equal(res.body.length, 6);
    assert.equal(res.body[5].month, time.monthKey(new Date()));
    assert.equal(res.body[0].month, time.monthKey(time.startOfMonth(new Date(), 5)));
    assert.ok(res.body.every((row) => /^\d{4}-\d{2}$/.test(row.month) && Number.isFinite(row.revenue)));
    assert.equal((await get('/api/admin/revenue/monthly?months=3')).body.length, 3);
    assert.equal((await get('/api/admin/revenue/monthly?months=0')).status, 400);
  });

  it('ranks the top tailors by revenue', async () => {
    const res = await get('/api/admin/tailors/top?limit=3');
    assert.equal(res.status, 200);
    assert.equal(res.body.length, 3);
    assert.deepEqual(res.body[0], {
      id: 'T001', name: "Sana's Couture", city: 'Lahore', total_orders: 7, rating: 4.7, revenue: 64500, completion_rate: 75,
    });
    assert.ok(res.body[0].revenue >= res.body[1].revenue && res.body[1].revenue >= res.body[2].revenue);
    assert.equal((await get('/api/admin/tailors/top')).body.length, 5);
  });
});

describe('M3 and M4 customers and tailors', () => {
  it('lists customers with their orders and spending', async () => {
    const res = await get('/api/admin/users');
    assert.equal(res.status, 200);
    assert.equal(res.body.length, 8);
    assert.ok(res.body.every((row) => row.role === 'customer'));
    const ayesha = res.body.find((row) => row.id === 'C001');
    assert.equal(ayesha.total_orders, 4);
    assert.equal(ayesha.total_spent, 27500);
    assert.equal(ayesha.password_hash, undefined);
    const dates = res.body.map((row) => Date.parse(row.created_at));
    assert.deepEqual(dates, [...dates].sort((a, b) => b - a));
  });

  it('filters by status and refuses unknown values', async () => {
    const suspended = await get('/api/admin/users?status=suspended');
    assert.deepEqual(suspended.body.map((row) => row.id), ['C004']);
    assert.equal((await get('/api/admin/users?status=gone')).status, 400);
    assert.equal((await get('/api/admin/users?role=admin')).status, 400);
  });

  it('suspends a customer, who can then no longer use the app', async () => {
    const res = await put('/api/admin/users/C001/status', { status: 'suspended' });
    assert.equal(res.status, 200);
    assert.equal(res.body.status, 'suspended');
    assert.equal(res.body.total_spent, 27500);
    const blocked = await request(app).get('/api/verifications/me').set(bearer(tokenFor('C001')));
    assert.equal(blocked.status, 403);
    assert.equal((await put('/api/admin/users/C001/status', { status: 'active' })).body.status, 'active');
  });

  it('checks the status body and the account', async () => {
    assert.equal((await put('/api/admin/users/C001/status', { status: 'paused' })).status, 400);
    assert.equal((await put('/api/admin/users/C999/status', { status: 'active' })).status, 404);
    assert.equal((await put('/api/admin/users/T001/status', { status: 'active' })).status, 404);
  });

  it('deletes a customer but keeps their orders', async () => {
    assert.equal((await del('/api/admin/users/C002')).status, 204);
    const customers = await get('/api/admin/users');
    assert.ok(!customers.body.some((row) => row.id === 'C002'));
    assert.equal((await del('/api/admin/users/C002')).status, 404);
    const orders = await get('/api/admin/orders');
    assert.equal(orders.body.find((row) => row.id === 'ORD-1003').customer_name, 'Sara Ahmed');
    assert.equal((await get('/api/admin/stats')).body.total_users, 15);
  });

  it('lists tailors with shop names, ratings and revenue', async () => {
    const res = await get('/api/admin/tailors');
    assert.equal(res.status, 200);
    assert.equal(res.body.length, 8);
    const sana = res.body.find((row) => row.id === 'T001');
    assert.equal(sana.name, "Sana's Couture");
    assert.equal(sana.rating, 4.7);
    assert.equal(sana.revenue, 64500);
    assert.equal(sana.is_verified, true);
    assert.deepEqual((await get('/api/admin/tailors?status=suspended')).body.map((row) => row.id), ['T006']);
    const updated = await put('/api/admin/tailors/T006/status', { status: 'active' });
    assert.equal(updated.body.status, 'active');
    assert.equal((await del('/api/admin/tailors/T008')).status, 204);
    assert.equal((await get('/api/admin/tailors')).body.length, 7);
  });

  it('has no rider accounts any more', async () => {
    assert.equal((await get('/api/admin/riders')).status, 404);
    assert.equal((await get('/api/admin/users?role=rider')).status, 400);
  });
});

describe('M7 orders', () => {
  it('lists every order newest first, with names and the city', async () => {
    const res = await get('/api/admin/orders');
    assert.equal(res.status, 200);
    assert.equal(res.body.length, 24);
    const first = res.body[0];
    assert.equal(first.id, 'ORD-1003');
    assert.equal(first.customer_name, 'Sara Ahmed');
    assert.equal(first.tailor_name, "Sana's Couture");
    assert.equal(first.city, 'Karachi');
    for (const key of ['customer_id', 'tailor_id', 'garment_type', 'amount', 'status', 'created_at', 'measurements']) {
      assert.ok(key in first, `missing ${key}`);
    }
    for (const key of ['updated_at', 'accepted_at', 'started_at', 'checked_at', 'ready_at', 'delivered_at', 'completed_at']) {
      assert.ok(res.body.every((row) => key in row), `missing ${key}`);
    }
    assert.equal(first.accepted_at, null, 'a pending order has no accepted time');
  });

  it('gives the times of the steps an order went through', async () => {
    await store.collection('orders').updateById('ORD-1008', {
      accepted_at: '2026-12-01T10:00:00.000Z',
      delivery_schedule: { status: 'pending_reply', requested_at: '2026-12-05T10:00:00.000Z' },
    });
    const row = (await get('/api/admin/orders')).body.find((order) => order.id === 'ORD-1008');
    assert.equal(row.accepted_at, '2026-12-01T10:00:00.000Z');
    assert.equal(row.ready_at, '2026-12-05T10:00:00.000Z');
  });

  it('filters by status and limits', async () => {
    const pending = await get('/api/admin/orders?status=pending');
    assert.deepEqual(pending.body.map((row) => row.id), ['ORD-1003', 'ORD-1010']);
    assert.equal((await get('/api/admin/orders?limit=5')).body.length, 5);
    assert.equal((await get('/api/admin/orders?status=done')).status, 400);
    assert.equal((await get('/api/admin/orders?limit=-1')).status, 400);
  });

  it('cancels an open order and tells both sides', async () => {
    const res = await put('/api/admin/orders/ORD-1008/cancel');
    assert.equal(res.status, 200);
    assert.equal(res.body.status, 'cancelled');
    const customerNote = await store.collection('notifications').find({ user_id: 'C007', type: 'order' });
    const tailorNote = await store.collection('notifications').find({ user_id: 'T001', type: 'order' });
    assert.equal(customerNote.length, 1);
    assert.equal(tailorNote.length, 1);
    assert.match(customerNote[0].body, /ORD-1008/);
  });

  it('refunds a paid order in full when it cancels it, and only that order', async () => {
    const payments = store.collection('payments');
    const paid = await payments.find({ order_id: 'ORD-1001', status: 'completed' });
    const others = (await payments.find({ status: 'completed' })).length - paid.length;
    assert.ok(paid.length);

    assert.equal((await put('/api/admin/orders/ORD-1001/cancel')).status, 200);

    assert.equal((await payments.find({ order_id: 'ORD-1001', status: 'completed' })).length, 0);
    assert.equal((await payments.find({ status: 'completed' })).length, others);
    const order = await store.collection('orders').findById('ORD-1001');
    assert.equal(order.status, 'cancelled');
    assert.equal(order.payment_status, 'refunded');
    const note = async (userId) =>
      (await store.collection('notifications').find({ user_id: userId, order_id: 'ORD-1001', title: 'Order cancelled' }))[0].body;
    assert.ok((await note(order.customer_id)).includes(`Rs ${sum(paid)} is refunded in full`));
    assert.match(await note(order.tailor_id), /payment is refunded in full/);
  });

  it('says nothing about a refund when nothing was paid', async () => {
    const payments = store.collection('payments');
    assert.equal((await payments.find({ order_id: 'ORD-1010', status: 'completed' })).length, 0);
    assert.equal((await put('/api/admin/orders/ORD-1010/cancel')).status, 200);
    const notes = await store.collection('notifications').find({ order_id: 'ORD-1010', title: 'Order cancelled' });
    assert.equal(notes.length, 2);
    for (const note of notes) assert.doesNotMatch(note.body, /refund/);
  });

  it('refuses to cancel a finished order', async () => {
    const res = await put('/api/admin/orders/ORD-1002/cancel');
    assert.equal(res.status, 409);
    assert.equal((await put('/api/admin/orders/ORD-9999/cancel')).status, 404);
  });
});

describe('M8 payments', () => {
  it('lists payments with names and filters them', async () => {
    const res = await get('/api/admin/payments');
    assert.equal(res.status, 200);
    assert.equal(res.body.length, 24);
    const row = res.body.find((payment) => payment.order_id === 'ORD-1001');
    assert.equal(row.transaction_id, 'TXN-8001');
    assert.equal(row.customer_name, 'Ayesha Khan');
    assert.equal(row.tailor_name, "Sana's Couture");
    const refunded = await get('/api/admin/payments?status=refunded');
    assert.deepEqual(refunded.body.map((payment) => payment.order_id), ['ORD-1016']);
    const jazz = await get('/api/admin/payments?method=jazzCash&status=completed');
    assert.ok(jazz.body.length > 0 && jazz.body.every((p) => p.method === 'jazzCash' && p.status === 'completed'));
    assert.equal((await get('/api/admin/payments?method=cash')).status, 400);
  });

  it('sums the payments', async () => {
    const res = await get('/api/admin/payments/summary');
    assert.equal(res.status, 200);
    assert.equal(res.body.total_revenue, 164900);
    assert.equal(res.body.pending, 11400);
    assert.equal(res.body.refunded, 1500);
    const stats = (await get('/api/admin/stats')).body;
    assert.equal(res.body.this_month, stats.this_month_revenue);
    assert.equal(res.body.this_month_change, stats.revenue_change);
  });
});

describe('M10 reports', () => {
  it('reports this month by default', async () => {
    const res = await get('/api/admin/reports');
    assert.equal(res.status, 200);
    assert.equal(res.body.range, 'thisMonth');
    assert.equal(res.body.from, time.startOfMonth(new Date()).toISOString());
    assert.equal(res.body.monthly_revenue.length, 6);
    assert.equal(res.body.stats.total_users, 16);
    const counts = Object.values(res.body.order_status_distribution);
    assert.equal(Object.keys(res.body.order_status_distribution).length, 9);
    assert.equal(counts.reduce((a, b) => a + b, 0), res.body.stats.total_orders);
  });

  it('takes a custom range', async () => {
    const res = await get('/api/admin/reports?range=custom&from=2000-01-01&to=2100-12-31');
    assert.equal(res.status, 200);
    assert.equal(res.body.stats.total_orders, 24);
    assert.equal(res.body.stats.total_revenue, 164900);
    assert.equal(res.body.order_status_distribution.completed, 14);
    assert.deepEqual(res.body.revenue_by_category.map((row) => row.category), ['Bridal', 'Eastern', 'Western', 'Casual']);
    assert.equal(res.body.revenue_by_category.reduce((total, row) => total + row.amount, 0), 164900);
    // The period figures cover the range. Nothing came before it to compare with.
    assert.equal(res.body.stats.new_users, 16);
    assert.equal(res.body.stats.new_tailors, 8);
    assert.equal(res.body.stats.new_orders, 24);
    assert.equal(res.body.stats.orders_change, null);
    assert.equal(res.body.stats.revenue_change, null);
  });

  it('checks the range', async () => {
    assert.equal((await get('/api/admin/reports?range=yesterday')).status, 400);
    assert.equal((await get('/api/admin/reports?range=custom&from=2026-01-01')).status, 400);
    assert.equal((await get('/api/admin/reports?range=custom&from=2026-02-01&to=2026-01-01')).status, 400);
    assert.equal((await get('/api/admin/reports?range=today')).status, 200);
    assert.equal((await get('/api/admin/reports?range=thisWeek')).status, 200);
  });
});

describe('M11 designs and reviews', () => {
  it('lists designs with the tailor name', async () => {
    const res = await get('/api/admin/content/designs');
    assert.equal(res.status, 200);
    assert.equal(res.body.length, 9);
    const flagged = res.body.find((row) => row.id === 'PF007');
    assert.deepEqual(
      { creator_name: flagged.creator_name, title: flagged.title, type: flagged.type, status: flagged.status },
      { creator_name: 'Raza Tailoring Works', title: "Men's Casual Wear", type: 'design', status: 'flagged' },
    );
  });

  it('deletes a design and closes its reports', async () => {
    assert.equal((await del('/api/admin/content/designs/PF007')).status, 204);
    assert.equal((await del('/api/admin/content/designs/PF007')).status, 404);
    const report = await store.collection('content_reports').findById('CR001');
    assert.equal(report.status, 'resolved');
    assert.equal(report.action, 'remove');
  });

  it('lists reviews and deletes one, updating the tailor rating', async () => {
    const res = await get('/api/admin/content/reviews');
    assert.equal(res.status, 200);
    assert.equal(res.body.length, 10);
    const review = res.body.find((row) => row.id === 'REV007');
    assert.equal(review.customer_name, 'Zara Sheikh');
    assert.equal(review.tailor_name, 'Raza Tailoring Works');
    assert.equal(review.rating, 1);

    assert.equal((await del('/api/admin/content/reviews/REV007')).status, 204);
    const raza = await store.collection('users').findById('T006');
    assert.equal(raza.rating, 0);
    assert.equal(raza.review_count, 0);
    assert.equal((await del('/api/admin/content/reviews/REV007')).status, 404);
  });
});

describe('M12 settings', () => {
  it('reads the settings', async () => {
    const res = await get('/api/admin/settings');
    assert.equal(res.status, 200);
    assert.equal(res.body.commission_rate, 8.5);
    assert.deepEqual(res.body.categories, ['Bridal', 'Eastern', 'Western', 'Casual', 'Children']);
    assert.equal(res.body.id, undefined);
  });

  it('changes only the fields sent', async () => {
    const res = await put('/api/admin/settings', { commission_rate: 10, notify_payment: true, session_timeout: 60 });
    assert.equal(res.status, 200);
    assert.equal(res.body.commission_rate, 10);
    assert.equal(res.body.notify_payment, true);
    assert.equal(res.body.session_timeout, 60);
    assert.equal(res.body.notify_new_order, true);
  });

  it('checks every field', async () => {
    for (const body of [
      { commission_rate: 21 },
      { commission_rate: 2.3 },
      { commission_rate: '10' },
      { session_timeout: 45 },
      { notify_dispute: 'yes' },
      { colour: 'red' },
      { categories: ['Bridal'] },
    ]) {
      const res = await put('/api/admin/settings', body);
      assert.equal(res.status, 400, JSON.stringify(body));
    }
  });

  it('adds and removes categories', async () => {
    const added = await request(app).post('/api/admin/settings/categories').set(asAdmin()).send({ name: ' Kids Wear ' });
    assert.equal(added.status, 201);
    assert.deepEqual(added.body, ['Bridal', 'Eastern', 'Western', 'Casual', 'Children', 'Kids Wear']);

    const duplicate = await request(app).post('/api/admin/settings/categories').set(asAdmin()).send({ name: 'bridal' });
    assert.equal(duplicate.status, 409);
    const empty = await request(app).post('/api/admin/settings/categories').set(asAdmin()).send({ name: '  ' });
    assert.equal(empty.status, 400);

    assert.equal((await del('/api/admin/settings/categories/Kids%20Wear')).status, 204);
    assert.equal((await del('/api/admin/settings/categories/children')).status, 204);
    assert.equal((await del('/api/admin/settings/categories/Children')).status, 404);
    assert.deepEqual((await get('/api/admin/settings')).body.categories, ['Bridal', 'Eastern', 'Western', 'Casual']);
  });
});

describe('M1 two-factor sign-in', () => {
  // The code an authenticator app shows `steps` steps of 30 seconds from now.
  const codeFor = (secret, steps = 0) => totp.codeAt(secret, totp.stepAt(Date.now()) + steps);

  async function turnOn() {
    const setup = await post('/api/admin/auth/2fa/setup');
    assert.equal(setup.status, 200);
    const enabled = await post('/api/admin/auth/2fa/enable', { code: codeFor(setup.body.secret) });
    assert.equal(enabled.status, 200);
    return setup.body.secret;
  }

  it('starts with a secret, a link and a QR code', async () => {
    const res = await post('/api/admin/auth/2fa/setup');
    assert.equal(res.status, 200);
    assert.match(res.body.secret, /^[A-Z2-7]{32}$/);
    assert.match(res.body.otpauth_url, /^otpauth:\/\/totp\/SewSmart%20Admin%3Aadmin%40sewsmart\.com\?secret=[A-Z2-7]{32}&issuer=SewSmart%20Admin/);
    assert.match(res.body.qr_code, /^data:image\/gif;base64,/);
    // Nothing changes until a code arrives.
    assert.equal((await get('/api/admin/settings')).body.two_fa_enabled, false);
    assert.equal((await login(ADMIN)).body.token !== undefined, true);
  });

  it('turns on only with a right code', async () => {
    assert.equal((await post('/api/admin/auth/2fa/enable', { code: '123456' })).status, 409, 'setup comes first');
    const { body } = await post('/api/admin/auth/2fa/setup');
    const wrong = await post('/api/admin/auth/2fa/enable', { code: codeFor(body.secret, 5) });
    assert.equal(wrong.status, 400);
    assert.match(wrong.body.message, /wrong or has expired/);
    const right = await post('/api/admin/auth/2fa/enable', { code: codeFor(body.secret) });
    assert.deepEqual(right.body, { two_fa_enabled: true });
    assert.equal((await get('/api/admin/settings')).body.two_fa_enabled, true);
    assert.equal((await post('/api/admin/auth/2fa/setup')).status, 409);
  });

  it('asks for the code after the password, and takes each code once', async () => {
    const secret = await turnOn();
    const first = await login(ADMIN);
    assert.equal(first.status, 200);
    assert.deepEqual(first.body, { two_factor_required: true });

    assert.equal((await login({ ...ADMIN, password: 'wrong-pass' })).status, 401, 'the password is still checked first');
    assert.equal((await login({ ...ADMIN, code: '000000' })).status, 401);
    // The code used to turn it on was spent, so the next one signs in.
    const next = codeFor(secret, 1);
    const signedIn = await login({ ...ADMIN, code: next });
    assert.equal(signedIn.status, 200);
    assert.ok(signedIn.body.token);
    assert.equal((await login({ ...ADMIN, code: next })).status, 401, 'a used code is refused');
  });

  it('locks the codes for a while after five wrong ones', async () => {
    const secret = await turnOn();
    for (let i = 0; i < 5; i += 1) assert.equal((await login({ ...ADMIN, code: '000000' })).status, 401);
    const locked = await login({ ...ADMIN, code: codeFor(secret, 1) });
    assert.equal(locked.status, 429);
    assert.match(locked.body.message, /Too many wrong codes/);
  });

  it('turns off with the password, and settings cannot turn it off', async () => {
    await turnOn();
    const viaSettings = await put('/api/admin/settings', { two_fa_enabled: false, notify_payment: true });
    assert.equal(viaSettings.status, 200);
    assert.equal(viaSettings.body.two_fa_enabled, true);
    assert.equal(viaSettings.body.notify_payment, true);

    assert.equal((await post('/api/admin/auth/2fa/disable', { password: 'wrong-pass' })).status, 400);
    const off = await post('/api/admin/auth/2fa/disable', { password: ADMIN.password });
    assert.deepEqual(off.body, { two_fa_enabled: false });
    assert.ok((await login(ADMIN)).body.token);
  });
});

describe('M13 payouts', () => {
  const asTailor = bearer(tokenFor('T001'));
  const requestWithdrawal = (amount) => request(app).post('/api/withdrawals').set(asTailor).send({ amount });

  it('lists withdrawals with the tailor and the payout account', async () => {
    const res = await get('/api/admin/withdrawals');
    assert.equal(res.status, 200);
    assert.deepEqual(res.body.map((row) => [row.id, row.status]), [['WD002', 'paid'], ['WD001', 'paid']]);
    assert.equal(res.body[0].tailor_name, "Sana's Couture");
    assert.equal(res.body[0].account.bank_name, 'HBL');
    assert.equal((await get('/api/admin/withdrawals?status=pending')).body.length, 0);
    assert.equal((await get('/api/admin/withdrawals?status=sent')).status, 400);
    assert.equal((await request(app).get('/api/admin/withdrawals').set(asTailor)).status, 403);
  });

  it('pays a pending withdrawal and tells the tailor', async () => {
    const { body: asked } = await requestWithdrawal(4200);
    assert.equal((await get('/api/admin/stats')).body.pending_withdrawals, 1);
    const pending = await get('/api/admin/withdrawals?status=pending');
    assert.deepEqual(pending.body.map((row) => [row.id, row.amount]), [[asked.id, 4200]]);

    const paid = await put(`/api/admin/withdrawals/${asked.id}/pay`);
    assert.equal(paid.status, 200);
    assert.equal(paid.body.status, 'paid');
    assert.ok(paid.body.paid_at);
    const mine = (await request(app).get('/api/withdrawals').set(asTailor)).body.find((row) => row.id === asked.id);
    assert.equal(mine.status, 'paid');
    const [note] = await store.collection('notifications').find({ user_id: 'T001', title: 'Withdrawal paid' });
    assert.equal(note.body, 'Rs 4,200 was sent to your bank account 0123-4567890.');
    assert.equal((await put(`/api/admin/withdrawals/${asked.id}/pay`)).status, 409);
    assert.equal((await put('/api/admin/withdrawals/WD999/pay')).status, 404);
  });

  it('marks a withdrawal failed and gives the money back to the balance', async () => {
    const before = (await request(app).get('/api/tailors/T001/earnings').set(asTailor)).body.available;
    const { body: asked } = await requestWithdrawal(1000);
    const failed = await put(`/api/admin/withdrawals/${asked.id}/fail`, { reason: 'The account number is wrong.' });
    assert.equal(failed.status, 200);
    assert.equal(failed.body.status, 'failed');
    assert.equal(failed.body.failure_reason, 'The account number is wrong.');
    const after = (await request(app).get('/api/tailors/T001/earnings').set(asTailor)).body;
    assert.equal(after.available, before);
    assert.equal(after.requested, 0);
    const [note] = await store.collection('notifications').find({ user_id: 'T001', title: 'Withdrawal failed' });
    assert.equal(note.body, 'The account number is wrong. Rs 1,000 is back in your available balance, so you can withdraw it again.');
    // The tailor's own list shows why.
    const mine = (await request(app).get('/api/withdrawals').set(asTailor)).body.find((row) => row.id === asked.id);
    assert.equal(mine.status, 'failed');
    assert.equal(mine.failure_reason, 'The account number is wrong.');
    assert.ok(mine.failed_at);
    assert.equal((await put(`/api/admin/withdrawals/${asked.id}/fail`)).status, 409);
  });

  it('gives a general reason when none is sent', async () => {
    const { body: asked } = await requestWithdrawal(800);
    const failed = await put(`/api/admin/withdrawals/${asked.id}/fail`);
    assert.equal(failed.body.failure_reason, 'The payout could not be sent to your payout account');
  });
});

describe('M14 notification bell', () => {
  const bell = async () => (await get('/api/admin/notifications')).body;
  const types = (body) => body.items.map((item) => item.type);

  it('shows what waits for the admin, as the settings allow', async () => {
    const startOfToday = time.startOfDay(new Date()).getTime();
    const newToday = (await store.collection('orders').find()).filter((o) => Date.parse(o.created_at) >= startOfToday).length;
    const body = await bell();
    const expected = { verifications: 2, disputes: 3, content_reports: 2 };
    if (newToday) expected.new_orders = newToday;
    for (const [type, count] of Object.entries(expected)) {
      assert.equal(body.items.find((item) => item.type === type)?.count, count, type);
    }
    // Payments and live streams are switched off in the demo settings.
    assert.ok(!types(body).includes('payments'));
    assert.ok(!types(body).includes('live_streams'));
    assert.ok(body.items.every((item) => item.count > 0));
    assert.equal(body.total, body.items.reduce((total, item) => total + item.count, 0));
  });

  it('follows the notification settings', async () => {
    await put('/api/admin/settings', { notify_dispute: false, notify_new_verification: false, notify_marketing: true });
    const body = await bell();
    assert.ok(!types(body).includes('disputes'));
    assert.ok(!types(body).includes('verifications'));
    assert.equal(body.items.find((item) => item.type === 'live_streams').count, 2);
  });

  it('always shows withdrawals to pay, with their total', async () => {
    await request(app).post('/api/withdrawals').set(bearer(tokenFor('T001'))).send({ amount: 600 });
    const item = (await bell()).items.find((entry) => entry.type === 'withdrawals');
    assert.deepEqual(item, { type: 'withdrawals', count: 1, amount: 600 });
  });

  it('counts the payments of today when that setting is on', async () => {
    await put('/api/admin/settings', { notify_payment: true });
    await store.collection('payments').insert({
      id: 'PAY900', order_id: 'ORD-1003', customer_id: 'C002', tailor_id: 'T001', amount: 2500,
      method: 'jazzCash', status: 'completed', created_at: new Date().toISOString(),
    });
    const item = (await bell()).items.find((entry) => entry.type === 'payments');
    assert.ok(item.count >= 1);
    assert.ok(item.amount >= 2500);
  });
});

describe('M15 coupons', () => {
  const validate = (code, amount = 3000, tailorId = 'T001') => request(app)
    .post('/api/coupons/validate').set(bearer(tokenFor('C001'))).send({ code, amount, tailor_id: tailorId });

  it('lists the coupons with their status and use', async () => {
    const res = await get('/api/admin/coupons');
    assert.equal(res.status, 200);
    assert.deepEqual(res.body.map((row) => row.code), ['EID20', 'SANA15', 'SUMMER25', 'WELCOME10']);
    const sana = res.body.find((row) => row.code === 'SANA15');
    assert.equal(sana.tailor_name, "Sana's Couture");
    assert.equal(sana.status, 'active');
    assert.equal(res.body.find((row) => row.code === 'SUMMER25').status, 'expired');
    const used = (await store.collection('orders').find({ coupon_code: 'EID20' })).length;
    assert.equal(res.body.find((row) => row.code === 'EID20').times_used, used);
  });

  it('creates a coupon that the app then accepts', async () => {
    const res = await post('/api/admin/coupons', { code: ' winter30 ', percent: 30, min_amount: 2500, expires_on: '2100-01-31' });
    assert.equal(res.status, 201);
    assert.equal(res.body.code, 'WINTER30');
    assert.equal(res.body.status, 'active');
    assert.equal(res.body.tailor_id, null);
    assert.equal(res.body.expires_at, new Date(time.parseLocalDate('2100-01-31').getTime() + time.DAY_MS).toISOString());
    assert.equal((await get('/api/admin/coupons')).body[0].code, 'WINTER30', 'newest first');

    const applied = await validate('WINTER30', 3000);
    assert.equal(applied.body.valid, true);
    assert.equal(applied.body.discount_amount, 900);
    assert.equal((await validate('WINTER30', 2000)).body.valid, false, 'below the smallest order');
    assert.equal((await post('/api/admin/coupons', { code: 'WINTER30', percent: 5 })).status, 409);
  });

  it('limits a coupon to one tailor', async () => {
    const res = await post('/api/admin/coupons', { code: 'RAZA10', percent: 10, tailor_id: 'T006' });
    assert.equal(res.body.tailor_name, 'Raza Tailoring Works');
    assert.equal((await validate('RAZA10', 3000, 'T001')).body.message, 'This coupon is for another tailor');
    assert.equal((await post('/api/admin/coupons', { code: 'NOPE10', percent: 10, tailor_id: 'C001' })).status, 400);
  });

  it('checks the fields', async () => {
    for (const body of [
      { percent: 10 },
      { code: 'AB', percent: 10 },
      { code: 'HAS SPACE', percent: 10 },
      { code: 'OK10' },
      { code: 'OK10', percent: 0 },
      { code: 'OK10', percent: 95 },
      { code: 'OK10', percent: 12.5 },
      { code: 'OK10', percent: 10, min_amount: -1 },
      { code: 'OK10', percent: 10, expires_on: '31-01-2100' },
      { code: 'OK10', percent: 10, expires_on: '2001-01-01' },
    ]) {
      assert.equal((await post('/api/admin/coupons', body)).status, 400, JSON.stringify(body));
    }
  });

  it('turns a coupon off and on, and deletes it', async () => {
    const off = await put('/api/admin/coupons/welcome10', { active: false });
    assert.equal(off.status, 200);
    assert.equal(off.body.status, 'inactive');
    assert.equal((await validate('WELCOME10')).body.message, 'Invalid coupon code');
    assert.equal((await put('/api/admin/coupons/WELCOME10', { active: true })).body.status, 'active');
    assert.equal((await validate('WELCOME10')).body.valid, true);
    assert.equal((await put('/api/admin/coupons/WELCOME10', { active: 'no' })).status, 400);

    assert.equal((await del('/api/admin/coupons/WELCOME10')).status, 204);
    assert.equal((await del('/api/admin/coupons/WELCOME10')).status, 404);
    assert.equal((await validate('WELCOME10')).body.valid, false);
  });
});
