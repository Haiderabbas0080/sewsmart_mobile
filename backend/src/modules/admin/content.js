'use strict';

// M11 Content moderation, the designs and reviews lists (docs/API.md 4.10).
// Designs are the portfolio samples that tailors upload. The reports list is
// in src/modules/content-reports.

const store = require('../../db/store');
const { notFound } = require('../../common/errors');
const { displayName, loadUsers } = require('../../common/people');
const { newestFirst } = require('../../common/lists');
const { recalcTailorRating } = require('../../common/ratings');
const { fileLink } = require('../../middleware/upload');
const { closeReportsFor } = require('../content-reports/reports');

const portfolio = store.collection('portfolio');
const reviews = store.collection('reviews');

// GET /api/admin/content/designs
async function listDesigns(req, res) {
  const [usersById, designs] = await Promise.all([loadUsers(), portfolio.find()]);
  res.json(designs.sort(newestFirst()).map((design) => ({
    id: design.id,
    tailor_id: design.tailor_id,
    creator_name: displayName(usersById.get(design.tailor_id)),
    title: design.title,
    type: 'design',
    status: design.status,
    image_url: fileLink(req, design.image_url),
    created_at: design.created_at,
  })));
}

// DELETE /api/admin/content/designs/:id
async function deleteDesign(req, res) {
  if (!(await portfolio.deleteById(req.params.id))) throw notFound('Design not found');
  await closeReportsFor('design', req.params.id, 'remove');
  res.status(204).end();
}

// GET /api/admin/content/reviews
async function listReviews(req, res) {
  const [usersById, found] = await Promise.all([loadUsers(), reviews.find()]);
  res.json(found.sort(newestFirst()).map((review) => ({
    id: review.id,
    order_id: review.order_id ?? null,
    customer_id: review.customer_id,
    customer_name: displayName(usersById.get(review.customer_id)),
    tailor_id: review.tailor_id,
    tailor_name: displayName(usersById.get(review.tailor_id)),
    rating: review.rating,
    comment: review.comment,
    created_at: review.created_at,
    status: review.status,
  })));
}

// DELETE /api/admin/content/reviews/:id
// The tailor's average rating is worked out again afterwards.
async function deleteReview(req, res) {
  const review = await reviews.findById(req.params.id);
  if (!review) throw notFound('Review not found');
  await reviews.deleteById(review.id);
  await recalcTailorRating(review.tailor_id);
  await closeReportsFor('review', review.id, 'remove');
  res.status(204).end();
}

module.exports = { listDesigns, deleteDesign, listReviews, deleteReview };
