'use strict';

// AI recommendations and wishlist, issue #21 (I2 and I4, docs/API.md 3.8 and 3.9).
// Customers only. The design catalogue is demo data (decision 10).
//   POST   /api/searches                   { query } records a search and works out its category
//   GET    /api/searches                   the customer's own searches, newest first
//   GET    /api/searches/trending?limit=   the most frequent searches of the last 7 days
//   GET    /api/ai/recommendations?query=&limit=
//   GET    /api/wishlist
//   POST   /api/wishlist                   { design_id }
//   DELETE /api/wishlist/:designId

const fs = require('node:fs');
const path = require('node:path');
const { Router } = require('express');

const store = require('../../db/store');
const validate = require('../../common/validate');
const { notFound } = require('../../common/errors');
const { nextId, defineIdKind } = require('../../common/ids');
const { nowIso, DAY_MS } = require('../../common/time');
const { newestFirst } = require('../../common/lists');
const { requireRole } = require('../../middleware/auth');
const { categoryFor, search, similar } = require('./match');
const { fileLink } = require('../../middleware/upload');
const { build, personalScores, popularity, dot } = require('./model');

defineIdKind('search', { collection: 'searches', prefix: 'S', digits: 4 });

const router = Router();
const designs = store.collection('designs');
const searches = store.collection('searches');
const wishlist = store.collection('wishlist');
const orders = store.collection('orders');
const customersOnly = requireRole('customer');

// A search repeated within this time is not counted again, so typing and
// searching twice does not push it up the trending list.
const REPEAT_MS = 10 * 60 * 1000;
const RECENT_SEARCHES = 10;

const PICTURES = path.join(__dirname, '..', '..', 'db', 'seed', 'pictures', 'designs');

function designView(req, design) {
  const demo = fs.existsSync(path.join(PICTURES, `${design.id}.jpg`)) ? `/demo/designs/${design.id}.jpg` : null;
  const link = design.image_url ?? demo;
  return {
    id: design.id,
    name: design.name,
    category: design.category,
    price_min: design.price_min,
    price_max: design.price_max,
    image_url: link ? fileLink(req, link) : null,
  };
}

const searchView = (item) => ({ query: item.query, category: item.category, created_at: item.created_at });
const catalogue = async () => (await designs.find()).sort((a, b) => a.id.localeCompare(b.id, 'en', { numeric: true }));

// POST /api/searches
router.post('/searches', customersOnly, async (req, res) => {
  const query = validate.text(validate.body(req).query, 'query', { min: 3, max: 100 }).replace(/\s+/g, ' ');
  const own = (await searches.find({ customer_id: req.user.id })).sort(newestFirst());
  const last = own[0];
  if (last && last.query.toLowerCase() === query.toLowerCase() && Date.now() - Date.parse(last.created_at) < REPEAT_MS) {
    return res.status(201).json(searchView(last));
  }
  const item = await searches.insert({
    id: nextId('search'),
    customer_id: req.user.id,
    query,
    category: categoryFor(query),
    created_at: nowIso(),
  });
  res.status(201).json(searchView(item));
});

// GET /api/searches — the latest 50.
router.get('/searches', customersOnly, async (req, res) => {
  const own = (await searches.find({ customer_id: req.user.id })).sort(newestFirst());
  res.json(own.slice(0, 50).map(searchView));
});

// GET /api/searches/trending?limit=10
// Searches are grouped without regard to capitals. count is the number of
// different customers who searched it, so one customer searching the same
// thing often does not make it trend. Each group shows the spelling used
// most, and ties go to the most recent search.
router.get('/searches/trending', customersOnly, async (req, res) => {
  const limit = validate.integer(req.query.limit, 'limit', { min: 1, max: 50, fallback: 10 });
  const since = Date.now() - 7 * DAY_MS;
  const recent = (await searches.find((item) => Date.parse(item.created_at) >= since)).sort(newestFirst());

  const groups = new Map();
  for (const item of recent) {
    const key = item.query.toLowerCase();
    const group = groups.get(key) || { customers: new Set(), spellings: new Map(), latest: item.created_at };
    group.customers.add(item.customer_id);
    group.count = group.customers.size;
    group.spellings.set(item.query, (group.spellings.get(item.query) || 0) + 1);
    groups.set(key, group);
  }
  const trending = [...groups.values()]
    .sort((a, b) => b.count - a.count || b.latest.localeCompare(a.latest))
    .slice(0, limit)
    .map((group) => ({
      query: [...group.spellings.entries()].sort((a, b) => b[1] - a[1])[0][0],
      count: group.count,
    }));
  res.json(trending);
});

// The trained model, kept until the data it learned from changes.
let cached = { key: null, model: null };

async function modelFor(all) {
  const [saved, placed, made] = await Promise.all([wishlist.find(), orders.find(), searches.find()]);
  const stamp = (list) => `${list.length}:${list.reduce((last, item) => (item.created_at > last ? item.created_at : last), '')}`;
  const key = [stamp(all.map((d) => ({ created_at: d.id }))), stamp(saved), stamp(placed), stamp(made)].join('|');
  if (cached.key !== key) cached = { key, model: build({ designs: all, wishlist: saved, orders: placed, searches: made }) };
  return cached.model;
}

// GET /api/ai/recommendations?query=&limit=6
// With a query: the designs that match it, ordered by how close their text is
// to it and then by the customer's taste. Without one: the designs the model
// scores highest for this customer. A customer with no history gets the most
// popular designs (docs/RECOMMENDATIONS.md).
router.get('/ai/recommendations', customersOnly, async (req, res) => {
  const query = validate.text(req.query.query, 'query', { required: false, max: 100 });
  const limit = validate.integer(req.query.limit, 'limit', { min: 1, max: 100, fallback: 6 });
  const all = await catalogue();
  const model = await modelFor(all);
  const recent = (await searches.find({ customer_id: req.user.id })).sort(newestFirst()).slice(0, RECENT_SEARCHES);
  const own = personalScores(model, req.user.id, all, recent);
  const byScore = (list, score) => [...list].sort((a, b) => score(b) - score(a));

  const like = validate.text(req.query.like, 'like', { required: false, max: 20 });

  let picked;
  if (like) {
    const design = all.find((item) => item.id === like);
    if (!design) throw notFound('Design not found');
    picked = similar(design, all);
  } else if (query) {
    const wanted = model.text.query(query);
    picked = byScore(search(query, all), (d) => dot(wanted, model.text.items.get(d.id)) + 0.2 * (own.get(d.id) || 0));
  } else {
    // Every design, so the feed can be scrolled: what suits the customer first,
    // then what is popular.
    const popular = popularity(model);
    picked = byScore(all, (d) => (own.get(d.id) || 0) * 1000 + (popular.get(d.id) || 0));
  }
  res.json(picked.slice(0, limit).map((design) => designView(req, design)));
});

// GET /api/wishlist — the latest saved first.
router.get('/wishlist', customersOnly, async (req, res) => {
  const saved = (await wishlist.find({ customer_id: req.user.id })).sort(newestFirst());
  const byId = new Map((await catalogue()).map((design) => [design.id, design]));
  res.json(saved.map((item) => byId.get(item.design_id)).filter(Boolean).map((design) => designView(req, design)));
});

// POST /api/wishlist — saving twice is not an error.
router.post('/wishlist', customersOnly, async (req, res) => {
  const designId = validate.text(validate.body(req).design_id, 'design_id', { max: 20 });
  if (!(await designs.findById(designId))) throw notFound('Design not found');
  const id = `${req.user.id}:${designId}`;
  if (!(await wishlist.findById(id))) {
    await wishlist.insert({ id, customer_id: req.user.id, design_id: designId, created_at: nowIso() });
  }
  res.status(204).end();
});

// DELETE /api/wishlist/:designId — 204 also when it was not saved.
router.delete('/wishlist/:designId', customersOnly, async (req, res) => {
  await wishlist.deleteById(`${req.user.id}:${req.params.designId}`);
  res.status(204).end();
});

module.exports = router;
