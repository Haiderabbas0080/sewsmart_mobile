'use strict';

// Live streams, issue #23 (docs/API.md 3.16 and 3.24). The video itself needs
// a streaming service later (decision 12). These routes keep the title, the
// numbers, the chat and the gifts.
//
// Tailor:
//   POST /api/streams                 { title, category, gifts_enabled? } goes live
//   PUT  /api/streams/:id/pin         { garment_ids } items of the tailor's price list, the first on top
//   PUT  /api/streams/:id/end
// Everyone signed in:
//   GET  /api/streams?status=live     most viewers first
//   GET  /api/streams/:id
//   GET  /api/streams/:id/messages    the latest 40 chat lines, oldest first
//   POST /api/streams/:id/messages    { text } viewers and the stream's tailor
// Viewers (customers):
//   POST /api/streams/:id/join, /leave, /like
//   POST /api/streams/:id/gifts       { gift } charged to the default payment method

const fsp = require('node:fs/promises');

const { Router } = require('express');

const store = require('../../db/store');
const validate = require('../../common/validate');
const { notFound, forbidden, conflict, badRequest } = require('../../common/errors');
const { nextId, defineIdKind } = require('../../common/ids');
const { nowIso } = require('../../common/time');
const { displayName, shortName, loadUsers } = require('../../common/people');
const { requireRole } = require('../../middleware/auth');
const { createUpload, checkFiles, fileUrl } = require('../../middleware/upload');
const { isExpired } = require('../payments/expiry');

defineIdKind('stream', { collection: 'streams', prefix: 'LIVE', digits: 4, start: 1001 });
defineIdKind('streamMessage', { collection: 'stream_messages', prefix: 'LM' });
defineIdKind('streamGift', { collection: 'stream_gifts', prefix: 'SG' });

const router = Router();
const streams = store.collection('streams');
const viewers = store.collection('stream_viewers');
const chat = store.collection('stream_messages');
const gifts = store.collection('stream_gifts');
const garments = store.collection('garments');
const signedIn = requireRole('customer', 'tailor');
const tailorsOnly = requireRole('tailor');
const customersOnly = requireRole('customer');
// The live "video" is sent as camera snapshots (~1 per second). Only the newest
// frame is kept per stream; the previous file is deleted as the next arrives.
const frameUpload = createUpload({ folder: 'streams', allow: 'images', maxFiles: 1 });

const CATEGORIES = ['Bridal Work', 'Stitching Tutorial', 'Design Showcase', 'Q&A Session'];
// The gifts the app offers, in rupees.
const GIFTS = { Star: 10, Rose: 50, Diamond: 100, Crown: 500 };
const CHAT_LINES = 40;
// The gifts named in recent_gifts, so the host and the viewers see who sent what.
const RECENT_GIFTS = 5;
const MAX_PINNED = 5;
// A live stream with no camera frame for this long is treated as abandoned
// (the app closed without ending it) and ended when it is next read.
const STALE_MS = 6 * 60 * 60 * 1000;

// The pinned items, the first on top. Streams from before several could be
// pinned have one pinned_garment_id.
const pinnedIds = (stream) => stream.pinned_garment_ids ?? (stream.pinned_garment_id ? [stream.pinned_garment_id] : []);

// userId is the caller, so each recent gift says whether it is their own
// (mine), and the app does not show their own gift twice.
async function streamView(stream, usersById, userId) {
  const received = await gifts.find({ stream_id: stream.id });
  const summary = Object.entries(GIFTS)
    .map(([name, amount]) => ({ name, amount, count: received.filter((gift) => gift.gift === name).length }))
    .filter((gift) => gift.count > 0);
  const recent = [...received]
    .sort((a, b) => a.created_at.localeCompare(b.created_at) || a.id.localeCompare(b.id, 'en', { numeric: true }))
    .slice(-RECENT_GIFTS)
    .map((gift) => ({
      id: gift.id,
      viewer_name: shortName(usersById.get(gift.viewer_id)),
      gift: gift.gift,
      amount: gift.amount,
      mine: gift.viewer_id === userId,
      created_at: gift.created_at,
    }));
  // An item taken off the price list is no longer pinned.
  const pinned = (await Promise.all(pinnedIds(stream).map((id) => garments.findById(id))))
    .filter(Boolean)
    .map(({ id, garment, price, estimated_time }) => ({ id, garment, price, estimated_time }));
  const end = stream.ended_at ? Date.parse(stream.ended_at) : Date.now();
  return {
    id: stream.id,
    tailor_id: stream.tailor_id,
    tailor_name: displayName(usersById.get(stream.tailor_id)),
    title: stream.title,
    category: stream.category,
    status: stream.status,
    gifts_enabled: stream.gifts_enabled,
    viewers: stream.viewers,
    peak_viewers: stream.peak_viewers,
    likes: stream.likes,
    earnings: stream.earnings,
    duration_seconds: Math.max(0, Math.floor((end - Date.parse(stream.started_at)) / 1000)),
    pinned_garments: pinned,
    // The top one alone, for app versions from before several could be pinned.
    pinned_garment_id: pinned[0]?.id ?? null,
    pinned_garment: pinned[0] ? { id: pinned[0].id, garment: pinned[0].garment, price: pinned[0].price } : null,
    started_at: stream.started_at,
    ended_at: stream.ended_at ?? null,
    gifts: summary,
    // The latest gifts, oldest first, for the gift pop-ups.
    recent_gifts: recent,
  };
}

async function sendStream(req, res, stream, status = 200) {
  res.status(status).json(await streamView(stream, await loadUsers(), req.user.id));
}

// Ends a stream the way PUT /end does: viewers leave, the last frame goes.
async function endStream(stream) {
  await viewers.deleteMany({ stream_id: stream.id });
  if (stream.frame_path) await fsp.rm(stream.frame_path, { force: true }).catch(() => {});
  return streams.updateById(stream.id, {
    status: 'ended', viewers: 0, ended_at: nowIso(), frame_path: null, frame_url: null, frame_at: null,
  });
}

async function endIfStale(stream) {
  if (stream.status !== 'live') return stream;
  const lastActive = Date.parse(stream.frame_at ?? stream.started_at);
  return Date.now() - lastActive > STALE_MS ? endStream(stream) : stream;
}

async function findStream(id) {
  const stream = await streams.findById(id);
  if (!stream) throw notFound('Live stream not found');
  return endIfStale(stream);
}

async function ownLiveStream(req) {
  const stream = await findStream(req.params.id);
  if (stream.tailor_id !== req.user.id) throw forbidden('This is another tailor\'s live stream');
  if (stream.status !== 'live') throw conflict('This live stream has ended');
  return stream;
}

async function liveStream(id) {
  const stream = await findStream(id);
  if (stream.status !== 'live') throw conflict('This live stream has ended');
  return stream;
}

// mine says whether the caller wrote the line, so the app shows it as "You".
function lineView(line, userId) {
  return { id: line.id, viewer_name: line.viewer_name, text: line.text, mine: line.user_id === userId, created_at: line.created_at };
}

// POST /api/streams
router.post('/streams', tailorsOnly, async (req, res) => {
  const body = validate.body(req);
  const title = validate.text(body.title, 'title', { min: 3, max: 80 });
  const category = validate.oneOf(body.category, 'category', CATEGORIES);
  const giftsEnabled = body.gifts_enabled === undefined ? true : validate.boolean(body.gifts_enabled, 'gifts_enabled');
  const current = await streams.findOne({ tailor_id: req.user.id, status: 'live' });
  if (current && (await endIfStale(current)).status === 'live') {
    throw conflict('End your current live stream first');
  }
  const stream = await streams.insert({
    id: nextId('stream'),
    tailor_id: req.user.id,
    title,
    category,
    status: 'live',
    gifts_enabled: giftsEnabled,
    viewers: 0,
    peak_viewers: 0,
    likes: 0,
    earnings: 0,
    pinned_garment_ids: [],
    started_at: nowIso(),
    ended_at: null,
  });
  await sendStream(req, res, stream, 201);
});

// GET /api/streams?status=live
router.get('/streams', signedIn, async (req, res) => {
  const status = validate.oneOf(req.query.status, 'status', ['live', 'ended'], { required: false, fallback: 'live' });
  await Promise.all((await streams.find({ status: 'live' })).map(endIfStale));
  const list = (await streams.find({ status })).sort((a, b) => b.viewers - a.viewers || b.started_at.localeCompare(a.started_at));
  const usersById = await loadUsers();
  res.json(await Promise.all(list.map((stream) => streamView(stream, usersById, req.user.id))));
});

// GET /api/streams/:id
router.get('/streams/:id', signedIn, async (req, res) => {
  await sendStream(req, res, await findStream(req.params.id));
});

// POST /api/streams/:id/frame — the host's camera sends its latest snapshot
// (multipart field "frame"), about once a second. Only the newest frame is
// kept, so the previous file is removed. 204, no body: the host does not need
// an answer each second.
router.post('/streams/:id/frame', tailorsOnly, frameUpload.single('frame'), checkFiles, async (req, res) => {
  const stream = await ownLiveStream(req);
  if (!req.file) throw badRequest('frame is required');
  const previous = stream.frame_path;
  await streams.updateById(stream.id, {
    frame_path: req.file.path,
    frame_url: fileUrl(req, req.file),
    frame_at: nowIso(),
  });
  if (previous && previous !== req.file.path) {
    await fsp.rm(previous, { force: true }).catch(() => {});
  }
  res.status(204).end();
});

// GET /api/streams/:id/frame — the latest frame for a viewer to show, or nulls
// before the first frame or once the stream has ended. Kept separate from the
// stream view so a viewer can refresh the picture often without the rest.
router.get('/streams/:id/frame', signedIn, async (req, res) => {
  const stream = await findStream(req.params.id);
  const live = stream.status === 'live';
  res.json({
    frame_url: live ? (stream.frame_url ?? null) : null,
    frame_at: live ? (stream.frame_at ?? null) : null,
  });
});

// PUT /api/streams/:id/pin
// garment_ids replaces the pinned items. garment_id, from older app versions,
// pins that one alone, and null takes everything down.
router.put('/streams/:id/pin', tailorsOnly, async (req, res) => {
  const stream = await ownLiveStream(req);
  const body = validate.body(req);
  let ids;
  if (body.garment_ids !== undefined) {
    if (!Array.isArray(body.garment_ids)) throw badRequest('garment_ids must be a list');
    ids = [...new Set(body.garment_ids.map((id) => validate.text(id, 'garment_ids', { max: 20 })))];
    if (ids.length > MAX_PINNED) throw badRequest(`You can pin up to ${MAX_PINNED} items at a time`);
  } else {
    ids = body.garment_id === null ? [] : [validate.text(body.garment_id, 'garment_id', { max: 20 })];
  }
  for (const id of ids) {
    const garment = await garments.findById(id);
    if (!garment || garment.tailor_id !== req.user.id) throw notFound('This garment is not in your price list');
  }
  await sendStream(req, res, await streams.updateById(stream.id, { pinned_garment_ids: ids }));
});

// PUT /api/streams/:id/end — the viewers leave with it, and the last frame is
// deleted so nothing of the video is kept after the stream.
router.put('/streams/:id/end', tailorsOnly, async (req, res) => {
  const stream = await ownLiveStream(req);
  await sendStream(req, res, await endStream(stream));
});

// GET /api/streams/:id/messages
router.get('/streams/:id/messages', signedIn, async (req, res) => {
  const stream = await findStream(req.params.id);
  const lines = (await chat.find({ stream_id: stream.id })).sort((a, b) => a.created_at.localeCompare(b.created_at) || a.id.localeCompare(b.id, 'en', { numeric: true }));
  res.json(lines.slice(-CHAT_LINES).map((line) => lineView(line, req.user.id)));
});

// POST /api/streams/:id/messages — a customer shows as "Fatima K.", the
// tailor as the shop name.
router.post('/streams/:id/messages', signedIn, async (req, res) => {
  const stream = await liveStream(req.params.id);
  if (req.user.role === 'tailor' && stream.tailor_id !== req.user.id) throw forbidden('Only viewers and the host can chat here');
  const text = validate.text(validate.body(req).text, 'text', { max: 300 });
  const usersById = await loadUsers();
  const me = usersById.get(req.user.id);
  const line = await chat.insert({
    id: nextId('streamMessage'),
    stream_id: stream.id,
    user_id: req.user.id,
    viewer_name: req.user.role === 'tailor' ? displayName(me) : shortName(me),
    text,
    created_at: nowIso(),
  });
  res.status(201).json(lineView(line, req.user.id));
});

// POST /api/streams/:id/join — an ended stream comes back with status ended
// and nothing is counted.
router.post('/streams/:id/join', customersOnly, async (req, res) => {
  let stream = await findStream(req.params.id);
  const presence = `${stream.id}:${req.user.id}`;
  if (stream.status === 'live' && !(await viewers.findById(presence))) {
    await viewers.insert({ id: presence, stream_id: stream.id, user_id: req.user.id, joined_at: nowIso() });
    const count = stream.viewers + 1;
    stream = await streams.updateById(stream.id, { viewers: count, peak_viewers: Math.max(stream.peak_viewers, count) });
  }
  await sendStream(req, res, stream);
});

// POST /api/streams/:id/leave
router.post('/streams/:id/leave', customersOnly, async (req, res) => {
  const stream = await findStream(req.params.id);
  if (await viewers.deleteById(`${stream.id}:${req.user.id}`)) {
    await streams.updateById(stream.id, { viewers: Math.max(0, stream.viewers - 1) });
  }
  res.status(204).end();
});

// POST /api/streams/:id/like — as many times as the viewer likes.
router.post('/streams/:id/like', customersOnly, async (req, res) => {
  const stream = await liveStream(req.params.id);
  await streams.updateById(stream.id, { likes: stream.likes + 1 });
  res.status(204).end();
});

// POST /api/streams/:id/gifts
// Charged to the viewer's default payment method (decision 17), which cannot
// be cash on delivery. The amount goes to the tailor's balance through
// stream_gifts, which the earnings of issue #19 read.
router.post('/streams/:id/gifts', customersOnly, async (req, res) => {
  const gift = validate.oneOf(validate.body(req).gift, 'gift', Object.keys(GIFTS));
  const stream = await liveStream(req.params.id);
  if (!stream.gifts_enabled) throw conflict('Gifts are turned off for this live stream');
  const method = await store.collection('payment_methods').findOne(
    (item) => item.customer_id === req.user.id && item.is_default && item.type !== 'cashOnDelivery',
  );
  if (!method) throw conflict('Choose a default payment method other than cash on delivery to send gifts');
  if (method.type === 'card' && isExpired(method.expiry)) {
    throw conflict('Your default card has expired. Choose another default payment method to send gifts');
  }

  await gifts.insert({
    id: nextId('streamGift'),
    stream_id: stream.id,
    tailor_id: stream.tailor_id,
    viewer_id: req.user.id,
    gift,
    amount: GIFTS[gift],
    payment_method_id: method.id,
    created_at: nowIso(),
  });
  await streams.updateById(stream.id, { earnings: stream.earnings + GIFTS[gift] });
  res.status(204).end();
});

module.exports = router;
