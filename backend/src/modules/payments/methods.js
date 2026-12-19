'use strict';

// P2 Saved payment methods, issue #19 (docs/API.md 3.7). Customers only.
//   GET    /api/payment-methods
//   POST   /api/payment-methods             { type, account_number, account_name }
//   PUT    /api/payment-methods/:id/default
//   DELETE /api/payment-methods/:id
//
// A card keeps its last four digits only, never the full number.

const { Router } = require('express');

const store = require('../../db/store');
const validate = require('../../common/validate');
const { badRequest, notFound, conflict } = require('../../common/errors');
const { nextId } = require('../../common/ids');
const { nowIso } = require('../../common/time');
const { newestFirst } = require('../../common/lists');
const { requireRole } = require('../../middleware/auth');

const router = Router();
const methods = store.collection('payment_methods');
const customersOnly = requireRole('customer');
const TYPES = ['jazzCash', 'easyPaisa', 'bank', 'card', 'cashOnDelivery'];

function methodView(method) {
  return {
    id: method.id,
    type: method.type,
    detail: method.detail,
    account_name: method.account_name,
    is_default: Boolean(method.is_default),
  };
}

// The text the list shows for the number the customer typed.
function detailFor(type, value) {
  if (type === 'cashOnDelivery') return '';
  if (type === 'jazzCash' || type === 'easyPaisa') return validate.phone(value, 'account_number');
  const clean = validate.text(value, 'account_number', { max: 40 });
  const digits = clean.replace(/[\s-]/g, '');
  if (type === 'card') {
    if (!/^\d{13,19}$/.test(digits)) throw badRequest('account_number must be a card number of 13 to 19 digits');
    return `•••• ${digits.slice(-4)}`;
  }
  if (!/^\d{8,24}$/.test(digits)) throw badRequest('account_number must be 8 to 24 digits');
  return clean;
}

async function ownMethod(req) {
  const method = await methods.findById(req.params.id);
  if (!method || method.customer_id !== req.user.id) throw notFound('Payment method not found');
  return method;
}

// GET /api/payment-methods — the default first.
router.get('/payment-methods', customersOnly, async (req, res) => {
  const list = (await methods.find({ customer_id: req.user.id }))
    .sort(newestFirst())
    .sort((a, b) => Number(b.is_default) - Number(a.is_default));
  res.json(list.map(methodView));
});

// POST /api/payment-methods — the first method becomes the default.
router.post('/payment-methods', customersOnly, async (req, res) => {
  const body = validate.body(req);
  const type = validate.oneOf(body.type, 'type', TYPES);
  const detail = detailFor(type, body.account_number);
  const accountName = validate.text(body.account_name, 'account_name', { required: type !== 'cashOnDelivery', max: 60 });

  const own = await methods.find({ customer_id: req.user.id });
  if (own.some((item) => item.type === type && item.detail === detail)) {
    throw conflict(type === 'cashOnDelivery' ? 'Cash on delivery is already saved' : 'This payment method is already saved');
  }
  const method = await methods.insert({
    id: nextId('paymentMethod'),
    customer_id: req.user.id,
    type,
    detail,
    account_name: accountName,
    is_default: own.length === 0,
    created_at: nowIso(),
  });
  res.status(201).json(methodView(method));
});

// PUT /api/payment-methods/:id/default
router.put('/payment-methods/:id/default', customersOnly, async (req, res) => {
  const method = await ownMethod(req);
  for (const other of await methods.find({ customer_id: req.user.id, is_default: true })) {
    if (other.id !== method.id) await methods.updateById(other.id, { is_default: false });
  }
  res.json(methodView(await methods.updateById(method.id, { is_default: true })));
});

// DELETE /api/payment-methods/:id — 409 for the default while others remain.
router.delete('/payment-methods/:id', customersOnly, async (req, res) => {
  const method = await ownMethod(req);
  const others = (await methods.count({ customer_id: req.user.id })) - 1;
  if (method.is_default && others > 0) throw conflict('Choose another default method before deleting this one');
  await methods.deleteById(method.id);
  res.status(204).end();
});

module.exports = router;
