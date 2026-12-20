'use strict';

// Demo data for payments and earnings (issue #19): saved payment methods for
// Ayesha (C001, as in the mobile mock), and a payout account and past
// withdrawals for Sana's Couture (T001).

const { startOfWeek, DAY_MS } = require('../../common/time');

// 11:00 on the first Monday after `requestedAt`, the day the admin pays out
// withdrawals (docs/API.md 3.12).
function nextPayout(requestedAt) {
  const nextMonday = startOfWeek(new Date(requestedAt)).getTime() + 7 * DAY_MS;
  return new Date(nextMonday + 11 * 60 * 60 * 1000);
}

module.exports = async ({ store, at }) => {
  await store.collection('payment_methods').insertMany([
    { id: 'PM001', customer_id: 'C001', type: 'jazzCash', detail: '0301-2345678', account_name: 'Ayesha Khan', is_default: true, created_at: at(200) },
    { id: 'PM002', customer_id: 'C001', type: 'cashOnDelivery', detail: '', account_name: '', is_default: false, created_at: at(150) },
    { id: 'PM003', customer_id: 'C002', type: 'card', detail: '•••• 4242', account_name: 'Sara Ahmed', is_default: true, created_at: at(90) },
  ]);

  const account = {
    id: 'PA001', type: 'bank', account_number: '0123-4567890', account_name: 'Sana Fatima',
    bank_name: 'HBL', iban: 'PK36HABB0000123456789012', is_default: true,
  };
  await store.collection('payout_accounts').insert({ ...account, user_id: 'T001', created_at: at(170) });

  // Paid by the admin on the Monday after the request.
  const paid = (id, amount, days) => ({
    id, user_id: 'T001', amount, status: 'paid', requested_at: at(days),
    paid_at: nextPayout(at(days)).toISOString(), paid_by: 'AD001', account,
  });
  await store.collection('withdrawals').insertMany([paid('WD001', 12400, 75), paid('WD002', 9800, 40)]);
};
