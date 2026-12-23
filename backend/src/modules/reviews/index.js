'use strict';

// C3 Reviews and ratings, issue #20 (docs/API.md 3.4 and 3.19).
//   POST /api/reviews                 { order_id, rating, comment? } one review per delivered or completed order
//   GET  /api/tailors/:id/reviews     the tailor's published reviews, newest first
//
// The tailor's rating is worked out again after each new review (decision 14).

const { Router } = require('express');

const store = require('../../db/store');
const validate = require('../../common/validate');
const { badRequest, notFound, forbidden, conflict } = require('../../common/errors');
const { nextId } = require('../../common/ids');
const { nowIso } = require('../../common/time');
const { shortName, loadUsers } = require('../../common/people');
const { newestFirst } = require('../../common/lists');
const { notify } = require('../../common/notify');
const { recalcTailorRating } = require('../../common/ratings');
const { requireRole } = require('../../middleware/auth');

const router = Router();
const reviews = store.collection('reviews');
const orders = store.collection('orders');
const users = store.collection('users');
const REVIEWABLE = ['delivered', 'completed'];

function reviewView(review, usersById) {
  return {
    id: review.id,
    order_id: review.order_id,
    customer_id: review.customer_id,
    tailor_id: review.tailor_id,
    customer_name: shortName(usersById.get(review.customer_id)),
    rating: review.rating,
    comment: review.comment ?? '',
    created_at: review.created_at,
  };
}

// POST /api/reviews
// customerId and customerName from the app are ignored: the customer comes
// from the token.
router.post('/reviews', requireRole('customer'), async (req, res) => {
  const body = validate.body(req);
  const orderId = validate.text(body.order_id, 'order_id', { max: 20 });
  const rating = validate.integer(body.rating, 'rating', { min: 1, max: 5 });
  if (rating === undefined) throw badRequest('rating is required');
  const comment = validate.text(body.comment, 'comment', { required: false, max: 1000 });

  const order = await orders.findById(orderId);
  if (!order) throw notFound('Order not found');
  if (order.customer_id !== req.user.id) throw forbidden('You can only review your own orders');
  if (body.tailor_id !== undefined && body.tailor_id !== order.tailor_id) {
    throw badRequest('tailor_id is not the tailor of this order');
  }
  if (!REVIEWABLE.includes(order.status)) {
    throw conflict(`Order ${order.id} is ${order.status}. You can review it once it is delivered`);
  }
  if (await reviews.findOne({ order_id: order.id })) throw conflict(`Order ${order.id} already has a review`);

  const review = await reviews.insert({
    id: nextId('review'),
    order_id: order.id,
    customer_id: req.user.id,
    tailor_id: order.tailor_id,
    rating,
    comment,
    status: 'published',
    created_at: nowIso(),
  });
  await recalcTailorRating(order.tailor_id);

  const usersById = await loadUsers();
  await notify(order.tailor_id, {
    type: 'order',
    title: 'New review',
    body: `${shortName(usersById.get(req.user.id))} rated order ${order.id} ${rating} out of 5.${comment ? ` "${comment.split('\n')[0]}"` : ''}`,
    order_id: order.id,
  });
  res.status(201).json(reviewView(review, usersById));
});

// GET /api/tailors/:id/reviews
router.get('/tailors/:id/reviews', requireRole('customer', 'tailor'), async (req, res) => {
  const tailor = await users.findById(req.params.id);
  if (!tailor || tailor.role !== 'tailor' || tailor.deleted_at) throw notFound('Tailor not found');
  const [usersById, list] = await Promise.all([
    loadUsers(),
    reviews.find({ tailor_id: tailor.id, status: 'published' }),
  ]);
  res.json(list.sort(newestFirst()).map((review) => reviewView(review, usersById)));
});

module.exports = router;
