'use strict';

// Admin panel API (docs/API.md section 4), issue #24. Every route except login
// needs an admin token. The admin routes for verifications, disputes and
// content reports live with their mobile routes, in src/modules/verifications,
// src/modules/disputes and src/modules/content-reports.

const { Router } = require('express');

const { requireAdmin } = require('../../middleware/auth');
const auth = require('./auth');
const dashboard = require('./dashboard');
const accounts = require('./accounts');
const orders = require('./orders');
const payments = require('./payments');
const content = require('./content');
const settings = require('./settings');
const withdrawals = require('./withdrawals');
const notifications = require('./notifications');
const coupons = require('./coupons');

const router = Router();

// M1 Admin sign-in
router.post('/admin/auth/login', auth.login);
router.post('/admin/auth/logout', requireAdmin, auth.logout);
router.put('/admin/auth/password', requireAdmin, auth.changePassword);
router.post('/admin/auth/2fa/setup', requireAdmin, auth.setupTwoFactor);
router.post('/admin/auth/2fa/enable', requireAdmin, auth.enableTwoFactor);
router.post('/admin/auth/2fa/disable', requireAdmin, auth.disableTwoFactor);

// M2 Dashboard and M10 Reports
router.get('/admin/stats', requireAdmin, dashboard.getStats);
router.get('/admin/revenue/monthly', requireAdmin, dashboard.getMonthlyRevenue);
router.get('/admin/tailors/top', requireAdmin, dashboard.getTopTailors);
router.get('/admin/reports', requireAdmin, dashboard.getReports);

// M3 Customers
router.get('/admin/users', requireAdmin, accounts.listUsers);
router.put('/admin/users/:id/status', requireAdmin, accounts.setUserStatus);
router.delete('/admin/users/:id', requireAdmin, accounts.deleteUser);

// M4 Tailors
router.get('/admin/tailors', requireAdmin, accounts.listTailors);
router.put('/admin/tailors/:id/status', requireAdmin, accounts.setTailorStatus);
router.delete('/admin/tailors/:id', requireAdmin, accounts.deleteTailor);

// M7 Orders
router.get('/admin/orders', requireAdmin, orders.listOrders);
router.put('/admin/orders/:id/cancel', requireAdmin, orders.cancelOrder);

// M8 Payments
router.get('/admin/payments', requireAdmin, payments.listPayments);
router.get('/admin/payments/summary', requireAdmin, payments.getSummary);

// M11 Content moderation: designs and reviews
router.get('/admin/content/designs', requireAdmin, content.listDesigns);
router.delete('/admin/content/designs/:id', requireAdmin, content.deleteDesign);
router.get('/admin/content/reviews', requireAdmin, content.listReviews);
router.delete('/admin/content/reviews/:id', requireAdmin, content.deleteReview);

// M12 Settings
router.get('/admin/settings', requireAdmin, settings.getSettings);
router.put('/admin/settings', requireAdmin, settings.updateSettings);
router.post('/admin/settings/categories', requireAdmin, settings.addCategory);
router.delete('/admin/settings/categories/:name', requireAdmin, settings.removeCategory);

// M13 Payouts
router.get('/admin/withdrawals', requireAdmin, withdrawals.listWithdrawals);
router.put('/admin/withdrawals/:id/pay', requireAdmin, withdrawals.payWithdrawal);
router.put('/admin/withdrawals/:id/fail', requireAdmin, withdrawals.failWithdrawal);

// M14 Notification bell
router.get('/admin/notifications', requireAdmin, notifications.getNotifications);

// M15 Coupons
router.get('/admin/coupons', requireAdmin, coupons.listCoupons);
router.post('/admin/coupons', requireAdmin, coupons.createCoupon);
router.put('/admin/coupons/:code', requireAdmin, coupons.setCouponActive);
router.delete('/admin/coupons/:code', requireAdmin, coupons.deleteCoupon);

module.exports = router;
