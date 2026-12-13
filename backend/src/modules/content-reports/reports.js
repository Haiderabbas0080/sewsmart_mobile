'use strict';

// Content reports: users report a design (portfolio sample), a review or a
// tailor's profile (docs/API.md 3.23), and the admin resolves them on the
// Content screen (4.10). A reported design or review is marked `flagged`
// until its reports are resolved.

const store = require('../../db/store');
const { displayName } = require('../../common/people');
const { nowIso } = require('../../common/time');

const reports = store.collection('content_reports');
const portfolio = store.collection('portfolio');
const reviews = store.collection('reviews');
const users = store.collection('users');

const TARGET_TYPES = ['review', 'design', 'profile'];
const ACTIONS = ['remove', 'warn', 'dismiss'];

// The reported item, or null when it does not exist (any more).
async function findTarget(type, id) {
  if (type === 'design') return portfolio.findById(id);
  if (type === 'review') return reviews.findById(id);
  const user = await users.findById(id);
  return user && user.role === 'tailor' && !user.deleted_at ? user : null;
}

// The text the admin reads, such as `Design "Mehndi Outfit" by Sana's Couture`.
// It is saved with the report, so it stays readable after the item is removed.
async function describeTarget(type, target) {
  if (type === 'design') {
    return `Design "${target.title}" by ${displayName(await users.findById(target.tailor_id))}`;
  }
  if (type === 'review') {
    const [customer, tailor] = await Promise.all([users.findById(target.customer_id), users.findById(target.tailor_id)]);
    return `Review by ${displayName(customer)} on ${displayName(tailor)}`;
  }
  return `Profile: ${displayName(target)}`;
}

// The account that owns the reported item: the tailor of a design, the
// customer who wrote a review, or the tailor of a profile.
function ownerOf(type, target) {
  if (type === 'design') return target.tailor_id;
  if (type === 'review') return target.customer_id;
  return target.id;
}

const FLAGGED = { design: 'flagged', review: 'flagged' };
const UNFLAGGED = { design: 'active', review: 'published' };

async function setFlag(type, id, flagged) {
  if (!FLAGGED[type]) return;
  const collection = type === 'design' ? portfolio : reviews;
  await collection.updateById(id, { status: flagged ? FLAGGED[type] : UNFLAGGED[type] });
}

// Marks the reported item as flagged, when it can be.
async function flagTarget(type, id) {
  await setFlag(type, id, true);
}

// Clears the flag once no report about the item is pending.
async function unflagIfClear(type, id) {
  const pending = await reports.count({ target_type: type, target_id: id, status: 'pending' });
  if (pending === 0) await setFlag(type, id, false);
}

// Resolves every pending report about an item, for example after the admin
// deletes the item itself.
async function closeReportsFor(type, id, action) {
  const pending = await reports.find({ target_type: type, target_id: id, status: 'pending' });
  const resolvedAt = nowIso();
  await Promise.all(
    pending.map((report) => reports.updateById(report.id, { status: 'resolved', action, resolved_at: resolvedAt })),
  );
  return pending.length;
}

module.exports = {
  TARGET_TYPES, ACTIONS, findTarget, describeTarget, ownerOf, flagTarget, unflagIfClear, closeReportsFor,
};
