'use strict';

// Sign-in tokens and the checks that protect routes.
//
//   router.get('/orders', requireAuth, handler)                  any signed-in user
//   router.post('/orders', requireRole('customer'), handler)      customers only
//   router.get('/admin/stats', requireAdmin, handler)             admins only
//
// A token is a JWT signed with JWT_SECRET. Its subject is the account ID and
// it carries the role. Every request loads the account again, so a suspended
// or deleted account stops working at once, even with a token that has not
// expired.

const { randomUUID } = require('node:crypto');
const jwt = require('jsonwebtoken');

const config = require('../config');
const store = require('../db/store');
const { unauthorized, forbidden } = require('../common/errors');

const ROLES = ['customer', 'tailor', 'rider', 'admin'];

// `account` is a user (with its role) or an admin. Admins are kept in their own
// collection, so their tokens say role "admin".
function signToken(account, { admin = false } = {}) {
  const role = admin ? 'admin' : account.role;
  if (!ROLES.includes(role)) throw new Error(`Cannot sign a token for role "${role}"`);
  return jwt.sign({ role }, config.jwtSecret, {
    algorithm: 'HS256',
    subject: account.id,
    expiresIn: config.jwtExpiresIn,
    jwtid: randomUUID(),
  });
}

function readBearerToken(req) {
  const [scheme, token] = (req.get('authorization') || '').split(' ');
  return scheme === 'Bearer' && token ? token : null;
}

// Fails with 401 when the token is missing, wrong, expired or signed out, and
// with 403 when the account is suspended. On success it sets:
//   req.user  { id, role, name, email } of the signed-in account
//   req.auth  { jti, exp } of the token, used to sign out
async function requireAuth(req, res, next) {
  const token = readBearerToken(req);
  if (!token) throw unauthorized('Sign in to continue');

  let payload;
  try {
    payload = jwt.verify(token, config.jwtSecret, { algorithms: ['HS256'] });
  } catch {
    throw unauthorized('Your session has expired. Sign in again.');
  }

  if (await store.collection('revoked_tokens').findById(payload.jti)) {
    throw unauthorized('You have signed out. Sign in again.');
  }

  const isAdmin = payload.role === 'admin';
  const account = await store.collection(isAdmin ? 'admins' : 'users').findById(payload.sub);
  if (!account || account.deleted_at) throw unauthorized('This account no longer exists');
  if (account.status === 'suspended') throw forbidden('This account is suspended');

  req.user = {
    id: account.id,
    role: isAdmin ? 'admin' : account.role,
    name: account.name,
    email: account.email,
  };
  req.auth = { jti: payload.jti, exp: payload.exp };
  next();
}

// requireAuth plus a role check. Pass one or more roles.
function requireRole(...roles) {
  const checkRole = (req, res, next) => {
    if (!roles.includes(req.user.role)) throw forbidden('Your account cannot do this');
    next();
  };
  return [requireAuth, checkRole];
}

const requireAdmin = requireRole('admin');

// Ends the session of the token on this request. The token stays refused until
// it would have expired anyway.
async function revokeToken(req) {
  const revoked = store.collection('revoked_tokens');
  const now = Math.floor(Date.now() / 1000);
  await revoked.deleteMany((entry) => entry.exp < now);
  if (!(await revoked.findById(req.auth.jti))) {
    await revoked.insert({ id: req.auth.jti, exp: req.auth.exp });
  }
}

module.exports = { signToken, requireAuth, requireRole, requireAdmin, revokeToken };
