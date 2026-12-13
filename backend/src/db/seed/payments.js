'use strict';

// One payment per order, made when the order was placed. The seed copies the
// amount, the customer, the tailor and the date from the order, and takes the
// methods in turn. Orders not listed below have a `completed` payment.
//
// ORD-1009 was cancelled after it was paid. Its customer has an open dispute
// asking for the refund, so its payment is still `completed`.

const methods = ['jazzCash', 'easyPaisa', 'bank', 'card'];

// Order ID -> payment status, for the orders whose payment did not complete.
const exceptions = {
  'ORD-1003': 'pending',
  'ORD-1010': 'pending',
  'ORD-1016': 'refunded',
  'ORD-1019': 'failed',
};

module.exports = { methods, exceptions };
