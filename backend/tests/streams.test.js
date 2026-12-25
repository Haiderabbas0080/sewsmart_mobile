'use strict';

// Live streams, issue #23 (docs/API.md 3.16 and 3.24).

const { describe, it, beforeEach } = require('node:test');
const assert = require('node:assert/strict');

const { request, store, createApp, freshData, tokenFor, bearer, FILES } = require('./helpers');

const app = createApp();
const as = (id) => bearer(tokenFor(id));
const get = (url, id = 'C001') => request(app).get(url).set(as(id));
const post = (url, id = 'C001', body = {}) => request(app).post(url).set(as(id)).send(body);
const put = (url, id, body = {}) => request(app).put(url).set(as(id)).send(body);
const start = (id = 'T001', body = {}) => post('/api/streams', id, { title: 'Bridal Lehenga Live Stitching Session', category: 'Bridal Work', ...body });

const STREAM_KEYS = [
  'category', 'duration_seconds', 'earnings', 'ended_at', 'gifts', 'gifts_enabled', 'id', 'likes', 'peak_viewers',
  'pinned_garment', 'pinned_garment_id', 'pinned_garments', 'recent_gifts', 'started_at', 'status', 'tailor_id', 'tailor_name', 'title',
  'viewers',
];

// Records these tests read from other modules: price lists (#16) and saved
// payment methods (#19). They are added only when that module's demo data has
// not been loaded, so this file runs with or without those modules.
const NEEDED = {
  garments: [
    { id: 'G006', tailor_id: 'T001', garment: 'Bridal Lehenga', price: 18500, estimated_time: '10-14 days' },
    { id: 'G007', tailor_id: 'T002', garment: 'Lawn Suit', price: 2200, estimated_time: '3-5 days' },
  ],
  payment_methods: [
    { id: 'PM001', customer_id: 'C001', type: 'jazzCash', detail: '0301-2345678', account_name: 'Ayesha Khan', is_default: true },
  ],
};

beforeEach(async () => {
  await freshData();
  for (const [name, docs] of Object.entries(NEEDED)) {
    const collection = store.collection(name);
    if ((await collection.count()) === 0) await collection.insertMany(docs);
  }
});

describe('L1 the tailor goes live', () => {
  it('starts a stream with the fields LiveStream reads', async () => {
    const res = await start();
    assert.equal(res.status, 201);
    assert.deepEqual(Object.keys(res.body).sort(), STREAM_KEYS);
    assert.equal(res.body.id, 'LIVE1004');
    assert.equal(res.body.tailor_name, "Sana's Couture");
    assert.equal(res.body.status, 'live');
    assert.equal(res.body.gifts_enabled, true);
    assert.equal(res.body.viewers, 0);
    assert.deepEqual(res.body.gifts, []);
    assert.equal((await start()).body.message, 'End your current live stream first');
  });

  it('checks the title, the category and the role', async () => {
    assert.equal((await start('T001', { category: 'Cooking' })).status, 400);
    assert.equal((await start('T001', { title: 'Hi' })).status, 400);
    assert.equal((await start('T001', { gifts_enabled: 'no' })).status, 400);
    assert.equal((await start('C001')).status, 403);
  });

  it("pins an item from the tailor's own price list", async () => {
    const { body } = await start();
    const res = await put(`/api/streams/${body.id}/pin`, 'T001', { garment_id: 'G006' });
    assert.equal(res.status, 200);
    assert.equal(res.body.pinned_garment_id, 'G006');
    assert.deepEqual(res.body.pinned_garment, { id: 'G006', garment: 'Bridal Lehenga', price: 18500 });
    assert.equal((await put(`/api/streams/${body.id}/pin`, 'T001', { garment_id: 'G007' })).status, 404);
    assert.equal((await put(`/api/streams/${body.id}/pin`, 'T002', { garment_id: 'G007' })).status, 403);
    assert.equal((await put(`/api/streams/${body.id}/pin`, 'T001', { garment_id: null })).body.pinned_garment_id, null);
  });

  it('pins several items, the first on top', async () => {
    const { body } = await start();
    const own = (await store.collection('garments').find({ tailor_id: 'T001' })).map((garment) => garment.id);
    const url = `/api/streams/${body.id}/pin`;
    const [first, second] = own;
    const res = await put(url, 'T001', { garment_ids: [second, first, second] });
    assert.equal(res.status, 200);
    assert.deepEqual(res.body.pinned_garments.map((garment) => garment.id), [second, first]);
    assert.deepEqual(Object.keys(res.body.pinned_garments[0]).sort(), ['estimated_time', 'garment', 'id', 'price']);
    assert.equal(res.body.pinned_garment_id, second);
    // Viewers get the same list.
    assert.deepEqual((await get(`/api/streams/${body.id}`, 'C001')).body.pinned_garments, res.body.pinned_garments);
    assert.equal((await put(url, 'T001', { garment_ids: [first, 'G007'] })).status, 404);
    assert.equal((await put(url, 'T001', { garment_ids: first })).status, 400);
    assert.equal((await put(url, 'T001', { garment_ids: ['1', '2', '3', '4', '5', '6'] })).status, 400);
    assert.deepEqual((await put(url, 'T001', { garment_ids: [] })).body.pinned_garments, []);
  });

  it('ends the stream with the final numbers and the gifts by type', async () => {
    const res = await put('/api/streams/LIVE1001/end', 'T004');
    assert.equal(res.status, 200);
    assert.equal(res.body.status, 'ended');
    assert.equal(res.body.viewers, 0);
    assert.equal(res.body.peak_viewers, 301);
    assert.equal(res.body.earnings, 650);
    assert.deepEqual(res.body.gifts, [{ name: 'Rose', amount: 50, count: 3 }, { name: 'Crown', amount: 500, count: 1 }]);
    assert.ok(res.body.duration_seconds >= 42 * 60);
    assert.ok(res.body.ended_at);
    assert.equal((await put('/api/streams/LIVE1001/end', 'T004')).status, 409);
    assert.equal((await put('/api/streams/LIVE1002/end', 'T004')).status, 403);
  });
});

describe('L1 viewers', () => {
  it('lists live streams, most viewers first', async () => {
    const res = await get('/api/streams?status=live');
    assert.equal(res.status, 200);
    assert.deepEqual(res.body.map((s) => s.id), ['LIVE1001', 'LIVE1002']);
    assert.equal(res.body[0].tailor_name, 'Nadia Creations');
    assert.deepEqual((await get('/api/streams')).body.map((s) => s.id), ['LIVE1001', 'LIVE1002']);
    assert.deepEqual((await get('/api/streams?status=ended')).body.map((s) => s.id), ['LIVE1003']);
  });

  it('counts each viewer once while they watch', async () => {
    const joined = await post('/api/streams/LIVE1002/join');
    assert.equal(joined.status, 200);
    assert.equal(joined.body.viewers, 135);
    assert.equal((await post('/api/streams/LIVE1002/join')).body.viewers, 135);
    assert.equal((await post('/api/streams/LIVE1002/leave')).status, 204);
    assert.equal((await get('/api/streams/LIVE1002')).body.viewers, 134);
    assert.equal((await post('/api/streams/LIVE1002/leave')).status, 204);
    assert.equal((await get('/api/streams/LIVE1002')).body.viewers, 134);
  });

  it('raises the peak and shows an ended stream as ended', async () => {
    const { body } = await start('T001');
    await post(`/api/streams/${body.id}/join`, 'C001');
    await post(`/api/streams/${body.id}/join`, 'C002');
    await post(`/api/streams/${body.id}/leave`, 'C002');
    const now = (await get(`/api/streams/${body.id}`)).body;
    assert.equal(now.viewers, 1);
    assert.equal(now.peak_viewers, 2);
    const ended = await post('/api/streams/LIVE1003/join');
    assert.equal(ended.status, 200);
    assert.equal(ended.body.status, 'ended');
    assert.equal(ended.body.viewers, 0);
  });

  it('chats with short names and keeps the latest 40 lines', async () => {
    const res = await post('/api/streams/LIVE1001/messages', 'C001', { text: 'Can you make this in blue?' });
    assert.equal(res.status, 201);
    assert.deepEqual(Object.keys(res.body).sort(), ['created_at', 'id', 'mine', 'text', 'viewer_name']);
    assert.equal(res.body.viewer_name, 'Ayesha K.');
    assert.equal(res.body.mine, true);
    const host = await post('/api/streams/LIVE1001/messages', 'T004', { text: 'Yes, any colour!' });
    assert.equal(host.body.viewer_name, 'Nadia Creations');
    // Each caller sees only their own lines marked mine, so the app shows them as "You".
    const seen = (await get('/api/streams/LIVE1001/messages', 'C001')).body;
    assert.deepEqual(seen.slice(-2).map((line) => line.mine), [true, false]);
    const seenByHost = (await get('/api/streams/LIVE1001/messages', 'T004')).body;
    assert.deepEqual(seenByHost.slice(-2).map((line) => line.mine), [false, true]);
    assert.equal((await post('/api/streams/LIVE1001/messages', 'T001', { text: 'Hello' })).status, 403);
    for (let i = 0; i < 40; i += 1) await post('/api/streams/LIVE1001/messages', 'C002', { text: `Line ${i}` });
    const lines = (await get('/api/streams/LIVE1001/messages')).body;
    assert.equal(lines.length, 40);
    assert.equal(lines.at(-1).text, 'Line 39');
    assert.equal((await post('/api/streams/LIVE1003/messages', 'C001', { text: 'Late' })).status, 409);
  });

  it('counts likes while the stream is live', async () => {
    assert.equal((await post('/api/streams/LIVE1002/like')).status, 204);
    await post('/api/streams/LIVE1002/like');
    assert.equal((await get('/api/streams/LIVE1002')).body.likes, 822);
    assert.equal((await post('/api/streams/LIVE1003/like')).status, 409);
    assert.equal((await post('/api/streams/LIVE9999/like')).status, 404);
  });
});

describe('L1 gifts', () => {
  it("charges the viewer's default method and adds to the stream's earnings", async () => {
    const res = await post('/api/streams/LIVE1002/gifts', 'C001', { gift: 'Diamond' });
    assert.equal(res.status, 204);
    const stream = (await get('/api/streams/LIVE1002')).body;
    assert.equal(stream.earnings, 100);
    assert.deepEqual(stream.gifts, [{ name: 'Diamond', amount: 100, count: 1 }]);
    const [gift] = await store.collection('stream_gifts').find({ stream_id: 'LIVE1002' });
    assert.equal(gift.payment_method_id, 'PM001');
    assert.equal(gift.tailor_id, 'T002');
    assert.equal(gift.amount, 100);
  });

  it('names the latest gifts for the pop-ups', async () => {
    for (const gift of ['Star', 'Rose', 'Star', 'Diamond', 'Rose', 'Crown']) {
      assert.equal((await post('/api/streams/LIVE1002/gifts', 'C001', { gift })).status, 204);
    }
    const { recent_gifts: recent } = (await get('/api/streams/LIVE1002')).body;
    assert.deepEqual(recent.map((item) => item.gift), ['Rose', 'Star', 'Diamond', 'Rose', 'Crown'], 'the last five, oldest first');
    assert.deepEqual(Object.keys(recent[0]).sort(), ['amount', 'created_at', 'gift', 'id', 'mine', 'viewer_name']);
    assert.match(recent[0].viewer_name, /^\S+ [A-Z]\.$/, 'a short name such as "Ayesha K."');
    assert.ok(recent.every((item) => item.mine), "the sender's own gifts are marked mine");
    const others = (await get('/api/streams/LIVE1002', 'C002')).body.recent_gifts;
    assert.ok(others.every((item) => !item.mine), 'another viewer sees them as not theirs');
  });

  // The earnings route belongs to #19. Until it is merged this test is skipped.
  it("counts in the tailor's earnings", async (t) => {
    const before = await get('/api/tailors/T002/earnings', 'T002');
    if (before.status === 404) return t.skip('needs the earnings route of #19');
    assert.equal(before.status, 200);
    assert.equal((await post('/api/streams/LIVE1002/gifts', 'C001', { gift: 'Diamond' })).status, 204);
    const after = await get('/api/tailors/T002/earnings', 'T002');
    assert.equal(after.body.this_month, before.body.this_month + 100);
  });

  it('needs gifts on, a live stream and a payment method', async () => {
    assert.equal((await post('/api/streams/LIVE1002/gifts', 'C001', { gift: 'Teddy' })).status, 400);
    assert.equal((await post('/api/streams/LIVE1003/gifts', 'C001', { gift: 'Rose' })).status, 409);
    const none = await post('/api/streams/LIVE1002/gifts', 'C003', { gift: 'Rose' });
    assert.equal(none.status, 409);
    assert.equal(none.body.message, 'Choose a default payment method other than cash on delivery to send gifts');
    const { body } = await start('T001', { gifts_enabled: false });
    assert.equal((await post(`/api/streams/${body.id}/gifts`, 'C001', { gift: 'Rose' })).body.message, 'Gifts are turned off for this live stream');
    assert.equal((await post('/api/streams/LIVE1002/gifts', 'T001', { gift: 'Rose' })).status, 403);
  });
});

describe('L1 gifts and expired cards', () => {
  it('refuses a gift charged to an expired default card', async () => {
    const methods = store.collection('payment_methods');
    await methods.updateById('PM001', { is_default: false });
    await methods.insert({ id: 'PM900', customer_id: 'C001', type: 'card', detail: '•••• 1111', account_name: 'Ayesha', expiry: '01/20', is_default: true });
    const res = await post('/api/streams/LIVE1002/gifts', 'C001', { gift: 'Rose' });
    assert.equal(res.status, 409);
    assert.equal(res.body.message, 'Your default card has expired. Choose another default payment method to send gifts');
  });
});

describe('L1 live frames', () => {
  const sendFrame = (streamId, id = 'T001', file = FILES.jpg, name = 'frame.jpg') =>
    request(app).post(`/api/streams/${streamId}/frame`).set(as(id)).attach('frame', file, name);

  it('the host sends a frame and viewers can fetch the latest one', async () => {
    const { body } = await start('T001');
    // Nothing before the first frame.
    const before = await get(`/api/streams/${body.id}/frame`);
    assert.deepEqual(before.body, { frame_url: null, frame_at: null });

    assert.equal((await sendFrame(body.id)).status, 204);

    const now = await get(`/api/streams/${body.id}/frame`, 'C001');
    assert.match(now.body.frame_url, /\/uploads\/streams\/.+\.jpg$/);
    assert.equal(typeof now.body.frame_at, 'string');
  });

  it('only the stream\'s own tailor can send frames', async () => {
    const { body } = await start('T001');
    assert.equal((await sendFrame(body.id, 'T002')).status, 403);
    // A customer is blocked before the file is even read.
    assert.equal(
      (await request(app).post(`/api/streams/${body.id}/frame`).set(as('C001')).attach('frame', FILES.jpg, 'f.jpg')).status,
      403,
    );
  });

  it('frames are gone once the stream ends', async () => {
    const { body } = await start('T001');
    assert.equal((await sendFrame(body.id)).status, 204);
    await put(`/api/streams/${body.id}/end`, 'T001');

    const after = await get(`/api/streams/${body.id}/frame`);
    assert.deepEqual(after.body, { frame_url: null, frame_at: null });
    // And no new frame can be sent to an ended stream.
    assert.equal((await sendFrame(body.id)).status, 409);
  });
});

describe('L1 abandoned live streams', () => {
  it('ends a live stream that has sent no frame for six hours', async () => {
    const old = new Date(Date.now() - 7 * 60 * 60 * 1000).toISOString();
    await store.collection('streams').insert({
      id: 'LS9001', tailor_id: 'T002', title: 'Left open', category: 'Q&A Session', status: 'live', gifts_enabled: true,
      viewers: 3, peak_viewers: 3, likes: 0, earnings: 0, pinned_garment_id: null, started_at: old, ended_at: null,
    });
    const live = await get('/api/streams?status=live');
    assert.ok(!live.body.some((item) => item.id === 'LS9001'));
    const stored = await store.collection('streams').findById('LS9001');
    assert.equal(stored.status, 'ended');
    assert.equal(stored.viewers, 0);
  });
});

