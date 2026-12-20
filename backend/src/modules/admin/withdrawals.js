'use strict';

// M13 Payouts (docs/API.md 4.12). Tailors ask for a withdrawal in the app (3.12).
// The admin sends the money by JazzCash, EasyPaisa or bank transfer, then marks
// the withdrawal paid here, or failed when it could not be sent. A failed
// withdrawal no longer counts against the tailor's balance, so the tailor can
// ask again. The tailor hears about both in the app.

const store = require('../../db/store');
const validate = require('../../common/validate');
const { notFound, conflict } = require('../../common/errors');
const { displayName, loadUsers } = require('../../common/people');
const { newestFirst } = require('../../common/lists');
const { nowIso } = require('../../common/time');
const { notify } = require('../../common/notify');

const withdrawals = store.collection('withdrawals');
const STATUSES = ['pending', 'paid', 'failed'];
const DEFAULT_FAILURE = 'The payout could not be sent to your payout account';
const ACCOUNT_NAMES = { jazzCash: 'JazzCash', easyPaisa: 'EasyPaisa', bank: 'bank' };

function withdrawalRow(item, usersById) {
  const tailor = usersById.get(item.user_id);
  return {
    id: item.id,
    tailor_id: item.user_id,
    tailor_name: displayName(tailor),
    owner_name: tailor ? tailor.name : null,
    phone: tailor ? tailor.phone ?? null : null,
    amount: item.amount,
    status: item.status,
    requested_at: item.requested_at,
    paid_at: item.paid_at ?? null,
    failed_at: item.failed_at ?? null,
    failure_reason: item.failure_reason ?? null,
    account: item.account ?? null,
  };
}

// "your JazzCash account 03001234567", for the tailor's notification.
function accountText(account) {
  if (!account) return 'your payout account';
  const name = ACCOUNT_NAMES[account.type] || 'payout';
  return `your ${name} account ${account.account_number}`;
}

const rupees = (amount) => `Rs ${amount.toLocaleString('en-US')}`;

async function pendingWithdrawal(id) {
  const item = await withdrawals.findById(id);
  if (!item) throw notFound('Withdrawal not found');
  if (item.status !== 'pending') throw conflict(`Withdrawal ${item.id} is already ${item.status}`);
  return item;
}

async function sendRow(res, item) {
  res.json(withdrawalRow(item, await loadUsers()));
}

// GET /api/admin/withdrawals?status=
async function listWithdrawals(req, res) {
  const status = validate.oneOf(req.query.status, 'status', STATUSES, { required: false });
  const [usersById, found] = await Promise.all([loadUsers(), withdrawals.find({ status })]);
  res.json(found.sort(newestFirst('requested_at')).map((item) => withdrawalRow(item, usersById)));
}

// PUT /api/admin/withdrawals/:id/pay
// The admin has sent the money.
async function payWithdrawal(req, res) {
  const item = await pendingWithdrawal(req.params.id);
  const updated = await withdrawals.updateById(item.id, { status: 'paid', paid_at: nowIso(), paid_by: req.user.id });
  await notify(item.user_id, {
    type: 'payment',
    title: 'Withdrawal paid',
    body: `${rupees(item.amount)} was sent to ${accountText(item.account)}.`,
  });
  await sendRow(res, updated);
}

// PUT /api/admin/withdrawals/:id/fail   { reason? }
// The money could not be sent. The amount goes back to the available balance.
async function failWithdrawal(req, res) {
  const item = await pendingWithdrawal(req.params.id);
  const reason = validate.text(validate.body(req).reason, 'reason', { required: false, max: 300, fallback: DEFAULT_FAILURE });
  const updated = await withdrawals.updateById(item.id, {
    status: 'failed',
    failed_at: nowIso(),
    failure_reason: reason,
  });
  await notify(item.user_id, {
    type: 'payment',
    title: 'Withdrawal failed',
    body: `${reason.replace(/[.!]+$/, '')}. ${rupees(item.amount)} is back in your available balance, so you can withdraw it again.`,
  });
  await sendRow(res, updated);
}

module.exports = { listWithdrawals, payWithdrawal, failWithdrawal };
