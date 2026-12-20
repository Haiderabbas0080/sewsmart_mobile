'use strict';

// M12 Platform settings (docs/API.md 4.11). One document with the ID
// "platform". The garment categories change only through their own two
// endpoints. GET /api/categories (T1) reads them from here.
//
// two_fa_enabled tells whether the signed-in admin has two-factor sign-in on.
// It belongs to the admin's account, so it changes only through
// /api/admin/auth/2fa (4.2). PUT still accepts it, as older panels send every
// field, and leaves it as it is.

const store = require('../../db/store');
const { badRequest, conflict, notFound } = require('../../common/errors');
const validate = require('../../common/validate');

const settings = store.collection('settings');
const admins = store.collection('admins');
const SETTINGS_ID = 'platform';
const SESSION_TIMEOUTS = [15, 30, 60, 120];

// The fields PUT /api/admin/settings accepts, each with its check.
const FIELDS = {
  commission_rate(value) {
    const valid = typeof value === 'number' && value >= 2 && value <= 20 && Number.isInteger(value * 2);
    if (!valid) throw badRequest('commission_rate must be a number from 2 to 20 in steps of 0.5');
    return value;
  },
  notify_new_order: (value) => validate.boolean(value, 'notify_new_order'),
  notify_order_complete: (value) => validate.boolean(value, 'notify_order_complete'),
  notify_new_verification: (value) => validate.boolean(value, 'notify_new_verification'),
  notify_dispute: (value) => validate.boolean(value, 'notify_dispute'),
  notify_payment: (value) => validate.boolean(value, 'notify_payment'),
  notify_marketing: (value) => validate.boolean(value, 'notify_marketing'),
  two_fa_enabled: (value) => validate.boolean(value, 'two_fa_enabled'),
  session_timeout(value) {
    if (!SESSION_TIMEOUTS.includes(value)) {
      throw badRequest(`session_timeout must be one of: ${SESSION_TIMEOUTS.join(', ')}`);
    }
    return value;
  },
};

async function current() {
  // A two_fa_enabled left over from an older seed is not a setting any more.
  const { id, two_fa_enabled: unused, ...values } = await settings.findById(SETTINGS_ID);
  return values;
}

// The settings as the signed-in admin sees them.
async function forAdmin(adminId) {
  const [values, admin] = await Promise.all([current(), admins.findById(adminId)]);
  return { ...values, two_fa_enabled: Boolean(admin && admin.two_fa_enabled) };
}

// GET /api/admin/settings
async function getSettings(req, res) {
  res.json(await forAdmin(req.user.id));
}

// PUT /api/admin/settings
// Send any of the fields. Fields left out keep their value.
async function updateSettings(req, res) {
  const body = validate.body(req);
  const changes = {};
  for (const [field, value] of Object.entries(body)) {
    if (field === 'categories') {
      throw badRequest('Change categories with POST and DELETE /api/admin/settings/categories');
    }
    if (!FIELDS[field]) throw badRequest(`Unknown setting: ${field}`);
    const checked = FIELDS[field](value);
    if (field !== 'two_fa_enabled') changes[field] = checked;
  }
  await settings.updateById(SETTINGS_ID, changes);
  res.json(await forAdmin(req.user.id));
}

const sameName = (a, b) => a.toLowerCase() === b.toLowerCase();

// POST /api/admin/settings/categories
async function addCategory(req, res) {
  const name = validate.text(validate.body(req).name, 'name', { max: 40 });
  const { categories } = await current();
  if (categories.some((category) => sameName(category, name))) {
    throw conflict(`The category ${name} already exists`);
  }
  const updated = [...categories, name];
  await settings.updateById(SETTINGS_ID, { categories: updated });
  res.status(201).json(updated);
}

// DELETE /api/admin/settings/categories/:name
// Tailors that already use the category keep it.
async function removeCategory(req, res) {
  const { categories } = await current();
  const name = req.params.name.trim();
  if (!categories.some((category) => sameName(category, name))) {
    throw notFound(`There is no category ${name}`);
  }
  await settings.updateById(SETTINGS_ID, {
    categories: categories.filter((category) => !sameName(category, name)),
  });
  res.status(204).end();
}

module.exports = { getSettings, updateSettings, addCategory, removeCategory };
