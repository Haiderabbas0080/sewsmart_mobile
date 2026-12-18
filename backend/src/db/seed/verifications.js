'use strict';

// Verification requests. Every verified tailor has an approved one.
// The pending ones fill the admin Verifications screen. The seed has no
// document files, so each document's url is empty.
//
// `documents` lists the document types on file: cnicFront, cnicBack and
// businessProof.

const TAILOR_DOCS = ['cnicFront', 'cnicBack', 'businessProof'];

module.exports = [
  { id: 'VR001', user_id: 'T001', cnic_number: '35202-1234567-1', documents: TAILOR_DOCS, status: 'approved', days_ago: 399 },
  { id: 'VR002', user_id: 'T002', cnic_number: '42101-2345678-2', documents: TAILOR_DOCS, status: 'approved', days_ago: 374 },
  { id: 'VR003', user_id: 'T003', cnic_number: '61101-3456789-4', documents: TAILOR_DOCS, status: 'approved', days_ago: 349 },
  { id: 'VR004', user_id: 'T004', cnic_number: '35202-4567890-5', documents: TAILOR_DOCS, status: 'approved', days_ago: 339 },
  { id: 'VR005', user_id: 'T006', cnic_number: '33100-5678901-6', documents: TAILOR_DOCS, status: 'approved', days_ago: 419 },
  { id: 'VR006', user_id: 'T005', cnic_number: '33100-8901234-9', documents: TAILOR_DOCS, status: 'pending', days_ago: 3 },
  // T007 has not sent a business proof yet.
  { id: 'VR007', user_id: 'T007', cnic_number: '42101-0123456-2', documents: ['cnicFront', 'cnicBack'], status: 'pending', days_ago: 6 },
  { id: 'VR008', user_id: 'T008', cnic_number: '61101-2234567-4', documents: TAILOR_DOCS, status: 'rejected', rejection_reason: 'CNIC photo is not readable', days_ago: 14 },
];
