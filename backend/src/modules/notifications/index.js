'use strict';

// C1 Notifications, issue #20 (docs/API.md 3.14). The other modules create
// notifications with notify() in src/common/notify.js. These routes let the
// signed-in user read them.
//   GET /api/notifications?userId=     newest first; userId may only be the user's own
//   PUT /api/notifications/:id/read
//   PUT /api/notifications/read-all

const { Router } = require('express');

const store = require('../../db/store');
const validate = require('../../common/validate');
const { notFound, forbidden } = require('../../common/errors');
const { newestFirst } = require('../../common/lists');
const { requireRole } = require('../../middleware/auth');

const router = Router();
const notifications = store.collection('notifications');
const signedIn = requireRole('customer', 'tailor');

function notificationView(item) {
  return {
    id: item.id,
    title: item.title,
    body: item.body ?? '',
    type: item.type,
    order_id: item.order_id ?? null,
    chat_with: item.chat_with ?? null,
    is_read: Boolean(item.is_read),
    created_at: item.created_at,
  };
}

// GET /api/notifications?userId=
router.get('/notifications', signedIn, async (req, res) => {
  const userId = validate.text(req.query.userId, 'userId', { required: false, max: 20 });
  if (userId && userId !== req.user.id) throw forbidden('You can only see your own notifications');
  const list = (await notifications.find({ user_id: req.user.id })).sort(newestFirst());
  res.json(list.map(notificationView));
});

// PUT /api/notifications/read-all
router.put('/notifications/read-all', signedIn, async (req, res) => {
  for (const item of await notifications.find({ user_id: req.user.id, is_read: false })) {
    await notifications.updateById(item.id, { is_read: true });
  }
  res.status(204).end();
});

// PUT /api/notifications/:id/read
router.put('/notifications/:id/read', signedIn, async (req, res) => {
  const item = await notifications.findById(req.params.id);
  if (!item || item.user_id !== req.user.id) throw notFound('Notification not found');
  await notifications.updateById(item.id, { is_read: true });
  res.status(204).end();
});

module.exports = router;
