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

const env = process.env.NODE_ENV || 'development';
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
  // Address of the Python AI service for the virtual try-on. Not used yet.
  aiServiceUrl: (process.env.AI_SERVICE_URL || '').replace(/\/+$/, ''),
};

module.exports = config;
