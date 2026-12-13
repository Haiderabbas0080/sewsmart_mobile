'use strict';

// Verifications, M6 (issue #24). Tailors and riders send their documents
// (docs/API.md 3.22) and the admin decides (4.5).
//   GET  /api/verifications/me                               the signed-in user's latest request
//   POST /api/verifications                                  send documents (multipart)
//   GET  /api/admin/verifications?status=                    the admin's list
//   PUT  /api/admin/verifications/:id/approve
//   PUT  /api/admin/verifications/:id/reject
//   POST /api/admin/verifications/:id/request-documents

const { Router } = require('express');

const store = require('../../db/store');
const validate = require('../../common/validate');
const { badRequest, conflict, notFound } = require('../../common/errors');
const { requireRole, requireAdmin } = require('../../middleware/auth');
const { createUpload, checkFiles, fileUrl } = require('../../middleware/upload');
const { nextId } = require('../../common/ids');
const { newestFirst } = require('../../common/lists');
const { displayName, loadUsers } = require('../../common/people');
const { notify } = require('../../common/notify');
const { nowIso } = require('../../common/time');

const router = Router();
const verifications = store.collection('verifications');
const users = store.collection('users');

// The documents each role sends. The third one is the role's extra document.
const DOCUMENTS = {
  tailor: ['cnicFront', 'cnicBack', 'businessProof'],
  rider: ['cnicFront', 'cnicBack', 'drivingLicence'],
};
const ALL_DOCUMENT_TYPES = ['cnicFront', 'cnicBack', 'businessProof', 'drivingLicence'];

const upload = createUpload({ folder: 'documents', allow: 'documents', maxFiles: 3 });
const documentFields = upload.fields(ALL_DOCUMENT_TYPES.map((name) => ({ name, maxCount: 1 })));

function mobileView(request) {
  return {
    id: request.id,
    status: request.status,
    cnic_number: request.cnic_number,
    documents: request.documents,
    submitted_at: request.submitted_at,
    rejection_reason: request.rejection_reason,
    admin_message: request.admin_message,
  };
}

function adminRow(request, user) {
  const extraDocument = DOCUMENTS[request.role][2];
  return {
    id: request.id,
    user_id: request.user_id,
    name: displayName(user),
    phone: user ? user.phone : null,
    city: user ? user.city : null,
    role: request.role,
    submitted_at: request.submitted_at,
    status: request.status,
    // True when the role's extra document is on file: business proof for a
    // tailor, driving licence for a rider.
    documents_submitted: request.documents.some((document) => document.type === extraDocument),
    documents: request.documents,
    cnic_number: request.cnic_number,
    rejection_reason: request.rejection_reason,
    admin_message: request.admin_message,
  };
}

// 13 digits, with or without dashes. Saved as 35202-1234567-1.
function cnicNumber(value) {
  const digits = validate.text(value, 'cnic_number', { max: 20 }).replace(/[\s-]/g, '');
  if (!/^\d{13}$/.test(digits)) throw badRequest('cnic_number must have 13 digits');
  return `${digits.slice(0, 5)}-${digits.slice(5, 12)}-${digits.slice(12)}`;
}

async function findRequest(id) {
  const request = await verifications.findById(id);
  if (!request) throw notFound('Verification request not found');
  return request;
}

function mustBePending(request) {
  if (request.status !== 'pending') throw conflict(`This request is already ${request.status}`);
}

// GET /api/verifications/me
router.get('/verifications/me', requireRole('tailor', 'rider'), async (req, res) => {
  const mine = await verifications.find({ user_id: req.user.id });
  if (mine.length === 0) throw notFound('You have not sent your documents yet');
  res.json(mobileView(mine.sort(newestFirst('submitted_at'))[0]));
});

// POST /api/verifications
// Multipart form data: cnic_number, and one file each for cnicFront, cnicBack,
// and businessProof (tailor) or drivingLicence (rider). Images or PDF.
// A new request replaces one that is still pending.
router.post('/verifications', requireRole('tailor', 'rider'), documentFields, checkFiles, async (req, res) => {
  const { role, id: userId } = req.user;
  const cnic = cnicNumber(req.body?.cnic_number);
  const files = req.files || {};
  const needed = DOCUMENTS[role];

  const extra = Object.keys(files).filter((type) => !needed.includes(type));
  if (extra.length) throw badRequest(`A ${role} does not send ${extra.join(', ')}`);
  const missing = needed.filter((type) => !files[type]);
  if (missing.length) throw badRequest(`Send these documents too: ${missing.join(', ')}`);

  await verifications.deleteMany({ user_id: userId, status: 'pending' });
  const request = await verifications.insert({
    id: nextId('verification'),
    user_id: userId,
    role,
    cnic_number: cnic,
    documents: needed.map((type) => ({ type, url: fileUrl(req, files[type][0]) })),
    status: 'pending',
    submitted_at: nowIso(),
    decided_at: null,
    rejection_reason: null,
    admin_message: null,
  });
  res.status(201).json(mobileView(request));
});

// GET /api/admin/verifications?status=
// The screens filter by role themselves.
router.get('/admin/verifications', requireAdmin, async (req, res) => {
  const status = validate.oneOf(req.query.status, 'status', ['pending', 'approved', 'rejected'], { required: false });
  const [usersById, found] = await Promise.all([loadUsers(), verifications.find({ status })]);
  res.json(found.sort(newestFirst('submitted_at')).map((request) => adminRow(request, usersById.get(request.user_id))));
});

// PUT /api/admin/verifications/:id/approve
router.put('/admin/verifications/:id/approve', requireAdmin, async (req, res) => {
  const request = await findRequest(req.params.id);
  mustBePending(request);

  const updated = await verifications.updateById(request.id, {
    status: 'approved',
    decided_at: nowIso(),
    admin_message: null,
  });
  const user = await users.updateById(request.user_id, { is_verified: true });
  await notify(request.user_id, {
    type: 'verified',
    title: 'You are verified',
    body: 'Your documents were approved. Your account is now verified.',
  });
  res.json(adminRow(updated, user));
});

// PUT /api/admin/verifications/:id/reject
router.put('/admin/verifications/:id/reject', requireAdmin, async (req, res) => {
  const reason = validate.text(validate.body(req).reason, 'reason', { max: 500 });
  const request = await findRequest(req.params.id);
  mustBePending(request);

  const updated = await verifications.updateById(request.id, {
    status: 'rejected',
    rejection_reason: reason,
    decided_at: nowIso(),
  });
  await notify(request.user_id, {
    type: 'account',
    title: 'Verification not approved',
    body: `${reason.replace(/[.!]+$/, '')}. You can send your documents again from the Verification screen.`,
  });
  res.json(adminRow(updated, await users.findById(request.user_id)));
});

// POST /api/admin/verifications/:id/request-documents
// The request stays pending and the applicant gets the message.
router.post('/admin/verifications/:id/request-documents', requireAdmin, async (req, res) => {
  const message = validate.text(validate.body(req).message, 'message', {
    required: false,
    max: 500,
    fallback: 'Please send your documents again.',
  });
  const request = await findRequest(req.params.id);
  mustBePending(request);

  await verifications.updateById(request.id, { admin_message: message });
  await notify(request.user_id, { type: 'account', title: 'More documents needed', body: message });
  res.status(204).end();
});

module.exports = router;
