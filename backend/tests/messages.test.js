'use strict';

// Notifications, chat and reviews, issue #20 (docs/API.md 3.13, 3.14 and 3.19).

const { describe, it, beforeEach } = require('node:test');
const assert = require('node:assert/strict');

const { request, store, createApp, freshData, tokenFor, bearer, FILES } = require('./helpers');

const { randomUUID } = require('node:crypto');
const sharp = require('sharp');
const { previews } = require('../src/modules/try-on');

const app = createApp();
const as = (id) => bearer(tokenFor(id));
const get = (url, id) => request(app).get(url).set(as(id));
const post = (url, id, body = {}) => request(app).post(url).set(as(id)).send(body);
const put = (url, id, body = {}) => request(app).put(url).set(as(id)).send(body);
const latest = async (userId) => {
  const list = await store.collection('notifications').find({ user_id: userId });
  return list.sort((a, b) => b.id.localeCompare(a.id, 'en', { numeric: true }))[0];
};

beforeEach(async () => {
  await freshData();
});

describe('C1 notifications', () => {
  it("lists the user's notifications, newest first, with the fields NotificationModel reads", async () => {
    const res = await get('/api/notifications', 'C001');
    assert.equal(res.status, 200);
    assert.ok(res.body.length > 0);
    assert.deepEqual(Object.keys(res.body[0]).sort(), ['body', 'chat_with', 'created_at', 'id', 'is_read', 'order_id', 'title', 'type']);
    for (let i = 1; i < res.body.length; i += 1) assert.ok(res.body[i - 1].created_at >= res.body[i].created_at);
    const own = await store.collection('notifications').count({ user_id: 'C001' });
    assert.equal(res.body.length, own);
    assert.equal((await get('/api/notifications?userId=C001', 'C001')).status, 200);
    assert.equal((await get('/api/notifications?userId=C002', 'C001')).status, 403);
  });

  it('marks one or all as read', async () => {
    const [first] = (await get('/api/notifications', 'C001')).body;
    assert.equal((await put(`/api/notifications/${first.id}/read`, 'C001')).status, 204);
    assert.equal((await store.collection('notifications').findById(first.id)).is_read, true);
    assert.equal((await put(`/api/notifications/${first.id}/read`, 'T001')).status, 404);
    assert.equal((await put('/api/notifications/read-all', 'C001')).status, 204);
    assert.equal(await store.collection('notifications').count({ user_id: 'C001', is_read: false }), 0);
  });

  it('is for customers and tailors', async () => {
    assert.equal((await request(app).get('/api/notifications')).status, 401);
  });
});

describe('C2 chat', () => {
  it('lists one conversation per tailor, latest activity first', async () => {
    const res = await get('/api/conversations', 'C001');
    assert.equal(res.status, 200);
    assert.equal(res.body.length, 4);
    assert.deepEqual(res.body[0], {
      order_id: 'ORD-1001', garment_type: 'Bridal Lehenga', other_user_id: 'T001', other_user_name: "Sana's Couture",
      last_message: 'Perfect, thank you so much!', last_message_at: res.body[0].last_message_at, unread_count: 0,
    });
    const quiet = res.body.find((c) => c.order_id === 'ORD-1010');
    assert.equal(quiet.last_message, '');
    assert.equal(quiet.last_message_at, null);
    const tailor = await get('/api/conversations', 'T001');
    assert.equal(tailor.body[0].other_user_name, 'Ayesha Khan');
    assert.equal(tailor.body[0].unread_count, 1);
  });

  it('reads a conversation, oldest first', async () => {
    const res = await get('/api/orders/ORD-1001/messages', 'T001');
    assert.equal(res.status, 200);
    assert.deepEqual(res.body.map((m) => m.id), ['MSG001', 'MSG002', 'MSG003', 'MSG004', 'MSG005']);
    assert.deepEqual(Object.keys(res.body[0]).sort(), [
      'created_at', 'file_url', 'id', 'is_read', 'order_id', 'receiver_id', 'sender_id', 'text', 'type',
    ]);
  });

  it('sends a message and tells the other side with the type their screen expects', async () => {
    const res = await post('/api/orders/ORD-1001/messages', 'T001', { text: 'The fitting is done!', type: 'text' });
    assert.equal(res.status, 201);
    assert.equal(res.body.id, 'MSG006');
    assert.equal(res.body.receiver_id, 'C001');
    assert.equal(res.body.is_read, false);
    const toCustomer = await latest('C001');
    assert.equal(toCustomer.type, 'chat');
    assert.equal(toCustomer.title, "New message from Sana's Couture");
    assert.equal(toCustomer.order_id, 'ORD-1001', 'the notification carries the order so the app can open its chat');
    await post('/api/orders/ORD-1001/messages', 'C001', { text: 'Thanks!' });
    assert.equal((await latest('T001')).type, 'message');
  });

  it('sends a picture or a PDF as a file', async () => {
    const res = await request(app).post('/api/orders/ORD-1001/messages').set(as('C001'))
      .attach('file', FILES.png, 'neckline.png');
    assert.equal(res.status, 201);
    assert.equal(res.body.type, 'image');
    assert.equal(res.body.text, '');
    assert.match(res.body.file_url, /\/uploads\/chat\/.+\.png$/);
    const pdf = await request(app).post('/api/orders/ORD-1001/messages').set(as('C001'))
      .field('text', 'My size chart').attach('file', FILES.pdf, 'sizes.pdf');
    assert.equal(pdf.body.type, 'document');
    assert.equal((await get('/api/conversations', 'C001')).body[0].last_message, 'My size chart');
  });

  it('checks the message and who sends it', async () => {
    assert.equal((await post('/api/orders/ORD-1001/messages', 'C001', { text: '' })).status, 400);
    const image = await post('/api/orders/ORD-1001/messages', 'C001', { text: 'x', type: 'image' });
    assert.equal(image.body.message, 'Send the picture or PDF as the file field');
    const stranger = await post('/api/orders/ORD-1001/messages', 'C002', { text: 'Hi' });
    assert.equal(stranger.status, 403);
    assert.equal((await get('/api/orders/ORD-1001/messages', 'T002')).status, 403);
    assert.equal((await get('/api/orders/ORD-9999/messages', 'C001')).status, 404);
  });

  it('reads the notifications about a conversation with it', async () => {
    const unread = () => store.collection('notifications').count({ user_id: 'T001', is_read: false });
    await put('/api/notifications/read-all', 'T001');
    await post('/api/orders/ORD-1001/messages', 'C001', { text: 'Hello' });
    await post('/api/chats/T001/messages', 'C001', { text: 'Hello again' });
    await post('/api/chats/T001/messages', 'C002', { text: 'Someone else' });
    await store.collection('notifications').insert({
      id: 'N-order', user_id: 'T001', title: 'New order', body: '', type: 'order', order_id: 'ORD-1001', is_read: false, created_at: '2026-12-26T00:00:00.000Z',
    });
    assert.equal(await unread(), 4);
    await put('/api/chats/C001/messages/read', 'T001');
    // Another customer's message and the order itself are still news.
    assert.equal(await unread(), 2);
  });

  it('marks the messages to the user as read', async () => {
    assert.equal((await put('/api/orders/ORD-1001/messages/read', 'T001')).status, 204);
    assert.equal((await get('/api/conversations', 'T001')).body[0].unread_count, 0);
    assert.equal((await put('/api/orders/ORD-1001/messages/read', 'C002')).status, 403);
  });
});

describe('C2b direct (pre-order) chat', () => {
  it('lets a customer chat with a tailor before any order, and the tailor reply', async () => {
    const res = await post('/api/chats/T003/messages', 'C001', { text: 'Hi, can you make a party dress?' });
    assert.equal(res.status, 201);
    assert.equal(res.body.order_id, null);
    assert.equal(res.body.sender_id, 'C001');
    assert.equal(res.body.receiver_id, 'T003');
    assert.deepEqual(Object.keys(res.body).sort(), [
      'created_at', 'file_url', 'id', 'is_read', 'order_id', 'receiver_id', 'sender_id', 'text', 'type',
    ]);
    const note = await latest('T003');
    assert.equal(note.type, 'message');
    assert.equal(note.chat_with, 'C001', 'the notification points back to this chat');
    assert.equal(note.order_id, null);
    const seen = await get('/api/chats/C001/messages', 'T003');
    assert.deepEqual(seen.body.map((m) => m.text), ['Hi, can you make a party dress?']);
    const reply = await post('/api/chats/C001/messages', 'T003', { text: 'Yes, of course!' });
    assert.equal(reply.body.sender_id, 'T003');
    assert.equal((await get('/api/chats/T003/messages', 'C001')).body.length, 2);
  });

  it('shows the direct thread in both lists and marks it read', async () => {
    await store.collection('orders').deleteMany({ customer_id: 'C001', tailor_id: 'T003' });
    await post('/api/chats/T003/messages', 'C001', { text: 'Hello' });
    const direct = (await get('/api/conversations', 'C001')).body.find((c) => c.other_user_id === 'T003');
    assert.equal(direct.order_id, null);
    assert.equal(direct.garment_type, null);
    assert.equal(direct.last_message, 'Hello');
    const forTailor = (await get('/api/conversations', 'T003')).body.find((c) => c.order_id === null && c.other_user_id === 'C001');
    assert.equal(forTailor.unread_count, 1);
    assert.equal((await put('/api/chats/C001/messages/read', 'T003')).status, 204);
    const after = (await get('/api/conversations', 'T003')).body.find((c) => c.order_id === null && c.other_user_id === 'C001');
    assert.equal(after.unread_count, 0);
  });

  it('keeps the messages before and after an order in one conversation', async () => {
    await store.collection('orders').deleteMany({ customer_id: 'C001', tailor_id: 'T003' });
    await post('/api/chats/T003/messages', 'C001', { text: 'Before the order' });
    const order = { customer_id: 'C001', tailor_id: 'T003', garment_type: 'Kurti', status: 'pending', amount: 1800 };
    await store.collection('orders').insert({ id: 'ORD-9001', ...order, created_at: new Date(Date.now() + 1000).toISOString() });
    await store.collection('orders').insert({ id: 'ORD-9002', ...order, garment_type: 'Party Dress', created_at: new Date(Date.now() + 2000).toISOString() });
    await post('/api/orders/ORD-9001/messages', 'T003', { text: 'About the order' });

    const list = (await get('/api/conversations', 'C001')).body.filter((c) => c.other_user_id === 'T003');
    assert.equal(list.length, 1);
    assert.equal(list[0].order_id, 'ORD-9002', 'the latest order');
    assert.equal(list[0].last_message, 'About the order');
    assert.equal(list[0].unread_count, 1);

    const byUser = (await get('/api/chats/T003/messages', 'C001')).body;
    assert.deepEqual(byUser.map((m) => [m.text, m.order_id]), [['Before the order', null], ['About the order', 'ORD-9001']]);
    assert.deepEqual((await get('/api/orders/ORD-9002/messages', 'C001')).body, byUser);
    await put('/api/orders/ORD-9002/messages/read', 'C001');
    assert.equal((await get('/api/conversations', 'C001')).body.find((c) => c.other_user_id === 'T003').unread_count, 0);
  });

  it('pairs only a customer with a tailor', async () => {
    assert.equal((await post('/api/chats/C002/messages', 'C001', { text: 'hi' })).status, 404, 'customer to customer');
    assert.equal((await post('/api/chats/ZZZ/messages', 'C001', { text: 'hi' })).status, 404, 'unknown user');
    assert.equal((await post('/api/chats/T003/messages', 'C001', { text: '' })).status, 400, 'empty message');
    assert.equal((await request(app).get('/api/chats/T003/messages')).status, 401, 'signed out');
  });
});

describe('C3 reviews', () => {
  const review = (body = {}) => ({ order_id: 'ORD-1002', tailor_id: 'T002', rating: 5, comment: 'Lovely fitting.\nPerfect fitting · On-time delivery', ...body });

  it('saves one review per finished order and updates the rating', async () => {
    const before = await store.collection('users').findById('T002');
    const res = await post('/api/reviews', 'C001', { ...review(), customerId: 'C009', customerName: 'Someone' });
    assert.equal(res.status, 201);
    assert.deepEqual(Object.keys(res.body).sort(), [
      'comment', 'created_at', 'customer_id', 'customer_name', 'id', 'order_id', 'rating', 'tailor_id',
    ]);
    assert.equal(res.body.customer_id, 'C001');
    assert.equal(res.body.customer_name, 'Ayesha K.');
    const after = await store.collection('users').findById('T002');
    assert.equal(after.review_count, before.review_count + 1);
    const note = await latest('T002');
    assert.equal(note.title, 'New review');
    assert.match(note.body, /Ayesha K\. rated order ORD-1002 5 out of 5\. "Lovely fitting\."/);
    const again = await post('/api/reviews', 'C001', review());
    assert.equal(again.status, 409);
    assert.equal(again.body.message, 'Order ORD-1002 already has a review');
  });

  it('refuses an open order, another customer and a bad rating', async () => {
    assert.equal((await post('/api/reviews', 'C001', review({ order_id: 'ORD-1001', tailor_id: 'T001' }))).status, 409);
    assert.equal((await post('/api/reviews', 'C002', review())).status, 403);
    assert.equal((await post('/api/reviews', 'C001', review({ rating: 6 }))).status, 400);
    assert.equal((await post('/api/reviews', 'C001', review({ rating: 4.5 }))).status, 400);
    assert.equal((await post('/api/reviews', 'C001', review({ rating: undefined }))).body.message, 'rating is required');
    assert.equal((await post('/api/reviews', 'C001', review({ tailor_id: 'T001' }))).status, 400);
    assert.equal((await post('/api/reviews', 'T002', review())).status, 403);
    assert.equal((await post('/api/reviews', 'C001', review({ comment: '' }))).status, 201, 'the comment may be empty');
  });

  it("lists a tailor's published reviews, newest first", async () => {
    const res = await get('/api/tailors/T004/reviews', 'C001');
    assert.equal(res.status, 200);
    assert.ok(!res.body.some((r) => r.id === 'REV006'), 'a flagged review is hidden');
    for (let i = 1; i < res.body.length; i += 1) assert.ok(res.body[i - 1].created_at >= res.body[i].created_at);
    const sana = await get('/api/tailors/T001/reviews', 'T001');
    assert.deepEqual(sana.body.map((r) => r.id), ['REV001', 'REV002', 'REV010']);
    assert.equal(sana.body[0].order_id, 'ORD-1012');
    assert.equal((await get('/api/tailors/C001/reviews', 'C001')).status, 404);
  });
});

describe('C2 sharing a try-on preview', () => {
  // ORD-1001 is between C001 and its tailor.
  async function readyPreview() {
    const photo = await sharp({ create: { width: 400, height: 500, channels: 3, background: '#887766' } }).jpeg().toBuffer();
    const { body } = await request(app).post('/api/ai/try-on').set(as('C001')).set('Idempotency-Key', randomUUID())
      .field('style', 'frock').field('consent', 'true').field('disclosure_version', 'mock-1')
      .attach('person', photo, 'a.jpg').attach('fabric', photo, 'b.jpg');
    await previews.idle();
    return body.id;
  }
  const path = (url) => new URL(url).pathname;

  it('is opened by the customer and the tailor of the order, and by nobody else', async () => {
    const order = await store.collection('orders').findOne({ customer_id: 'C001' });
    const other = order.tailor_id === 'T002' ? 'T001' : 'T002';
    const url = `/api/orders/${order.id}/messages`;
    const id = await readyPreview();
    const sent = await post(url, 'C001', { try_on_id: id, text: 'Frock' });
    assert.equal(sent.status, 201);
    assert.equal(sent.body.type, 'image');
    assert.deepEqual(Object.keys(sent.body).sort(),
      ['created_at', 'file_url', 'id', 'is_read', 'order_id', 'receiver_id', 'sender_id', 'text', 'type']);
    const file = path(sent.body.file_url);
    assert.equal(file, `${url}/${sent.body.id}/file`);

    for (const user of ['C001', order.tailor_id]) {
      const res = await get(file, user);
      assert.equal(res.status, 200);
      assert.equal(res.headers['content-type'], 'image/jpeg');
      assert.equal(res.headers['cache-control'], 'private, no-store');
    }
    for (const user of ['C002', other]) assert.equal((await get(file, user)).status, 403);
    assert.ok([401, 403].includes((await get(file, 'AD001')).status), 'not for the admin either');
    assert.equal((await request(app).get(file)).status, 401);

    const { preview_file: name } = await store.collection('messages').findById(sent.body.id);
    for (const guess of [`/uploads/chat/${name}`, `/uploads/${name}`, `/uploads/../private/try-on/shared/${name}`]) {
      assert.equal((await request(app).get(guess)).status, 404);
    }
    // Another order of the same customer does not lead to it.
    const second = (await store.collection('orders').find({ customer_id: 'C001' })).find((o) => o.id !== order.id);
    if (second) assert.equal((await get(`/api/orders/${second.id}/messages/${sent.body.id}/file`, 'C001')).status, 404);

    // The copy in the chat stays when the preview is deleted.
    assert.equal((await request(app).delete(`/api/ai/try-on/${id}`).set(as('C001'))).status, 204);
    await previews.sweep();
    assert.equal((await get(file, order.tailor_id)).status, 200);
  });

  it("refuses someone else's preview, one that is gone and one that does not exist", async () => {
    const id = await readyPreview();
    const foreign = await store.collection('orders').findOne({ customer_id: 'C002' });
    assert.equal((await post(`/api/orders/${foreign.id}/messages`, 'C002', { try_on_id: id })).status, 404);
    const own = await store.collection('orders').findOne({ customer_id: 'C001' });
    const url = `/api/orders/${own.id}/messages`;
    const before = await store.collection('messages').count();
    assert.equal((await post(url, own.tailor_id, { try_on_id: id })).status, 404);
    assert.equal((await post(url, 'C001', { try_on_id: 'TRY9999' })).status, 404);
    await store.collection('try_ons').updateById(id, { expires_at: new Date(0).toISOString() });
    assert.equal((await post(url, 'C001', { try_on_id: id })).status, 410);
    assert.equal(await store.collection('messages').count(), before);
  });
});
