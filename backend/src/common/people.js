'use strict';

// Helpers for showing users next to other records, such as the customer and
// tailor names on an order.

const store = require('../db/store');

// The name the apps show: a tailor's shop name, everyone else's own name.
function displayName(user) {
  if (!user) return 'Deleted account';
  return user.business_name || user.name;
}

// The name other customers see on a review or in a live stream chat: the
// first name and the initial of the last one, such as "Ayesha K.".
function shortName(user) {
  if (!user) return 'Deleted account';
  const [first, ...rest] = user.name.trim().split(/\s+/);
  return rest.length ? `${first} ${rest.at(-1)[0].toUpperCase()}.` : first;
}

// Every user, deleted ones too, by ID. Deleted accounts stay in the store so
// old orders still show their names.
async function loadUsers() {
  const users = await store.collection('users').find();
  return new Map(users.map((user) => [user.id, user]));
}

module.exports = { displayName, shortName, loadUsers };
