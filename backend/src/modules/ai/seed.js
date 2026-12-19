'use strict';

// Demo data for issue #21: the design catalogue the recommendations come from
// (the mobile mock's 24 designs), recent searches by Ayesha (C001) and Sara
// (C002), and Ayesha's wishlist.

const { categoryFor } = require('./match');

const DESIGNS = [
  ['D001', 'Heavy Bridal Lehenga', 'Bridal', 4500, 8000],
  ['D002', 'Embroidered Bridal Set', 'Bridal', 5000, 9000],
  ['D003', 'Silk Wedding Gown', 'Bridal', 6000, 12000],
  ['D004', 'Golden Nikkah Dress', 'Bridal', 3500, 6000],
  ['D005', 'Formal Shalwar Kameez', 'Formal', 1800, 3200],
  ['D006', 'Linen Executive Suit', 'Formal', 2200, 4000],
  ['D007', 'Classic Kurta Pajama', 'Formal', 1500, 2800],
  ['D008', 'Sherwani Set', 'Formal', 4000, 8000],
  ['D009', 'Long Anarkali Frock', 'Eastern', 2500, 4500],
  ['D010', 'Printed Georgette Suit', 'Eastern', 1800, 3000],
  ['D011', 'Floor-length Maxi', 'Eastern', 2000, 3800],
  ['D012', 'Cotton Palazzo Set', 'Eastern', 1500, 2500],
  ['D013', 'Lawn Summer Suit', 'Casual', 1200, 2000],
  ['D014', 'Casual Cotton Kameez', 'Casual', 900, 1500],
  ['D015', 'Kids Party Frock', 'Casual', 800, 1400],
  ['D016', 'Comfy Loungewear Set', 'Casual', 1100, 1800],
  ['D017', 'Party Wear Short Dress', 'Western', 2000, 4000],
  ['D018', 'Formal Blazer & Trousers', 'Western', 3500, 6000],
  ['D019', 'Flared Midi Dress', 'Western', 2200, 3800],
  ['D020', 'Denim Jacket Set', 'Western', 1800, 3000],
  ['D021', 'Embroidered Suit', 'General', 2000, 4000],
  ['D022', 'Printed Lawn Pair', 'General', 1200, 2200],
  ['D023', 'Festive Sharara', 'General', 3000, 5500],
  ['D024', 'Classic Kameez', 'General', 1000, 1800],
];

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
  await store.collection('designs').insertMany(DESIGNS.map(([id, name, category, min, max]) => ({
    id, name, category, price_min: min, price_max: max, image_url: null,
  })));
  await store.collection('searches').insertMany(SEARCHES.map(([customer, query, hours], index) => ({
    id: `S${String(index + 1).padStart(4, '0')}`, customer_id: customer, query, category: categoryFor(query), created_at: at(hours / 24),
  })));
  await store.collection('wishlist').insertMany(['D001', 'D009', 'D017'].map((designId, index) => ({
    id: `C001:${designId}`, customer_id: 'C001', design_id: designId, created_at: at(30 - index),
  })));
};
