'use strict';

// O6 Saved measurements, issue #17 (docs/API.md 3.6). One set per customer,
// stored under the customer's ID. weight is in kilograms, the other nine
// values in `unit`.
//   GET /api/measurements
//   PUT /api/measurements

const { Router } = require('express');

const store = require('../../db/store');
const validate = require('../../common/validate');
const { notFound } = require('../../common/errors');
const { nowIso } = require('../../common/time');
const { requireRole } = require('../../middleware/auth');

const router = Router();
const measurements = store.collection('measurements');
const customersOnly = requireRole('customer');

const LENGTHS = ['height', 'chest', 'waist', 'hips', 'shoulder', 'arm_length', 'inseam', 'neck', 'wrist'];

function measurementView(set) {
  return {
    unit: set.unit, height: set.height, weight: set.weight, chest: set.chest, waist: set.waist,
    hips: set.hips, shoulder: set.shoulder, arm_length: set.arm_length, inseam: set.inseam,
    neck: set.neck, wrist: set.wrist, updated_at: set.updated_at,
  };
}

// GET /api/measurements — 404 until the customer saves a set.
router.get('/measurements', customersOnly, async (req, res) => {
  const set = await measurements.findById(req.user.id);
  if (!set) throw notFound('No measurements saved yet');
  res.json(measurementView(set));
});

// PUT /api/measurements — creates the set the first time, replaces it after.
router.put('/measurements', customersOnly, async (req, res) => {
  const body = validate.body(req);
  const set = {
    unit: validate.oneOf(body.unit, 'unit', ['cm', 'in']),
    weight: validate.number(body.weight, 'weight', { min: 1, max: 300 }),
  };
  for (const field of LENGTHS) set[field] = validate.number(body[field], field, { min: 1, max: 300 });
  set.updated_at = nowIso();

  const saved = (await measurements.findById(req.user.id))
    ? await measurements.updateById(req.user.id, set)
    : await measurements.insert({ id: req.user.id, ...set });
  res.json(measurementView(saved));
});

module.exports = router;
