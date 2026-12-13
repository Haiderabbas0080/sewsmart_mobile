'use strict';

// M1 Admin sign-in (docs/API.md 4.2). There is no admin sign-up: the first
// admin comes from the seed. Admin tokens say role "admin", so they open the
// admin routes and nothing else.

const bcrypt = require('bcryptjs');

const config = require('../../config');
const store = require('../../db/store');
const validate = require('../../common/validate');
const { badRequest, unauthorized } = require('../../common/errors');
const { signToken, revokeToken } = require('../../middleware/auth');

const admins = store.collection('admins');

// Compared against when the email is unknown, so a wrong email takes as long
// as a wrong password and the response does not tell which one was wrong.
let unknownEmailHash;
function hashForUnknownEmail() {
  unknownEmailHash ??= bcrypt.hashSync('no-such-admin', config.bcryptRounds);
  return unknownEmailHash;
}

// Passwords are not trimmed: spaces count.
function password(value, field) {
  if (typeof value !== 'string' || value === '') throw badRequest(`${field} is required`);
  if (value.length > 200) throw badRequest(`${field} must be at most 200 characters`);
  return value;
}

// POST /api/admin/auth/login
async function login(req, res) {
  const body = validate.body(req);
  const email = validate.text(body.email, 'email', { max: 200 }).toLowerCase();
  const given = password(body.password, 'password');

  const admin = await admins.findOne({ email });
  const matches = await bcrypt.compare(given, admin ? admin.password_hash : hashForUnknownEmail());
  if (!admin || !matches) throw unauthorized('Wrong email or password');

  res.json({
    token: signToken(admin, { admin: true }),
    admin: { id: admin.id, name: admin.name, email: admin.email },
  });
}

// POST /api/admin/auth/logout
async function logout(req, res) {
  await revokeToken(req);
  res.status(204).end();
}

// PUT /api/admin/auth/password
async function changePassword(req, res) {
  const body = validate.body(req);
  const current = password(body.current_password, 'current_password');
  const next = password(body.new_password, 'new_password');

  const admin = await admins.findById(req.user.id);
  if (!(await bcrypt.compare(current, admin.password_hash))) {
    throw badRequest('The current password is wrong');
  }
  if (next.length < 8) throw badRequest('The new password must be at least 8 characters');

  await admins.updateById(admin.id, {
    password_hash: await bcrypt.hash(next, config.bcryptRounds),
    updated_at: new Date().toISOString(),
  });
  res.status(204).end();
}

module.exports = { login, logout, changePassword };
