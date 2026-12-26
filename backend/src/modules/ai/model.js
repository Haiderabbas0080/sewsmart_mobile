'use strict';

// The recommendation model (docs/RECOMMENDATIONS.md). Two parts, blended:
//   content        TF-IDF vectors of the design names and categories, compared
//                  by cosine similarity with what the customer showed interest in
//   collaborative  matrix factorization trained by gradient descent on which
//                  customers saved, ordered or searched which designs
// Plain functions with a fixed random seed, so the same data always gives the
// same result.

const { words, categoryFor, rank } = require('./match');

// How much each action says about a customer's taste.
const WEIGHT = { order: 4, wishlist: 3, search: 1 };
const HALF_LIFE_DAYS = 30;
const CONTENT_SHARE = 0.6;

function tokens(design) {
  return [...words(design.name), `cat:${design.category}`];
}

function normalise(vector) {
  const length = Math.hypot(...vector.values()) || 1;
  for (const [key, value] of vector) vector.set(key, value / length);
  return vector;
}

const dot = (a, b) => [...a].reduce((sum, [key, value]) => sum + value * (b.get(key) || 0), 0);

function textVectors(designs) {
  const seen = new Map();
  for (const design of designs) {
    for (const token of new Set(tokens(design))) seen.set(token, (seen.get(token) || 0) + 1);
  }
  const idf = (token) => Math.log((designs.length + 1) / ((seen.get(token) || 0) + 1)) + 1;
  const vectorOf = (list) => {
    const vector = new Map();
    for (const token of list) vector.set(token, (vector.get(token) || 0) + idf(token));
    return normalise(vector);
  };
  return {
    items: new Map(designs.map((design) => [design.id, vectorOf(tokens(design))])),
    query: (text) => {
      const category = categoryFor(text);
      return vectorOf([...words(text), ...(category === 'General' ? [] : [`cat:${category}`])]);
    },
  };
}

// [{ customer_id, design_id, weight }] from the saved designs, the orders and
// the searches. Older actions count less. Orders and searches are free text, so
// they count for the designs closest to that text.
function interactions({ designs, wishlist = [], orders = [], searches = [] }, now = Date.now()) {
  const found = new Map();
  const add = (customerId, designId, weight, createdAt) => {
    const days = Math.max(0, (now - Date.parse(createdAt)) / 86400000) || 0;
    const key = `${customerId}|${designId}`;
    const item = found.get(key) || { customer_id: customerId, design_id: designId, weight: 0 };
    item.weight += weight * 0.5 ** (days / HALF_LIFE_DAYS);
    found.set(key, item);
  };
  for (const item of wishlist) add(item.customer_id, item.design_id, WEIGHT.wishlist, item.created_at);
  for (const order of orders) {
    if (order.status === 'cancelled' || order.status === 'rejected') continue;
    const [design] = rank(order.garment_type, designs);
    if (design) add(order.customer_id, design.id, WEIGHT.order, order.created_at);
  }
  for (const search of searches) {
    rank(search.query, designs).slice(0, 3).forEach((design, place) => {
      add(search.customer_id, design.id, WEIGHT.search / (place + 1), search.created_at);
    });
  }
  return [...found.values()];
}

// A small seeded random generator (mulberry32).
function random(seed) {
  let state = seed;
  return () => {
    state = (state + 0x6d2b79f5) | 0;
    let t = Math.imul(state ^ (state >>> 15), 1 | state);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

// Matrix factorization for implicit feedback: each customer and design gets a
// few learned numbers whose product is high when the customer acted on the
// design. Cells with no action count as 0 with less confidence.
function train(list, designIds, { factors = 6, epochs = 150, rate = 0.03, penalty = 0.05, seed = 7 } = {}) {
  const next = random(seed);
  const customerIds = [...new Set(list.map((item) => item.customer_id))].sort();
  const fresh = () => Array.from({ length: factors }, () => (next() - 0.5) * 0.1);
  const customers = new Map(customerIds.map((id) => [id, fresh()]));
  const items = new Map(designIds.map((id) => [id, fresh()]));
  const weights = new Map(list.map((item) => [`${item.customer_id}|${item.design_id}`, item.weight]));

  for (let epoch = 0; epoch < epochs; epoch += 1) {
    for (const customerId of customerIds) {
      const p = customers.get(customerId);
      for (const designId of designIds) {
        const q = items.get(designId);
        const weight = weights.get(`${customerId}|${designId}`) || 0;
        const confidence = weight ? 1 + weight : 0.2;
        let guess = 0;
        for (let f = 0; f < factors; f += 1) guess += p[f] * q[f];
        const error = (weight ? 1 : 0) - guess;
        for (let f = 0; f < factors; f += 1) {
          const was = p[f];
          p[f] += rate * (Math.min(confidence, 5) * error * q[f] - penalty * p[f]);
          q[f] += rate * (Math.min(confidence, 5) * error * was - penalty * q[f]);
        }
      }
    }
  }
  return {
    score(customerId, designId) {
      const p = customers.get(customerId);
      const q = items.get(designId);
      return p && q ? p.reduce((sum, value, f) => sum + value * q[f], 0) : 0;
    },
  };
}

function build(data) {
  const list = interactions(data);
  return {
    list,
    text: textVectors(data.designs),
    factors: train(list, data.designs.map((design) => design.id)),
  };
}

const clamp = (value) => Math.min(1, Math.max(0, value));

// The score of every design for one customer, id -> number. Empty when the
// customer has done nothing yet.
function personalScores(model, customerId, designs, searches = []) {
  const own = model.list.filter((item) => item.customer_id === customerId);
  const profile = new Map();
  const addTo = (vector, weight) => {
    for (const [key, value] of vector) profile.set(key, (profile.get(key) || 0) + value * weight);
  };
  for (const item of own) addTo(model.text.items.get(item.design_id) || new Map(), item.weight);
  // The customer's own words count too, newer searches more.
  searches.forEach((search, position) => addTo(model.text.query(search.query), 1 / (position + 1)));
  if (!profile.size) return new Map();
  normalise(profile);
  return new Map(designs.map((design) => [
    design.id,
    CONTENT_SHARE * clamp(dot(profile, model.text.items.get(design.id)))
      + (1 - CONTENT_SHARE) * clamp(model.factors.score(customerId, design.id)),
  ]));
}

// How much everyone acted on each design, for customers with no history.
function popularity(model) {
  const totals = new Map();
  for (const item of model.list) totals.set(item.design_id, (totals.get(item.design_id) || 0) + item.weight);
  return totals;
}

module.exports = { interactions, textVectors, train, build, personalScores, popularity, dot };
