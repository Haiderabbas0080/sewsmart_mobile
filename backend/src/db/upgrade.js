'use strict';

// Brings data saved by an older version of the API up to date. It runs on
// every start, after the data is loaded, and only changes documents that are
// missing a newer field, so running it again does nothing.

const fsp = require('node:fs/promises');
const path = require('node:path');

const config = require('../config');
const store = require('./store');
const demoPortfolio = require('./seed/portfolio');
const demoDesigns = require('./seed/designs');

// payment_status (unpaid, paid, refunded) arrived after orders were already
// saved. An older order takes it from its payments: a completed payment means
// paid, a refunded one refunded, none unpaid.
async function addPaymentStatus() {
  const orders = store.collection('orders');
  const missing = await orders.find((order) => !order.payment_status);
  if (!missing.length) return 0;
  const payments = await store.collection('payments').find();
  for (const order of missing) {
    const own = payments.filter((payment) => payment.order_id === order.id);
    let status = 'unpaid';
    if (own.some((payment) => payment.status === 'completed')) status = 'paid';
    else if (own.some((payment) => payment.status === 'refunded')) status = 'refunded';
    await orders.updateById(order.id, { payment_status: status });
  }
  return missing.length;
}

// The demo portfolio samples had no pictures at first.
async function addDemoPictures() {
  const portfolio = store.collection('portfolio');
  let changed = 0;
  for (const demo of demoPortfolio) {
    const item = await portfolio.findById(demo.id);
    if (!item || item.image_url || item.title !== demo.title || item.tailor_id !== demo.tailor_id) continue;
    await portfolio.updateById(item.id, { image_url: demo.image_url });
    changed += 1;
  }
  return changed;
}

// Identity documents were once public uploads, saved with their link. Moves the
// files to the private folder and keeps only their names. A request is changed
// after its files are moved, so a run that stops halfway can be repeated.
async function makeDocumentsPrivate() {
  const verifications = store.collection('verifications');
  const from = path.join(config.uploadDir, 'documents');
  const to = path.join(config.privateUploadDir, 'documents');
  const old = await verifications.find((request) => request.documents.some((document) => 'url' in document));
  if (old.length) await fsp.mkdir(to, { recursive: true });
  for (const request of old) {
    const documents = [];
    for (const { type, url, file } of request.documents) {
      const name = file || (url ? path.basename(new URL(url, 'http://localhost').pathname) : null);
      if (name && url) {
        // Copied, then deleted: the two folders can be on different disks.
        await fsp.copyFile(path.join(from, name), path.join(to, name)).then(
          () => fsp.rm(path.join(from, name), { force: true }),
          (err) => { if (err.code !== 'ENOENT') throw err; },
        );
      }
      documents.push({ type, file: name });
    }
    await verifications.updateById(request.id, { documents });
  }
  return old.length;
}

// The design catalogue has grown and gained search words. Adds the new demo
// designs and the words to a database that already holds the first ones.
async function updateDemoDesigns() {
  const designs = store.collection('designs');
  if (!(await designs.findById('D001'))) return 0;
  let changed = 0;
  for (const demo of demoDesigns) {
    const saved = await designs.findById(demo.id);
    if (!saved) await designs.insert(demo);
    else if (saved.tags === undefined && saved.name === demo.name) await designs.updateById(demo.id, { tags: demo.tags });
    else continue;
    changed += 1;
  }
  return changed;
}

async function upgradeData() {
  const orders = await addPaymentStatus();
  const pictures = await addDemoPictures();
  const documents = await makeDocumentsPrivate();
  const designs = await updateDemoDesigns();
  return { orders, pictures, documents, designs };
}

module.exports = { upgradeData };
