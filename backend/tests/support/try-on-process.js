'use strict';

// Started by try-on.mongodb.test.js as a process of its own. It is not a test.
//   reserve   takes attempts from the shared limit as fast as it can
//   make      starts previews whose image service never answers, until killed

const [, , mode, uri, account] = process.argv;
const { config, store } = require('../helpers');

async function main() {
  await store.connect(uri);
  if (mode === 'reserve') {
    const tries = await Promise.all(Array.from({ length: 10 }, () => (
      store.reserveSpending(account, { cost: 0.1, maxCount: 7, maxCost: 100 }))));
    console.log(tries.filter(Boolean).length);
    await store.close();
    return;
  }
  const { Previews } = require('../../src/modules/try-on/previews');
  const provider = {
    name: account, model: 'stand-in', isMock: true, reservedUsd: 0.1, render: () => new Promise(() => {}),
  };
  const previews = new Previews({ provider, settings: { ...config.tryOn, concurrency: 1 } });
  for (const key of ['first-key-0000000000', 'second-key-000000000']) {
    await previews.reserve({
      userId: 'C001', key, fingerprint: key, sourceId: 's', style: 'frock', person: {}, fabric: {}, disclosureVersion: 'mock-1',
    });
  }
  while (!(await store.collection('try_ons').findOne({ status: 'generating' }))) {
    await new Promise((resolve) => { setTimeout(resolve, 10); });
  }
  // The write has reached MongoDB once a later one has.
  await store.collection('try_ons').updateById((await store.collection('try_ons').findOne({ status: 'queued' })).id, {});
  console.log('started');
  setInterval(() => {}, 1000);
}

main().catch((err) => { console.error(err); process.exit(1); });
