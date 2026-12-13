'use strict';

// Adds a notification to a user's list. The notification endpoints (C1) read
// these. Call it whenever something changes that the user should hear about.
// `type` is one of the notification types in docs/API.md section 2. The app
// picks the icon from it.

const store = require('../db/store');
const { nextId } = require('./ids');
const { nowIso } = require('./time');

async function notify(userId, { title, body = '', type }) {
  if (!userId || !title || !type) throw new Error('notify needs a user id, a title and a type');
  return store.collection('notifications').insert({
    id: nextId('notification'),
    user_id: userId,
    title,
    body,
    type,
    is_read: false,
    created_at: nowIso(),
  });
}

module.exports = { notify };
