'use strict';

// M15 Coupons (docs/API.md 4.14). The admin makes the discount codes that
// customers type when they place an order (3.5). A coupon takes a percentage
// off the garment price. It can be limited to one tailor, need a smallest
// order and end on a day. Orders keep the code they used, so turning a coupon
// off or deleting it does not change them.

const store = require('../../db/store');
const time = require('../../common/time');
const validate = require('../../common/validate');
const { badRequest, conflict, notFound } = require('../../common/errors');
const { displayName, loadUsers } = require('../../common/people');

const coupons = store.collection('coupons');
const CODE_PATTERN = /^[A-Z0-9]{3,20}$/;

const isExpired = (coupon, now = Date.now()) => Boolean(coupon.expires_at) && Date.parse(coupon.expires_at) <= now;

function couponRow(coupon, usersById, uses) {
  let status = 'active';
  if (!coupon.active) status = 'inactive';
  else if (isExpired(coupon)) status = 'expired';
  return {
    code: coupon.code,
    percent: coupon.percent,
    tailor_id: coupon.tailor_id ?? null,
    tailor_name: coupon.tailor_id ? displayName(usersById.get(coupon.tailor_id)) : null,
    min_amount: coupon.min_amount ?? 0,
    expires_at: coupon.expires_at ?? null,
    active: Boolean(coupon.active),
    status,
    times_used: uses.get(coupon.code) ?? 0,
    created_at: coupon.created_at ?? null,
  };
}

// How many orders used each code.
async function usage() {
  const uses = new Map();
  for (const order of await store.collection('orders').find((item) => Boolean(item.coupon_code))) {
    uses.set(order.coupon_code, (uses.get(order.coupon_code) ?? 0) + 1);
  }
  return uses;
}

async function sendRow(res, coupon, status = 200) {
  const [usersById, uses] = await Promise.all([loadUsers(), usage()]);
  res.status(status).json(couponRow(coupon, usersById, uses));
}

async function findCoupon(code) {
  const coupon = await coupons.findById(String(code).trim().toUpperCase());
  if (!coupon) throw notFound('Coupon not found');
  return coupon;
}

// GET /api/admin/coupons
// Newest first. The demo coupons have no creation date and come last, by code.
async function listCoupons(req, res) {
  const [usersById, uses, found] = await Promise.all([loadUsers(), usage(), coupons.find()]);
  const created = (coupon) => (coupon.created_at ? Date.parse(coupon.created_at) : 0);
  found.sort((a, b) => created(b) - created(a) || a.code.localeCompare(b.code));
  res.json(found.map((coupon) => couponRow(coupon, usersById, uses)));
}

// POST /api/admin/coupons   { code, percent, tailor_id?, min_amount?, expires_on? }
// expires_on is the last day the code works, as YYYY-MM-DD.
async function createCoupon(req, res) {
  const body = validate.body(req);
  const code = validate.text(body.code, 'code', { max: 20 }).toUpperCase();
  if (!CODE_PATTERN.test(code)) throw badRequest('code must be 3 to 20 letters or digits, without spaces');
  const percent = validate.integer(body.percent, 'percent', { min: 1, max: 90 });
  if (percent === undefined) throw badRequest('percent is required');
  const minAmount = validate.integer(body.min_amount ?? undefined, 'min_amount', { min: 0, max: 1_000_000, fallback: 0 });

  let tailorId = null;
  if (body.tailor_id !== undefined && body.tailor_id !== null && body.tailor_id !== '') {
    tailorId = validate.text(body.tailor_id, 'tailor_id', { max: 40 });
    const tailor = await store.collection('users').findById(tailorId);
    if (!tailor || tailor.role !== 'tailor' || tailor.deleted_at) throw badRequest('tailor_id is not a tailor');
  }

  let expiresAt = null;
  if (body.expires_on !== undefined && body.expires_on !== null && body.expires_on !== '') {
    const day = time.parseLocalDate(body.expires_on);
    if (!day) throw badRequest('expires_on must be a date as YYYY-MM-DD');
    // The code works until the end of that day.
    const end = new Date(day.getTime() + time.DAY_MS);
    if (end.getTime() <= Date.now()) throw badRequest('expires_on must be today or later');
    expiresAt = end.toISOString();
  }

  if (await coupons.findById(code)) throw conflict(`The coupon ${code} already exists`);
  const coupon = await coupons.insert({
    id: code,
    code,
    percent,
    tailor_id: tailorId,
    min_amount: minAmount,
    expires_at: expiresAt,
    active: true,
    created_at: time.nowIso(),
  });
  await sendRow(res, coupon, 201);
}

// PUT /api/admin/coupons/:code   { active }
async function setCouponActive(req, res) {
  const active = validate.boolean(validate.body(req).active, 'active');
  const coupon = await findCoupon(req.params.code);
  await sendRow(res, await coupons.updateById(coupon.id, { active }));
}

// DELETE /api/admin/coupons/:code
async function deleteCoupon(req, res) {
  const coupon = await findCoupon(req.params.code);
  await coupons.deleteById(coupon.id);
  res.status(204).end();
}

module.exports = { listCoupons, createCoupon, setCouponActive, deleteCoupon };
