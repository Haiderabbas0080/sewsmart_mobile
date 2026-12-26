'use strict';

// Shared set-up for the tests. It sets the values the config needs before
// anything loads it, so the tests never use your own .env.

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

process.env.NODE_ENV = 'test';
process.env.JWT_SECRET = 'test-secret-that-is-long-enough-0123456789';
process.env.SEED_ADMIN_EMAIL = 'admin@sewsmart.com';
process.env.SEED_ADMIN_PASSWORD = 'admin-test-password';
process.env.SEED_USER_PASSWORD = 'user-test-password';
process.env.BCRYPT_ROUNDS = '4';
process.env.MAX_UPLOAD_MB = '1';
process.env.PRIVATE_UPLOAD_DIR = fs.mkdtempSync(path.join(os.tmpdir(), 'sewsmart-test-private-'));
process.env.UPLOAD_DIR = fs.mkdtempSync(path.join(os.tmpdir(), 'sewsmart-test-uploads-'));
// The try-on never leaves the computer in the tests: it is the mock, or a stand-in.
process.env.SEWSMART_PREVIEW_ENABLED = 'true';
process.env.SEWSMART_PREVIEW_PROVIDER = 'mock';
process.env.SEWSMART_PREVIEW_MOCK_DELAY_MS = '0';
process.env.GEMINI_API_KEY = '';
// No test sends a real email, whatever your .env holds.
process.env.BREVO_API_KEY = '';
process.env.BREVO_SENDER_EMAIL = '';
process.env.SEWSMART_IMAGE_MODEL = 'gemini-nano-banana-3';
process.env.SEWSMART_PREVIEW_TIMEOUT_SECONDS = '90';
process.env.SEWSMART_PREVIEW_DAILY_LIMIT_PER_USER = '9';
process.env.SEWSMART_PREVIEW_PROJECT_LIMIT = '1000';
process.env.SEWSMART_PREVIEW_BUDGET_USD = '5';
process.env.SEWSMART_PREVIEW_CONCURRENCY = '2';
process.env.SEWSMART_PREVIEW_RESULT_HOURS = '24';
process.env.SEWSMART_PREVIEW_DIR = fs.mkdtempSync(path.join(os.tmpdir(), 'sewsmart-test-try-on-'));
process.on('exit', () => {
  fs.rmSync(process.env.PRIVATE_UPLOAD_DIR, { recursive: true, force: true });
  fs.rmSync(process.env.UPLOAD_DIR, { recursive: true, force: true });
  fs.rmSync(process.env.SEWSMART_PREVIEW_DIR, { recursive: true, force: true });
});

const request = require('supertest');

const config = require('../src/config');
const store = require('../src/db/store');
const { createApp } = require('../src/app');
const { seed } = require('../src/db/seed');
const { signToken } = require('../src/middleware/auth');
const seedUsers = require('../src/db/seed/users');

const ADMIN = { email: 'admin@sewsmart.com', password: 'admin-test-password' };

// Empties the store and loads the demo data again.
function freshData() {
  return seed({
    adminEmail: ADMIN.email,
    adminPassword: ADMIN.password,
    userPassword: config.seed.userPassword,
    bcryptRounds: config.bcryptRounds,
  });
}

// A token for a demo account, without going through a login endpoint.
function tokenFor(id) {
  if (id.startsWith('AD')) return signToken({ id }, { admin: true });
  const user = seedUsers.find((candidate) => candidate.id === id);
  if (!user) throw new Error(`No demo user ${id}`);
  return signToken(user);
}

const bearer = (token) => ({ Authorization: `Bearer ${token}` });

// Smallest valid files of each type, for upload tests.
const FILES = {
  png: Buffer.from(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
    'base64',
  ),
  jpg: Buffer.from([0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01, 0xff, 0xd9]),
  pdf: Buffer.from('%PDF-1.4\n1 0 obj\n<<>>\nendobj\ntrailer\n<<>>\n%%EOF\n', 'latin1'),
};

module.exports = { request, config, store, createApp, freshData, tokenFor, bearer, ADMIN, FILES };
