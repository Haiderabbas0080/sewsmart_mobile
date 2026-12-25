'use strict';

// C2 Chat, issue #20 (docs/API.md 3.13). Each order has one conversation,
// between its customer and its tailor, so the order ID identifies it.
//   GET  /api/conversations                 one entry per order, latest activity first
//   GET  /api/orders/:id/messages           oldest first
//   POST /api/orders/:id/messages           { text, type: 'text' }, or multipart with a file (image or PDF) and text?
//                                           or { try_on_id, text? } to share a try-on preview
//   GET  /api/orders/:id/messages/:messageId/file   a shared preview, for the two people in the chat only
//   PUT  /api/orders/:id/messages/read      marks the messages to the signed-in user as read

const { Router } = require('express');

const store = require('../../db/store');
const validate = require('../../common/validate');
const { HttpError, badRequest, notFound, forbidden } = require('../../common/errors');
const { nextId, defineIdKind } = require('../../common/ids');
const { nowIso } = require('../../common/time');
const { displayName, loadUsers } = require('../../common/people');
const { notify } = require('../../common/notify');
const { requireRole } = require('../../middleware/auth');
const { createUpload, checkFiles, fileUrl, baseUrl } = require('../../middleware/upload');
const { previews } = require('../try-on');

defineIdKind('message', { collection: 'messages', prefix: 'MSG' });

const router = Router();
const messages = store.collection('messages');
const orders = store.collection('orders');
const signedIn = requireRole('customer', 'tailor');
const upload = createUpload({ folder: 'chat', allow: 'documents', maxFiles: 1 });

// A shared preview is behind the sign-in, every other file at a public link.
function messageFile(req, message) {
  if (message.preview_file) return `${baseUrl(req)}/api/orders/${message.order_id}/messages/${message.id}/file`;
  return message.file_url ?? null;
}

function messageView(req, message) {
  return {
    id: message.id,
    order_id: message.order_id,
    sender_id: message.sender_id,
    receiver_id: message.receiver_id,
    text: message.text,
    type: message.type,
    file_url: messageFile(req, message),
    is_read: Boolean(message.is_read),
    created_at: message.created_at,
  };
}

// The order, if the signed-in user is its customer or tailor (403 otherwise).
async function chatOrder(req) {
  const order = await orders.findById(req.params.id);
  if (!order) throw notFound('Order not found');
  if (order.customer_id !== req.user.id && order.tailor_id !== req.user.id) {
    throw forbidden('This conversation belongs to another customer and tailor');
  }
  return order;
}

const otherSide = (order, userId) => (order.customer_id === userId ? order.tailor_id : order.customer_id);
const byTime = (a, b) => a.created_at.localeCompare(b.created_at) || a.id.localeCompare(b.id, 'en', { numeric: true });

// GET /api/conversations
router.get('/conversations', signedIn, async (req, res) => {
  const ownField = req.user.role === 'customer' ? 'customer_id' : 'tailor_id';
  const [usersById, ownOrders, ownMessages] = await Promise.all([
    loadUsers(),
    orders.find({ [ownField]: req.user.id }),
    messages.find((message) => message.sender_id === req.user.id || message.receiver_id === req.user.id),
  ]);

  const list = ownOrders.map((order) => {
    const thread = ownMessages.filter((message) => message.order_id === order.id).sort(byTime);
    const last = thread.at(-1);
    const otherId = otherSide(order, req.user.id);
    const entry = {
      order_id: order.id,
      garment_type: order.garment_type,
      other_user_id: otherId,
      other_user_name: displayName(usersById.get(otherId)),
      last_message: last ? last.text || (last.type === 'image' ? 'Photo' : 'Document') : '',
      last_message_at: last ? last.created_at : null,
      unread_count: thread.filter((message) => message.receiver_id === req.user.id && !message.is_read).length,
    };
    return { entry, activity: last ? last.created_at : order.created_at };
  });
  list.sort((a, b) => b.activity.localeCompare(a.activity));
  res.json(list.map((item) => item.entry));
});

// GET /api/orders/:id/messages
router.get('/orders/:id/messages', signedIn, async (req, res) => {
  const order = await chatOrder(req);
  res.json((await messages.find({ order_id: order.id })).sort(byTime).map((message) => messageView(req, message)));
});

// POST /api/orders/:id/messages
// The other side gets a notification: `chat` for a customer and `message` for
// a tailor, the types their screens expect (section 2).
router.post('/orders/:id/messages', signedIn, upload.single('file'), checkFiles, async (req, res) => {
  const order = await chatOrder(req);
  const body = validate.body(req);
  const tryOnId = req.file ? '' : validate.text(body.try_on_id, 'try_on_id', { required: false, max: 40 });
  if (!req.file && !tryOnId && body.type !== undefined && body.type !== 'text') {
    throw badRequest('Send the picture or PDF as the file field');
  }
  const type = req.file?.mimetype === 'application/pdf' ? 'document' : req.file || tryOnId ? 'image' : 'text';
  const text = validate.text(body.text, 'text', { required: type === 'text', max: 2000 });
  // 404 when the preview is someone else's, 410 when it has expired.
  const shared = tryOnId ? await previews.share(tryOnId, req.user.id) : null;

  const receiverId = otherSide(order, req.user.id);
  const message = await messages.insert({
    id: nextId('message'),
    order_id: order.id,
    sender_id: req.user.id,
    receiver_id: receiverId,
    text,
    type,
    file_url: req.file ? fileUrl(req, req.file) : null,
    ...(shared && { preview_file: shared.name, preview_type: shared.mimeType }),
    is_read: false,
    created_at: nowIso(),
  }).catch(async (err) => {
    if (shared) await previews.unshare(shared.name);
    throw err;
  });

  const usersById = await loadUsers();
  const receiver = usersById.get(receiverId);
  if (receiver) {
    const preview = text || (type === 'image' ? 'Sent a photo' : 'Sent a document');
    await notify(receiverId, {
      type: receiver.role === 'tailor' ? 'message' : 'chat',
      title: `New message from ${displayName(usersById.get(req.user.id))}`,
      body: preview.length > 100 ? `${preview.slice(0, 97)}...` : preview,
    });
  }
  res.status(201).json(messageView(req, message));
});

// GET /api/orders/:id/messages/:messageId/file
router.get('/orders/:id/messages/:messageId/file', signedIn, async (req, res) => {
  const order = await chatOrder(req);
  const message = await messages.findById(req.params.messageId);
  if (!message?.preview_file || message.order_id !== order.id) throw notFound('Picture not found');
  const bytes = await previews.shared(message.preview_file);
  if (!bytes) throw new HttpError(410, 'This picture is no longer kept', 'expired');
  res.set({ 'Cache-Control': 'private, no-store', 'X-Content-Type-Options': 'nosniff' }).type(message.preview_type).send(bytes);
});

// PUT /api/orders/:id/messages/read
router.put('/orders/:id/messages/read', signedIn, async (req, res) => {
  const order = await chatOrder(req);
  for (const message of await messages.find({ order_id: order.id, receiver_id: req.user.id, is_read: false })) {
    await messages.updateById(message.id, { is_read: true });
  }
  res.status(204).end();
});

module.exports = router;
