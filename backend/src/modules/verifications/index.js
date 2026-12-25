'use strict';

// Verifications, M6 (issue #24). Tailors send their documents
// (docs/API.md 3.22) and the admin decides (4.5).
//   GET  /api/verifications/me                               the signed-in user's latest request
//   POST /api/verifications                                  send or update documents (multipart)
//   GET  /api/verifications/:id/documents/:type              one file, for its tailor and the admin only
//   GET  /api/admin/verifications?status=                    the admin's list
//   PUT  /api/admin/verifications/:id/approve
//   PUT  /api/admin/verifications/:id/reject
//   POST /api/admin/verifications/:id/request-documents

const fsp = require('node:fs/promises');
const path = require('node:path');

const { Router } = require('express');

const config = require('../../config');
const store = require('../../db/store');
const validate = require('../../common/validate');
const { badRequest, conflict, notFound } = require('../../common/errors');
const { requireRole, requireAdmin } = require('../../middleware/auth');
const { createUpload, checkFiles, baseUrl } = require('../../middleware/upload');
const { nextId } = require('../../common/ids');
const { newestFirst } = require('../../common/lists');
const { displayName, loadUsers } = require('../../common/people');
const { notify } = require('../../common/notify');
const { nowIso } = require('../../common/time');

const router = Router();
const verifications = store.collection('verifications');
const users = store.collection('users');

// The documents a tailor sends. Any other file field is refused with 400.
const DOCUMENTS = ['cnicFront', 'cnicBack', 'businessProof'];

const upload = createUpload({ folder: 'documents', allow: 'documents', maxFiles: 3, private: true });
const documentFields = upload.fields(DOCUMENTS.map((name) => ({ name, maxCount: 1 })));

const DOCUMENTS_DIR = path.join(config.privateUploadDir, 'documents');
const TYPES = { '.jpg': 'image/jpeg', '.png': 'image/png', '.webp': 'image/webp', '.pdf': 'application/pdf' };

// `file` is the name on disk and stays on the server. The url needs a token.
// It is empty for the demo requests, which have no files.
const documentsView = (req, request) => request.documents.map(({ type, file }) => ({
  type,
  url: file ? `${baseUrl(req)}/api/verifications/${request.id}/documents/${type}` : '',
  content_type: file ? TYPES[path.extname(file)] : null,
}));

function mobileView(req, request, user) {
  return {
    id: request.id,
    status: request.status,
    cnic_number: request.cnic_number,
    documents: documentsView(req, request),
    submitted_at: request.submitted_at,
    rejection_reason: request.rejection_reason,
    admin_message: request.admin_message,
    // Still true while an update waits, or after one is rejected.
    is_verified: Boolean(user?.is_verified),
  };
}

function adminRow(req, request, user) {
  return {
    id: request.id,
    user_id: request.user_id,
    name: displayName(user),
    phone: user ? user.phone : null,
    city: user ? user.city : null,
    role: request.role,
    submitted_at: request.submitted_at,
    status: request.status,
    // True when the business proof is on file.
    documents_submitted: request.documents.some((document) => document.type === 'businessProof'),
    documents: documentsView(req, request),
    // A verified tailor sent new documents. The badge stays meanwhile.
    is_update: Boolean(request.is_update),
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
router.get('/verifications/me', requireRole('tailor'), async (req, res) => {
  const mine = await verifications.find({ user_id: req.user.id });
  if (mine.length === 0) throw notFound('You have not sent your documents yet');
  res.json(mobileView(req, mine.sort(newestFirst('submitted_at'))[0], await users.findById(req.user.id)));
});

// POST /api/verifications
// Multipart form data: cnic_number, and one file each for cnicFront, cnicBack
// and businessProof. Images or PDF.
// A new request replaces one that is still pending, and a document that is not
// sent again is taken from it. A verified tailor sends only what changed: the
// CNIC number is fixed, the rest comes from the approved request, and the badge
// stays while the admin checks. The approved request is kept either way.
router.post('/verifications', requireRole('tailor'), documentFields, checkFiles, async (req, res) => {
  const { role, id: userId } = req.user;
  const user = await users.findById(userId);
  const mine = (await verifications.find({ user_id: userId })).sort(newestFirst('submitted_at'));
  const pending = mine.find((request) => request.status === 'pending');
  const approved = user.is_verified ? mine.find((request) => request.status === 'approved') : undefined;

  const typed = req.body?.cnic_number;
  const cnic = approved && !typed ? approved.cnic_number : cnicNumber(typed);
  if (approved && cnic !== approved.cnic_number) throw badRequest('Your CNIC number is verified and cannot be changed');
  const files = req.files || {};
  if (approved && !DOCUMENTS.some((type) => files[type])) throw badRequest('Send at least one new document');
  const earlier = (type) => (pending || approved)?.documents.find((document) => document.type === type);
  const missing = DOCUMENTS.filter((type) => !files[type] && !earlier(type));
  if (missing.length) throw badRequest(`Send these documents too: ${missing.join(', ')}`);

  await verifications.deleteMany({ user_id: userId, status: 'pending' });
  const request = await verifications.insert({
    id: nextId('verification'),
    user_id: userId,
    role,
    cnic_number: cnic,
    documents: DOCUMENTS.map((type) => (files[type] ? { type, file: files[type][0].filename } : earlier(type))),
    is_update: Boolean(approved),
    status: 'pending',
    submitted_at: nowIso(),
    decided_at: null,
    rejection_reason: null,
    admin_message: null,
  });
  if (pending) await removeUnusedFiles(pending);
  res.status(201).json(mobileView(req, request, user));
});

// Deletes the files of a replaced request that no other request still uses.
async function removeUnusedFiles(request) {
  const inUse = new Set((await verifications.find()).flatMap((other) => other.documents.map((document) => document.file)));
  const unused = request.documents.filter(({ file }) => file && !inUse.has(file));
  await Promise.all(unused.map(({ file }) => fsp.rm(path.join(DOCUMENTS_DIR, file), { force: true })));
}

// GET /api/verifications/:id/documents/:type
// 404 for anyone else's, so the answer does not say that a request exists.
router.get('/verifications/:id/documents/:type', requireRole('tailor', 'admin'), async (req, res) => {
  const request = await verifications.findById(req.params.id);
  const allowed = request && (req.user.role === 'admin' || request.user_id === req.user.id);
  const file = allowed && request.documents.find((document) => document.type === req.params.type)?.file;
  if (!file) throw notFound('Document not found');
  const bytes = await fsp.readFile(path.join(DOCUMENTS_DIR, path.basename(file))).catch(() => null);
  if (!bytes) throw notFound('Document not found');
  res.set({ 'Cache-Control': 'private, no-store', 'X-Content-Type-Options': 'nosniff' })
    .type(TYPES[path.extname(file)]).send(bytes);
});

// GET /api/admin/verifications?status=
// The screens filter by role themselves.
router.get('/admin/verifications', requireAdmin, async (req, res) => {
  const status = validate.oneOf(req.query.status, 'status', ['pending', 'approved', 'rejected'], { required: false });
  const [usersById, found] = await Promise.all([loadUsers(), verifications.find({ status })]);
  res.json(found.sort(newestFirst('submitted_at')).map((request) => adminRow(req, request, usersById.get(request.user_id))));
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
    title: request.is_update ? 'Documents updated' : 'You are verified',
    body: request.is_update
      ? 'Your new documents were approved.'
      : 'Your documents were approved. Your account is now verified.',
  });
  res.json(adminRow(req, updated, user));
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
    title: request.is_update ? 'Document update not approved' : 'Verification not approved',
    body: `${reason.replace(/[.!]+$/, '')}. ${request.is_update
      ? 'You are still verified with your earlier documents.'
      : 'You can send your documents again from the Verification screen.'}`,
  });
  res.json(adminRow(req, updated, await users.findById(request.user_id)));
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
