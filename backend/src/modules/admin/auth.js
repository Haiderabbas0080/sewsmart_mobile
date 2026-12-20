'use strict';

// M1 Admin sign-in (docs/API.md 4.2). There is no admin sign-up: the first
// admin comes from the seed. Admin tokens say role "admin", so they open the
// admin routes and nothing else.
//
// Two-factor sign-in is optional, for each admin. Once it is on, sign-in also
// needs the six-digit code from an authenticator app such as Google
// Authenticator (src/common/totp.js).

const bcrypt = require('bcryptjs');
const qrcode = require('qrcode-generator');

const config = require('../../config');
const store = require('../../db/store');
const validate = require('../../common/validate');
const totp = require('../../common/totp');
const { HttpError, badRequest, unauthorized, conflict } = require('../../common/errors');
const { signToken, revokeToken } = require('../../middleware/auth');

const admins = store.collection('admins');
const ISSUER = 'SewSmart Admin';
// Five wrong codes in a row lock the codes for five minutes, so they cannot be guessed.
const MAX_WRONG_CODES = 5;
const LOCK_MS = 5 * 60 * 1000;
const TWO_FACTOR_OFF = {
  two_fa_enabled: false,
  two_fa_secret: null,
  two_fa_pending_secret: null,
  two_fa_last_step: null,
  two_fa_wrong_codes: 0,
  two_fa_locked_until: null,
};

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

// Checks a code from the admin's authenticator app at sign-in.
async function checkSignInCode(admin, code) {
  if (admin.two_fa_locked_until && Date.parse(admin.two_fa_locked_until) > Date.now()) {
    throw new HttpError(429, 'Too many wrong codes. Wait five minutes and try again');
  }
  const step = totp.verify(admin.two_fa_secret, code, { after: admin.two_fa_last_step ?? -1 });
  if (step === null) {
    const wrong = (admin.two_fa_wrong_codes ?? 0) + 1;
    const locked = wrong >= MAX_WRONG_CODES;
    await admins.updateById(admin.id, {
      two_fa_wrong_codes: locked ? 0 : wrong,
      two_fa_locked_until: locked ? new Date(Date.now() + LOCK_MS).toISOString() : null,
    });
    throw unauthorized('The code is wrong or has expired. Enter the newest code from your authenticator app');
  }
  await admins.updateById(admin.id, { two_fa_last_step: step, two_fa_wrong_codes: 0, two_fa_locked_until: null });
}

// POST /api/admin/auth/login   { email, password, code? }
// With two-factor sign-in on, a right email and password without `code` answer
// { "two_factor_required": true } and no token. The panel then asks for the
// code and sends all three again.
async function login(req, res) {
  const body = validate.body(req);
  const email = validate.text(body.email, 'email', { max: 200 }).toLowerCase();
  const given = password(body.password, 'password');

  const admin = await admins.findOne({ email });
  const matches = await bcrypt.compare(given, admin ? admin.password_hash : hashForUnknownEmail());
  if (!admin || !matches) throw unauthorized('Wrong email or password');

  if (admin.two_fa_enabled) {
    const code = validate.text(body.code, 'code', { required: false, max: 20 });
    if (!code) {
      res.json({ two_factor_required: true });
      return;
    }
    await checkSignInCode(admin, code);
  }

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

// POST /api/admin/auth/2fa/setup
// The first step of turning two-factor sign-in on. The new secret waits until
// 2fa/enable gets a right code made from it, so a scan that went wrong changes
// nothing. `qr_code` is a GIF image as a data URL; `secret` is for typing in
// by hand.
async function setupTwoFactor(req, res) {
  const admin = await admins.findById(req.user.id);
  if (admin.two_fa_enabled) throw conflict('Two-factor sign-in is already on');
  const secret = totp.generateSecret();
  await admins.updateById(admin.id, { two_fa_pending_secret: secret });

  const url = totp.otpauthUrl({ secret, account: admin.email, issuer: ISSUER });
  const qr = qrcode(0, 'M');
  qr.addData(url);
  qr.make();
  res.json({ secret, otpauth_url: url, qr_code: qr.createDataURL(6, 2) });
}

// POST /api/admin/auth/2fa/enable   { code }
async function enableTwoFactor(req, res) {
  const code = validate.text(validate.body(req).code, 'code', { max: 20 });
  const admin = await admins.findById(req.user.id);
  if (admin.two_fa_enabled) throw conflict('Two-factor sign-in is already on');
  if (!admin.two_fa_pending_secret) throw conflict('Start with POST /api/admin/auth/2fa/setup');

  const step = totp.verify(admin.two_fa_pending_secret, code);
  if (step === null) {
    throw badRequest('The code is wrong or has expired. Check that the time on your phone is right and enter the newest code');
  }
  await admins.updateById(admin.id, {
    ...TWO_FACTOR_OFF,
    two_fa_enabled: true,
    two_fa_secret: admin.two_fa_pending_secret,
    two_fa_last_step: step,
    updated_at: new Date().toISOString(),
  });
  res.json({ two_fa_enabled: true });
}

// POST /api/admin/auth/2fa/disable   { password }
// The password is asked again, so an open session alone cannot turn it off.
async function disableTwoFactor(req, res) {
  const given = password(validate.body(req).password, 'password');
  const admin = await admins.findById(req.user.id);
  if (!(await bcrypt.compare(given, admin.password_hash))) throw badRequest('The password is wrong');
  await admins.updateById(admin.id, { ...TWO_FACTOR_OFF, updated_at: new Date().toISOString() });
  res.json({ two_fa_enabled: false });
}

module.exports = { login, logout, changePassword, setupTwoFactor, enableTwoFactor, disableTwoFactor };
