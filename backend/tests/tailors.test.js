'use strict';

// Tailors and catalogue, issue #16 (docs/API.md 3.1, 3.4 and 3.17).

const { describe, it, beforeEach } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const { request, config, store, createApp, freshData, tokenFor, bearer, FILES } = require('./helpers');

const app = createApp();
const as = (id) => bearer(tokenFor(id));
const get = (url, id = 'C001') => request(app).get(url).set(as(id));
const portfolioFiles = () => {
  const dir = path.join(config.uploadDir, 'portfolio');
  return fs.existsSync(dir) ? fs.readdirSync(dir).length : 0;
};

beforeEach(async () => {
  await freshData();
});

describe('T1 search and categories', () => {
  it('lists the categories the admin manages', async () => {
    const res = await get('/api/categories');
    assert.equal(res.status, 200);
    assert.deepEqual(res.body, ['Bridal', 'Eastern', 'Western', 'Casual', 'Children']);
  });

  it('lists active tailors, highest rated first, with the fields TailorModel reads', async () => {
    const res = await get('/api/tailors');
    assert.equal(res.status, 200);
    const ids = res.body.map((tailor) => tailor.id);
    assert.ok(!ids.includes('T006'), 'a suspended tailor is hidden');
    assert.equal(ids.length, 7);
    for (let i = 1; i < res.body.length; i += 1) assert.ok(res.body[i - 1].rating >= res.body[i].rating);
    assert.deepEqual(Object.keys(res.body[0]).sort(), [
      'avatar', 'bio', 'category', 'city', 'experience_years', 'id', 'is_verified', 'name', 'portfolio',
      'price_from', 'rating', 'review_count', 'specialties', 'total_orders',
    ]);
  });

  it('filters by category, city, rating, price and text', async () => {
    const ids = async (query) => (await get(`/api/tailors?${query}`)).body.map((tailor) => tailor.id).sort();
    assert.deepEqual(await ids('category=Bridal'), ['T001', 'T004', 'T008']);
    assert.deepEqual(await ids('category=All&city=karachi'), ['T002', 'T007']);
    assert.deepEqual(await ids('rating=4.5'), (await get('/api/tailors')).body.filter((t) => t.rating >= 4.5).map((t) => t.id).sort());
    assert.deepEqual(await ids('price=1500'), ['T005']);
    assert.deepEqual(await ids('q=kids'), ['T005']);
    assert.deepEqual(await ids('category=Children'), ['T005'], 'Kids counts as Children');
    assert.deepEqual(await ids('q=sana'), ['T001']);
    assert.deepEqual(await ids('q=ana'), [], 'only the start of a word matches');
    assert.equal((await get('/api/tailors?rating=9')).status, 400);
  });
});

describe('T2 public profile', () => {
  it('shows one tailor with prices, done orders and portfolio pictures', async () => {
    await store.collection('portfolio').updateById('PF001', { image_url: 'http://localhost/uploads/portfolio/pf001.jpg' });
    const res = await get('/api/tailors/T001');
    assert.equal(res.status, 200);
    assert.equal(res.body.name, "Sana's Couture");
    assert.equal(res.body.price_from, 1700);
    const done = (await store.collection('orders').find({ tailor_id: 'T001' }))
      .filter((order) => ['delivered', 'completed'].includes(order.status)).length;
    assert.equal(res.body.total_orders, done);
    assert.equal(res.body.portfolio.length, 4);
    assert.equal(res.body.portfolio.at(-1), 'http://localhost/uploads/portfolio/pf001.jpg');
    assert.equal((await request(app).get(new URL(res.body.portfolio[0]).pathname)).status, 200, 'a demo picture opens');
  });

  it('gives a new tailor a category and a city the app can read', async () => {
    await store.collection('users').updateById('T007', { category: null, city: null });
    const res = await get('/api/tailors/T007');
    assert.equal(res.body.category, 'General');
    assert.equal(res.body.city, '');
    assert.equal(res.body.price_from, 1600);
  });

  it('answers 404 for a suspended tailor or a customer', async () => {
    assert.equal((await get('/api/tailors/T006')).status, 404);
    assert.equal((await get('/api/tailors/C001')).status, 404);
    assert.equal((await request(app).get('/api/tailors/T001')).status, 401);
  });
});

describe('T2b saved tailors', () => {
  it('saves a tailor once, lists the latest first and removes it', async () => {
    const save = (id) => request(app).post('/api/saved-tailors').set(as('C001')).send({ tailor_id: id });
    assert.equal((await save('T001')).status, 204);
    assert.equal((await save('T001')).status, 204);
    await store.collection('saved_tailors').updateById('C001:T001', { created_at: '2026-01-01T00:00:00.000Z' });
    await save('T002');
    const ids = async (user) => (await get('/api/saved-tailors', user)).body.map((tailor) => tailor.id);
    assert.deepEqual(await ids('C001'), ['T002', 'T001']);
    assert.deepEqual(await ids('C002'), []);
    assert.equal((await request(app).delete('/api/saved-tailors/T002').set(as('C001'))).status, 204);
    assert.deepEqual(await ids('C001'), ['T001']);
    assert.equal((await save('T999')).status, 404);
    assert.equal((await get('/api/saved-tailors', 'T001')).status, 403);
  });
});

describe('T3 profile management', () => {
  it('lets the tailor change their own profile', async () => {
    const res = await request(app).put('/api/tailors/T001').set(as('T001')).send({
      name: 'Sana Couture House', city: 'Lahore', bio: 'Bridal specialist.', experience_years: 9,
      category: 'Eastern', specialties: ['Bridal', ' Formal ', 'Bridal'], phone: '03024445556',
    });
    assert.equal(res.status, 200);
    assert.equal(res.body.name, 'Sana Couture House');
    assert.equal(res.body.experience_years, 9);
    assert.equal(res.body.category, 'Eastern');
    assert.deepEqual(res.body.specialties, ['Bridal', 'Formal']);
    assert.equal((await store.collection('users').findById('T001')).phone, '0302-4445556');
  });

  it('refuses other accounts and checks the fields', async () => {
    assert.equal((await request(app).put('/api/tailors/T001').set(as('T002')).send({ bio: 'x' })).status, 403);
    assert.equal((await request(app).put('/api/tailors/T001').set(as('C001')).send({ bio: 'x' })).status, 403);
    assert.equal((await request(app).put('/api/tailors/T001').set(as('T001')).send({ category: 'Sports' })).status, 400);
    assert.equal((await request(app).put('/api/tailors/T001').set(as('T001')).send({ name: ' ' })).status, 400);
    assert.equal((await request(app).put('/api/tailors/T001').set(as('T001')).send({ phone: '0300-1234567' })).status, 409);
  });
});

describe('T4 portfolio', () => {
  it('lists samples: everything for the owner, active ones for others', async () => {
    await store.collection('portfolio').updateById('PF002', { status: 'flagged' });
    const owner = await get('/api/tailors/T001/portfolio', 'T001');
    assert.deepEqual(owner.body.map((item) => item.id), ['PF004', 'PF003', 'PF002', 'PF001']);
    const customer = await get('/api/tailors/T001/portfolio');
    assert.deepEqual(customer.body.map((item) => item.id), ['PF004', 'PF003', 'PF001']);
  });

  it('adds a picture and shows it on the profile', async () => {
    const res = await request(app)
      .post('/api/tailors/T002/portfolio')
      .set(as('T002'))
      .field('title', 'Eid Collection')
      .attach('image', FILES.png, 'eid.png');
    assert.equal(res.status, 201);
    assert.equal(res.body.id, 'PF010');
    assert.equal(res.body.title, 'Eid Collection');
    assert.match(res.body.image_url, /\/uploads\/portfolio\/[0-9a-f-]{36}\.png$/);
    assert.equal((await request(app).get(new URL(res.body.image_url).pathname)).status, 200);
    assert.deepEqual((await get('/api/tailors/T002')).body.portfolio[0], res.body.image_url);
  });

  it('saves nothing for another tailor or a missing picture', async () => {
    const before = portfolioFiles();
    const other = await request(app).post('/api/tailors/T002/portfolio').set(as('T001')).attach('image', FILES.png, 'x.png');
    assert.equal(other.status, 403);
    assert.equal(portfolioFiles(), before);
    const noFile = await request(app).post('/api/tailors/T002/portfolio').set(as('T002')).field('title', 'Nothing');
    assert.equal(noFile.status, 400);
  });

  it('deletes a sample and closes the reports about it', async () => {
    await request(app).post('/api/content-reports').set(as('C001')).send({ target_type: 'design', target_id: 'PF003', reason: 'Copied design' });
    assert.equal((await request(app).delete('/api/tailors/T001/portfolio/PF003').set(as('T001'))).status, 204);
    assert.equal(await store.collection('portfolio').findById('PF003'), null);
    const reports = await store.collection('content_reports').find({ target_id: 'PF003' });
    assert.ok(reports.length > 0 && reports.every((report) => report.status === 'resolved'));
    assert.equal((await request(app).delete('/api/tailors/T001/portfolio/PF005').set(as('T001'))).status, 404);
  });
});

describe('T5 price lists', () => {
  it('shows a tailor\'s list, cheapest first', async () => {
    const res = await get('/api/tailors/T002/garments');
    assert.equal(res.status, 200);
    assert.deepEqual(res.body[0], { id: 'G007', garment: 'Lawn Suit', price: 2200, estimated_time: '3-5 days' });
    assert.deepEqual(res.body.map((item) => item.price), [2200, 2400, 3600, 4200, 7800]);
  });

  it('adds, changes and removes the tailor\'s own garments', async () => {
    const added = await request(app).post('/api/tailors/T001/garments').set(as('T001'))
      .send({ garment: 'Abaya', price: '2800', estimated_time: '4-5 days' });
    assert.equal(added.status, 201);
    assert.deepEqual(added.body, { id: 'G030', garment: 'Abaya', price: 2800, estimated_time: '4-5 days' });

    const twice = await request(app).post('/api/tailors/T001/garments').set(as('T001'))
      .send({ garment: 'abaya', price: 3000, estimated_time: '4 days' });
    assert.equal(twice.status, 409);

    const changed = await request(app).put('/api/tailors/T001/garments/G030').set(as('T001')).send({ price: 3100 });
    assert.equal(changed.body.price, 3100);
    assert.equal((await request(app).delete('/api/tailors/T001/garments/G030').set(as('T001'))).status, 204);
    assert.equal((await request(app).delete('/api/tailors/T001/garments/G030').set(as('T001'))).status, 404);
  });

  it('keeps other tailors and bad prices out', async () => {
    assert.equal((await request(app).put('/api/tailors/T001/garments/G001').set(as('T002')).send({ price: 1 })).status, 403);
    assert.equal((await request(app).put('/api/tailors/T002/garments/G001').set(as('T002')).send({ price: 1 })).status, 404);
    assert.equal((await request(app).post('/api/tailors/T001/garments').set(as('T001')).send({ garment: 'Cap', price: 0, estimated_time: '1 day' })).status, 400);
  });

  it('gives the lowest price of each garment among visible tailors', async () => {
    const res = await get('/api/garments/pricing');
    const price = (name) => res.body.find((item) => item.garment === name);
    assert.equal(price('Shalwar Kameez').price, 1800);
    assert.equal(price('Kurta').price, 1200, 'the suspended T006 does not count');
    assert.equal(price('Kurta').id, 'kurta');
    assert.deepEqual(res.body.map((item) => item.garment), [...res.body.map((item) => item.garment)].sort((a, b) => a.localeCompare(b)));
  });
});
