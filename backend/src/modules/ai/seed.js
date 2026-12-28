'use strict';

// Demo data for issue #21: the design catalogue the recommendations come from
// (db/seed/designs.js), recent searches by Ayesha (C001) and Sara
// (C002), and Ayesha's wishlist.

const { categoryFor } = require('./match');
const designs = require('../../db/seed/designs');

// [customer, query, hours ago], as in MockData.searchHistory, plus two more
// customers so Bridal Lehenga trends.
const SEARCHES = [
  ['C001', 'Bridal Lehenga', 1],
  ['C002', 'Red embroidered dress', 2],
  ['C001', 'Shalwar Kameez formal', 3],
  ['C002', 'Anarkali blue silk', 4],
  ['C001', 'Wedding outfit golden', 5],
  ['C002', 'Casual lawn summer suit', 6],
  ['C001', 'Party wear short dress', 8],
  ['C002', 'Formal white kameez', 10],
  ['C001', 'Kids frock pink', 12],
  ['C002', 'Heavy embroidery set', 14],
  ['C003', 'Bridal Lehenga', 20],
  ['C005', 'bridal lehenga', 30],
];

module.exports = async ({ store, at }) => {
  await store.collection('designs').insertMany(designs);
  await store.collection('searches').insertMany(SEARCHES.map(([customer, query, hours], index) => ({
    id: `S${String(index + 1).padStart(4, '0')}`, customer_id: customer, query, category: categoryFor(query), created_at: at(hours / 24),
  })));
  await store.collection('wishlist').insertMany(['D001', 'D009', 'D017'].map((designId, index) => ({
    id: `C001:${designId}`, customer_id: 'C001', design_id: designId, created_at: at(30 - index),
  })));
};
