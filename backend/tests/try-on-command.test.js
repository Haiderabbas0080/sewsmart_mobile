'use strict';

// The command npm run tryon:test, with a stand-in for the image service.

const { describe, it, before, beforeEach } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');

const { config, store, freshData } = require('./helpers');
const { run } = require('../scripts/make-preview');
const { ProviderError } = require('../src/modules/try-on/providers/errors');

const root = fs.mkdtempSync(path.join(config.uploadDir, 'command-'));
const usage = { promptTokenCount: 1000, candidatesTokenCount: 1120 };
let number = 0;
let picture;

function setUp({ render, settings = {}, persistent = true, isMock = false } = {}) {
  const calls = [];
  const lines = [];
  number += 1;
  const provider = {
    name: `command-${number}`, model: 'stand-in', isMock, reservedUsd: 0.1, costOf: (u) => (u ? 0.04 : null),
    render: async (input) => { calls.push(input); return render ? render() : { bytes: picture, usage }; },
  };
  // The same store, which says it has a database.
  const db = new Proxy(store, {
    get: (target, name) => {
      if (name === 'persistent') return persistent;
      const value = target[name];
      return typeof value === 'function' ? value.bind(target) : value;
    },
  });
  const go = (...extra) => run(['--person', 'p.jpg', '--fabric', 'f.jpg', '--style', 'short_kurti', ...extra], {
    config: { ...config, tryOn: { ...config.tryOn, projectLimit: 3, budgetUsd: 0.5, ...settings } },
    store: db, provider, root, cwd: root, print: (line) => lines.push(line),
  });
  return { go, calls, lines, spending: () => store.spending(`try_on:${provider.name}`) };
}

describe('the try-on test command', () => {
  before(async () => {
    picture = await sharp({ create: { width: 768, height: 1024, channels: 3, background: '#336699' } }).png().toBuffer();
    fs.writeFileSync(path.join(root, 'p.jpg'), picture);
    fs.writeFileSync(path.join(root, 'f.jpg'), await sharp(picture).negate().toBuffer());
  });
  beforeEach(async () => {
    await freshData();
    await store.collection('try_on_tests').deleteMany();
  });

  it('sends nothing unless --live is given', async () => {
    const { go, calls, spending } = setUp();
    assert.deepEqual(await go(), { mode: 'dry-run', ready: true });
    assert.deepEqual(await go('--dry-run'), { mode: 'dry-run', ready: true });
    await assert.rejects(go('--dry-run', '--live'), /not both/);
    assert.equal(calls.length, 0);
    assert.equal((await spending()).count, 0);
  });

  it('makes one preview, writes the report and does not pay twice', async () => {
    const { go, calls, spending } = setUp();
    const made = await go('--live', '--reference', 'f.jpg');
    assert.equal(made.status, 'ready');
    assert.ok(calls[0].reference, 'the picture of the cut is sent');
    assert.equal(calls[0].prompt, made.prompt);
    assert.match(made.prompt, /image 3/);
    assert.deepEqual([made.output.width, made.output.height, made.estimated_cost_usd], [768, 1024, 0.04]);
    assert.ok(fs.existsSync(path.join(root, 'outputs', made.output.file)));
    const report = JSON.parse(fs.readFileSync(path.join(root, 'reports', `${made.id}.json`), 'utf8'));
    assert.deepEqual([report.input_tokens, report.output_tokens, report.model], [1000, 1120, 'stand-in']);

    assert.equal((await go('--live', '--reference', 'f.jpg')).repeated, true);
    assert.equal(calls.length, 1);
    await go('--live', '--reference', 'f.jpg', '--new-attempt');
    assert.equal(calls.length, 2);
    assert.equal((await spending()).count, 2);
  });

  it('keeps to the limits and does not repeat a failure', async () => {
    const { go, calls } = setUp({ render: () => { throw new ProviderError('blocked'); }, settings: { projectLimit: 1 } });
    assert.deepEqual([(await go('--live')).status, calls.length], ['failed', 1]);
    assert.equal((await go('--live')).repeated, true);
    await assert.rejects(go('--live', '--new-attempt'), /Not ready/);
    assert.equal(calls.length, 1);
  });

  it('refuses the mock, a missing database, a spent budget and a public folder', async () => {
    for (const options of [{ isMock: true }, { persistent: false }, { settings: { budgetUsd: 0.05 } }, { settings: { enabled: false } }]) {
      const { go, calls } = setUp(options);
      assert.equal((await go()).ready, false);
      await assert.rejects(go('--live'), /Not ready/);
      assert.equal(calls.length, 0);
    }
    await assert.rejects(setUp().go('--out', '../elsewhere'), /must be inside/);
    await assert.rejects(setUp().go('--style', 'bridal'), /must be one of/);
  });
});
