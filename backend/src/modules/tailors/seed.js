'use strict';

// Demo price lists for the tailors module (issue #16). Each tailor's list
// holds the garments their demo orders are for, so a tailor's lowest price
// (`price_from`) matches what customers paid.

const GARMENTS = [
  // T001 Sana's Couture, bridal
  ['G001', 'T001', 'Shalwar Kameez', 1800, '3-4 days'],
  ['G002', 'T001', 'Formal Shirt', 1700, '2-3 days'],
  ['G003', 'T001', 'Embroidered Suit', 5400, '5-7 days'],
  ['G004', 'T001', 'Mehndi Outfit', 9800, '7-10 days'],
  ['G005', 'T001', 'Sharara Set', 12500, '7-10 days'],
  ['G006', 'T001', 'Bridal Lehenga', 18500, '10-14 days'],
  // T002 Mehak Boutique, eastern
  ['G007', 'T002', 'Lawn Suit', 2200, '3-5 days'],
  ['G008', 'T002', 'Shalwar Kameez', 2400, '3-4 days'],
  ['G009', 'T002', 'Party Dress', 3600, '5-7 days'],
  ['G010', 'T002', 'Anarkali Frock', 4200, '5-7 days'],
  ['G011', 'T002', 'Formal Suit', 7800, '6-8 days'],
  // T003 Zara Stitching, western
  ['G012', 'T003', 'Kurti', 1800, '2-3 days'],
  ['G013', 'T003', 'Party Dress', 3200, '4-6 days'],
  ['G014', 'T003', 'Denim Jacket Set', 3900, '5-6 days'],
  ['G015', 'T003', 'Casual Dress', 4600, '4-5 days'],
  ['G016', 'T003', 'Western Gown', 6800, '7-9 days'],
  // T004 Nadia Creations, bridal
  ['G017', 'T004', 'Party Wear', 9600, '6-8 days'],
  ['G018', 'T004', 'Walima Maxi', 14000, '10-12 days'],
  ['G019', 'T004', 'Nikah Dress', 16500, '10-14 days'],
  ['G020', 'T004', 'Bridal Lehenga', 25000, '14-20 days'],
  // T005 Farah Fashion, casual and kids
  ['G021', 'T005', 'Kids Dress', 900, '2-3 days'],
  ['G022', 'T005', 'Kurta', 1200, '2-3 days'],
  ['G023', 'T005', 'Lawn Suit', 2000, '3-4 days'],
  // T006 Raza Tailoring Works (suspended)
  ['G024', 'T006', 'Kurta', 1500, '2-3 days'],
  ['G025', 'T006', 'Shalwar Kameez', 2100, '3-4 days'],
  // T007 Modern Stitching Co.
  ['G026', 'T007', 'Formal Shirt', 1600, '2-3 days'],
  ['G027', 'T007', 'Western Gown', 6200, '6-8 days'],
  // T008 Elite Couture House
  ['G028', 'T008', 'Formal Suit', 7200, '5-7 days'],
  ['G029', 'T008', 'Bridal Lehenga', 21000, '12-15 days'],
];

module.exports = async ({ store, at }) => {
  await store.collection('garments').insertMany(
    GARMENTS.map(([id, tailorId, garment, price, estimatedTime], index) => ({
      id,
      tailor_id: tailorId,
      garment,
      price,
      estimated_time: estimatedTime,
      created_at: at(200 - index),
    })),
  );
};
