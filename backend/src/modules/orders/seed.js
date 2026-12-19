'use strict';

// Demo data for the orders module (issue #17): coupons, saved measurements and
// delivery addresses. Nothing in the apps creates coupons, so they live here
// (docs/API.md 3.5).

const DAY_MS = 24 * 60 * 60 * 1000;

module.exports = async ({ store, at, now }) => {
  const inDays = (days) => new Date(now.getTime() + days * DAY_MS).toISOString();

  // percent off the garment price. tailor_id limits a coupon to one tailor.
  await store.collection('coupons').insertMany([
    { id: 'EID20', code: 'EID20', percent: 20, tailor_id: null, min_amount: 2000, expires_at: inDays(30), active: true },
    { id: 'WELCOME10', code: 'WELCOME10', percent: 10, tailor_id: null, min_amount: 0, expires_at: null, active: true },
    { id: 'SANA15', code: 'SANA15', percent: 15, tailor_id: 'T001', min_amount: 0, expires_at: inDays(60), active: true },
    { id: 'SUMMER25', code: 'SUMMER25', percent: 25, tailor_id: null, min_amount: 0, expires_at: at(20), active: true },
  ]);

  // One set per customer, stored under the customer's ID.
  await store.collection('measurements').insert({
    id: 'C001', unit: 'cm', height: 165, weight: 60, chest: 91, waist: 76, hips: 97,
    shoulder: 38, arm_length: 61, inseam: 71, neck: 35, wrist: 15, updated_at: at(40),
  });

  await store.collection('addresses').insertMany([
    {
      id: 'ADR001', customer_id: 'C001', label: 'home', street: 'House 12, Street 5', area: 'Gulberg III', city: 'Lahore',
      phone: '0300-1234567', landmark: 'Near Liberty Market', is_default: true, created_at: at(300),
    },
    {
      id: 'ADR002', customer_id: 'C001', label: 'work', street: 'Office 4, Arfa Tower', area: 'Johar Town', city: 'Lahore',
      phone: '0300-1234567', landmark: null, is_default: false, created_at: at(120),
    },
    {
      id: 'ADR003', customer_id: 'C002', label: 'home', street: 'Flat 7, Block B', area: 'Clifton', city: 'Karachi',
      phone: '0301-2345678', landmark: 'Opposite Dolmen Mall', is_default: true, created_at: at(250),
    },
  ]);
};
