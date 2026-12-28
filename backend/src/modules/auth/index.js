'use strict';

// Auth and profile, issue #15 (docs/API.md 3.1 Auth and 3.3).
//   POST /api/auth/send-otp          { phone, email, name? }         sign-up code, emailed to a new customer or tailor
//   POST /api/auth/verify-otp        { phone, otp }
//   POST /api/auth/register          { name, email, phone, password, role, city,
//                                      experience_years?, specialties? }   the last two for tailors
//   POST /api/auth/login             { email, password }
//   POST /api/auth/logout
//   POST /api/auth/forgot-password   { email }
//   POST /api/auth/reset-password    { token, new_password }
//   GET  /api/users/me
//   PUT  /api/users/me               { name?, phone?, city? }
//
// Customers confirm their phone with the code before they register. Tailors
// register straight away and are verified later by the admin (3.22 and 4.5).

const { Router } = require('express');
const bcrypt = require('bcryptjs');

const config = require('../../config');
const store = require('../../db/store');
const validate = require('../../common/validate');
const { badRequest, unauthorized, forbidden, conflict } = require('../../common/errors');
const { nextId } = require('../../common/ids');
const { nowIso } = require('../../common/time');
const { signToken, requireRole, revokeToken } = require('../../middleware/auth');
const { createUpload, checkFiles, fileUrl } = require('../../middleware/upload');
const codes = require('./codes');

const router = Router();
const users = store.collection('users');
const avatarUpload = createUpload({ folder: 'avatars', allow: 'images', maxFiles: 1 });

// The same rule as the app's Validators.passwordProblem (docs/API.md 3.3 and
// decision 13).
const MIN_PASSWORD = 8;
// Compared against when the email is unknown, so a wrong email takes as long
// to answer as a wrong password.
const DUMMY_HASH = bcrypt.hashSync('no-account-has-this-password', config.bcryptRounds);

// Passwords are taken as typed, without trimming.
function password(value, field) {
  if (typeof value !== 'string' || value.length < MIN_PASSWORD) {
    throw badRequest(`${field} must be at least ${MIN_PASSWORD} characters`);
  }
  if (value.length > 100) throw badRequest(`${field} must be at most 100 characters`);
  if (!/[A-Z]/.test(value)) throw badRequest(`${field} must have an uppercase letter`);
  if (!/[a-z]/.test(value)) throw badRequest(`${field} must have a lowercase letter`);
  if (!/[0-9]/.test(value)) throw badRequest(`${field} must have a number`);
  if (!/[^A-Za-z0-9\s]/.test(value)) throw badRequest(`${field} must have a special character`);
  return value;
}

// Up to 10 short names, from an array or a comma-separated text.
function specialties(value) {
  if (value === undefined || value === null || value === '') return [];
  const list = typeof value === 'string' ? value.split(',') : value;
  if (!Array.isArray(list) || list.some((item) => typeof item !== 'string')) {
    throw badRequest('specialties must be a list of names');
  }
  const names = [...new Set(list.map((item) => item.trim()).filter(Boolean))];
  if (names.length > 10 || names.some((name) => name.length > 30)) {
    throw badRequest('specialties takes up to 10 names of up to 30 characters');
  }
  return names;
}

// The user object of docs/API.md 3.3, the same one login returns.
function userView(user) {
  return {
    id: user.id,
    name: user.name,
    email: user.email,
    phone: user.phone,
    role: user.role,
    is_verified: Boolean(user.is_verified),
    avatar: user.avatar ?? null,
    city: user.city ?? null,
    created_at: user.created_at,
  };
}

// a***@gmail.com, so the app can say where the code went without showing the
// whole address.
function maskEmail(email) {
  const [user, domain] = email.split('@');
  return `${user.slice(0, 1)}${'*'.repeat(Math.max(1, user.length - 1))}@${domain}`;
}

async function phoneTaken(mobile, exceptId) {
  const owner = await users.findOne((user) => user.phone === mobile && !user.deleted_at && user.id !== exceptId);
  return Boolean(owner);
}

// One account per email and per mobile number. Checked before the code is
// sent, so sign-up stops at the first step, and again when the account is made.
async function refuseTaken(mail, mobile) {
  if (await users.findOne({ email: mail, deleted_at: null })) throw conflict('An account with this email already exists');
  if (await phoneTaken(mobile)) throw conflict('An account with this phone number already exists');
}

// POST /api/auth/send-otp
router.post('/auth/send-otp', async (req, res) => {
  const body = validate.body(req);
  const phone = validate.phone(body.phone);
  // The code is emailed, and sign-up must use the same email.
  const email = validate.email(body.email);
  const name = body.name ? validate.text(body.name, 'name', { max: 80, fallback: '' }) : null;
  await refuseTaken(email, phone);
  // Emailed with Brevo when it is set up. The code is also written to the
  // server window, so the team can test without email.
  const result = await codes.sendOtp(phone, { email, name, channel: 'email' });
  res.json({
    sent: true,
    channel: result.channel,
    // channel is 'email' when the email went out, 'log' when it could not
    // be sent and the code is only in the server window.
    destination: maskEmail(email),
  });
});

// POST /api/auth/verify-otp
router.post('/auth/verify-otp', async (req, res) => {
  const body = validate.body(req);
  const mobile = validate.phone(body.phone);
  const otp = validate.text(body.otp, 'otp', { max: 10 });
  if (!(await codes.verifyOtp(mobile, otp))) throw badRequest('The code is wrong or has expired');
  res.status(204).end();
});

// POST /api/auth/register
router.post('/auth/register', async (req, res) => {
  const body = validate.body(req);
  const role = validate.oneOf(body.role, 'role', ['customer', 'tailor']);
  const name = validate.text(body.name, 'name', { max: 80 });
  const mail = validate.email(body.email);
  const mobile = validate.phone(body.phone);
  const pass = password(body.password, 'password');
  const city = validate.text(body.city, 'city', { max: 40 });

  const extra = {};
  if (role === 'tailor') {
    // The shop name starts as the name typed here and is changed on the tailor profile.
    extra.business_name = name;
    extra.category = null;
    extra.bio = '';
    extra.experience_years = validate.integer(body.experience_years ?? undefined, 'experience_years', { min: 0, max: 60, fallback: null });
    extra.specialties = specialties(body.specialties);
    extra.rating = 0;
    extra.review_count = 0;
  }

  // Hashed before the check: the hash is slow, and two sign-ups sent together
  // could otherwise both pass the check.
  const passwordHash = await bcrypt.hash(pass, config.bcryptRounds);
  await refuseTaken(mail, mobile);
  // Customers and tailors both confirm their email with the code first.
  if (!(await codes.signUpVerified(mobile, mail))) {
    throw badRequest('Confirm your email with the code we sent first');
  }

  const user = await users.insert({
    id: nextId(role),
    role,
    name,
    email: mail,
    phone: mobile,
    city,
    avatar: null,
    status: 'active',
    // A customer is verified by the email code. A tailor also waits for the
    // admin to check their documents (4.5).
    is_verified: role === 'customer',
    password_hash: passwordHash,
    created_at: nowIso(),
    deleted_at: null,
    ...extra,
  });
  await codes.forgetPhone(mobile);
  res.status(201).json({ token: signToken(user), user: userView(user) });
});

// POST /api/auth/login
// The same answer for an unknown email and a wrong password.
router.post('/auth/login', async (req, res) => {
  const body = validate.body(req);
  const mail = validate.text(body.email, 'email', { max: 120 }).toLowerCase();
  if (typeof body.password !== 'string' || body.password === '') throw badRequest('password is required');

  const user = await users.findOne({ email: mail, deleted_at: null });
  const matches = await bcrypt.compare(body.password, user ? user.password_hash : DUMMY_HASH);
  if (!user || !matches) throw unauthorized('Wrong email or password');
  if (user.status === 'suspended') throw forbidden('This account is suspended');
  res.json({ token: signToken(user), user: userView(user) });
});

// POST /api/auth/logout
router.post('/auth/logout', requireRole('customer', 'tailor'), async (req, res) => {
  await revokeToken(req);
  res.status(204).end();
});

// POST /api/auth/forgot-password
// Always 204, so nobody learns which emails have an account.
router.post('/auth/forgot-password', async (req, res) => {
  const user = await users.findOne({ email: validate.email(validate.body(req).email), deleted_at: null });
  if (user && user.status === 'active') await codes.sendResetCode(user);
  res.status(204).end();
});

// POST /api/auth/reset-password
// The password is checked before the code, so a too-short password does not
// use the code up.
router.post('/auth/reset-password', async (req, res) => {
  const body = validate.body(req);
  const token = validate.text(body.token, 'token', { max: 200 });
  const pass = password(body.new_password, 'new_password');
  const userId = await codes.redeemResetCode(token);
  const user = userId ? await users.findById(userId) : null;
  if (!user || user.deleted_at) throw badRequest('The reset code is wrong or has expired');
  await users.updateById(user.id, { password_hash: await bcrypt.hash(pass, config.bcryptRounds), updated_at: nowIso() });
  res.status(204).end();
});

// GET /api/users/me
router.get('/users/me', requireRole('customer', 'tailor'), async (req, res) => {
  res.json(userView(await users.findById(req.user.id)));
});

// PUT /api/users/me
router.put('/users/me', requireRole('customer', 'tailor'), async (req, res) => {
  const body = validate.body(req);
  const changes = {};
  if (body.name !== undefined) changes.name = validate.text(body.name, 'name', { max: 80 });
  if (body.phone !== undefined) {
    changes.phone = validate.phone(body.phone);
    if (await phoneTaken(changes.phone, req.user.id)) throw conflict('Another account uses this phone number');
  }
  if (body.city !== undefined) changes.city = validate.text(body.city, 'city', { required: false, max: 40, fallback: null });
  const user = await users.updateById(req.user.id, { ...changes, updated_at: nowIso() });
  res.json(userView(user));
});

// POST /api/users/me/avatar — a profile picture (JPG, PNG or WebP) as the
// `avatar` file field. Returns the updated user.
router.post('/users/me/avatar', requireRole('customer', 'tailor'), avatarUpload.single('avatar'), checkFiles, async (req, res) => {
  if (!req.file) throw badRequest('Send the picture as the avatar field');
  const user = await users.updateById(req.user.id, { avatar: fileUrl(req, req.file), updated_at: nowIso() });
  res.json(userView(user));
});

// DELETE /api/users/me/avatar — remove the profile picture.
router.delete('/users/me/avatar', requireRole('customer', 'tailor'), async (req, res) => {
  const user = await users.updateById(req.user.id, { avatar: null, updated_at: nowIso() });
  res.json(userView(user));
});

module.exports = router;
