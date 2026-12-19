'use strict';

// Payouts are processed every Monday (3.12). Nothing in the admin panel pays
// withdrawals yet, so a pending withdrawal counts as paid at 11:00 on the first
// Monday after it was requested. This runs whenever withdrawals or earnings
// are read.

const store = require('../../db/store');
const { startOfWeek, DAY_MS } = require('../../common/time');

const PAYOUT_HOUR_MS = 11 * 60 * 60 * 1000;

// When a withdrawal requested at `requestedAt` is paid.
function payoutTime(requestedAt) {
  const nextMonday = startOfWeek(new Date(requestedAt)).getTime() + 7 * DAY_MS;
  return new Date(nextMonday + PAYOUT_HOUR_MS);
}

async function settleWithdrawals(userId, now = new Date()) {
  const withdrawals = store.collection('withdrawals');
  for (const item of await withdrawals.find({ user_id: userId, status: 'pending' })) {
    const paidAt = payoutTime(item.requested_at);
    if (paidAt <= now) await withdrawals.updateById(item.id, { status: 'paid', paid_at: paidAt.toISOString() });
  }
}

module.exports = { settleWithdrawals, payoutTime };
