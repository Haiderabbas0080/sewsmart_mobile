'use strict';

// Small checks for request bodies and query parameters. Each one returns the
// clean value or throws a 400 error with a message the app can show.

const { badRequest } = require('./errors');

// The JSON body as an object. Express leaves req.body undefined when nothing
// was sent, which counts as an empty object.
function body(req) {
  const value = req.body ?? {};
  if (typeof value !== 'object' || Array.isArray(value)) {
    throw badRequest('Send the request body as a JSON object');
  }
  return value;
}

// Text. Trimmed. `required: false` turns a missing value into `fallback`.
function text(value, field, { required = true, max = 1000, min = 0, fallback = '' } = {}) {
  if (value === undefined || value === null || (typeof value === 'string' && value.trim() === '')) {
    if (required) throw badRequest(`${field} is required`);
    return fallback;
  }
  if (typeof value !== 'string') throw badRequest(`${field} must be text`);
  const trimmed = value.trim();
  if (trimmed.length < min) throw badRequest(`${field} must be at least ${min} characters`);
  if (trimmed.length > max) throw badRequest(`${field} must be at most ${max} characters`);
  return trimmed;
}

// One of a fixed list of values, such as a status.
function oneOf(value, field, allowed, { required = true, fallback } = {}) {
  if (value === undefined || value === null || value === '') {
    if (required) throw badRequest(`${field} is required`);
    return fallback;
  }
  if (!allowed.includes(value)) {
    throw badRequest(`${field} must be one of: ${allowed.join(', ')}`);
  }
  return value;
}

function boolean(value, field) {
  if (typeof value !== 'boolean') throw badRequest(`${field} must be true or false`);
  return value;
}

// A whole number from a query parameter, such as ?limit=5.
function integer(value, field, { min = 1, max = 1000, fallback } = {}) {
  if (value === undefined || value === '') return fallback;
  if (typeof value !== 'string' && typeof value !== 'number') {
    throw badRequest(`${field} must be a whole number`);
  }
  const number = Number(value);
  if (!Number.isInteger(number) || number < min || number > max) {
    throw badRequest(`${field} must be a whole number from ${min} to ${max}`);
  }
  return number;
}

// A number from a JSON body, such as a price. Numeric text is accepted too.
function number(value, field, { min = 0, max = 10_000_000, required = true, fallback } = {}) {
  if (value === undefined || value === null || value === '') {
    if (required) throw badRequest(`${field} is required`);
    return fallback;
  }
  const parsed = typeof value === 'string' ? Number(value.trim()) : value;
  if (typeof parsed !== 'number' || !Number.isFinite(parsed) || parsed < min || parsed > max) {
    throw badRequest(`${field} must be a number from ${min} to ${max}`);
  }
  return parsed;
}

const EMAIL_PATTERN = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

// An email address, trimmed and in lower case.
function email(value, field = 'email') {
  const clean = text(value, field, { max: 120 }).toLowerCase();
  if (!EMAIL_PATTERN.test(clean)) throw badRequest(`${field} must be a valid email address`);
  return clean;
}

// A Pakistani mobile number, as 03001234567, 0300-1234567 or +92 300 1234567,
// the same rule as the app's Validators.isMobile. Returned as 0300-1234567.
function phone(value, field = 'phone') {
  const digits = text(value, field, { max: 20 }).replace(/\D/g, '');
  const local = digits.length === 12 && digits.startsWith('923') ? `0${digits.slice(2)}` : digits;
  if (local.length !== 11 || !local.startsWith('03')) {
    throw badRequest(`${field} must be a mobile number such as 0300-1234567`);
  }
  return `${local.slice(0, 4)}-${local.slice(4)}`;
}

module.exports = { body, text, oneOf, boolean, integer, number, email, phone };
