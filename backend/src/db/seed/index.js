'use strict';

// Fills the store with the demo data in this folder, after emptying it. Without
// a database the server runs it on every start, because memory is empty after
// a restart. With MongoDB it runs once, into an empty database, and again with
// `npm run seed`, which replaces everything with the demo data.
//
// Each file here holds one collection that several modules share. Dates are
// given as `days_ago` and turned into ISO dates when the seed runs, so the data
// always looks recent and the admin charts show the last six months.
//
// A module with collections of its own keeps their demo data in
// src/modules/<name>/seed.js, which runs after the files here (seedModules
// below). Its pull request then touches only its own folder.

const fs = require('node:fs');
const path = require('node:path');

const bcrypt = require('bcryptjs');

const store = require('../store');
const { resetIds } = require('../../common/ids');
const { daysAgo } = require('../../common/time');

const users = require('./users');
const orders = require('./orders');
const payments = require('./payments');
const reviews = require('./reviews');
const portfolio = require('./portfolio');
const verifications = require('./verifications');
const disputes = require('./disputes');
const contentReports = require('./content-reports');
const notifications = require('./notifications');
const settings = require('./settings');

const FIVE_MINUTES_MS = 5 * 60 * 1000;

function byId(docs) {
  return new Map(docs.map((doc) => [doc.id, doc]));
}

// Average rating and number of reviews per tailor.
function tailorRatings(reviewDocs) {
  const totals = new Map();
  for (const review of reviewDocs) {
    const entry = totals.get(review.tailor_id) || { sum: 0, count: 0 };
    entry.sum += review.rating;
    entry.count += 1;
    totals.set(review.tailor_id, entry);
  }
  return totals;
}

async function seed({ adminEmail, adminPassword, userPassword, bcryptRounds = 10, now = new Date() }) {
  await store.reset();
  resetIds();

  const at = (days) => daysAgo(days, now);
  const [adminHash, userHash] = await Promise.all([
    bcrypt.hash(adminPassword, bcryptRounds),
    bcrypt.hash(userPassword, bcryptRounds),
  ]);

  const orderDocs = orders.map(({ days_ago: days, ...order }) => ({
    notes: null,
    has_design_ref: false,
    ...order,
    created_at: at(days),
    updated_at: at(order.status === 'pending' ? days : days / 2),
  }));
  const ordersById = byId(orderDocs);

  const reviewDocs = reviews.map(({ days_ago: days, ...review }) => {
    const order = ordersById.get(review.order_id);
    return {
      status: 'published',
      ...review,
      customer_id: order.customer_id,
      tailor_id: order.tailor_id,
      created_at: at(days),
    };
  });
  const ratings = tailorRatings(reviewDocs);

  const userDocs = users.map(({ joined_days_ago: days, ...user }) => {
    const doc = {
      avatar: null,
      status: 'active',
      // Customers confirm their phone with an OTP when they sign up.
      is_verified: user.role === 'customer',
      ...user,
      email: user.email.toLowerCase(),
      password_hash: userHash,
      created_at: at(days),
      deleted_at: null,
    };
    if (user.role === 'tailor') {
      const entry = ratings.get(user.id);
      doc.rating = entry ? Math.round((entry.sum / entry.count) * 10) / 10 : 0;
      doc.review_count = entry ? entry.count : 0;
    }
    return doc;
  });
  const usersById = byId(userDocs);

  const paymentDocs = orderDocs.map((order, index) => ({
    id: `PAY-${1001 + index}`,
    transaction_id: `TXN-${8001 + index}`,
    order_id: order.id,
    customer_id: order.customer_id,
    tailor_id: order.tailor_id,
    amount: order.amount,
    method: payments.methods[index % payments.methods.length],
    status: payments.exceptions[order.id] || 'completed',
    // Paid five minutes after the order was placed.
    created_at: new Date(Date.parse(order.created_at) + FIVE_MINUTES_MS).toISOString(),
  }));

  const portfolioDocs = portfolio.map(({ days_ago: days, ...item }) => ({
    image_url: '',
    status: 'active',
    ...item,
    created_at: at(days),
  }));

  const verificationDocs = verifications.map(({ days_ago: days, documents, ...request }) => ({
    rejection_reason: null,
    admin_message: null,
    ...request,
    role: usersById.get(request.user_id).role,
    documents: documents.map((type) => ({ type, url: '' })),
    submitted_at: at(days),
    decided_at: request.status === 'pending' ? null : at(days - 1),
  }));

  const disputeDocs = disputes.map(({ days_ago: days, ...dispute }) => ({
    status: 'open',
    resolution: null,
    resolution_notes: null,
    ...dispute,
    raised_by_role: usersById.get(dispute.raised_by).role,
    created_at: at(days),
    resolved_at: dispute.status === 'resolved' ? at(days - 2) : null,
  }));

  const reportDocs = contentReports.map(({ days_ago: days, ...report }) => ({
    status: 'pending',
    action: null,
    ...report,
    reporter_name: usersById.get(report.reporter_id).name,
    created_at: at(days),
    resolved_at: report.status === 'resolved' ? at(days - 1) : null,
  }));

  const notificationDocs = notifications.map(({ days_ago: days, ...notification }) => ({
    is_read: false,
    order_id: null,
    chat_with: null,
    ...notification,
    created_at: at(days),
  }));

  await store.collection('admins').insert({
    id: 'AD001', name: 'Admin', email: adminEmail, password_hash: adminHash, created_at: at(420),
  });
  await store.collection('users').insertMany(userDocs);
  await store.collection('orders').insertMany(orderDocs);
  await store.collection('payments').insertMany(paymentDocs);
  await store.collection('reviews').insertMany(reviewDocs);
  await store.collection('portfolio').insertMany(portfolioDocs);
  await store.collection('verifications').insertMany(verificationDocs);
  await store.collection('disputes').insertMany(disputeDocs);
  await store.collection('content_reports').insertMany(reportDocs);
  await store.collection('notifications').insertMany(notificationDocs);
  await store.collection('settings').insert({ ...settings, categories: [...settings.categories] });

  await seedModules({ at, now, usersById, ordersById });

  return {
    admins: 1,
    users: userDocs.length,
    orders: orderDocs.length,
    payments: paymentDocs.length,
    reviews: reviewDocs.length,
  };
}

// Runs src/modules/<name>/seed.js for every module that has one, in name order.
// Each one exports `async ({ store, at, now, usersById, ordersById }) => {}` and
// inserts its own demo data. `at(days)` turns days ago into an ISO date. Write
// the IDs out, as the files in this folder do.
async function seedModules(context, modulesDir = path.join(__dirname, '..', '..', 'modules')) {
  const names = fs
    .readdirSync(modulesDir, { withFileTypes: true })
    .filter((entry) => entry.isDirectory())
    .map((entry) => entry.name)
    .sort();

  for (const name of names) {
    const file = path.join(modulesDir, name, 'seed.js');
    if (!fs.existsSync(file)) continue;
    const seedModule = require(file);
    if (typeof seedModule !== 'function') {
      throw new Error(`src/modules/${name}/seed.js must export a function`);
    }
    await seedModule({ store, ...context });
  }
}

module.exports = { seed, seedModules };
