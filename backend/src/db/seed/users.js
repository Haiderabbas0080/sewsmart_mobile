'use strict';

// Demo customers, tailors and riders. They all sign in with SEED_USER_PASSWORD
// from .env. The IDs C001, T001 and R001 match the mobile app's mock data,
// because some screens still pass those IDs directly.
//
// `joined_days_ago` becomes created_at when the seed runs, so the data always
// looks recent. A tailor's rating is worked out from the seeded reviews.

module.exports = [
  // Customers
  { id: 'C001', role: 'customer', name: 'Ayesha Khan', email: 'ayesha@email.com', phone: '0300-1234567', city: 'Lahore', joined_days_ago: 330 },
  { id: 'C002', role: 'customer', name: 'Sara Ahmed', email: 'sara@email.com', phone: '0301-2345678', city: 'Karachi', joined_days_ago: 305 },
  { id: 'C003', role: 'customer', name: 'Hina Malik', email: 'hina@email.com', phone: '0333-5551234', city: 'Islamabad', joined_days_ago: 280 },
  { id: 'C004', role: 'customer', name: 'Fatima Khan', email: 'fatima.khan@email.com', phone: '0345-7778899', city: 'Islamabad', status: 'suspended', joined_days_ago: 260 },
  { id: 'C005', role: 'customer', name: 'Nadia Hussain', email: 'nadia.h@email.com', phone: '0311-2223344', city: 'Faisalabad', joined_days_ago: 240 },
  { id: 'C006', role: 'customer', name: 'Zara Sheikh', email: 'zara.sheikh@email.com', phone: '0302-4445566', city: 'Lahore', joined_days_ago: 210 },
  { id: 'C007', role: 'customer', name: 'Amna Butt', email: 'amna.butt@email.com', phone: '0315-6667788', city: 'Rawalpindi', joined_days_ago: 190 },
  { id: 'C008', role: 'customer', name: 'Rabia Siddiqui', email: 'rabia.s@email.com', phone: '0320-8889900', city: 'Karachi', joined_days_ago: 150 },

  // Tailors. `name` is the owner and `business_name` the shop the apps show.
  {
    id: 'T001', role: 'tailor', name: 'Sana Fatima', business_name: "Sana's Couture", email: 'sana@couture.com', phone: '0302-3456789', city: 'Lahore',
    category: 'Bridal', bio: 'Expert in bridal and formal wear with 8+ years of experience.', experience_years: 8,
    specialties: ['Bridal', 'Formal', 'Heavy Embroidery'], is_verified: true, joined_days_ago: 400,
  },
  {
    id: 'T002', role: 'tailor', name: 'Mehak Ali', business_name: 'Mehak Boutique', email: 'mehak@boutique.com', phone: '0303-4567890', city: 'Karachi',
    category: 'Eastern', bio: 'Specializing in eastern casual and party wear.', experience_years: 6,
    specialties: ['Eastern', 'Casual', 'Party Wear'], is_verified: true, joined_days_ago: 375,
  },
  {
    id: 'T003', role: 'tailor', name: 'Zara Malik', business_name: 'Zara Stitching', email: 'zara@stitching.com', phone: '0321-7778888', city: 'Islamabad',
    category: 'Western', bio: 'Modern western and fusion designs.', experience_years: 4,
    specialties: ['Western', 'Fusion', 'Formal'], is_verified: true, joined_days_ago: 350,
  },
  {
    id: 'T004', role: 'tailor', name: 'Nadia Iqbal', business_name: 'Nadia Creations', email: 'nadia@creations.com', phone: '0333-4445556', city: 'Lahore',
    category: 'Bridal', bio: 'Luxury bridal wear specialist.', experience_years: 10,
    specialties: ['Bridal', 'Heavy Formals', 'Couture'], is_verified: true, joined_days_ago: 340,
  },
  {
    id: 'T005', role: 'tailor', name: 'Farah Naz', business_name: 'Farah Fashion', email: 'farah@fashion.com', phone: '0311-5556667', city: 'Faisalabad',
    category: 'Casual', bio: 'Affordable everyday stitching.', experience_years: 3,
    specialties: ['Casual', 'Kids', 'Summer'], is_verified: false, joined_days_ago: 20,
  },
  {
    id: 'T006', role: 'tailor', name: 'Raza Ahmed', business_name: 'Raza Tailoring Works', email: 'raza.works@email.com', phone: '0345-1112223', city: 'Faisalabad',
    category: 'Casual', bio: "Men's shalwar kameez and casual wear.", experience_years: 12,
    specialties: ['Casual', 'Formal'], is_verified: true, status: 'suspended', joined_days_ago: 420,
  },
  {
    id: 'T007', role: 'tailor', name: 'Kashif Mehmood', business_name: 'Modern Stitching Co.', email: 'modern.stitching@email.com', phone: '0301-2223334', city: 'Karachi',
    category: 'Western', bio: 'Ready-to-wear and made-to-measure western outfits.', experience_years: 5,
    specialties: ['Western', 'Formal'], is_verified: false, joined_days_ago: 6,
  },
  {
    id: 'T008', role: 'tailor', name: 'Saima Rauf', business_name: 'Elite Couture House', email: 'elite.couture@email.com', phone: '0312-8889990', city: 'Islamabad',
    category: 'Bridal', bio: 'Bridal couture and formal wear.', experience_years: 7,
    specialties: ['Bridal', 'Formal'], is_verified: false, joined_days_ago: 15,
  },

  // Riders. Each one was added by the tailor in assigned_tailor_id. Rider
  // ratings are stored as they are, because nothing rates riders yet.
  { id: 'R001', role: 'rider', name: 'Ali Raza', email: 'ali@rider.com', phone: '0304-5678901', city: 'Lahore', assigned_tailor_id: 'T001', is_verified: true, is_available: true, rating: 4.8, joined_days_ago: 280 },
  { id: 'R002', role: 'rider', name: 'Bilal Ahmed', email: 'bilal@rider.com', phone: '0305-1122334', city: 'Lahore', assigned_tailor_id: 'T001', is_verified: true, is_available: false, rating: 4.6, joined_days_ago: 250 },
  { id: 'R003', role: 'rider', name: 'Usman Tariq', email: 'usman@rider.com', phone: '0306-9988776', city: 'Lahore', assigned_tailor_id: 'T001', is_verified: false, is_available: true, rating: 0, joined_days_ago: 4 },
  { id: 'R004', role: 'rider', name: 'Kamran Iqbal', email: 'kamran@rider.com', phone: '0300-7778889', city: 'Karachi', assigned_tailor_id: 'T002', is_verified: true, is_available: true, rating: 3.8, status: 'suspended', joined_days_ago: 300 },
  { id: 'R005', role: 'rider', name: 'Zubair Khan', email: 'zubair@rider.com', phone: '0322-5556667', city: 'Lahore', assigned_tailor_id: 'T004', is_verified: false, is_available: true, rating: 0, joined_days_ago: 2 },
];
