'use strict';

// Verification requests. Every verified tailor and rider has an approved one.
// The pending ones fill the admin Verifications screen. The seed has no
// document files, so each document's url is empty.
//
// `documents` lists the document types on file: cnicFront and cnicBack for
// everyone, plus businessProof for a tailor or drivingLicence for a rider.

const TAILOR_DOCS = ['cnicFront', 'cnicBack', 'businessProof'];
const RIDER_DOCS = ['cnicFront', 'cnicBack', 'drivingLicence'];

module.exports = [
  { id: 'VR001', user_id: 'T001', cnic_number: '35202-1234567-1', documents: TAILOR_DOCS, status: 'approved', days_ago: 399 },
  { id: 'VR002', user_id: 'R001', cnic_number: '35202-7654321-3', documents: RIDER_DOCS, status: 'approved', days_ago: 279 },
  { id: 'VR003', user_id: 'T002', cnic_number: '42101-2345678-2', documents: TAILOR_DOCS, status: 'approved', days_ago: 374 },
  { id: 'VR004', user_id: 'T003', cnic_number: '61101-3456789-4', documents: TAILOR_DOCS, status: 'approved', days_ago: 349 },
  { id: 'VR005', user_id: 'T004', cnic_number: '35202-4567890-5', documents: TAILOR_DOCS, status: 'approved', days_ago: 339 },
  { id: 'VR006', user_id: 'T006', cnic_number: '33100-5678901-6', documents: TAILOR_DOCS, status: 'approved', days_ago: 419 },
  { id: 'VR007', user_id: 'R002', cnic_number: '35202-6789012-7', documents: RIDER_DOCS, status: 'approved', days_ago: 249 },
  { id: 'VR008', user_id: 'R004', cnic_number: '42101-7890123-8', documents: RIDER_DOCS, status: 'approved', days_ago: 299 },
  { id: 'VR009', user_id: 'T005', cnic_number: '33100-8901234-9', documents: TAILOR_DOCS, status: 'pending', days_ago: 3 },
  // R003 has not sent a driving licence yet.
  { id: 'VR010', user_id: 'R003', cnic_number: '35202-9012345-1', documents: ['cnicFront', 'cnicBack'], status: 'pending', days_ago: 4 },
  { id: 'VR011', user_id: 'T007', cnic_number: '42101-0123456-2', documents: TAILOR_DOCS, status: 'pending', days_ago: 6 },
  { id: 'VR012', user_id: 'R005', cnic_number: '35202-1123456-3', documents: RIDER_DOCS, status: 'pending', days_ago: 2 },
  { id: 'VR013', user_id: 'T008', cnic_number: '61101-2234567-4', documents: TAILOR_DOCS, status: 'rejected', rejection_reason: 'CNIC photo is not readable', days_ago: 14 },
];
