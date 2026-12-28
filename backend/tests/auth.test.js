'use strict';

// Auth and profile, issue #15 (docs/API.md 3.1 Auth and 3.3).

const { describe, it, beforeEach, afterEach } = require('node:test');
const assert = require('node:assert/strict');

const { request, store, createApp, freshData, tokenFor, bearer, FILES } = require('./helpers');
const codes = require('../src/modules/auth/codes');

const app = createApp();
const post = (path, body) => request(app).post(path).send(body);
const PASSWORD = 'user-test-password';

// The codes are random and go to the server log. The tests fix them and keep
// what was sent.
const original = { makeOtp: codes.makeOtp, makeResetCode: codes.makeResetCode, deliver: codes.deliver, emailOtp: codes.emailOtp };
let delivered;

beforeEach(async () => {
  await freshData();
  delivered = [];
  codes.makeOtp = () => '4321';
  codes.makeResetCode = () => 'RESETABC';
  codes.deliver = (message) => delivered.push(message);
});

afterEach(() => Object.assign(codes, original));

const customer = {
  name: 'Hina Malik', email: 'Hina@Example.com', phone: '0301 7654321', password: 'Hina@1234', role: 'customer', city: 'Multan',
};

// Sends the sign-up code to the email and confirms it, as the app does.
async function confirmCode(phone = customer.phone, email = customer.email) {
  assert.equal((await post('/api/auth/send-otp', { phone, email })).status, 200);
  assert.equal((await post('/api/auth/verify-otp', { phone, otp: '4321' })).status, 204);
}

describe('sign-up codes', () => {
  it('sends a code and accepts it once', async () => {
    const sent = await post('/api/auth/send-otp', { phone: '+92 301 7654321', email: customer.email });
    assert.equal(sent.status, 200);
    // Without Brevo configured the code stays in the server log.
    assert.deepEqual(sent.body, { sent: true, channel: 'log', destination: 'h***@example.com' });
    assert.deepEqual(delivered, ['Sign-up code for 0301-7654321: 4321']);
    assert.equal((await post('/api/auth/verify-otp', { phone: '03017654321', otp: '1111' })).status, 400);
    assert.equal((await post('/api/auth/verify-otp', { phone: '03017654321', otp: '4321' })).status, 204);
    assert.equal((await post('/api/auth/verify-otp', { phone: '03017654321', otp: '4321' })).status, 400);
  });

  it('emails the code and masks the address', async () => {
    const emailed = [];
    codes.emailOtp = (email, name, code) => { emailed.push({ email, name, code }); return true; };
    const sent = await post('/api/auth/send-otp', { phone: customer.phone, email: 'Hina@Example.com', name: 'Hina' });
    assert.equal(sent.status, 200);
    assert.deepEqual(sent.body, { sent: true, channel: 'email', destination: 'h***@example.com' });
    // The code is logged too, so the demo still works if the email bounces.
    assert.deepEqual(delivered, ['Sign-up code for 0301-7654321: 4321']);
    assert.deepEqual(emailed, [{ email: 'hina@example.com', name: 'Hina', code: '4321' }]);
    // The verify path is unchanged.
    assert.equal((await post('/api/auth/verify-otp', { phone: customer.phone, otp: '4321' })).status, 204);
  });

  it('falls back to the log when the email cannot be sent', async () => {
    codes.emailOtp = () => false;
    const sent = await post('/api/auth/send-otp', { phone: customer.phone, email: 'Hina@Example.com' });
    assert.deepEqual(sent.body, { sent: true, channel: 'log', destination: 'h***@example.com' });
  });

  it('needs the email to send the code to', async () => {
    const res = await post('/api/auth/send-otp', { phone: customer.phone });
    assert.equal(res.status, 400);
  });

  it('refuses the right code after five wrong ones, and an expired code', async () => {
    await post('/api/auth/send-otp', { phone: customer.phone, email: customer.email });
    for (let i = 0; i < 5; i += 1) await post('/api/auth/verify-otp', { phone: customer.phone, otp: '0000' });
    const tooLate = await post('/api/auth/verify-otp', { phone: customer.phone, otp: '4321' });
    assert.equal(tooLate.status, 400);
    assert.equal(tooLate.body.message, 'The code is wrong or has expired');

    await post('/api/auth/send-otp', { phone: customer.phone, email: customer.email });
    await store.collection('auth_codes').updateById('otp:0301-7654321', { expires_at: new Date(Date.now() - 1000).toISOString() });
    assert.equal((await post('/api/auth/verify-otp', { phone: customer.phone, otp: '4321' })).status, 400);
  });

  it('checks the phone number', async () => {
    const res = await post('/api/auth/send-otp', { phone: '042-1234567', email: customer.email });
    assert.equal(res.status, 400);
    assert.equal(res.body.message, 'phone must be a mobile number such as 0300-1234567');
  });
});

describe('register', () => {
  it('refuses an email or phone that already has an account, before sending a code', async () => {
    await confirmCode();
    assert.equal((await post('/api/auth/register', customer)).status, 201);
    delivered = [];
    const email = await post('/api/auth/send-otp', { phone: '0302 1112223', email: 'hina@example.com' });
    assert.equal(email.status, 409);
    assert.equal(email.body.message, 'An account with this email already exists');
    const phone = await post('/api/auth/send-otp', { phone: customer.phone, email: 'other@example.com' });
    assert.equal(phone.status, 409);
    assert.equal(phone.body.message, 'An account with this phone number already exists');
    assert.deepEqual(delivered, []);
  });

  it('makes one account when the same sign-up arrives twice at once', async () => {
    await confirmCode();
    const both = await Promise.all([post('/api/auth/register', customer), post('/api/auth/register', customer)]);
    assert.equal(both.filter((res) => res.status === 201).length, 1);
    assert.equal(await store.collection('users').count({ email: 'hina@example.com' }), 1);
  });

  it('signs up a customer whose email code was confirmed', async () => {
    assert.equal((await post('/api/auth/register', customer)).status, 400);
    await confirmCode();
    const res = await post('/api/auth/register', customer);
    assert.equal(res.status, 201);
    assert.equal(typeof res.body.token, 'string');
    assert.deepEqual({ ...res.body.user, created_at: undefined }, {
      id: 'C009', name: 'Hina Malik', email: 'hina@example.com', phone: '0301-7654321', role: 'customer',
      is_verified: true, avatar: null, city: 'Multan', created_at: undefined,
    });
    const me = await request(app).get('/api/users/me').set(bearer(res.body.token));
    assert.equal(me.body.id, 'C009');
    const saved = await store.collection('users').findById('C009');
    assert.notEqual(saved.password_hash, 'Hina@1234');
    // The confirmation is used up, and the phone now belongs to Hina.
    assert.equal(await store.collection('auth_codes').findById('otp:0301-7654321'), null);
    assert.equal((await post('/api/auth/register', { ...customer, email: 'other@example.com' })).status, 409);
  });

  it('signs up a tailor after the email code, waiting for the admin', async () => {
    const tailor = {
      name: 'Bano Stitching', email: 'bano@stitch.pk', phone: '0333-1112223', password: 'Bano@1234', role: 'tailor', city: 'Lahore',
      experience_years: '6', specialties: 'Bridal, Formal, Bridal',
    };
    const noCode = await post('/api/auth/register', tailor);
    assert.equal(noCode.status, 400);
    assert.equal(noCode.body.message, 'Confirm your email with the code we sent first');
    await confirmCode(tailor.phone, tailor.email);
    const res = await post('/api/auth/register', tailor);
    assert.equal(res.status, 201);
    assert.equal(res.body.user.id, 'T009');
    assert.equal(res.body.user.is_verified, false);
    const saved = await store.collection('users').findById('T009');
    assert.equal(saved.business_name, 'Bano Stitching');
    assert.equal(saved.experience_years, 6);
    assert.deepEqual(saved.specialties, ['Bridal', 'Formal']);
    const verification = await request(app).get('/api/verifications/me').set(bearer(res.body.token));
    assert.equal(verification.status, 404);
  });

  it('refuses an email other than the one the code went to', async () => {
    await confirmCode(customer.phone, 'someone@else.com');
    const res = await post('/api/auth/register', customer);
    assert.equal(res.status, 400);
    assert.equal(res.body.message, 'Confirm your email with the code we sent first');
  });

  it('checks the input and refuses a taken email or phone', async () => {
    await confirmCode();
    assert.equal((await post('/api/auth/register', { ...customer, role: 'rider' })).status, 400);
    assert.equal((await post('/api/auth/register', { ...customer, email: 'not-an-email' })).status, 400);
    const short = await post('/api/auth/register', { ...customer, password: 'abc' });
    assert.equal(short.body.message, 'password must be at least 8 characters');
    const weak = {
      'hina@1234': 'password must have an uppercase letter',
      'HINA@1234': 'password must have a lowercase letter',
      'Hina@hina': 'password must have a number',
      'Hina 1234': 'password must have a special character',
    };
    for (const [password, message] of Object.entries(weak)) {
      const res = await post('/api/auth/register', { ...customer, password });
      assert.equal(res.status, 400);
      assert.equal(res.body.message, message);
    }
    assert.equal((await post('/api/auth/register', { ...customer, city: ' ' })).status, 400);
    assert.equal((await post('/api/auth/register', { ...customer, city: undefined })).status, 400);
    const taken = await post('/api/auth/register', { ...customer, email: 'AYESHA@email.com' });
    assert.equal(taken.status, 409);
    const phoneTaken = await post('/api/auth/register', { ...customer, role: 'tailor', email: 'new@example.com', phone: '0300-1234567' });
    assert.equal(phoneTaken.status, 409);
  });
});

describe('login and logout', () => {
  it('signs in with the email and password', async () => {
    const res = await post('/api/auth/login', { email: 'SANA@couture.com', password: PASSWORD });
    assert.equal(res.status, 200);
    assert.equal(res.body.user.id, 'T001');
    assert.equal(res.body.user.role, 'tailor');
    assert.equal(res.body.user.password_hash, undefined);
  });

  it('gives the same answer for a wrong password and an unknown email', async () => {
    const wrong = await post('/api/auth/login', { email: 'sana@couture.com', password: 'nope' });
    const unknown = await post('/api/auth/login', { email: 'nobody@example.com', password: 'nope' });
    assert.equal(wrong.status, 401);
    assert.deepEqual(wrong.body, unknown.body);
    assert.equal((await post('/api/auth/login', { email: 'sana@couture.com' })).status, 400);
  });

  it('refuses suspended and deleted accounts', async () => {
    const suspended = await store.collection('users').findById('C004');
    assert.equal((await post('/api/auth/login', { email: suspended.email, password: PASSWORD })).status, 403);
    await store.collection('users').updateById('C002', { deleted_at: new Date().toISOString() });
    const deleted = await store.collection('users').findById('C002');
    assert.equal((await post('/api/auth/login', { email: deleted.email, password: PASSWORD })).status, 401);
  });

  it('signs out, so the token stops working', async () => {
    const { body } = await post('/api/auth/login', { email: 'ayesha@email.com', password: PASSWORD });
    assert.equal((await request(app).post('/api/auth/logout').set(bearer(body.token))).status, 204);
    assert.equal((await request(app).get('/api/users/me').set(bearer(body.token))).status, 401);
  });
});

describe('forgot and reset password', () => {
  it('emails a code that sets a new password once', async () => {
    assert.equal((await post('/api/auth/forgot-password', { email: 'Ayesha@email.com' })).status, 204);
    assert.deepEqual(delivered, ['Password reset code for ayesha@email.com: RESETABC']);

    const short = await post('/api/auth/reset-password', { token: 'resetabc', new_password: 'abc' });
    assert.equal(short.status, 400);
    assert.equal((await post('/api/auth/reset-password', { token: 'resetabc', new_password: 'Brand-new1' })).status, 204);
    assert.equal((await post('/api/auth/reset-password', { token: 'RESETABC', new_password: 'Brand-new1' })).status, 400);

    assert.equal((await post('/api/auth/login', { email: 'ayesha@email.com', password: PASSWORD })).status, 401);
    assert.equal((await post('/api/auth/login', { email: 'ayesha@email.com', password: 'Brand-new1' })).status, 200);
  });

  it('answers 204 for an unknown email and sends nothing', async () => {
    assert.equal((await post('/api/auth/forgot-password', { email: 'nobody@example.com' })).status, 204);
    assert.deepEqual(delivered, []);
  });

  it('refuses an expired code', async () => {
    await post('/api/auth/forgot-password', { email: 'ayesha@email.com' });
    await store.collection('auth_codes').updateById('reset:C001', { expires_at: new Date(Date.now() - 1000).toISOString() });
    assert.equal((await post('/api/auth/reset-password', { token: 'RESETABC', new_password: 'Brand-new1' })).status, 400);
  });
});

describe('profile', () => {
  it('shows and changes the signed-in user', async () => {
    const me = await request(app).get('/api/users/me').set(bearer(tokenFor('C001')));
    assert.equal(me.body.name, 'Ayesha Khan');

    const res = await request(app).put('/api/users/me').set(bearer(tokenFor('C001'))).send({ name: ' Ayesha K. ', phone: '03119998887', city: '' });
    assert.equal(res.status, 200);
    assert.equal(res.body.name, 'Ayesha K.');
    assert.equal(res.body.phone, '0311-9998887');
    assert.equal(res.body.city, null);
  });

  it('checks the name and the phone', async () => {
    const asAyesha = bearer(tokenFor('C001'));
    assert.equal((await request(app).put('/api/users/me').set(asAyesha).send({ name: '  ' })).status, 400);
    const taken = await request(app).put('/api/users/me').set(asAyesha).send({ phone: '0302-3456789' });
    assert.equal(taken.status, 409);
    assert.equal((await request(app).put('/api/users/me').set(asAyesha).send({ phone: '0300-1234567' })).status, 200);
    assert.equal((await request(app).get('/api/users/me').set(bearer(tokenFor('AD001')))).status, 403);
  });

  it('uploads and removes a profile picture', async () => {
    const asAyesha = bearer(tokenFor('C001'));
    const up = await request(app).post('/api/users/me/avatar').set(asAyesha).attach('avatar', FILES.png, 'me.png');
    assert.equal(up.status, 200);
    assert.match(up.body.avatar, /\/uploads\/avatars\/.+\.png$/);
    assert.equal((await request(app).get('/api/users/me').set(asAyesha)).body.avatar, up.body.avatar);
    const noFile = await request(app).post('/api/users/me/avatar').set(asAyesha);
    assert.equal(noFile.status, 400);
    const pdf = await request(app).post('/api/users/me/avatar').set(asAyesha).attach('avatar', FILES.pdf, 'x.pdf');
    assert.equal(pdf.status, 400, 'a PDF is not an image');
    const removed = await request(app).delete('/api/users/me/avatar').set(asAyesha);
    assert.equal(removed.body.avatar, null);
  });
});
