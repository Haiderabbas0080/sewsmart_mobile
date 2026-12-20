'use strict';

// Platform settings, one document. The admin Settings screen changes them, and
// GET /api/categories (T1) reads the garment categories from here. The notify_
// settings choose what the admin's notification bell shows (docs/API.md 4.13).
// Two-factor sign-in is not here: each admin turns it on for their own account.

module.exports = {
  id: 'platform',
  commission_rate: 8.5,
  categories: ['Bridal', 'Eastern', 'Western', 'Casual', 'Children'],
  notify_new_order: true,
  notify_order_complete: true,
  notify_new_verification: true,
  notify_dispute: true,
  notify_payment: false,
  notify_marketing: false,
  session_timeout: 30,
};
