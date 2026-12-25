'use strict';

// U1 the start-up upgrade of older data (src/db/upgrade.js).

const { describe, it, beforeEach } = require('node:test');
const assert = require('node:assert/strict');

const fs = require('node:fs');
const path = require('node:path');

const { config, store, freshData, FILES } = require('./helpers');
const { upgradeData } = require('../src/db/upgrade');

beforeEach(freshData);

describe('U1 payment status of older orders', () => {
  it('takes it from the payments and leaves set ones alone', async () => {
    const orders = store.collection('orders');
    const payments = store.collection('payments');
    const base = { customer_id: 'C001', tailor_id: 'T001', garment_type: 'Lawn Suit', amount: 2000, created_at: new Date().toISOString() };
    await orders.insert({ id: 'ORD-9001', status: 'pending', ...base });
    await orders.insert({ id: 'ORD-9002', status: 'pending', ...base });
    await orders.insert({ id: 'ORD-9003', status: 'rejected', ...base });
    await orders.insert({ id: 'ORD-9004', status: 'pending', payment_status: 'unpaid', ...base });
    await payments.insert({ id: 'PAY-9002', order_id: 'ORD-9002', amount: 2000, status: 'completed' });
    await payments.insert({ id: 'PAY-9003', order_id: 'ORD-9003', amount: 2000, status: 'refunded' });
    await payments.insert({ id: 'PAY-9004', order_id: 'ORD-9004', amount: 2000, status: 'completed' });

    const result = await upgradeData();
    assert.ok(result.orders >= 3);
    assert.equal((await orders.findById('ORD-9001')).payment_status, 'unpaid');
    assert.equal((await orders.findById('ORD-9002')).payment_status, 'paid');
    assert.equal((await orders.findById('ORD-9003')).payment_status, 'refunded');
    assert.equal((await orders.findById('ORD-9004')).payment_status, 'unpaid', 'a set status is not changed');
    assert.equal((await upgradeData()).orders, 0, 'a second run changes nothing');
  });
});

describe('U2 demo pictures and private documents', () => {
  it('adds the pictures and moves the documents out of the public folder, once', async () => {
    await store.collection('portfolio').updateById('PF001', { image_url: '' });
    const from = path.join(config.uploadDir, 'documents');
    fs.mkdirSync(from, { recursive: true });
    fs.writeFileSync(path.join(from, 'front.jpg'), FILES.jpg);
    await store.collection('verifications').updateById('VR001', {
      documents: [{ type: 'cnicFront', url: 'http://10.0.2.2:5000/uploads/documents/front.jpg' }, { type: 'cnicBack', url: '' }],
    });

    const result = await upgradeData();
    assert.equal(result.pictures, 1);
    assert.equal(result.documents, 1);
    assert.equal((await store.collection('portfolio').findById('PF001')).image_url, '/demo/portfolio/PF001.jpg');
    assert.deepEqual((await store.collection('verifications').findById('VR001')).documents,
      [{ type: 'cnicFront', file: 'front.jpg' }, { type: 'cnicBack', file: null }]);
    assert.ok(!fs.existsSync(path.join(from, 'front.jpg')));
    assert.ok(fs.existsSync(path.join(config.privateUploadDir, 'documents', 'front.jpg')));
    const again = await upgradeData();
    assert.deepEqual([again.pictures, again.documents], [0, 0]);
  });
});
