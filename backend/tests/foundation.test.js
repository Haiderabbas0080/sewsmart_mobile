'use strict';

const { describe, it, beforeEach } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const jwt = require('jsonwebtoken');
const { Router } = require('express');

const {
  request, config, store, createApp, freshData, tokenFor, bearer, FILES,
} = require('./helpers');
const { nextId } = require('../src/common/ids');
const { seedModules } = require('../src/db/seed');
const { requireAuth, requireRole, requireAdmin, revokeToken } = require('../src/middleware/auth');
const { createUpload, checkFiles, fileUrl } = require('../src/middleware/upload');
const { badRequest } = require('../src/common/errors');
const validate = require('../src/common/validate');
const time = require('../src/common/time');
const { displayName, shortName } = require('../src/common/people');

// Routes that exist only in these tests, to try the shared middleware.
const testRouter = Router();
testRouter.get('/test/signed-in', requireAuth, (req, res) => res.json(req.user));
testRouter.get('/test/tailors-only', requireRole('tailor'), (req, res) => res.json({ ok: true }));
testRouter.get('/test/admins-only', requireAdmin, (req, res) => res.json({ ok: true }));
testRouter.post('/test/sign-out', requireAuth, async (req, res) => {
  await revokeToken(req);
  res.status(204).end();
});
testRouter.post('/test/fail', () => {
  throw badRequest('Name is required');
});
testRouter.post('/test/crash', () => {
  throw new Error('boom');
});
const imageUpload = createUpload({ folder: 'test-images' });
testRouter.post('/test/upload', imageUpload.single('image'), checkFiles, (req, res) => {
  if (!req.file) throw badRequest('image is required');
  res.status(201).json({ url: fileUrl(req, req.file) });
});
const documentUpload = createUpload({ folder: 'test-documents', allow: 'documents' });
testRouter.post('/test/document', documentUpload.single('file'), checkFiles, (req, res) => {
  res.status(201).json({ url: fileUrl(req, req.file) });
});
testRouter.post('/test/upload-then-fail', imageUpload.single('image'), checkFiles, () => {
  throw badRequest('Something else was wrong');
});

const app = createApp({ extraRouters: [testRouter] });

const filesIn = (folder) => {
  const dir = path.join(config.uploadDir, folder);
  return fs.existsSync(dir) ? fs.readdirSync(dir) : [];
};

beforeEach(async () => {
  await freshData();
});

describe('basics', () => {
  it('answers GET /api/health', async () => {
    const res = await request(app).get('/api/health');
    assert.equal(res.status, 200);
    assert.equal(res.body.status, 'ok');
    assert.equal(res.body.version, require('../package.json').version);
    // The tests keep the data in memory.
    assert.equal(res.body.database, 'memory');
    assert.equal(res.body.database_name, null);
    assert.ok(Date.parse(res.body.started_at) <= Date.parse(res.body.time));
  });

  it('sends 404 with a message for an unknown route', async () => {
    const res = await request(app).get('/api/nothing-here');
    assert.equal(res.status, 404);
    assert.match(res.body.message, /No route for GET \/api\/nothing-here/);
  });

  it('sends 400 for a body that is not JSON', async () => {
    const res = await request(app)
      .post('/api/test/fail')
      .set('Content-Type', 'application/json')
      .send('{"name": ');
    assert.equal(res.status, 400);
    assert.equal(res.body.message, 'The request body is not valid JSON');
  });

  it('turns a thrown HttpError into its status and message', async () => {
    const res = await request(app).post('/api/test/fail');
    assert.equal(res.status, 400);
    assert.deepEqual(res.body, { message: 'Name is required' });
  });

  it('hides the details of an unexpected error', async (t) => {
    t.mock.method(console, 'error', () => {});
    const res = await request(app).post('/api/test/crash');
    assert.equal(res.status, 500);
    assert.deepEqual(res.body, { message: 'Something went wrong on the server' });
  });

  it('allows calls from a browser on another origin', async () => {
    const res = await request(app).get('/api/health').set('Origin', 'http://localhost:8080');
    assert.equal(res.headers['access-control-allow-origin'], 'http://localhost:8080');
  });
});

describe('store', () => {
  it('returns copies, so changing a result changes nothing stored', async () => {
    const users = store.collection('users');
    const user = await users.findById('C001');
    user.name = 'Changed';
    assert.equal((await users.findById('C001')).name, 'Ayesha Khan');
  });

  it('ignores filter fields that are undefined', async () => {
    const users = store.collection('users');
    const all = await users.find({ role: 'tailor', status: undefined });
    const active = await users.find({ role: 'tailor', status: 'active' });
    assert.equal(all.length, 8);
    assert.equal(active.length, 7);
  });

  it('updates, counts and deletes', async () => {
    const orders = store.collection('orders');
    const updated = await orders.updateById('ORD-1003', { status: 'accepted', id: 'other' });
    assert.equal(updated.status, 'accepted');
    assert.equal(updated.id, 'ORD-1003');
    assert.equal(await orders.updateById('ORD-0000', { status: 'accepted' }), null);
    assert.equal(await orders.count({ customer_id: 'C001' }), 4);
    assert.equal(await orders.deleteMany((order) => order.customer_id === 'C001'), 4);
    assert.equal(await orders.count(), 20);
  });

  it('refuses a duplicate id', async () => {
    await assert.rejects(store.collection('users').insert({ id: 'C001' }), /already used/);
  });
});

describe('demo data', () => {
  it('loads every collection', async () => {
    assert.equal(await store.collection('admins').count(), 1);
    assert.equal(await store.collection('users').count({ role: 'customer' }), 8);
    assert.equal(await store.collection('users').count({ role: 'tailor' }), 8);
    assert.equal(await store.collection('users').count({ role: 'rider' }), 0);
    assert.equal(await store.collection('orders').count(), 24);
    assert.equal(await store.collection('payments').count(), 24);
    assert.equal(await store.collection('verifications').count({ status: 'pending' }), 2);
    assert.equal(await store.collection('disputes').count({ status: 'open' }), 3);
    assert.equal((await store.collection('settings').findById('platform')).commission_rate, 8.5);
  });

  it('works out tailor ratings from the reviews', async () => {
    const tailor = await store.collection('users').findById('T001');
    assert.equal(tailor.rating, 4.7);
    assert.equal(tailor.review_count, 3);
  });

  it('keeps every order and payment in the past', async () => {
    const now = Date.now();
    for (const name of ['orders', 'payments', 'reviews', 'disputes']) {
      for (const doc of await store.collection(name).find()) {
        assert.ok(Date.parse(doc.created_at) <= now, `${name} ${doc.id} is in the future`);
      }
    }
  });

  it('stores hashed passwords only', async () => {
    const user = await store.collection('users').findById('C001');
    assert.match(user.password_hash, /^\$2[aby]\$/);
    assert.equal(user.password, undefined);
  });

  it('runs the seed file of each module, in name order', async () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'sewsmart-modules-'));
    const addModule = (name, seedCode) => {
      fs.mkdirSync(path.join(dir, name));
      if (seedCode) fs.writeFileSync(path.join(dir, name, 'seed.js'), seedCode);
    };
    addModule('b-second', `module.exports = async ({ store }) => {
      const rows = store.collection('module_seed_test');
      await rows.insert({ id: 'S2', position: (await rows.count()) + 1 });
    };`);
    addModule('a-first', `module.exports = async ({ store, at, usersById, ordersById }) => {
      await store.collection('module_seed_test').insert({
        id: 'S1', customer: usersById.get('C001').name, amount: ordersById.get('ORD-1001').amount, created_at: at(1),
      });
    };`);
    addModule('c-without-seed');
    try {
      const [users, orders] = await Promise.all([store.collection('users').find(), store.collection('orders').find()]);
      await seedModules({
        at: (days) => time.daysAgo(days),
        now: new Date(),
        usersById: new Map(users.map((user) => [user.id, user])),
        ordersById: new Map(orders.map((order) => [order.id, order])),
      }, dir);
      const first = await store.collection('module_seed_test').findById('S1');
      assert.equal(first.customer, 'Ayesha Khan');
      assert.equal(first.amount, (await store.collection('orders').findById('ORD-1001')).amount);
      assert.equal((await store.collection('module_seed_test').findById('S2')).position, 2);
    } finally {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  });

  it('refuses a module seed file that exports no function', async () => {
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'sewsmart-modules-'));
    fs.mkdirSync(path.join(dir, 'broken'));
    fs.writeFileSync(path.join(dir, 'broken', 'seed.js'), 'module.exports = { rows: [] };');
    try {
      await assert.rejects(seedModules({}, dir), /src\/modules\/broken\/seed\.js must export a function/);
    } finally {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  });
});

describe('ids', () => {
  it('continues from the demo data', () => {
    assert.equal(nextId('order'), 'ORD-1025');
    assert.equal(nextId('order'), 'ORD-1026');
    assert.equal(nextId('customer'), 'C009');
    assert.equal(nextId('tailor'), 'T009');
    assert.equal(nextId('transaction'), 'TXN-8025');
    assert.equal(nextId('dispute'), 'DIS-1006');
    assert.equal(nextId('verification'), 'VR009');
  });

  it('never hands out the same id twice', () => {
    const ids = new Set(Array.from({ length: 50 }, () => nextId('payment')));
    assert.equal(ids.size, 50);
  });

  it('refuses an unknown kind', () => {
    assert.throws(() => nextId('planet'), /Unknown id kind/);
    assert.throws(() => nextId('rider'), /Unknown id kind/);
  });
});

describe('sign-in tokens', () => {
  it('needs a token', async () => {
    const res = await request(app).get('/api/test/signed-in');
    assert.equal(res.status, 401);
    assert.equal(res.body.message, 'Sign in to continue');
  });

  it('refuses a token signed with another secret', async () => {
    const forged = jwt.sign({ role: 'customer' }, 'another-secret', { subject: 'C001', jwtid: 'x' });
    const res = await request(app).get('/api/test/signed-in').set(bearer(forged));
    assert.equal(res.status, 401);
  });

  it('refuses an expired token', async () => {
    const expired = jwt.sign(
      { role: 'customer', exp: Math.floor(Date.now() / 1000) - 60 },
      config.jwtSecret,
      { subject: 'C001', jwtid: 'y' },
    );
    const res = await request(app).get('/api/test/signed-in').set(bearer(expired));
    assert.equal(res.status, 401);
    assert.match(res.body.message, /expired/);
  });

  it('sets req.user from the account', async () => {
    const res = await request(app).get('/api/test/signed-in').set(bearer(tokenFor('T001')));
    assert.equal(res.status, 200);
    assert.deepEqual(res.body, { id: 'T001', role: 'tailor', name: 'Sana Fatima', email: 'sana@couture.com' });
  });

  it('checks the role', async () => {
    const asCustomer = await request(app).get('/api/test/tailors-only').set(bearer(tokenFor('C001')));
    const asTailor = await request(app).get('/api/test/tailors-only').set(bearer(tokenFor('T001')));
    assert.equal(asCustomer.status, 403);
    assert.equal(asTailor.status, 200);
  });

  it('keeps user tokens out of admin routes', async () => {
    const asUser = await request(app).get('/api/test/admins-only').set(bearer(tokenFor('C001')));
    const asAdmin = await request(app).get('/api/test/admins-only').set(bearer(tokenFor('AD001')));
    assert.equal(asUser.status, 403);
    assert.equal(asAdmin.status, 200);
  });

  it('stops a suspended account', async () => {
    const res = await request(app).get('/api/test/signed-in').set(bearer(tokenFor('C004')));
    assert.equal(res.status, 403);
    assert.equal(res.body.message, 'This account is suspended');
  });

  it('stops a deleted account', async () => {
    await store.collection('users').updateById('C001', { deleted_at: new Date().toISOString() });
    const res = await request(app).get('/api/test/signed-in').set(bearer(tokenFor('C001')));
    assert.equal(res.status, 401);
  });

  it('refuses a token after sign-out', async () => {
    const token = tokenFor('C002');
    const out = await request(app).post('/api/test/sign-out').set(bearer(token));
    assert.equal(out.status, 204);
    const again = await request(app).get('/api/test/signed-in').set(bearer(token));
    assert.equal(again.status, 401);
    const other = await request(app).get('/api/test/signed-in').set(bearer(tokenFor('C002')));
    assert.equal(other.status, 200);
  });
});

describe('uploads', () => {
  it('saves an image and serves it back', async () => {
    const res = await request(app).post('/api/test/upload').attach('image', FILES.png, 'photo.png');
    assert.equal(res.status, 201);
    assert.match(res.body.url, /^http:\/\/127\.0\.0\.1:\d+\/uploads\/test-images\/[0-9a-f-]{36}\.png$/);
    const file = await request(app).get(new URL(res.body.url).pathname);
    assert.equal(file.status, 200);
    assert.ok(Buffer.from(file.body).equals(FILES.png));
  });

  it('refuses a file type that is not allowed', async () => {
    const res = await request(app)
      .post('/api/test/upload')
      .attach('image', Buffer.from('hello'), { filename: 'notes.txt', contentType: 'text/plain' });
    assert.equal(res.status, 400);
    assert.equal(res.body.message, 'image must be a JPG, PNG or WebP image');
  });

  it('refuses a file that only pretends to be an image, and deletes it', async () => {
    const before = filesIn('test-images').length;
    const res = await request(app)
      .post('/api/test/upload')
      .attach('image', Buffer.from('not really a picture'), { filename: 'fake.png', contentType: 'image/png' });
    assert.equal(res.status, 400);
    assert.equal(res.body.message, 'image is not a real PNG file');
    assert.equal(filesIn('test-images').length, before);
  });

  it('refuses a file over the size limit', async () => {
    const big = Buffer.concat([FILES.jpg, Buffer.alloc(config.maxUploadMb * 1024 * 1024)]);
    const res = await request(app).post('/api/test/upload').attach('image', big, 'big.jpg');
    assert.equal(res.status, 400);
    assert.equal(res.body.message, `Each file must be ${config.maxUploadMb} MB or smaller`);
  });

  it('deletes the upload when the request fails later', async () => {
    const before = filesIn('test-images').length;
    const res = await request(app).post('/api/test/upload-then-fail').attach('image', FILES.jpg, 'a.jpg');
    assert.equal(res.status, 400);
    assert.equal(filesIn('test-images').length, before);
  });

  it('takes PDF files where documents are allowed', async () => {
    const res = await request(app).post('/api/test/document').attach('file', FILES.pdf, 'proof.pdf');
    assert.equal(res.status, 201);
    assert.match(res.body.url, /\.pdf$/);
  });
});

describe('validation helpers', () => {
  it('trims text and checks its length', () => {
    assert.equal(validate.text('  Formal  ', 'name'), 'Formal');
    assert.throws(() => validate.text('', 'name'), /name is required/);
    assert.throws(() => validate.text(5, 'name'), /name must be text/);
    assert.throws(() => validate.text('abc', 'details', { min: 20 }), /at least 20/);
    assert.equal(validate.text(undefined, 'notes', { required: false }), '');
  });

  it('checks values and numbers', () => {
    assert.equal(validate.oneOf('active', 'status', ['active', 'suspended']), 'active');
    assert.throws(() => validate.oneOf('gone', 'status', ['active', 'suspended']), /one of: active, suspended/);
    assert.equal(validate.integer('5', 'limit', { max: 10 }), 5);
    assert.equal(validate.integer(undefined, 'limit', { fallback: 6 }), 6);
    assert.throws(() => validate.integer('5.5', 'limit'), /whole number/);
    assert.throws(() => validate.integer(['1', '2'], 'limit'), /whole number/);
    assert.equal(validate.number('2500', 'price', { min: 1 }), 2500);
    assert.equal(validate.number(99.5, 'price'), 99.5);
    assert.equal(validate.number(undefined, 'price', { required: false, fallback: null }), null);
    assert.throws(() => validate.number(0, 'price', { min: 1 }), /price must be a number from 1/);
    assert.throws(() => validate.number('ten', 'price'), /must be a number/);
  });

  it('checks emails and Pakistani mobile numbers', () => {
    assert.equal(validate.email(' Sana@Couture.COM '), 'sana@couture.com');
    assert.throws(() => validate.email('sana@couture'), /email must be a valid email address/);
    for (const form of ['03001234567', '0300-1234567', '+92 300 1234567', '923001234567']) {
      assert.equal(validate.phone(form), '0300-1234567');
    }
    assert.throws(() => validate.phone('042-35761234'), /phone must be a mobile number/);
  });
});

describe('names', () => {
  it('shows the shop name of a tailor and a short name for reviews and live chat', () => {
    assert.equal(displayName({ name: 'Sana Fatima', business_name: "Sana's Couture" }), "Sana's Couture");
    assert.equal(displayName(undefined), 'Deleted account');
    assert.equal(shortName({ name: 'Ayesha Khan' }), 'Ayesha K.');
    assert.equal(shortName({ name: '  Rabia  bano Siddiqui ' }), 'Rabia S.');
    assert.equal(shortName({ name: 'Hina' }), 'Hina');
    assert.equal(shortName(null), 'Deleted account');
  });
});

describe('calendar helpers', () => {
  it('uses Pakistan time for days and months', () => {
    // 20:00 UTC on 31 December is already 1 January in Pakistan.
    const moment = new Date('2026-12-31T20:00:00.000Z');
    assert.equal(time.monthKey(moment), '2027-01');
    assert.equal(time.startOfDay(moment).toISOString(), '2026-12-31T19:00:00.000Z');
    assert.equal(time.startOfMonth(moment).toISOString(), '2026-12-31T19:00:00.000Z');
    assert.equal(time.startOfMonth(moment, 1).toISOString(), '2026-11-30T19:00:00.000Z');
  });

  it('starts weeks on Monday', () => {
    // Sunday 13 December 2026, noon in Pakistan.
    const sunday = new Date('2026-12-13T07:00:00.000Z');
    assert.equal(time.startOfWeek(sunday).toISOString(), '2026-12-06T19:00:00.000Z');
  });

  it('reads YYYY-MM-DD and refuses impossible dates', () => {
    assert.equal(time.parseLocalDate('2026-02-01').toISOString(), '2026-01-31T19:00:00.000Z');
    assert.equal(time.parseLocalDate('2026-02-30'), null);
    assert.equal(time.parseLocalDate('01-02-2026'), null);
  });
});
