'use strict';

// Portfolio samples that tailors upload. The admin panel calls them designs.
// The pictures are drawings in the pictures folder, named after the sample's ID
// and served at /demo. Replace a file to show another picture.

const samples = [
  { id: 'PF001', tailor_id: 'T001', title: 'Royal Bridal Lehenga', days_ago: 220 },
  { id: 'PF002', tailor_id: 'T001', title: 'Mehndi Outfit', days_ago: 210 },
  { id: 'PF003', tailor_id: 'T001', title: 'Formal Embroidered Suit', days_ago: 190 },
  { id: 'PF004', tailor_id: 'T001', title: 'Nikkah Dress', days_ago: 170 },
  { id: 'PF005', tailor_id: 'T002', title: 'Printed Lawn Suit', days_ago: 160 },
  { id: 'PF006', tailor_id: 'T002', title: 'Party Wear Anarkali', days_ago: 150 },
  { id: 'PF007', tailor_id: 'T006', title: "Men's Casual Wear", status: 'flagged', days_ago: 75 },
  { id: 'PF008', tailor_id: 'T004', title: 'Walima Maxi Collection', days_ago: 60 },
  { id: 'PF009', tailor_id: 'T003', title: 'Western Mix Collection', days_ago: 45 },
];

module.exports = samples.map((sample) => ({ image_url: `/demo/portfolio/${sample.id}.jpg`, ...sample }));
