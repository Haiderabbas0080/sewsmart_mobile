'use strict';

// Checks the store against a real MongoDB. Skipped unless MONGODB_TEST_URI
// names a database the test may empty, for example in PowerShell:
//
//   $env:MONGODB_TEST_URI = 'mongodb://127.0.0.1:27017/sewsmart_test'; npm test
//
// Never point it at the database in .env: the test deletes everything in it.

const { describe, it, before, after } = require('node:test');
const assert = require('node:assert/strict');

const { store, freshData } = require('./helpers');

const uri = (process.env.MONGODB_TEST_URI || '').trim();

describe('a real MongoDB', { skip: uri ? false : 'set MONGODB_TEST_URI to run it' }, () => {
  before(async () => {
    await store.connect(uri);
    await freshData();
  });

  after(async () => {
    await store.reset();
    await store.close();
  });

  it('keeps the demo data and every change after reconnecting', async () => {
    await store.collection('orders').updateById('ORD-1001', { status: 'qualityCheck' });
    await store.collection('notifications').insert({ id: 'N9000', user_id: 'C001', title: 'Saved?', is_read: false });
    const users = await store.collection('users').count();

    const restarted = new store.Store();
    await restarted.connect(uri);
    try {
      assert.equal(await restarted.collection('users').count(), users);
      assert.equal((await restarted.collection('orders').findById('ORD-1001')).status, 'qualityCheck');
      assert.equal((await restarted.collection('notifications').findById('N9000')).title, 'Saved?');
      assert.equal((await restarted.collection('users').findById('C001')).name, 'Ayesha Khan');
    } finally {
      await restarted.close();
    }
  });

  it('says clearly when MongoDB cannot be reached', async () => {
    const other = new store.Store();
    await assert.rejects(other.connect('mongodb://127.0.0.1:1/nothing'), /Cannot reach MongoDB/);
  });
});
