'use strict';

// Keeps a tailor's `rating` and `review_count` in step with their reviews.
// Call it after a review is added or removed. The rating has one decimal and
// is 0 when there are no reviews.

const store = require('../db/store');

async function recalcTailorRating(tailorId) {
  const reviews = await store.collection('reviews').find({ tailor_id: tailorId });
  const reviewCount = reviews.length;
  const total = reviews.reduce((sum, review) => sum + review.rating, 0);
  const rating = reviewCount ? Math.round((total / reviewCount) * 10) / 10 : 0;
  await store.collection('users').updateById(tailorId, { rating, review_count: reviewCount });
  return { rating, review_count: reviewCount };
}

module.exports = { recalcTailorRating };
