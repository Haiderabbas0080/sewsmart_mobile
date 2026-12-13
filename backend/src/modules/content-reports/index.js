'use strict';

// Content reports, part of M11 (issue #24).
//   POST /api/content-reports                      a user reports something (docs/API.md 3.23)
//   GET  /api/admin/content/reports?status=        the admin's list (4.10)
//   PUT  /api/admin/content/reports/:id/resolve    remove, warn or dismiss

const { Router } = require('express');

const store = require('../../db/store');
const validate = require('../../common/validate');
const { badRequest, conflict, notFound } = require('../../common/errors');
const { requireRole, requireAdmin } = require('../../middleware/auth');
const { nextId } = require('../../common/ids');
const { newestFirst } = require('../../common/lists');
const { notify } = require('../../common/notify');
const { nowIso } = require('../../common/time');
const { recalcTailorRating } = require('../../common/ratings');
const {
  TARGET_TYPES, ACTIONS, findTarget, describeTarget, ownerOf, flagTarget, unflagIfClear, closeReportsFor,
} = require('./reports');

const router = Router();
const reports = store.collection('content_reports');

const TARGET_LABELS = { design: 'design', review: 'review', profile: 'profile' };

function adminRow(report) {
  return {
    id: report.id,
    reporter_name: report.reporter_name,
    reported_item: report.reported_item,
    target_type: report.target_type,
    target_id: report.target_id,
    reason: report.reason,
    details: report.details,
    created_at: report.created_at,
    status: report.status,
    action: report.action,
    resolved_at: report.resolved_at,
  };
}

// POST /api/content-reports
// Reporting the same item twice is not an error. The person reported is never
// told who reported them.
router.post('/content-reports', requireRole('customer', 'tailor', 'rider'), async (req, res) => {
  const body = validate.body(req);
  const targetType = validate.oneOf(body.target_type, 'target_type', TARGET_TYPES);
  const targetId = validate.text(body.target_id, 'target_id', { max: 40 });
  const reason = validate.text(body.reason, 'reason', { max: 200 });
  const details = validate.text(body.details, 'details', { required: false, max: 2000 });

  const target = await findTarget(targetType, targetId);
  if (!target) throw notFound(`There is no ${TARGET_LABELS[targetType]} with the ID ${targetId}`);

  const report = await reports.insert({
    id: nextId('contentReport'),
    reporter_id: req.user.id,
    reporter_name: req.user.name,
    target_type: targetType,
    target_id: targetId,
    reported_item: await describeTarget(targetType, target),
    reason,
    details,
    status: 'pending',
    action: null,
    created_at: nowIso(),
    resolved_at: null,
  });
  await flagTarget(targetType, targetId);

  res.status(201).json({
    id: report.id,
    target_type: report.target_type,
    target_id: report.target_id,
    reason: report.reason,
    details: report.details,
    status: report.status,
    created_at: report.created_at,
  });
});

// GET /api/admin/content/reports?status=
router.get('/admin/content/reports', requireAdmin, async (req, res) => {
  const status = validate.oneOf(req.query.status, 'status', ['pending', 'resolved'], { required: false });
  const found = await reports.find({ status });
  res.json(found.sort(newestFirst()).map(adminRow));
});

// PUT /api/admin/content/reports/:id/resolve
// remove deletes the reported design or review, warn notifies its owner, and
// dismiss only closes the report. A profile cannot be removed here (decision 7).
router.put('/admin/content/reports/:id/resolve', requireAdmin, async (req, res) => {
  const action = validate.oneOf(validate.body(req).action, 'action', ACTIONS);
  const report = await reports.findById(req.params.id);
  if (!report) throw notFound('Report not found');
  if (report.status === 'resolved') throw conflict('This report is already resolved');

  const { target_type: type, target_id: targetId } = report;
  if (action === 'remove' && type === 'profile') {
    throw badRequest('A profile cannot be removed here. Suspend the tailor on the Tailors screen, or warn or dismiss.');
  }

  const target = await findTarget(type, targetId);
  const updated = await reports.updateById(report.id, { status: 'resolved', action, resolved_at: nowIso() });

  if (action === 'remove' && target) {
    if (type === 'design') {
      await store.collection('portfolio').deleteById(targetId);
    } else {
      await store.collection('reviews').deleteById(targetId);
      await recalcTailorRating(target.tailor_id);
    }
    // The item is gone, so the other reports about it are settled too.
    await closeReportsFor(type, targetId, 'remove');
  } else if (target) {
    if (action === 'warn') {
      await notify(ownerOf(type, target), {
        type: 'account',
        title: 'Warning from SewSmart',
        body: `Your ${TARGET_LABELS[type]} was reported for "${report.reason}". Please follow the SewSmart guidelines, or your account can be suspended.`,
      });
    }
    await unflagIfClear(type, targetId);
  }

  res.json(adminRow(updated));
});

module.exports = router;
