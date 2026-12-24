'use strict';

// A card's expiry, as MM/YY. A card works until the end of its expiry month.

const { badRequest } = require('../../common/errors');

// The expiry as MM/YY, or a 400. A month already over is refused.
function checkExpiry(value, field = 'expiry') {
  const match = /^(\d{2})\/(\d{2})$/.exec(String(value ?? '').trim());
  if (!match) throw badRequest(`${field} must be the month and year as MM/YY`);
  const month = Number(match[1]);
  if (month < 1 || month > 12) throw badRequest(`${field} must be the month and year as MM/YY`);
  if (isExpired(`${match[1]}/${match[2]}`)) throw badRequest('This card has expired');
  return `${match[1]}/${match[2]}`;
}

// true when the MM/YY month is already over. A missing expiry is not expired.
function isExpired(expiry, now = new Date()) {
  const match = /^(\d{2})\/(\d{2})$/.exec(expiry || '');
  if (!match) return false;
  const last = (2000 + Number(match[2])) * 12 + Number(match[1]);
  const current = now.getFullYear() * 12 + (now.getMonth() + 1);
  return last < current;
}

module.exports = { checkExpiry, isExpired };
