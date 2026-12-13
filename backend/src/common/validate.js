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

module.exports = { body, text, oneOf, boolean, integer };
