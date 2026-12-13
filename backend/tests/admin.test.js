'use strict';

// Admin panel API, docs/API.md section 4 (issue #24).

const { describe, it, beforeEach } = require('node:test');
const assert = require('node:assert/strict');

const { request, store, createApp, freshData, tokenFor, bearer, ADMIN } = require('./helpers');
const time = require('../src/common/time');

const app = createApp();
const asAdmin = () => bearer(tokenFor('AD001'));
const get = (path) => request(app).get(path).set(asAdmin());
const put = (path, body) => request(app).put(path).set(asAdmin()).send(body);
const del = (path) => request(app).delete(path).set(asAdmin());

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
    const monthStart = time.startOfMonth(new Date()).getTime();
    const lastMonthStart = time.startOfMonth(new Date(), 1).getTime();
    assert.deepEqual(res.body, {
      total_users: 21,
      total_orders: 24,
      total_revenue: 164900,
      active_orders: 4,
      pending_verifications: 4,
      registered_tailors: 8,
      active_riders: 4,
      open_disputes: 3,
      this_month_revenue: sum(payments.filter((p) => Date.parse(p.created_at) >= monthStart)),
      last_month_revenue: sum(payments.filter((p) => {
        const at = Date.parse(p.created_at);
        return at >= lastMonthStart && at < monthStart;
      })),
      average_tailor_rating: 3.6,
    });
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

describe('M3 to M5 customers, tailors and riders', () => {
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
    assert.equal((await get('/api/admin/stats')).body.total_users, 20);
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

  it('lists riders with their tailor and deliveries', async () => {
    const res = await get('/api/admin/riders');
    assert.equal(res.status, 200);
    assert.equal(res.body.length, 5);
    const kamran = res.body.find((row) => row.id === 'R004');
    assert.equal(kamran.assigned_tailor_name, 'Mehak Boutique');
    assert.equal(kamran.total_deliveries, 3);
    assert.equal(kamran.status, 'suspended');
    assert.equal((await put('/api/admin/riders/R004/status', { status: 'active' })).body.status, 'active');
    assert.equal((await del('/api/admin/riders/R005')).status, 204);
    assert.equal((await del('/api/admin/riders/T001')).status, 404);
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
    assert.equal(res.body.this_month, (await get('/api/admin/stats')).body.this_month_revenue);
  });
});

describe('M10 reports', () => {
  it('reports this month by default', async () => {
    const res = await get('/api/admin/reports');
    assert.equal(res.status, 200);
    assert.equal(res.body.range, 'thisMonth');
    assert.equal(res.body.from, time.startOfMonth(new Date()).toISOString());
    assert.equal(res.body.monthly_revenue.length, 6);
    assert.equal(res.body.stats.total_users, 21);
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
