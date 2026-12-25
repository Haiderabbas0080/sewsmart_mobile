'use strict';

// Payments and earnings, issue #19 (docs/API.md 3.1, 3.7 and 3.12).

const { describe, it, beforeEach } = require('node:test');
const assert = require('node:assert/strict');

const { request, store, createApp, freshData, tokenFor, bearer } = require('./helpers');

const app = createApp();
const as = (id) => bearer(tokenFor(id));
const get = (url, id) => request(app).get(url).set(as(id));
const post = (url, id, body = {}) => request(app).post(url).set(as(id)).send(body);
const put = (url, id, body = {}) => request(app).put(url).set(as(id)).send(body);
const del = (url, id) => request(app).delete(url).set(as(id));
const DAY_MS = 24 * 60 * 60 * 1000;

beforeEach(async () => {
  await freshData();
});

describe('P1 order payment', () => {
  it('pays a new order with the amount of the order and tells both sides', async () => {
    const placed = await post('/api/orders', 'C001', { tailor_id: 'T001', garment_type: 'Formal Shirt', measurements: '36-30-38' });
    const res = await post('/api/payments', 'C001', { order_id: placed.body.id, method: 'jazzCash', amount: 5 });
    assert.equal(res.status, 201);
    assert.deepEqual(Object.keys(res.body).sort(), [
      'amount', 'created_at', 'customer_id', 'id', 'method', 'order_id', 'status', 'tailor_id', 'transaction_id',
    ]);
    assert.equal(res.body.id, 'PAY-1025');
    assert.equal(res.body.transaction_id, 'TXN-8025');
    assert.equal(res.body.amount, 1700);
    assert.equal(res.body.status, 'completed');
    const [tailorNote] = await store.collection('notifications').find({ user_id: 'T001', type: 'payment' });
    assert.equal(tailorNote.body, `Ayesha Khan paid Rs 1700 for order ${placed.body.id}.`);
    const customerNotes = await store.collection('notifications').find({ user_id: 'C001', type: 'payment' });
    assert.ok(customerNotes.some((note) => note.body === `Rs 1700 paid for order ${placed.body.id}. Transaction TXN-8025.`));
  });

  it('completes a payment that was left pending instead of adding one', async () => {
    const res = await post('/api/payments', 'C002', { order_id: 'ORD-1003', method: 'card' });
    assert.equal(res.status, 201);
    assert.equal(res.body.id, 'PAY-1003');
    assert.equal(res.body.method, 'card');
    assert.equal(await store.collection('payments').count({ order_id: 'ORD-1003' }), 1);
    assert.equal((await post('/api/payments', 'C002', { order_id: 'ORD-1003', method: 'card' })).status, 409);
  });

  it('refuses a paid, cancelled or other customer\'s order and cash on delivery', async () => {
    assert.equal((await post('/api/payments', 'C001', { order_id: 'ORD-1001', method: 'card' })).body.message, 'Order ORD-1001 is already paid');
    assert.equal((await post('/api/payments', 'C002', { order_id: 'ORD-1019', method: 'card' })).status, 409);
    assert.equal((await post('/api/payments', 'C001', { order_id: 'ORD-1003', method: 'card' })).status, 404);
    const cod = await post('/api/payments', 'C002', { order_id: 'ORD-1003', method: 'cashOnDelivery' });
    assert.equal(cod.status, 400);
    assert.match(cod.body.message, /method must be one of: jazzCash, easyPaisa, bank, card/);
    assert.equal((await post('/api/payments', 'T001', { order_id: 'ORD-1003', method: 'card' })).status, 403);
  });
});

describe('P2 saved payment methods', () => {
  it('lists the default first', async () => {
    const res = await get('/api/payment-methods', 'C001');
    assert.equal(res.status, 200);
    assert.deepEqual(res.body, [
      { id: 'PM001', type: 'jazzCash', detail: '0301-2345678', account_name: 'Ayesha Khan', expiry: null, is_default: true },
      { id: 'PM002', type: 'cashOnDelivery', detail: '', account_name: '', expiry: null, is_default: false },
    ]);
  });

  it('keeps only the last four digits of a card', async () => {
    const res = await post('/api/payment-methods', 'C001', { type: 'card', account_number: '4111 1111 1111 1234', account_name: 'Ayesha Khan' });
    assert.equal(res.status, 201);
    assert.equal(res.body.id, 'PM004');
    assert.equal(res.body.detail, '•••• 1234');
    assert.equal(res.body.is_default, false);
    const stored = await store.collection('payment_methods').findById('PM004');
    assert.ok(!JSON.stringify(stored).includes('4111'), 'the full card number is not stored');
  });

  it('keeps a card expiry and refuses an expired card', async () => {
    const ok = await post('/api/payment-methods', 'C003', { type: 'card', account_number: '4111111111111111', account_name: 'Hina Malik', expiry: '12/99' });
    assert.equal(ok.status, 201);
    assert.equal(ok.body.expiry, '12/99');
    const old = await post('/api/payment-methods', 'C003', { type: 'card', account_number: '5500000000000004', account_name: 'Hina Malik', expiry: '01/20' });
    assert.equal(old.status, 400);
    assert.equal(old.body.message, 'This card has expired');
    assert.equal((await post('/api/payment-methods', 'C003', { type: 'card', account_number: '5500000000000004', account_name: 'Hina', expiry: '13/30' })).status, 400);
  });

  it('edits a saved method', async () => {
    const card = await post('/api/payment-methods', 'C003', { type: 'card', account_number: '4111111111111111', account_name: 'Hina', expiry: '12/98' });
    const edited = await put(`/api/payment-methods/${card.body.id}`, 'C003', { account_name: 'Hina Malik', expiry: '11/99' });
    assert.equal(edited.status, 200);
    assert.equal(edited.body.account_name, 'Hina Malik');
    assert.equal(edited.body.expiry, '11/99');
    assert.equal(edited.body.detail, '•••• 1111', 'the number is kept when left out');
    assert.equal((await put(`/api/payment-methods/${card.body.id}`, 'C003', { expiry: '01/20' })).status, 400);
    assert.equal((await put(`/api/payment-methods/${card.body.id}`, 'C001', { account_name: 'X' })).status, 404);
    const wallet = await put('/api/payment-methods/PM001', 'C001', { account_number: '0302-1112223' });
    assert.equal(wallet.body.detail, '0302-1112223');
    assert.equal((await put('/api/payment-methods/PM001', 'C001', {})).status, 400);
  });

  it('makes the first method the default and refuses duplicates', async () => {
    const first = await post('/api/payment-methods', 'C003', { type: 'easyPaisa', account_number: '03455551234', account_name: 'Hina Malik' });
    assert.equal(first.body.is_default, true);
    assert.equal(first.body.detail, '0345-5551234');
    assert.equal((await post('/api/payment-methods', 'C003', { type: 'easyPaisa', account_number: '0345-5551234', account_name: 'Hina' })).status, 409);
    assert.equal((await post('/api/payment-methods', 'C001', { type: 'cashOnDelivery' })).body.message, 'Cash on delivery is already saved');
  });

  it('checks each type', async () => {
    const send = (body) => post('/api/payment-methods', 'C003', { account_name: 'Hina Malik', ...body });
    assert.equal((await send({ type: 'card', account_number: '1234' })).status, 400);
    assert.equal((await send({ type: 'jazzCash', account_number: '12345' })).status, 400);
    assert.equal((await send({ type: 'bank', account_number: 'abc' })).status, 400);
    assert.equal((await send({ type: 'paypal', account_number: '03001234567' })).status, 400);
    assert.equal((await send({ type: 'jazzCash', account_number: '03001234567', account_name: '' })).status, 400);
    assert.equal((await send({ type: 'bank', account_number: '0011-22334455' })).status, 201);
  });

  it('moves the default and keeps it until another is chosen', async () => {
    assert.equal((await del('/api/payment-methods/PM001', 'C001')).status, 409);
    const moved = await put('/api/payment-methods/PM002/default', 'C001');
    assert.equal(moved.body.is_default, true);
    assert.equal((await del('/api/payment-methods/PM001', 'C001')).status, 204);
    assert.equal((await del('/api/payment-methods/PM002', 'C001')).status, 204, 'the last method can go');
    assert.equal((await del('/api/payment-methods/PM003', 'C001')).status, 404);
    assert.equal((await get('/api/payment-methods', 'T001')).status, 403);
  });
});

describe('P3 tailor earnings', () => {
  it("works out the tailor's share after the commission", async () => {
    const res = await get('/api/tailors/T001/earnings', 'T001');
    assert.equal(res.status, 200);
    // Completed orders 22000 + 12500 + 1700, less 8.5%.
    assert.equal(res.body.total, 20130 + 11438 + 1556);
    // Paid open orders: ORD-1001 18500 and ORD-1008 9800. ORD-1003 is not paid.
    assert.equal(res.body.pending, 16928 + 8967);
    assert.equal(res.body.withdrawn, 12400 + 9800);
    assert.equal(res.body.requested, 0);
    assert.equal(res.body.available, 33124 - 22200);
    assert.equal(res.body.commission_rate, 8.5);
    assert.equal(res.body.monthly.length, 6);
    assert.deepEqual(Object.keys(res.body.monthly[0]).sort(), ['amount', 'label', 'month', 'orders']);
    assert.match(res.body.monthly[5].month, /^\d{4}-\d{2}$/);
    assert.equal(res.body.monthly.reduce((sum, m) => sum + m.orders, 0) <= 3, true);
  });

  it('counts an order once the customer completes it, and live stream gifts', async () => {
    await put('/api/orders/ORD-1005/status', 'C003', { status: 'completed' });
    await store.collection('stream_gifts').insert({ id: 'SG900', tailor_id: 'T002', amount: 500, created_at: new Date().toISOString() });
    const res = await get('/api/tailors/T002/earnings', 'T002');
    const month = res.body.monthly[5];
    assert.equal(month.amount, res.body.this_month);
    assert.ok(res.body.this_month >= Math.round(2400 * 0.915) + 500);
    assert.ok(month.orders >= 1);
  });

  it('shows a tailor their own figures only', async () => {
    assert.equal((await get('/api/tailors/T002/earnings', 'T001')).status, 403);
    assert.equal((await get('/api/tailors/T001/earnings', 'C001')).status, 403);
  });
});

describe('P5 payout accounts', () => {
  const wallet = { type: 'jazzCash', account_number: '03023456789', account_name: 'Sana Fatima' };

  it('lists the default first with the fields PayoutAccount reads', async () => {
    const res = await get('/api/payout-accounts', 'T001');
    assert.deepEqual(res.body, [{
      id: 'PA001', type: 'bank', account_number: '0123-4567890', account_name: 'Sana Fatima',
      bank_name: 'HBL', iban: 'PK36HABB0000123456789012', is_default: true,
    }]);
  });

  it('adds wallets and banks with their own checks', async () => {
    const res = await post('/api/payout-accounts', 'T001', wallet);
    assert.equal(res.status, 201);
    assert.equal(res.body.id, 'PA002');
    assert.equal(res.body.account_number, '0302-3456789');
    assert.equal(res.body.is_default, false);
    assert.equal((await post('/api/payout-accounts', 'T001', wallet)).status, 409);
    const bank = { type: 'bank', account_number: '1234567890', account_name: 'Mehak Ali' };
    assert.equal((await post('/api/payout-accounts', 'T002', bank)).body.message, 'bank_name is required');
    assert.equal((await post('/api/payout-accounts', 'T002', { ...bank, bank_name: 'MCB', iban: 'PK12' })).status, 400);
    const ok = await post('/api/payout-accounts', 'T002', { ...bank, bank_name: 'MCB', iban: 'pk36 mucb 0000 1234 5678 9012' });
    assert.equal(ok.body.iban, 'PK36MUCB0000123456789012');
    assert.equal(ok.body.is_default, true);
    assert.equal((await post('/api/payout-accounts', 'C001', wallet)).status, 403);
  });

  it('moves the default and keeps it until another is chosen', async () => {
    await post('/api/payout-accounts', 'T001', wallet);
    assert.equal((await del('/api/payout-accounts/PA001', 'T001')).status, 409);
    assert.equal((await put('/api/payout-accounts/PA002/default', 'T001')).body.is_default, true);
    assert.equal((await del('/api/payout-accounts/PA001', 'T001')).status, 204);
    assert.equal((await del('/api/payout-accounts/PA002', 'T002')).status, 404);
  });
  it('edits a saved account but not its type', async () => {
    const res = await put('/api/payout-accounts/PA001', 'T001', {
      type: 'jazzCash', account_number: '9876543210', account_name: 'Sana F.', bank_name: 'Meezan', iban: '',
    });
    assert.equal(res.status, 200);
    assert.equal(res.body.type, 'bank');
    assert.equal(res.body.account_number, '9876543210');
    assert.equal(res.body.bank_name, 'Meezan');
    assert.equal(res.body.iban, null);
    assert.equal(res.body.is_default, true);
    await post('/api/payout-accounts', 'T001', wallet);
    const clash = await put('/api/payout-accounts/PA002', 'T001', { account_number: '0302-3456789', account_name: 'Sana' });
    assert.equal(clash.status, 200, 'its own number is not a clash');
    await post('/api/payout-accounts', 'T001', { ...wallet, account_number: '03111111111' });
    assert.equal((await put('/api/payout-accounts/PA003', 'T001', { account_number: '03023456789', account_name: 'Sana' })).status, 409);
    assert.equal((await put('/api/payout-accounts/PA001', 'T002', { account_number: '1234567890', account_name: 'X', bank_name: 'MCB' })).status, 404);
  });
});

describe('P6 withdrawals', () => {
  it('lists past payouts, newest first', async () => {
    const res = await get('/api/withdrawals', 'T001');
    assert.deepEqual(res.body.map((w) => [w.id, w.amount, w.status]), [['WD002', 9800, 'paid'], ['WD001', 12400, 'paid']]);
    assert.ok(res.body[0].paid_at > res.body[0].requested_at);
    assert.equal(res.body[0].account.bank_name, 'HBL');
  });

  it('withdraws the whole available balance by default', async () => {
    const res = await post('/api/withdrawals', 'T001');
    assert.equal(res.status, 201);
    assert.equal(res.body.id, 'WD003');
    assert.equal(res.body.amount, 10924);
    assert.equal(res.body.status, 'pending');
    assert.equal(res.body.paid_at, null);
    const after = await get('/api/tailors/T001/earnings', 'T001');
    assert.equal(after.body.requested, 10924);
    assert.equal(after.body.available, 0);
    const again = await post('/api/withdrawals', 'T001');
    assert.equal(again.status, 400);
    assert.equal(again.body.message, 'Your available balance is Rs 0. The minimum withdrawal is Rs 500');
  });

  it('checks the amount and the payout account', async () => {
    assert.equal((await post('/api/withdrawals', 'T001', { amount: 499 })).body.message, 'The minimum withdrawal is Rs 500');
    assert.equal((await post('/api/withdrawals', 'T001', { amount: 20000 })).body.message, 'You can withdraw up to Rs 10924');
    assert.equal((await post('/api/withdrawals', 'T001', { amount: 4200 })).body.amount, 4200);
    const none = await post('/api/withdrawals', 'T002', { amount: 600 });
    assert.equal(none.status, 409);
    assert.equal(none.body.message, 'Add a payout account first');
  });

  it('keeps a withdrawal pending until the admin pays it', async () => {
    const requested = new Date(Date.now() - 10 * DAY_MS).toISOString();
    await store.collection('withdrawals').insert({
      id: 'WD050', user_id: 'T001', amount: 1000, status: 'pending', requested_at: requested, paid_at: null, account: null,
    });
    const item = (await get('/api/withdrawals', 'T001')).body.find((w) => w.id === 'WD050');
    assert.equal(item.status, 'pending');
    assert.equal(item.paid_at, null);
    assert.equal((await get('/api/tailors/T001/earnings', 'T001')).body.requested, 1000);
  });
});
