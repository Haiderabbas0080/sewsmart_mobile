'use strict';

// The order object the mobile app reads (OrderModel.fromJson), and the check
// that the signed-in user is the order's customer or tailor. The delivery
// module (issue #18) uses both too.

const store = require('../../db/store');
const { notFound } = require('../../common/errors');
const { displayName, loadUsers } = require('../../common/people');

const orders = store.collection('orders');

function orderView(order, usersById) {
  return {
    id: order.id,
    customer_id: order.customer_id,
    tailor_id: order.tailor_id,
    customer_name: displayName(usersById.get(order.customer_id)),
    tailor_name: displayName(usersById.get(order.tailor_id)),
    garment_type: order.garment_type,
    status: order.status,
    amount: order.amount,
    // The price before the coupon. Orders from the demo data had no coupon.
    subtotal: order.subtotal ?? order.amount,
    discount: order.discount ?? 0,
    coupon_code: order.coupon_code ?? null,
    measurements: order.measurements ?? '',
    notes: order.notes ?? null,
    has_design_ref: Boolean(order.has_design_ref),
    design_ref_url: order.design_ref_url ?? null,
    delivery_schedule: order.delivery_schedule ?? null,
    // Orders from before payment_status was kept count as paid once the
    // tailor has taken them.
    payment_status: order.payment_status
      ?? (['pending', 'rejected', 'cancelled'].includes(order.status) ? 'unpaid' : 'paid'),
    created_at: order.created_at,
    updated_at: order.updated_at ?? order.created_at,
  };
}

// One order with names, ready to send.
async function sendOrder(res, order, status = 200) {
  res.status(status).json(orderView(order, await loadUsers()));
}

// The order, if the signed-in user is its customer or its tailor. Anyone else
// gets 404, so order IDs of other people cannot be probed.
async function findOwnOrder(req) {
  const order = await orders.findById(req.params.id);
  const mine = order && (order.customer_id === req.user.id || order.tailor_id === req.user.id);
  if (!mine) throw notFound('Order not found');
  return order;
}

module.exports = { orderView, sendOrder, findOwnOrder };
