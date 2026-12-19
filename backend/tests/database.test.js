'use strict';

// How the store saves data in MongoDB. These tests use a small stand-in for a
// MongoDB database, so they run without one. tests/mongodb.test.js runs the
// same kind of checks against a real MongoDB when MONGODB_TEST_URI is set.

const { describe, it, beforeEach } = require('node:test');
const assert = require('node:assert/strict');

const { request, store, createApp, freshData, bearer, tokenFor } = require('./helpers');

const { Store } = store;

// Just the MongoDB calls the store makes, kept in maps.
class StandInCollection {
  constructor() {
    this.docs = new Map();
    this.failNext = false;
  }

  #maybeFail() {
    if (this.failNext) {
      this.failNext = false;
      throw new Error('MongoDB is not answering');
    }
  }

  async insertOne(doc) {
    this.#maybeFail();
    if (this.docs.has(doc._id)) throw new Error(`E11000 duplicate key ${doc._id}`);
    this.docs.set(doc._id, structuredClone(doc));
  }

  async insertMany(docs) {
    this.#maybeFail();
    for (const doc of docs) await this.insertOne(doc);
  }

  async replaceOne(filter, doc) {
    this.#maybeFail();
    await new Promise((resolve) => setTimeout(resolve, Math.random() * 5));
    if (this.docs.has(filter._id)) this.docs.set(filter._id, structuredClone(doc));
  }

  async deleteOne(filter) {
    this.#maybeFail();
    this.docs.delete(filter._id);
  }

  async deleteMany(filter) {
    this.#maybeFail();
    if (!filter._id) this.docs.clear();
    else for (const id of filter._id.$in) this.docs.delete(id);
  }

  find() {
    return { toArray: async () => [...this.docs.values()].map((doc) => structuredClone(doc)) };
  }
}

class StandInDatabase {
  constructor() {
    this.databaseName = 'sewsmart_test';
    this.collections = new Map();
  }

  collection(name) {
    if (!this.collections.has(name)) this.collections.set(name, new StandInCollection());
    return this.collections.get(name);
  }

  listCollections() {
    return { toArray: async () => [...this.collections.keys()].map((name) => ({ name })) };
  }
}

let db;

beforeEach(async () => {
  db = new StandInDatabase();
  await store.useDatabase(db);
  await freshData();
});

describe('saving in MongoDB', () => {
  it('saves the demo data with the id as _id', async () => {
    const users = db.collection('users');
    assert.equal(users.docs.size, await store.collection('users').count());
    const ayesha = users.docs.get('C001');
    assert.equal(ayesha._id, 'C001');
    assert.equal(ayesha.id, undefined);
    assert.equal(ayesha.name, 'Ayesha Khan');
  });

  it('writes every change before answering', async () => {
    const orders = store.collection('orders');
    await orders.updateById('ORD-1001', { status: 'qualityCheck' });
    assert.equal(db.collection('orders').docs.get('ORD-1001').status, 'qualityCheck');
    await orders.insert({ id: 'ORD-5000', status: 'pending' });
    assert.ok(db.collection('orders').docs.has('ORD-5000'));
    await orders.deleteById('ORD-5000');
    assert.ok(!db.collection('orders').docs.has('ORD-5000'));
    await orders.deleteMany({ status: 'cancelled' });
    assert.ok(![...db.collection('orders').docs.values()].some((doc) => doc.status === 'cancelled'));
  });

  it('keeps the order of quick changes to the same document', async () => {
    const orders = store.collection('orders');
    await Promise.all(['accepted', 'inProgress', 'qualityCheck', 'readyForDelivery'].map(
      (status) => orders.updateById('ORD-1003', { status }),
    ));
    assert.equal((await orders.findById('ORD-1003')).status, 'readyForDelivery');
    assert.equal(db.collection('orders').docs.get('ORD-1003').status, 'readyForDelivery');
  });

  it('undoes a change that MongoDB did not save', async () => {
    const orders = store.collection('orders');
    db.collection('orders').failNext = true;
    await assert.rejects(orders.updateById('ORD-1001', { status: 'delivered' }), /not answering/);
    assert.equal((await orders.findById('ORD-1001')).status, 'inProgress');
    db.collection('orders').failNext = true;
    await assert.rejects(orders.insert({ id: 'ORD-6000', status: 'pending' }));
    assert.equal(await orders.findById('ORD-6000'), null);
    db.collection('orders').failNext = true;
    await assert.rejects(orders.deleteById('ORD-1001'));
    assert.ok(await orders.findById('ORD-1001'));
  });

  it('loads everything again after a restart', async () => {
    const app = createApp();
    const res = await request(app)
      .post('/api/admin/settings/categories')
      .set(bearer(tokenFor('AD001')))
      .send({ name: 'Uniforms' });
    assert.equal(res.status, 201);

    const restarted = new Store();
    const loaded = await restarted.useDatabase(db);
    assert.ok(loaded > 0);
    const settings = await restarted.collection('settings').findById('platform');
    assert.ok(settings.categories.includes('Uniforms'));
    assert.equal(await restarted.collection('users').count(), await store.collection('users').count());
    assert.equal((await restarted.collection('users').findById('T001')).business_name, "Sana's Couture");
    assert.equal(restarted.isEmpty(), false);
  });

  it('empties the database before seeding again', async () => {
    await store.collection('orders').insert({ id: 'ORD-7000', status: 'pending' });
    await freshData();
    assert.ok(!db.collection('orders').docs.has('ORD-7000'));
    assert.equal(db.collection('orders').docs.size, 24);
  });
});
