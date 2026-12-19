'use strict';

// Demo data for delivery scheduling (issue #18): ORD-1004 is ready, so its
// tailor has asked the customer to choose a delivery time.

module.exports = async ({ store, at }) => {
  const orders = store.collection('orders');
  const order = await orders.findById('ORD-1004');
  if (!order || order.status !== 'readyForDelivery') return;
  await orders.updateById(order.id, {
    delivery_schedule: {
      status: 'pending_reply',
      requested_at: at(1),
      pickup_date: null,
      delivery_date: null,
      pickup_slot: null,
      delivery_slot: null,
      address: null,
      updated_at: at(1),
    },
  });
};
