'use strict';

// P5 Payout accounts and P6 withdrawals, issue #19 (docs/API.md 3.12). Tailors only.
//   GET    /api/payout-accounts
//   POST   /api/payout-accounts            { type, account_number, account_name, bank_name?, iban? }
//   PUT    /api/payout-accounts/:id/default
//   DELETE /api/payout-accounts/:id
//   GET    /api/withdrawals
//   POST   /api/withdrawals                { amount? } no amount means the whole available balance
// A withdrawal stays pending until the admin pays it or marks it failed in the
// Payouts tab of the admin panel (4.12).

const { Router } = require('express');

const store = require('../../db/store');
const validate = require('../../common/validate');
const { badRequest, notFound, conflict } = require('../../common/errors');
const { nextId } = require('../../common/ids');
const { nowIso } = require('../../common/time');
const { newestFirst } = require('../../common/lists');
const { requireRole } = require('../../middleware/auth');
const { tailorBalance } = require('./earnings');

const router = Router();
const accounts = store.collection('payout_accounts');
const withdrawals = store.collection('withdrawals');
const tailorsOnly = requireRole('tailor');

const MINIMUM_WITHDRAWAL = 500;
const IBAN_PATTERN = /^PK\d{2}[A-Z]{4}\d{16}$/;

function accountView(account) {
  return {
    id: account.id,
    type: account.type,
    account_number: account.account_number,
    account_name: account.account_name,
    bank_name: account.bank_name ?? null,
    iban: account.iban ?? null,
    is_default: Boolean(account.is_default),
  };
}

function withdrawalView(item) {
  return {
    id: item.id,
    amount: item.amount,
    status: item.status,
    requested_at: item.requested_at,
    paid_at: item.paid_at ?? null,
    // Set when the admin could not send the money (4.12). The tailor reads the reason.
    failed_at: item.failed_at ?? null,
    failure_reason: item.failure_reason ?? null,
    account: item.account ?? null,
  };
}

// A bank account number: 8 to 24 digits, dashes and spaces allowed.
function bankNumber(value, field) {
  const clean = validate.text(value, field, { max: 40 });
  const digits = clean.replace(/[\s-]/g, '');
  if (!/^\d{8,24}$/.test(digits)) throw badRequest(`${field} must be 8 to 24 digits`);
  return clean;
}

function accountFields(body) {
  const type = validate.oneOf(body.type, 'type', ['jazzCash', 'easyPaisa', 'bank']);
  const fields = {
    type,
    account_number: type === 'bank' ? bankNumber(body.account_number, 'account_number') : validate.phone(body.account_number, 'account_number'),
    account_name: validate.text(body.account_name, 'account_name', { max: 60 }),
    bank_name: null,
    iban: null,
  };
  if (type === 'bank') {
    fields.bank_name = validate.text(body.bank_name, 'bank_name', { max: 40 });
    const iban = validate.text(body.iban, 'iban', { required: false, max: 40 }).replace(/\s/g, '').toUpperCase();
    if (iban && !IBAN_PATTERN.test(iban)) throw badRequest('iban must be a Pakistani IBAN such as PK36HABB0000123456789012');
    fields.iban = iban || null;
  }
  return fields;
}

async function ownAccount(req) {
  const account = await accounts.findById(req.params.id);
  if (!account || account.user_id !== req.user.id) throw notFound('Payout account not found');
  return account;
}

// GET /api/payout-accounts — the default first.
router.get('/payout-accounts', tailorsOnly, async (req, res) => {
  const list = (await accounts.find({ user_id: req.user.id }))
    .sort(newestFirst())
    .sort((a, b) => Number(b.is_default) - Number(a.is_default));
  res.json(list.map(accountView));
});

// POST /api/payout-accounts — the first account becomes the default.
router.post('/payout-accounts', tailorsOnly, async (req, res) => {
  const fields = accountFields(validate.body(req));
  const own = await accounts.find({ user_id: req.user.id });
  if (own.some((item) => item.type === fields.type && item.account_number === fields.account_number)) {
    throw conflict('This account is already saved');
  }
  const account = await accounts.insert({
    id: nextId('payoutAccount'),
    user_id: req.user.id,
    ...fields,
    is_default: own.length === 0,
    created_at: nowIso(),
  });
  res.status(201).json(accountView(account));
});

// PUT /api/payout-accounts/:id — changes the number, holder name, or a bank's
// name and IBAN. The type stays as it is; a different type is a new account.
router.put('/payout-accounts/:id', tailorsOnly, async (req, res) => {
  const account = await ownAccount(req);
  const fields = accountFields({ ...validate.body(req), type: account.type });
  const own = await accounts.find({ user_id: req.user.id });
  if (own.some((item) => item.id !== account.id && item.type === fields.type && item.account_number === fields.account_number)) {
    throw conflict('This account is already saved');
  }
  res.json(accountView(await accounts.updateById(account.id, { ...fields, updated_at: nowIso() })));
});

// PUT /api/payout-accounts/:id/default
router.put('/payout-accounts/:id/default', tailorsOnly, async (req, res) => {
  const account = await ownAccount(req);
  for (const other of await accounts.find({ user_id: req.user.id, is_default: true })) {
    if (other.id !== account.id) await accounts.updateById(other.id, { is_default: false });
  }
  res.json(accountView(await accounts.updateById(account.id, { is_default: true })));
});

// DELETE /api/payout-accounts/:id — 409 for the default while others remain.
router.delete('/payout-accounts/:id', tailorsOnly, async (req, res) => {
  const account = await ownAccount(req);
  const others = (await accounts.count({ user_id: req.user.id })) - 1;
  if (account.is_default && others > 0) throw conflict('Choose another default account before deleting this one');
  await accounts.deleteById(account.id);
  res.status(204).end();
});

// GET /api/withdrawals — newest first.
router.get('/withdrawals', tailorsOnly, async (req, res) => {
  const list = (await withdrawals.find({ user_id: req.user.id })).sort(newestFirst('requested_at'));
  res.json(list.map(withdrawalView));
});

// POST /api/withdrawals — paid to the default payout account.
router.post('/withdrawals', tailorsOnly, async (req, res) => {
  const body = validate.body(req);
  const asked = validate.number(body.amount, 'amount', { required: false, min: 1, max: 10_000_000 });
  const account = (await accounts.find({ user_id: req.user.id })).find((item) => item.is_default);
  if (!account) throw conflict('Add a payout account first');

  const { available } = await tailorBalance(req.user.id);
  const amount = asked ?? available;
  if (amount < MINIMUM_WITHDRAWAL) {
    throw badRequest(asked === undefined
      ? `Your available balance is Rs ${available}. The minimum withdrawal is Rs ${MINIMUM_WITHDRAWAL}`
      : `The minimum withdrawal is Rs ${MINIMUM_WITHDRAWAL}`);
  }
  if (amount > available) throw badRequest(`You can withdraw up to Rs ${available}`);

  const item = await withdrawals.insert({
    id: nextId('withdrawal'),
    user_id: req.user.id,
    amount,
    status: 'pending',
    requested_at: nowIso(),
    paid_at: null,
    account: accountView(account),
  });
  res.status(201).json(withdrawalView(item));
});

module.exports = router;
