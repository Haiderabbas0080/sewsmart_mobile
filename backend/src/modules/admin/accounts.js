'use strict';

// M3 Customers, M4 Tailors and M5 Riders (docs/API.md 4.4). The three lists
// follow one pattern but carry different fields. Deleting an account only marks
// it as deleted, so its orders, payments and reviews keep their names and the
// revenue totals stay right.

const store = require('../../db/store');
const validate = require('../../common/validate');
const { notFound } = require('../../common/errors');
const { displayName } = require('../../common/people');
const { newestFirst, sumOf } = require('../../common/lists');
const { nowIso } = require('../../common/time');
const { DONE_STATUSES } = require('./figures');

const users = store.collection('users');
const STATUSES = ['active', 'suspended'];
const ROLE_LABELS = { customer: 'Customer', tailor: 'Tailor', rider: 'Rider' };

async function loadContext() {
  const [allUsers, orders, payments] = await Promise.all([
    users.find(),
    store.collection('orders').find(),
    store.collection('payments').find({ status: 'completed' }),
  ]);
  return { usersById: new Map(allUsers.map((user) => [user.id, user])), allUsers, orders, payments };
}

// The field of an order that points at an account of this role.
const ORDER_FIELD = { customer: 'customer_id', tailor: 'tailor_id', rider: 'rider_id' };

function customerRow(user, { orders, payments }) {
  const field = ORDER_FIELD[user.role];
  return {
    id: user.id,
    name: user.name,
    email: user.email,
    phone: user.phone,
    city: user.city,
    role: user.role,
    status: user.status,
    created_at: user.created_at,
    total_orders: orders.filter((order) => order[field] === user.id).length,
    total_spent: sumOf(payments.filter((payment) => payment.customer_id === user.id)),
  };
}

function tailorRow(user, { orders, payments }) {
  return {
    id: user.id,
    name: displayName(user),
    owner_name: user.name,
    email: user.email,
    phone: user.phone,
    city: user.city,
    category: user.category ?? null,
    status: user.status,
    is_verified: Boolean(user.is_verified),
    created_at: user.created_at,
    total_orders: orders.filter((order) => order.tailor_id === user.id).length,
    rating: user.rating ?? 0,
    revenue: sumOf(payments.filter((payment) => payment.tailor_id === user.id)),
  };
}

function riderRow(user, { orders, usersById }) {
  const tailor = user.assigned_tailor_id ? usersById.get(user.assigned_tailor_id) : null;
  return {
    id: user.id,
    name: user.name,
    email: user.email,
    phone: user.phone,
    city: user.city,
    assigned_tailor_id: user.assigned_tailor_id ?? null,
    assigned_tailor_name: tailor ? displayName(tailor) : null,
    status: user.status,
    is_verified: Boolean(user.is_verified),
    created_at: user.created_at,
    total_deliveries: orders.filter((order) => order.rider_id === user.id && DONE_STATUSES.has(order.status)).length,
    rating: user.rating ?? 0,
  };
}

// The account with this ID and role, or 404. Deleted accounts count as missing.
async function findAccount(id, role) {
  const user = await users.findById(id);
  if (!user || user.role !== role || user.deleted_at) throw notFound(`${ROLE_LABELS[role]} not found`);
  return user;
}

function listHandler(role, toRow) {
  return async (req, res) => {
    const status = validate.oneOf(req.query.status, 'status', STATUSES, { required: false });
    const context = await loadContext();
    const rows = context.allUsers
      .filter((user) => user.role === role && !user.deleted_at && (!status || user.status === status))
      .sort(newestFirst())
      .map((user) => toRow(user, context));
    res.json(rows);
  };
}

function statusHandler(role, toRow) {
  return async (req, res) => {
    const status = validate.oneOf(validate.body(req).status, 'status', STATUSES);
    const user = await findAccount(req.params.id, role);
    await users.updateById(user.id, { status, updated_at: nowIso() });
    const context = await loadContext();
    res.json(toRow(context.usersById.get(user.id), context));
  };
}

function deleteHandler(role) {
  return async (req, res) => {
    const user = await findAccount(req.params.id, role);
    await users.updateById(user.id, { deleted_at: nowIso() });
    res.status(204).end();
  };
}

// GET /api/admin/users?role=&status=
// role defaults to customer, the only value the Customers screen sends.
async function listUsers(req, res) {
  const role = validate.oneOf(req.query.role, 'role', ['customer', 'tailor', 'rider'], {
    required: false,
    fallback: 'customer',
  });
  return listHandler(role, customerRow)(req, res);
}

module.exports = {
  listUsers,
  setUserStatus: statusHandler('customer', customerRow),
  deleteUser: deleteHandler('customer'),
  listTailors: listHandler('tailor', tailorRow),
  setTailorStatus: statusHandler('tailor', tailorRow),
  deleteTailor: deleteHandler('tailor'),
  listRiders: listHandler('rider', riderRow),
  setRiderStatus: statusHandler('rider', riderRow),
  deleteRider: deleteHandler('rider'),
};
