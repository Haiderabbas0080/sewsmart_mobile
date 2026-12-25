'use strict';

// One-time codes for issue #15: a 4-digit sign-up code, emailed to the new
// customer or tailor, and an 8-character code that resets a password. Only a hash of
// each code is kept, so the store never holds a code that could be used.
//
// There is no SMS or email service yet, so `deliver` writes the code to the
// server log, where the team reads it while testing. Replace `deliver` with an
// SMS and an email service before the app goes live.

const crypto = require('node:crypto');

const store = require('../../db/store');
const mailer = require('../../common/mailer');

const codes = store.collection('auth_codes');

// Plain emails for the codes. The code is the only thing that matters, so the
// body is short and the same in both.
const codeEmailHtml = (heading, code, note) => `
  <div style="font-family:Arial,sans-serif;max-width:480px;margin:0 auto;padding:24px;color:#1f2937">
    <h2 style="color:#6d28d9;margin:0 0 8px">SewSmart</h2>
    <p style="font-size:15px;margin:0 0 16px">${heading}</p>
    <div style="font-size:32px;font-weight:bold;letter-spacing:6px;background:#f3f0ff;color:#6d28d9;text-align:center;padding:16px;border-radius:12px">${code}</div>
    <p style="font-size:13px;color:#6b7280;margin:16px 0 0">${note}</p>
  </div>`;

const OTP_MINUTES = 10;
const RESET_MINUTES = 15;
// A confirmed phone can be used to sign up for this long.
const VERIFIED_MINUTES = 30;
const MAX_ATTEMPTS = 5;
// No 0/O or 1/I, so a code read from an email is typed correctly.
const RESET_ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

const hash = (code) => crypto.createHash('sha256').update(String(code)).digest('hex');
const minutesFromNow = (minutes) => new Date(Date.now() + minutes * 60 * 1000).toISOString();
const isPast = (iso) => Date.parse(iso) <= Date.now();

const helpers = {
  // Tests replace these three to know the codes and keep the log quiet.
  makeOtp: () => String(crypto.randomInt(0, 10000)).padStart(4, '0'),
  makeResetCode: () => Array.from({ length: 8 }, () => RESET_ALPHABET[crypto.randomInt(RESET_ALPHABET.length)]).join(''),
  deliver: (message) => console.log(`[codes] ${message}`),

  // Emails the sign-up code with Brevo when it is configured; returns false
  // otherwise so the caller falls back to the log. Tests can replace it.
  emailOtp: (email, name, code) => mailer.sendEmail({
    to: email, name,
    subject: 'Your SewSmart verification code',
    html: codeEmailHtml('Your verification code is:', code, 'It expires in 10 minutes. If you did not sign up, ignore this email.'),
  }),

  // Sends a new code to the phone, and emails it too when channel is 'email'
  // and an email is given. An older code for the phone stops working. Returns
  // { channel: 'email' } when the email went out, else { channel: 'log' }.
  async sendOtp(phone, { email = null, name = null, channel = 'sms' } = {}) {
    const code = helpers.makeOtp();
    await codes.deleteById(`otp:${phone}`);
    await codes.insert({
      id: `otp:${phone}`, purpose: 'otp', code_hash: hash(code),
      // The address the code went to. Sign-up must use this same email, so
      // the code proves the person owns it.
      email: email ? String(email).toLowerCase() : null,
      expires_at: minutesFromNow(OTP_MINUTES), attempts: 0, verified_at: null,
    });
    helpers.deliver(`Sign-up code for ${phone}: ${code}`);
    if (channel === 'email' && email && (await helpers.emailOtp(email, name, code))) {
      return { channel: 'email' };
    }
    return { channel: 'log' };
  },

  // True when the code is right and still valid. Five wrong tries use it up.
  async verifyOtp(phone, code) {
    const record = await codes.findById(`otp:${phone}`);
    if (!record || record.verified_at || isPast(record.expires_at) || record.attempts >= MAX_ATTEMPTS) return false;
    if (record.code_hash !== hash(String(code).trim())) {
      await codes.updateById(record.id, { attempts: record.attempts + 1 });
      return false;
    }
    await codes.updateById(record.id, { verified_at: new Date().toISOString() });
    return true;
  },

  // True when the code sent for this phone and email was confirmed in the
  // last 30 minutes. A code sent to another email does not count.
  async signUpVerified(phone, email) {
    const record = await codes.findById(`otp:${phone}`);
    if (!record || !record.verified_at) return false;
    if (Date.parse(record.verified_at) <= Date.now() - VERIFIED_MINUTES * 60 * 1000) return false;
    return Boolean(record.email) && record.email === String(email).toLowerCase();
  },

  // After sign-up, so one confirmation cannot open a second account.
  async forgetPhone(phone) {
    await codes.deleteById(`otp:${phone}`);
  },

  // Emails a reset code to the user with Brevo when configured, and always
  // logs it as a fallback. An older code of theirs stops working.
  async sendResetCode(user) {
    const code = helpers.makeResetCode();
    await codes.deleteById(`reset:${user.id}`);
    await codes.insert({
      id: `reset:${user.id}`, purpose: 'reset', user_id: user.id, code_hash: hash(code),
      expires_at: minutesFromNow(RESET_MINUTES),
    });
    helpers.deliver(`Password reset code for ${user.email}: ${code}`);
    await mailer.sendEmail({
      to: user.email, name: user.name,
      subject: 'Your SewSmart password reset code',
      html: codeEmailHtml('Your password reset code is:', code, 'It expires in 15 minutes. If you did not ask to reset your password, ignore this email.'),
    });
  },

  // Uses up a reset code and returns the ID of its user, or null.
  async redeemResetCode(code) {
    const record = await codes.findOne({ purpose: 'reset', code_hash: hash(String(code).trim().toUpperCase()) });
    if (!record) return null;
    await codes.deleteById(record.id);
    return isPast(record.expires_at) ? null : record.user_id;
  },
};

module.exports = helpers;
