'use strict';

// Time-based one-time codes (RFC 6238) for the admin's two-factor sign-in:
// the six-digit codes that Google Authenticator and similar apps show, a new
// one every 30 seconds. A secret is 20 random bytes written in Base32, the
// form those apps read from the QR code.

const crypto = require('node:crypto');

const ALPHABET = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
const STEP_SECONDS = 30;
const DIGITS = 6;

// Base32 without padding (RFC 4648).
function base32Encode(bytes) {
  let output = '';
  let value = 0;
  let bits = 0;
  for (const byte of bytes) {
    value = (value << 8) | byte;
    bits += 8;
    while (bits >= 5) {
      output += ALPHABET[(value >>> (bits - 5)) & 31];
      bits -= 5;
    }
    value &= (1 << bits) - 1;
  }
  if (bits > 0) output += ALPHABET[(value << (5 - bits)) & 31];
  return output;
}

// Spaces, dashes and padding are ignored, and lower case is fine.
function base32Decode(text) {
  const bytes = [];
  let value = 0;
  let bits = 0;
  for (const char of String(text).replace(/[\s=-]/g, '').toUpperCase()) {
    const index = ALPHABET.indexOf(char);
    if (index === -1) throw new Error('A secret has only the letters A to Z and the digits 2 to 7');
    value = (value << 5) | index;
    bits += 5;
    if (bits >= 8) {
      bytes.push((value >>> (bits - 8)) & 255);
      bits -= 8;
      value &= (1 << bits) - 1;
    }
  }
  return Buffer.from(bytes);
}

const generateSecret = () => base32Encode(crypto.randomBytes(20));

// The 30-second step a moment falls in.
const stepAt = (ms) => Math.floor(ms / 1000 / STEP_SECONDS);

// The code of one step (RFC 4226 section 5.3).
function codeAt(secret, step) {
  const message = Buffer.alloc(8);
  message.writeBigUInt64BE(BigInt(step));
  const hash = crypto.createHmac('sha1', base32Decode(secret)).update(message).digest();
  const offset = hash[hash.length - 1] & 0x0f;
  const number = hash.readUInt32BE(offset) & 0x7fffffff;
  return String(number % 10 ** DIGITS).padStart(DIGITS, '0');
}

// The step of `code` when it is right, otherwise null. The step before and the
// step after are accepted too, so a phone clock that is a little off still
// works. Steps up to `after` are refused, so a code that was already used
// cannot be used again.
function verify(secret, code, { now = Date.now(), after = -1 } = {}) {
  const given = String(code ?? '').replace(/\s/g, '');
  if (!/^\d{6}$/.test(given)) return null;
  const current = stepAt(now);
  for (const step of [current - 1, current, current + 1]) {
    if (step <= after) continue;
    if (crypto.timingSafeEqual(Buffer.from(codeAt(secret, step)), Buffer.from(given))) return step;
  }
  return null;
}

// The link that the QR code holds. Authenticator apps show `issuer` and
// `account` above the codes.
function otpauthUrl({ secret, account, issuer }) {
  const label = encodeURIComponent(`${issuer}:${account}`);
  const query = Object.entries({ secret, issuer, algorithm: 'SHA1', digits: DIGITS, period: STEP_SECONDS })
    .map(([name, value]) => `${name}=${encodeURIComponent(value)}`)
    .join('&');
  return `otpauth://totp/${label}?${query}`;
}

module.exports = { base32Encode, base32Decode, generateSecret, stepAt, codeAt, verify, otpauthUrl };
