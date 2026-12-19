'use strict';

// O7 Delivery addresses, issue #17 (docs/API.md 3.20). A customer keeps
// several addresses and one default, and orders are delivered to the default.
//   GET    /api/addresses
//   POST   /api/addresses                { label, street, area, city, phone, landmark? }
//   PUT    /api/addresses/:id            the same body
//   PUT    /api/addresses/:id/default
//   DELETE /api/addresses/:id

const { Router } = require('express');

const store = require('../../db/store');
const validate = require('../../common/validate');
const { notFound, conflict } = require('../../common/errors');
const { nextId, defineIdKind } = require('../../common/ids');
const { nowIso } = require('../../common/time');
const { newestFirst } = require('../../common/lists');
const { requireRole } = require('../../middleware/auth');

// ADR, because AD is the admin's prefix.
defineIdKind('address', { collection: 'addresses', prefix: 'ADR' });

const router = Router();
const addresses = store.collection('addresses');
const customersOnly = requireRole('customer');

function addressView(address) {
  return {
    id: address.id,
    label: address.label,
    street: address.street,
    area: address.area,
    city: address.city,
    phone: address.phone,
    landmark: address.landmark ?? null,
    is_default: Boolean(address.is_default),
  };
}

function addressFields(body) {
  return {
    label: validate.oneOf(body.label ?? 'other', 'label', ['home', 'work', 'other']),
    street: validate.text(body.street, 'street', { max: 120 }),
    area: validate.text(body.area, 'area', { max: 80 }),
    city: validate.text(body.city, 'city', { max: 40 }),
    phone: validate.phone(body.phone),
    landmark: validate.text(body.landmark, 'landmark', { required: false, max: 120 }) || null,
  };
}

async function ownAddress(req) {
  const address = await addresses.findById(req.params.id);
  if (!address || address.customer_id !== req.user.id) throw notFound('Address not found');
  return address;
}

// GET /api/addresses — the default first, then the newest.
router.get('/addresses', customersOnly, async (req, res) => {
  const list = (await addresses.find({ customer_id: req.user.id }))
    .sort(newestFirst())
    .sort((a, b) => Number(b.is_default) - Number(a.is_default));
  res.json(list.map(addressView));
});

// POST /api/addresses — the first address becomes the default.
router.post('/addresses', customersOnly, async (req, res) => {
  const fields = addressFields(validate.body(req));
  const hasOthers = (await addresses.count({ customer_id: req.user.id })) > 0;
  const address = await addresses.insert({
    id: nextId('address'),
    customer_id: req.user.id,
    ...fields,
    is_default: !hasOthers,
    created_at: nowIso(),
  });
  res.status(201).json(addressView(address));
});

// PUT /api/addresses/:id — is_default does not change here.
router.put('/addresses/:id', customersOnly, async (req, res) => {
  const address = await ownAddress(req);
  const fields = addressFields(validate.body(req));
  res.json(addressView(await addresses.updateById(address.id, { ...fields, updated_at: nowIso() })));
});

// PUT /api/addresses/:id/default
router.put('/addresses/:id/default', customersOnly, async (req, res) => {
  const address = await ownAddress(req);
  for (const other of await addresses.find({ customer_id: req.user.id, is_default: true })) {
    if (other.id !== address.id) await addresses.updateById(other.id, { is_default: false });
  }
  res.json(addressView(await addresses.updateById(address.id, { is_default: true })));
});

// DELETE /api/addresses/:id — 409 for the default while others remain.
router.delete('/addresses/:id', customersOnly, async (req, res) => {
  const address = await ownAddress(req);
  const others = (await addresses.count({ customer_id: req.user.id })) - 1;
  if (address.is_default && others > 0) {
    throw conflict('Choose another default address before deleting this one');
  }
  await addresses.deleteById(address.id);
  res.status(204).end();
});

module.exports = router;
