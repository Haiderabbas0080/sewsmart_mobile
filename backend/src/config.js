'use strict';

// Reads the settings from backend/.env once, when the server starts.
// Copy .env.example to .env and fill it in before the first run.

const path = require('node:path');

require('dotenv').config({ path: path.resolve(__dirname, '..', '.env'), quiet: true });

const JWT_SECRET_PLACEHOLDER = 'change-this-to-a-long-random-string';

function required(name) {
  const value = (process.env[name] || '').trim();
  if (!value) {
    throw new Error(
      `${name} is not set. Copy backend/.env.example to backend/.env and fill it in.`,
    );
  }
  return value;
}

function number(name, fallback) {
  const raw = process.env[name];
  if (raw === undefined || raw.trim() === '') return fallback;
  const value = Number(raw);
  if (!Number.isFinite(value)) throw new Error(`${name} must be a number, got "${raw}"`);
  return value;
}

function password(name) {
  const value = required(name);
  if (value.length < 8) throw new Error(`${name} must be at least 8 characters`);
  return value;
}

// A whole number of at least `min`, for limits that guard money.
function limit(name, fallback, min = 0) {
  const value = number(name, fallback);
  if (!Number.isInteger(value) || value < min) throw new Error(`${name} must be a whole number of at least ${min}`);
  return value;
}

const env = process.env.NODE_ENV || 'development';

// The virtual try-on (docs/API.md 3.11). It is off until SEWSMART_PREVIEW_ENABLED
// is exactly true, and a live preview costs money.
function tryOnSettings() {
  const provider = (process.env.SEWSMART_PREVIEW_PROVIDER || 'gemini').trim();
  if (!['gemini', 'mock'].includes(provider)) {
    throw new Error('SEWSMART_PREVIEW_PROVIDER must be gemini or mock');
  }
  const enabled = (process.env.SEWSMART_PREVIEW_ENABLED || '').trim() === 'true';
  // Only these two, so a misspelled production is refused as well.
  if (enabled && provider === 'mock' && !['development', 'test'].includes(env)) {
    throw new Error('SEWSMART_PREVIEW_PROVIDER=mock is for development only. It cannot run in production.');
  }
  return {
    enabled,
    provider,
    geminiApiKey: (process.env.GEMINI_API_KEY || '').trim(),
    model: (process.env.SEWSMART_IMAGE_MODEL || 'gemini-nano-banana-3').trim(),
    timeoutMs: limit('SEWSMART_PREVIEW_TIMEOUT_SECONDS', 90, 1) * 1000,
    dailyLimitPerUser: limit('SEWSMART_PREVIEW_DAILY_LIMIT_PER_USER', 9),
    // Every paid attempt this project may ever make, failed ones included.
    projectLimit: limit('SEWSMART_PREVIEW_PROJECT_LIMIT', 60),
    // Dollars, worked out from the token counts Google returns.
    budgetUsd: number('SEWSMART_PREVIEW_BUDGET_USD', 5),
    concurrency: limit('SEWSMART_PREVIEW_CONCURRENCY', 2, 1),
    resultHours: limit('SEWSMART_PREVIEW_RESULT_HOURS', 24, 1),
    // Finished previews. Not under uploadDir, which anyone can read from.
    privateDir: path.resolve(__dirname, '..', process.env.SEWSMART_PREVIEW_DIR || 'private/try-on'),
    mockDelayMs: limit('SEWSMART_PREVIEW_MOCK_DELAY_MS', 1500),
  };
}

const jwtSecret = required('JWT_SECRET');

if (jwtSecret === JWT_SECRET_PLACEHOLDER && env === 'production') {
  throw new Error('JWT_SECRET still has the example value. Set a long random string.');
}

const config = {
  env,
  port: number('PORT', 5000),
  jwtSecret,
  // server.js warns about it when the API starts.
  usesExampleJwtSecret: jwtSecret === JWT_SECRET_PLACEHOLDER,
  jwtExpiresIn: process.env.JWT_EXPIRES_IN || '7d',
  bcryptRounds: number('BCRYPT_ROUNDS', 10),
  // A comma-separated list of origins that may call the API from a browser,
  // or * for any origin. The admin panel runs in the browser.
  corsOrigin: process.env.CORS_ORIGIN || '*',
  uploadDir: path.resolve(__dirname, '..', process.env.UPLOAD_DIR || 'uploads'),
  // Identity documents. Not under uploadDir, which anyone can read from.
  privateUploadDir: path.resolve(__dirname, '..', process.env.PRIVATE_UPLOAD_DIR || 'private/uploads'),
  maxUploadMb: number('MAX_UPLOAD_MB', 5),
  // Start of file links, for example https://api.sewsmart.pk. When empty, links
  // use the address the request came to.
  publicBaseUrl: (process.env.PUBLIC_BASE_URL || '').replace(/\/+$/, ''),
  // Offset from UTC for calendar days, weeks and months in the admin figures.
  // 300 minutes is Pakistan time.
  timezoneOffsetMinutes: number('TIMEZONE_OFFSET_MINUTES', 300),
  // MongoDB keeps the data when this is set, for example
  // mongodb://127.0.0.1:27017/sewsmart. Empty keeps the data in memory only.
  mongodbUri: (process.env.MONGODB_URI || '').trim(),
  seed: {
    adminEmail: (process.env.SEED_ADMIN_EMAIL || 'admin@sewsmart.com').trim().toLowerCase(),
    adminPassword: password('SEED_ADMIN_PASSWORD'),
    userPassword: password('SEED_USER_PASSWORD'),
  },
  tryOn: tryOnSettings(),
};

// Everything in uploadDir can be opened by anyone with its link.
for (const [name, directory] of [['SEWSMART_PREVIEW_DIR', config.tryOn.privateDir], ['PRIVATE_UPLOAD_DIR', config.privateUploadDir]]) {
  const inside = path.relative(config.uploadDir, directory);
  if (!inside.startsWith('..') && !path.isAbsolute(inside)) {
    throw new Error(`${name} must be outside UPLOAD_DIR, because uploads are public`);
  }
}

module.exports = config;
