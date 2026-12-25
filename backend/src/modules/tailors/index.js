'use strict';

// Tailors and catalogue, issue #16 (docs/API.md 3.1, 3.4 and 3.17).
//   GET    /api/tailors?category=&city=&rating=&price=&q=     search, highest rated first
//   GET    /api/tailors/:id                                   one tailor's public profile
//   PUT    /api/tailors/:id                                   the tailor edits their profile
//   GET    /api/tailors/:id/portfolio                         portfolio samples
//   POST   /api/tailors/:id/portfolio                         multipart: image, title?
//   DELETE /api/tailors/:id/portfolio/:itemId
//   GET    /api/tailors/:id/garments                          the tailor's price list
//   POST   /api/tailors/:id/garments                          { garment, price, estimated_time }
//   PUT    /api/tailors/:id/garments/:garmentId
//   DELETE /api/tailors/:id/garments/:garmentId
//   GET    /api/saved-tailors                                 the customer's saved tailors, latest first
//   POST   /api/saved-tailors                                 { tailor_id }
//   DELETE /api/saved-tailors/:id
//   GET    /api/garments/pricing                              one shared list, the lowest price of each garment
//   GET    /api/categories                                    the admin's category list (4.11)
//
// Only the tailor who owns a profile may change it, its portfolio or its
// price list. Everyone signed in may read them.

const { Router } = require('express');

const store = require('../../db/store');
const validate = require('../../common/validate');
const { badRequest, notFound, forbidden, conflict } = require('../../common/errors');
const { nextId, defineIdKind } = require('../../common/ids');
const { nowIso } = require('../../common/time');
const { displayName } = require('../../common/people');
const { newestFirst } = require('../../common/lists');
const { startsWord, inCategory } = require('../../common/search');
const { requireRole } = require('../../middleware/auth');
const { createUpload, checkFiles, fileUrl, fileLink } = require('../../middleware/upload');
const { closeReportsFor } = require('../content-reports/reports');

defineIdKind('garment', { collection: 'garments', prefix: 'G' });

const router = Router();
const users = store.collection('users');
const garments = store.collection('garments');
const portfolio = store.collection('portfolio');
const savedTailors = store.collection('saved_tailors');
const signedIn = requireRole('customer', 'tailor');
const tailorsOnly = requireRole('tailor');
const customersOnly = requireRole('customer');
const upload = createUpload({ folder: 'portfolio', allow: 'images', maxFiles: 1 });

// Orders that count on a profile: delivered or completed.
const DONE_STATUSES = new Set(['delivered', 'completed']);
const visible = (user) => user && user.role === 'tailor' && !user.deleted_at && user.status === 'active';

// The tailor object TailorModel.fromJson reads. `name` is the shop name, and
// `portfolio` is the list of active sample pictures.
function tailorView(user, { req, garmentList, portfolioList, orders }) {
  const prices = garmentList.filter((item) => item.tailor_id === user.id).map((item) => item.price);
  return {
    id: user.id,
    name: displayName(user),
    category: user.category || 'General',
    city: user.city || '',
    bio: user.bio || '',
    avatar: user.avatar || '',
    rating: user.rating ?? 0,
    review_count: user.review_count ?? 0,
    price_from: prices.length ? Math.min(...prices) : 0,
    total_orders: orders.filter((order) => order.tailor_id === user.id && DONE_STATUSES.has(order.status)).length,
    specialties: user.specialties || [],
    is_verified: Boolean(user.is_verified),
    portfolio: portfolioList
      .filter((item) => item.tailor_id === user.id && item.status === 'active' && item.image_url)
      .sort(newestFirst())
      .map((item) => fileLink(req, item.image_url)),
    experience_years: user.experience_years ?? 0,
  };
}

async function loadContext(req) {
  const [garmentList, portfolioList, orders] = await Promise.all([
    garments.find(),
    portfolio.find(),
    store.collection('orders').find(),
  ]);
  return { req, garmentList, portfolioList, orders };
}

async function findTailor(id) {
  const user = await users.findById(id);
  if (!visible(user)) throw notFound('Tailor not found');
  return user;
}

// For the routes that change a profile: the signed-in tailor must own it.
function mustOwn(req) {
  if (req.user.id !== req.params.id) throw forbidden('You can only change your own profile');
}

function garmentView(item) {
  return { id: item.id, garment: item.garment, price: item.price, estimated_time: item.estimated_time };
}

function portfolioView(req, item) {
  return {
    id: item.id,
    tailor_id: item.tailor_id,
    title: item.title || '',
    image_url: fileLink(req, item.image_url),
    status: item.status,
    created_at: item.created_at,
  };
}

async function categories() {
  const settings = await store.collection('settings').findById('platform');
  return settings ? settings.categories : [];
}

// GET /api/categories
router.get('/categories', signedIn, async (req, res) => {
  res.json(await categories());
});

// GET /api/garments/pricing
// Decision 9: each tailor's own list is the real one. This shared list gives
// the lowest price of each garment among the tailors customers can see.
router.get('/garments/pricing', signedIn, async (req, res) => {
  const tailorIds = new Set((await users.find()).filter(visible).map((user) => user.id));
  const cheapest = new Map();
  for (const item of await garments.find()) {
    if (!tailorIds.has(item.tailor_id)) continue;
    const key = item.garment.toLowerCase();
    if (!cheapest.has(key) || item.price < cheapest.get(key).price) cheapest.set(key, item);
  }
  const list = [...cheapest.values()]
    .sort((a, b) => a.garment.localeCompare(b.garment))
    .map((item) => ({ ...garmentView(item), id: item.garment.toLowerCase().replace(/[^a-z0-9]+/g, '-') }));
  res.json(list);
});

// GET /api/tailors?category=&city=&rating=&price=&q=
// rating is the lowest rating and price the highest starting price wanted.
router.get('/tailors', signedIn, async (req, res) => {
  const category = validate.text(req.query.category, 'category', { required: false, max: 40 });
  const city = validate.text(req.query.city, 'city', { required: false, max: 40 }).toLowerCase();
  const minRating = validate.number(req.query.rating, 'rating', { min: 0, max: 5, required: false, fallback: 0 });
  const maxPrice = validate.number(req.query.price, 'price', { min: 0, required: false, fallback: null });
  const query = validate.text(req.query.q, 'q', { required: false, max: 60 }).toLowerCase();

  const context = await loadContext(req);
  const list = (await users.find())
    .filter(visible)
    .map((user) => tailorView(user, context))
    .filter((tailor) => !category || category === 'All' || inCategory(tailor, category))
    .filter((tailor) => !city || tailor.city.toLowerCase() === city)
    .filter((tailor) => tailor.rating >= minRating)
    .filter((tailor) => maxPrice === null || (tailor.price_from > 0 && tailor.price_from <= maxPrice))
    .filter((tailor) => !query || [tailor.name, tailor.city, tailor.category, ...tailor.specialties]
      .some((value) => startsWord(value, query)))
    .sort((a, b) => b.rating - a.rating || b.total_orders - a.total_orders);
  res.json(list);
});

// GET /api/saved-tailors: the latest saved first. A tailor who closed the shop
// or was suspended is left out.
router.get('/saved-tailors', customersOnly, async (req, res) => {
  const saved = (await savedTailors.find({ customer_id: req.user.id })).sort(newestFirst());
  const byId = new Map((await users.find()).filter(visible).map((user) => [user.id, user]));
  const context = await loadContext(req);
  res.json(saved.map((item) => byId.get(item.tailor_id)).filter(Boolean).map((user) => tailorView(user, context)));
});

// POST /api/saved-tailors: saving twice is not an error.
router.post('/saved-tailors', customersOnly, async (req, res) => {
  const tailor = await findTailor(validate.text(validate.body(req).tailor_id, 'tailor_id', { max: 20 }));
  const id = `${req.user.id}:${tailor.id}`;
  if (!(await savedTailors.findById(id))) {
    await savedTailors.insert({ id, customer_id: req.user.id, tailor_id: tailor.id, created_at: nowIso() });
  }
  res.status(204).end();
});

// DELETE /api/saved-tailors/:id: 204 also when the tailor was not saved.
router.delete('/saved-tailors/:id', customersOnly, async (req, res) => {
  await savedTailors.deleteById(`${req.user.id}:${req.params.id}`);
  res.status(204).end();
});

// GET /api/tailors/:id
router.get('/tailors/:id', signedIn, async (req, res) => {
  res.json(tailorView(await findTailor(req.params.id), await loadContext(req)));
});

// PUT /api/tailors/:id
// name is the shop name. phone is the account's phone. category is one of the
// admin's categories.
router.put('/tailors/:id', tailorsOnly, async (req, res) => {
  mustOwn(req);
  await findTailor(req.params.id);
  const body = validate.body(req);
  const changes = {};
  if (body.name !== undefined) changes.business_name = validate.text(body.name, 'name', { max: 80 });
  if (body.city !== undefined) changes.city = validate.text(body.city, 'city', { required: false, max: 40 });
  if (body.bio !== undefined) changes.bio = validate.text(body.bio, 'bio', { required: false, max: 500 });
  if (body.experience_years !== undefined) {
    changes.experience_years = validate.integer(body.experience_years ?? undefined, 'experience_years', { min: 0, max: 60, fallback: 0 });
  }
  if (body.category !== undefined) changes.category = validate.oneOf(body.category, 'category', await categories());
  if (body.specialties !== undefined) {
    if (!Array.isArray(body.specialties) || body.specialties.some((item) => typeof item !== 'string')) {
      throw badRequest('specialties must be a list of names');
    }
    changes.specialties = [...new Set(body.specialties.map((item) => item.trim()).filter(Boolean))].slice(0, 10);
  }
  if (body.phone !== undefined) {
    changes.phone = validate.phone(body.phone);
    const owner = await users.findOne((user) => user.phone === changes.phone && !user.deleted_at && user.id !== req.user.id);
    if (owner) throw conflict('Another account uses this phone number');
  }
  const user = await users.updateById(req.params.id, { ...changes, updated_at: nowIso() });
  res.json(tailorView(user, await loadContext(req)));
});

// GET /api/tailors/:id/portfolio
// The owner sees every sample, others only the active ones.
router.get('/tailors/:id/portfolio', signedIn, async (req, res) => {
  await findTailor(req.params.id);
  const isOwner = req.user.id === req.params.id;
  const items = (await portfolio.find({ tailor_id: req.params.id }))
    .filter((item) => isOwner || item.status === 'active')
    .sort(newestFirst());
  res.json(items.map((item) => portfolioView(req, item)));
});

// POST /api/tailors/:id/portfolio
// The owner is checked before the file is saved.
router.post(
  '/tailors/:id/portfolio',
  tailorsOnly,
  (req, res, next) => { mustOwn(req); next(); },
  upload.single('image'),
  checkFiles,
  async (req, res) => {
    if (!req.file) throw badRequest('Send the picture as the image field');
    const item = await portfolio.insert({
      id: nextId('portfolio'),
      tailor_id: req.user.id,
      title: validate.text(req.body?.title, 'title', { required: false, max: 60 }),
      image_url: fileUrl(req, req.file),
      status: 'active',
      created_at: nowIso(),
    });
    res.status(201).json(portfolioView(req, item));
  },
);

// DELETE /api/tailors/:id/portfolio/:itemId
// Open reports about the sample close with it.
router.delete('/tailors/:id/portfolio/:itemId', tailorsOnly, async (req, res) => {
  mustOwn(req);
  const item = await portfolio.findById(req.params.itemId);
  if (!item || item.tailor_id !== req.user.id) throw notFound('Portfolio sample not found');
  await portfolio.deleteById(item.id);
  await closeReportsFor('design', item.id, 'remove');
  res.status(204).end();
});

// GET /api/tailors/:id/garments
router.get('/tailors/:id/garments', signedIn, async (req, res) => {
  await findTailor(req.params.id);
  const items = (await garments.find({ tailor_id: req.params.id })).sort((a, b) => a.price - b.price);
  res.json(items.map(garmentView));
});

function garmentFields(body, { required }) {
  const fields = {};
  if (required || body.garment !== undefined) fields.garment = validate.text(body.garment, 'garment', { max: 40 });
  if (required || body.price !== undefined) fields.price = validate.number(body.price, 'price', { min: 1, max: 1_000_000 });
  if (required || body.estimated_time !== undefined) {
    fields.estimated_time = validate.text(body.estimated_time, 'estimated_time', { max: 30 });
  }
  return fields;
}

async function nameTaken(tailorId, garment, exceptId) {
  const same = await garments.findOne((item) => item.tailor_id === tailorId && item.id !== exceptId
    && item.garment.toLowerCase() === garment.toLowerCase());
  return Boolean(same);
}

// POST /api/tailors/:id/garments
router.post('/tailors/:id/garments', tailorsOnly, async (req, res) => {
  mustOwn(req);
  const fields = garmentFields(validate.body(req), { required: true });
  if (await nameTaken(req.user.id, fields.garment)) throw conflict(`${fields.garment} is already on your price list`);
  const item = await garments.insert({ id: nextId('garment'), tailor_id: req.user.id, ...fields, created_at: nowIso() });
  res.status(201).json(garmentView(item));
});

async function ownGarment(req) {
  mustOwn(req);
  const item = await garments.findById(req.params.garmentId);
  if (!item || item.tailor_id !== req.user.id) throw notFound('Garment not found');
  return item;
}

// PUT /api/tailors/:id/garments/:garmentId
router.put('/tailors/:id/garments/:garmentId', tailorsOnly, async (req, res) => {
  const item = await ownGarment(req);
  const fields = garmentFields(validate.body(req), { required: false });
  if (fields.garment && (await nameTaken(req.user.id, fields.garment, item.id))) {
    throw conflict(`${fields.garment} is already on your price list`);
  }
  res.json(garmentView(await garments.updateById(item.id, { ...fields, updated_at: nowIso() })));
});

// DELETE /api/tailors/:id/garments/:garmentId
router.delete('/tailors/:id/garments/:garmentId', tailorsOnly, async (req, res) => {
  const item = await ownGarment(req);
  await garments.deleteById(item.id);
  res.status(204).end();
});

module.exports = router;
