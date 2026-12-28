'use strict';

// AI recommendations and wishlist, issue #21 (I2 and I4, docs/API.md 3.8 and 3.9).

const { describe, it, beforeEach } = require('node:test');
const assert = require('node:assert/strict');

const { request, store, createApp, freshData, tokenFor, bearer } = require('./helpers');
const { categoryFor, score, rank } = require('../src/modules/ai/match');

const app = createApp();
const as = (id) => bearer(tokenFor(id));
const get = (url, id = 'C001') => request(app).get(url).set(as(id));
const post = (url, body = {}, id = 'C001') => request(app).post(url).set(as(id)).send(body);
const del = (url, id = 'C001') => request(app).delete(url).set(as(id));
const ids = (res) => res.body.map((item) => item.id);

beforeEach(async () => {
  await freshData();
});

describe('how designs are matched', () => {
  it('picks the category with the most matching words', () => {
    assert.equal(categoryFor('Bridal Lehenga'), 'Bridal');
    assert.equal(categoryFor('nikah dress'), 'Bridal');
    assert.equal(categoryFor('Casual lawn summer suit'), 'Casual');
    assert.equal(categoryFor('Kids frock pink'), 'Casual');
    assert.equal(categoryFor('Anarkali blue silk'), 'Eastern');
    assert.equal(categoryFor('Party wear short dress'), 'Western');
    assert.equal(categoryFor('Heavy embroidery set'), 'General');
  });

  it('scores shared words, word starts and the category', () => {
    const lehenga = { name: 'Heavy Bridal Lehenga', category: 'Bridal' };
    assert.equal(score('bridal lehenga', lehenga), 3 + 2 + 2);
    assert.equal(score('embroid', { name: 'Embroidered Suit', category: 'General' }), 1);
    assert.equal(score('denim', lehenga), 0);
    const list = [lehenga, { name: 'Golden Nikkah Dress', category: 'Bridal' }, { name: 'Denim Jacket Set', category: 'Western' }];
    assert.deepEqual(rank('heavy lehenga', list).map((d) => d.name), ['Heavy Bridal Lehenga', 'Golden Nikkah Dress']);
  });
});

describe('I2 searches', () => {
  it('records a search with its category', async () => {
    const res = await post('/api/searches', { query: '  Red   bridal gharara ' });
    assert.equal(res.status, 201);
    assert.deepEqual(Object.keys(res.body).sort(), ['category', 'created_at', 'query']);
    assert.equal(res.body.query, 'Red bridal gharara');
    assert.equal(res.body.category, 'Bridal');
    assert.equal((await get('/api/searches')).body[0].query, 'Red bridal gharara');
  });

  it('does not count the same search twice in a row', async () => {
    const before = await store.collection('searches').count();
    await post('/api/searches', { query: 'velvet shawl' });
    await post('/api/searches', { query: 'Velvet Shawl' });
    assert.equal(await store.collection('searches').count(), before + 1);
  });

  it('needs three characters', async () => {
    const res = await post('/api/searches', { query: 'ab' });
    assert.equal(res.status, 400);
    assert.equal(res.body.message, 'query must be at least 3 characters');
  });

  it("lists the customer's own searches, newest first", async () => {
    const res = await get('/api/searches', 'C002');
    assert.equal(res.body.length, 5);
    assert.equal(res.body[0].query, 'Red embroidered dress');
  });

  it('lists the trending searches of the last seven days', async () => {
    const res = await get('/api/searches/trending');
    assert.equal(res.status, 200);
    assert.deepEqual(res.body[0], { query: 'Bridal Lehenga', count: 3 });
    assert.equal(res.body.length, 10);
    assert.equal((await get('/api/searches/trending?limit=2')).body.length, 2);
    await store.collection('searches').insert({
      id: 'S9000', customer_id: 'C004', query: 'Old search', category: 'General', created_at: new Date(Date.now() - 8 * 86400000).toISOString(),
    });
    assert.ok(!(await get('/api/searches/trending?limit=50')).body.some((item) => item.query === 'Old search'));
  });

  it('counts each customer once in the trending list', async () => {
    const at = (hours) => new Date(Date.now() - hours * 3600000).toISOString();
    for (const [id, hours] of [['S9101', 1], ['S9102', 2], ['S9103', 3]]) {
      await store.collection('searches').insert({ id, customer_id: 'C004', query: 'Sana Couture', category: 'General', created_at: at(hours) });
    }
    const res = await get('/api/searches/trending?limit=50');
    assert.deepEqual(res.body.find((item) => item.query === 'Sana Couture'), { query: 'Sana Couture', count: 1 });
    assert.deepEqual(res.body[0], { query: 'Bridal Lehenga', count: 3 });
  });

  it('is for customers', async () => {
    assert.equal((await post('/api/searches', { query: 'lehenga' }, 'T001')).status, 403);
  });
});

describe('I2 recommendations', () => {
  it('returns the designs most like the query with the fields DesignModel reads', async () => {
    const res = await get('/api/ai/recommendations?query=bridal%20lehenga');
    assert.equal(res.status, 200);
    assert.deepEqual(res.body.map((design) => design.id).sort(), ['D001', 'D002'], 'the lehengas only, not every Bridal design');
    assert.equal(res.body[0].id, 'D001');
    assert.deepEqual(Object.keys(res.body[0]).sort(), ['category', 'id', 'image_url', 'name', 'price_max', 'price_min']);
    assert.deepEqual(ids(await get('/api/ai/recommendations?query=denim%20jacket&limit=1')), ['D020']);
  });

  it('shows the kind of clothing that was typed, in either spelling', async () => {
    const found = async (query) => (await get(`/api/ai/recommendations?limit=100&query=${encodeURIComponent(query)}`)).body;
    const suits = await found('shalwar qameez');
    assert.ok(suits.length >= 8);
    assert.deepEqual(ids({ body: suits }), ids({ body: await found('Shalwar Kameez') }));
    const frocks = await found('frocks');
    assert.ok(frocks.length >= 8 && frocks.every((design) => /frock|maxi|gown/i.test(design.name)), frocks.map((d) => d.name).join());
    assert.deepEqual(ids({ body: await found('black frock') }).sort(), ids({ body: frocks }).sort(), 'no black frock, so every frock');
    assert.ok((await found('s')).length > 0, 'one letter already finds designs');
    assert.deepEqual(await found('zzzz'), []);
  });

  it('gives the designs like one design, without that design', async () => {
    const like = (await get('/api/ai/recommendations?like=D009&limit=5')).body;
    assert.equal(like.length, 5);
    assert.ok(!like.some((design) => design.id === 'D009') && /frock/i.test(like[0].name));
    assert.equal((await get('/api/ai/recommendations?like=D999')).status, 404);
  });

  it('gives every design when nothing is typed', async () => {
    assert.equal((await get('/api/ai/recommendations?limit=100')).body.length, 45);
  });

  it("follows the customer's recent searches without a query", async () => {
    const res = await get('/api/ai/recommendations', 'C001');
    assert.equal(res.body.length, 6);
    assert.equal(res.body[0].category, 'Bridal', 'the latest search was Bridal Lehenga');
  });

  it('gives a customer with no history the most popular designs', async () => {
    for (const name of ['orders', 'searches', 'wishlist']) {
      for (const item of await store.collection(name).find()) await store.collection(name).deleteById(item.id);
    }
    for (const id of ['C001', 'C002']) {
      await store.collection('wishlist').insert({ id: `${id}:D019`, customer_id: id, design_id: 'D019', created_at: new Date().toISOString() });
    }
    assert.deepEqual(ids(await get('/api/ai/recommendations?limit=1', 'C006')), ['D019']);
  });

  it('learns from what the customer saves', async () => {
    const before = ids(await get('/api/ai/recommendations', 'C007'));
    for (const id of ['D018', 'D020']) assert.equal((await post('/api/wishlist', { design_id: id }, 'C007')).status, 204);
    const after = ids(await get('/api/ai/recommendations', 'C007'));
    assert.notDeepEqual(after, before);
    assert.ok(after.includes('D018') && after.includes('D020'), after.join());
  });

  it('checks the limit', async () => {
    assert.equal((await get('/api/ai/recommendations?limit=0')).status, 400);
  });
});

describe('I4 wishlist', () => {
  it('lists the saved designs', async () => {
    const res = await get('/api/wishlist');
    assert.equal(res.status, 200);
    assert.deepEqual(ids(res).sort(), ['D001', 'D009', 'D017']);
  });

  it('saves a design once and removes it', async () => {
    assert.equal((await post('/api/wishlist', { design_id: 'D005' })).status, 204);
    assert.equal((await post('/api/wishlist', { design_id: 'D005' })).status, 204, 'saving twice is not an error');
    assert.equal((await get('/api/wishlist')).body.length, 4);
    assert.equal((await get('/api/wishlist')).body[0].id, 'D005');
    assert.equal((await del('/api/wishlist/D005')).status, 204);
    assert.equal((await del('/api/wishlist/D005')).status, 204);
    assert.equal((await get('/api/wishlist')).body.length, 3);
  });

  it('refuses an unknown design and keeps lists apart', async () => {
    assert.equal((await post('/api/wishlist', { design_id: 'D999' })).status, 404);
    assert.equal((await post('/api/wishlist', {})).status, 400);
    assert.deepEqual((await get('/api/wishlist', 'C002')).body, []);
    assert.equal((await get('/api/wishlist', 'T001')).status, 403);
  });
});
