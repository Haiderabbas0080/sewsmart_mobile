'use strict';

// Coupon checks for issue #17 (docs/API.md 3.5). The same check runs when the
// app validates a code and again when the order is placed, so the server never
// trusts a discount the app sends.

const store = require('../../db/store');

const coupons = store.collection('coupons');

// The answer of POST /api/coupons/validate for this code, amount and tailor.
async function checkCoupon(code, amount, tailorId) {
  const clean = String(code).trim().toUpperCase();
  const invalid = (message) => ({ code: clean, valid: false, discount_percent: 0, discount_amount: 0, message });

  const coupon = await coupons.findById(clean);
  if (!coupon || !coupon.active) return invalid('Invalid coupon code');
  if (coupon.expires_at && Date.parse(coupon.expires_at) <= Date.now()) return invalid('This coupon has expired');
  if (coupon.tailor_id && tailorId && coupon.tailor_id !== tailorId) return invalid('This coupon is for another tailor');
  if (coupon.tailor_id && !tailorId) return invalid('This coupon is for one tailor only');
  if (amount < coupon.min_amount) return invalid(`This coupon needs an order of at least Rs ${coupon.min_amount}`);

  return {
    code: clean,
    valid: true,
    discount_percent: coupon.percent,
    discount_amount: Math.round((amount * coupon.percent) / 100),
    message: `${coupon.percent}% discount applied!`,
  };
}

module.exports = { checkCoupon };
