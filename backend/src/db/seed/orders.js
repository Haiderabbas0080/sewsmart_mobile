'use strict';

// Demo orders, spread over the last six months so the admin charts have data.
// Status values are the ones in docs/API.md section 2. `days_ago` becomes
// created_at when the seed runs.

module.exports = [
  { id: 'ORD-1001', customer_id: 'C001', tailor_id: 'T001', garment_type: 'Bridal Lehenga', amount: 18500, status: 'inProgress', measurements: '36-30-38', notes: 'Red and gold, heavy dabka work', has_design_ref: true, days_ago: 3 },
  { id: 'ORD-1002', customer_id: 'C001', tailor_id: 'T002', garment_type: 'Lawn Suit', amount: 2200, status: 'completed', measurements: '34-28-36', rider_id: 'R004', days_ago: 12 },
  { id: 'ORD-1003', customer_id: 'C002', tailor_id: 'T001', garment_type: 'Formal Shirt', amount: 1800, status: 'pending', measurements: '36-30-38', days_ago: 0.2 },
  { id: 'ORD-1004', customer_id: 'C002', tailor_id: 'T003', garment_type: 'Party Dress', amount: 3200, status: 'readyForDelivery', measurements: '32-26-34', days_ago: 7 },
  { id: 'ORD-1005', customer_id: 'C003', tailor_id: 'T002', garment_type: 'Shalwar Kameez', amount: 2400, status: 'delivered', measurements: '34-29-37', rider_id: 'R004', days_ago: 9.5 },
  { id: 'ORD-1006', customer_id: 'C005', tailor_id: 'T003', garment_type: 'Casual Dress', amount: 4600, status: 'completed', measurements: '35-29-38', days_ago: 26 },
  { id: 'ORD-1007', customer_id: 'C006', tailor_id: 'T004', garment_type: 'Nikah Dress', amount: 16500, status: 'qualityCheck', measurements: '33-27-35', notes: 'Ivory with silver embroidery', has_design_ref: true, days_ago: 15 },
  { id: 'ORD-1008', customer_id: 'C007', tailor_id: 'T001', garment_type: 'Mehndi Outfit', amount: 9800, status: 'accepted', measurements: '34-28-36', days_ago: 2 },
  { id: 'ORD-1009', customer_id: 'C008', tailor_id: 'T002', garment_type: 'Formal Suit', amount: 7800, status: 'cancelled', measurements: '36-31-39', days_ago: 33 },
  { id: 'ORD-1010', customer_id: 'C001', tailor_id: 'T004', garment_type: 'Party Wear', amount: 9600, status: 'pending', measurements: '36-30-38', days_ago: 1 },
  { id: 'ORD-1011', customer_id: 'C003', tailor_id: 'T003', garment_type: 'Kurti', amount: 1800, status: 'completed', measurements: '34-29-37', days_ago: 40 },
  { id: 'ORD-1012', customer_id: 'C005', tailor_id: 'T001', garment_type: 'Bridal Lehenga', amount: 22000, status: 'completed', measurements: '35-29-38', has_design_ref: true, rider_id: 'R001', days_ago: 48 },
  { id: 'ORD-1013', customer_id: 'C002', tailor_id: 'T002', garment_type: 'Anarkali Frock', amount: 4200, status: 'completed', measurements: '32-26-34', rider_id: 'R004', days_ago: 55 },
  { id: 'ORD-1014', customer_id: 'C006', tailor_id: 'T006', garment_type: 'Shalwar Kameez', amount: 2100, status: 'completed', measurements: '33-27-35', days_ago: 63 },
  { id: 'ORD-1015', customer_id: 'C008', tailor_id: 'T001', garment_type: 'Sharara Set', amount: 12500, status: 'completed', measurements: '36-31-39', rider_id: 'R002', days_ago: 70 },
  { id: 'ORD-1016', customer_id: 'C004', tailor_id: 'T006', garment_type: 'Kurta', amount: 1500, status: 'rejected', measurements: '38-34-40', days_ago: 78 },
  { id: 'ORD-1017', customer_id: 'C007', tailor_id: 'T004', garment_type: 'Bridal Lehenga', amount: 25000, status: 'completed', measurements: '34-28-36', has_design_ref: true, days_ago: 90 },
  { id: 'ORD-1018', customer_id: 'C001', tailor_id: 'T003', garment_type: 'Western Gown', amount: 6800, status: 'completed', measurements: '36-30-38', days_ago: 100 },
  { id: 'ORD-1019', customer_id: 'C002', tailor_id: 'T001', garment_type: 'Embroidered Suit', amount: 5400, status: 'cancelled', measurements: '32-26-34', days_ago: 112 },
  { id: 'ORD-1020', customer_id: 'C003', tailor_id: 'T004', garment_type: 'Walima Maxi', amount: 14000, status: 'completed', measurements: '34-29-37', days_ago: 125 },
  { id: 'ORD-1021', customer_id: 'C005', tailor_id: 'T002', garment_type: 'Lawn Suit', amount: 2300, status: 'completed', measurements: '35-29-38', days_ago: 138 },
  { id: 'ORD-1022', customer_id: 'C006', tailor_id: 'T001', garment_type: 'Formal Shirt', amount: 1700, status: 'completed', measurements: '33-27-35', rider_id: 'R001', days_ago: 150 },
  { id: 'ORD-1023', customer_id: 'C008', tailor_id: 'T003', garment_type: 'Denim Jacket Set', amount: 3900, status: 'completed', measurements: '36-31-39', days_ago: 160 },
  { id: 'ORD-1024', customer_id: 'C004', tailor_id: 'T002', garment_type: 'Party Dress', amount: 3600, status: 'completed', measurements: '38-34-40', days_ago: 172 },
];
