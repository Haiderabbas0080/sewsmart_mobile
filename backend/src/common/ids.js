'use strict';

// Short readable IDs, as docs/API.md section 1 asks: C001 for a customer,
// T001 for a tailor, ORD-1001 for an order, and so on. Each kind continues
// from the highest number already in its collection.
//
// Add your own kind with defineIdKind before you use it, for example
//   defineIdKind('address', { collection: 'addresses', prefix: 'ADR', digits: 3 });
// When the data moves to MongoDB, nextId needs a counters collection instead.

const store = require('../db/store');

const kinds = new Map();
const lastNumber = new Map();

function defineIdKind(kind, { collection, prefix, digits = 3, start = 1, field = 'id' }) {
  if (kinds.has(kind)) throw new Error(`The id kind "${kind}" is already defined`);
  kinds.set(kind, { collection, prefix, digits, start, field });
}

defineIdKind('customer', { collection: 'users', prefix: 'C' });
defineIdKind('tailor', { collection: 'users', prefix: 'T' });
defineIdKind('rider', { collection: 'users', prefix: 'R' });
defineIdKind('admin', { collection: 'admins', prefix: 'AD' });
defineIdKind('order', { collection: 'orders', prefix: 'ORD-', digits: 4, start: 1001 });
defineIdKind('payment', { collection: 'payments', prefix: 'PAY-', digits: 4, start: 1001 });
defineIdKind('transaction', {
  collection: 'payments', field: 'transaction_id', prefix: 'TXN-', digits: 4, start: 8001,
});
defineIdKind('dispute', { collection: 'disputes', prefix: 'DIS-', digits: 4, start: 1001 });
defineIdKind('review', { collection: 'reviews', prefix: 'REV' });
defineIdKind('portfolio', { collection: 'portfolio', prefix: 'PF' });
defineIdKind('contentReport', { collection: 'content_reports', prefix: 'CR' });
defineIdKind('verification', { collection: 'verifications', prefix: 'VR' });
defineIdKind('notification', { collection: 'notifications', prefix: 'N' });

const escapeRegExp = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

function highestInUse({ collection, prefix, start, field }) {
  const pattern = new RegExp(`^${escapeRegExp(prefix)}(\\d+)$`);
  let highest = start - 1;
  for (const value of store.collection(collection).valuesOf(field)) {
    const match = typeof value === 'string' && value.match(pattern);
    if (match) highest = Math.max(highest, Number(match[1]));
  }
  return highest;
}

// Hands out the next ID of a kind. It runs without waiting, so two requests
// at the same moment can never get the same ID.
function nextId(kind) {
  const spec = kinds.get(kind);
  if (!spec) throw new Error(`Unknown id kind "${kind}". Add it with defineIdKind.`);
  const next = (lastNumber.has(kind) ? lastNumber.get(kind) : highestInUse(spec)) + 1;
  lastNumber.set(kind, next);
  return spec.prefix + String(next).padStart(spec.digits, '0');
}

// Forgets the numbers handed out so far. Call it after the store is reset.
function resetIds() {
  lastNumber.clear();
}

module.exports = { nextId, defineIdKind, resetIds };
