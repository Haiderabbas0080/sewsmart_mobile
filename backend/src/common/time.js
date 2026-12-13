'use strict';

// Dates are stored and sent as ISO 8601 strings in UTC (docs/API.md section 1).
// Calendar days, weeks and months for the admin figures follow the offset in
// TIMEZONE_OFFSET_MINUTES, Pakistan time by default, so "today" starts at
// midnight in Pakistan and not at 5 in the morning.

const config = require('../config');

const MINUTE_MS = 60 * 1000;
const DAY_MS = 24 * 60 * MINUTE_MS;

const offsetMs = () => config.timezoneOffsetMinutes * MINUTE_MS;

const nowIso = () => new Date().toISOString();

// An ISO date `days` days before `now`. Fractions are allowed: 0.25 is six hours.
function daysAgo(days, now = new Date()) {
  return new Date(now.getTime() - days * DAY_MS).toISOString();
}

// The local calendar fields of a moment, read through the UTC getters.
const toLocal = (date) => new Date(date.getTime() + offsetMs());
// The moment at which a local calendar time, given in UTC fields, happens.
const fromLocal = (localDate) => new Date(localDate.getTime() - offsetMs());

function startOfDay(date) {
  const local = toLocal(date);
  return fromLocal(new Date(Date.UTC(local.getUTCFullYear(), local.getUTCMonth(), local.getUTCDate())));
}

// Weeks start on Monday.
function startOfWeek(date) {
  const local = toLocal(date);
  const daysSinceMonday = (local.getUTCDay() + 6) % 7;
  return fromLocal(new Date(Date.UTC(
    local.getUTCFullYear(), local.getUTCMonth(), local.getUTCDate() - daysSinceMonday,
  )));
}

// The first moment of the month `monthsBack` months before the month of `date`.
function startOfMonth(date, monthsBack = 0) {
  const local = toLocal(date);
  return fromLocal(new Date(Date.UTC(local.getUTCFullYear(), local.getUTCMonth() - monthsBack, 1)));
}

// "2026-12" for a moment in December 2026, local time.
function monthKey(date) {
  const local = toLocal(date);
  return `${local.getUTCFullYear()}-${String(local.getUTCMonth() + 1).padStart(2, '0')}`;
}

// Reads "YYYY-MM-DD" as the start of that local day. Returns null when the text
// is not a real date.
function parseLocalDate(text) {
  const match = typeof text === 'string' && text.match(/^(\d{4})-(\d{2})-(\d{2})$/);
  if (!match) return null;
  const [year, month, day] = match.slice(1).map(Number);
  const local = new Date(Date.UTC(year, month - 1, day));
  if (local.getUTCFullYear() !== year || local.getUTCMonth() !== month - 1 || local.getUTCDate() !== day) {
    return null;
  }
  return fromLocal(local);
}

module.exports = {
  DAY_MS, nowIso, daysAgo, startOfDay, startOfWeek, startOfMonth, monthKey, parseLocalDate,
};
