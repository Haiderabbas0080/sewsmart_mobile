'use strict';

// The try-on's promises about money, against a real MongoDB and with real
// processes that stop halfway. Skipped unless MONGODB_TEST_URI is set, see
// mongodb.test.js. It uses a database of its own next to that one, whose name
// ends in _try_on, and drops it afterwards. Nothing here reaches Google.

const { describe, it, before, beforeEach, after } = require('node:test');
const assert = require('node:assert/strict');
const { execFile, spawn } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { promisify } = require('node:util');
const { randomUUID } = require('node:crypto');
const { MongoClient } = require('mongodb');
const express = require('express');
const sharp = require('sharp');

const { request, config, store, freshData, tokenFor, bearer } = require('./helpers');
const { errorHandler } = require('../src/middleware/errors');
const { createTryOnRouter } = require('../src/modules/try-on');

const base = (process.env.MONGODB_TEST_URI || '').trim();
const HELPER = path.join(__dirname, 'support', 'try-on-process.js');

function ownDatabase(uri) {
  const url = new URL(uri);
  if (!/^\/[^/]*test[^/]*$/.test(url.pathname)) throw new Error('MONGODB_TEST_URI must name a database with "test" in its name');
  url.pathname += '_try_on';
  return url.toString();
}

describe('try-on on a real MongoDB', { skip: base ? false : 'set MONGODB_TEST_URI to run it' }, () => {
  let uri;
  let client;
  let photo;
  const db = () => client.db();
  const user = bearer(tokenFor('C001'));

  function appWith(render, extra = {}, changes = {}) {
    let calls = 0;
    const provider = {
      name: `stand-in-${randomUUID()}`, model: 'stand-in', isMock: true, reservedUsd: 0.1, costOf: () => null, ...extra,
      render: (input) => { calls += 1; return render ? render(input) : Promise.resolve({ bytes: photo }); },
    };
    const router = createTryOnRouter({ provider, settings: { ...config.tryOn, ...changes } });
    const app = express().use('/api', router).use(errorHandler);
    return { app, previews: router.previews, provider, calls: () => calls };
  }
  const send = (app, { key = randomUUID(), style = 'frock' } = {}) => request(app).post('/api/ai/try-on').set(user)
    .set('Idempotency-Key', key).field('style', style).field('consent', 'true').field('disclosure_version', 'mock-1')
    .attach('person', photo, 'a.jpg').attach('fabric', photo, 'b.jpg');
  async function reconnect() {
    await store.close();
    await store.connect(uri);
  }

  before(async () => {
    uri = ownDatabase(base);
    client = await new MongoClient(uri).connect();
    photo = await sharp({ create: { width: 600, height: 800, channels: 3, background: '#556677' } }).jpeg().toBuffer();
    await db().dropDatabase();
    await store.connect(uri);
  });
  beforeEach(() => freshData());
  after(async () => {
    await store.close();
    await db().dropDatabase();
    await client.close();
  });

  it('runs on a standalone server or a replica set', async () => {
    assert.equal(store.persistent, true);
    assert.equal((await db().admin().command({ hello: 1 })).isWritablePrimary, true);
  });

  it('never gives out more attempts than the limit to several processes', async () => {
    const run = promisify(execFile);
    const taken = await Promise.all([1, 2, 3, 4].map(() => run(process.execPath, [HELPER, 'reserve', uri, 'race'])));
    assert.equal(taken.reduce((sum, { stdout }) => sum + Number(stdout), 0), 7);
    assert.equal((await db().collection('spending').findOne({ _id: 'race' })).count, 7);
  });

  it('keeps the budget between processes too', async () => {
    const other = new store.Store();
    await other.connect(uri);
    const limits = { cost: 0.1, maxCount: 100, maxCost: 0.5 };
    const taken = await Promise.all([store, other, store, other, store, other, store, other]
      .map((s) => s.reserveSpending('money', limits)));
    await other.close();
    assert.equal(taken.filter(Boolean).length, 5);
  });

  it('keeps the count through npm run seed and a restart', async () => {
    const { app, previews } = appWith(null, {}, { projectLimit: 1 });
    assert.equal((await send(app)).status, 202);
    await previews.idle();
    await store.collection('try_on_tests').insert({ id: 'KEEP' });
    await freshData();
    await reconnect();
    assert.equal(await store.collection('try_ons').count(), 0);
    assert.equal((await send(app)).body.code, 'project_limit');
    assert.equal(await store.collection('try_on_tests').count(), 1);

    // A database with nothing but these still gets the demo data.
    await store.reset();
    await reconnect();
    assert.equal(store.isEmpty(), true);
  });

  it('makes one preview for the same key, sent at once and after a restart', async () => {
    const made = appWith();
    const key = randomUUID();
    const answers = await Promise.all([1, 2, 3, 4].map(() => send(made.app, { key })));
    await made.previews.idle();
    assert.equal(new Set(answers.map((res) => res.body.id)).size, 1);
    assert.equal(await db().collection('try_ons').countDocuments(), 1);
    await reconnect();
    const again = await send(made.app, { key });
    assert.deepEqual([again.status, again.body.status], [200, 'ready']);
    assert.equal(made.calls(), 1);
    assert.equal((await made.previews.spending()).count, 1);
  });

  it('has the attempt in MongoDB before the image service is called', async () => {
    let seen;
    const { app, previews, provider } = appWith(async () => {
      seen = {
        record: await db().collection('try_ons').findOne({}),
        spending: await db().collection('spending').findOne({ _id: `try_on:${provider.name}` }),
      };
      return { bytes: photo };
    });
    await send(app);
    await previews.idle();
    assert.equal(seen.record.status, 'generating');
    assert.ok(seen.record.attempted_at);
    assert.deepEqual([seen.spending.count, seen.spending.cost], [1, 0.1]);
  });

  it('recovers when the server is killed while previews are being made', async () => {
    const child = spawn(process.execPath, [HELPER, 'make', uri, 'killed'], { stdio: ['ignore', 'pipe', 'inherit'] });
    await new Promise((resolve, reject) => {
      child.stdout.once('data', resolve);
      child.once('exit', () => reject(new Error('It ended too soon')));
    });
    const gone = new Promise((resolve) => { child.once('exit', resolve); });
    child.kill('SIGKILL');
    await gone;
    await reconnect();
    const { app, calls } = appWith(null, { name: 'killed' });
    const list = (await request(app).get('/api/ai/try-on').set(user)).body;
    assert.deepEqual(list.map((p) => [p.status, p.code]).sort(), [['failed', 'not_started'], ['uncertain', 'interrupted']]);
    assert.equal(calls(), 0, 'nothing is made again');
    assert.equal((await store.spending('try_on:killed')).count, 2, 'both stay counted');
  });

  it('deletes an expired picture after a restart', async () => {
    const { app, previews } = appWith();
    const { id } = (await send(app)).body;
    await previews.idle();
    const file = path.join(config.tryOn.privateDir, `${id}.jpg`);
    assert.ok(fs.existsSync(file));
    await db().collection('try_ons').updateOne({ _id: id }, { $set: { expires_at: new Date(0).toISOString() } });
    await reconnect();
    await previews.sweep();
    assert.equal(fs.existsSync(file), false);
    assert.equal((await db().collection('try_ons').findOne({ _id: id })).status, 'expired');
  });
});
