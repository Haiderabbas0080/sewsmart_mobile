'use strict';

// Demo chat for issue #20: Ayesha (C001) and Sana's Couture (T001) talk about
// the bridal lehenga ORD-1001, as in the mobile mock. The last message is
// still unread by the tailor.

const HOUR = 1 / 24;

module.exports = async ({ store, at }) => {
  const line = (id, from, to, text, hoursAgo, isRead = true) => ({
    id, order_id: 'ORD-1001', sender_id: from, receiver_id: to, text, type: 'text', file_url: null,
    is_read: isRead, created_at: at(hoursAgo * HOUR),
  });
  await store.collection('messages').insertMany([
    line('MSG001', 'C001', 'T001', 'Hello! I wanted to check on my order ORD-1001.', 2.5),
    line('MSG002', 'T001', 'C001', 'Hi! Yes, I have started working on ORD-1001. The fabric is cut and initial stitching is done.', 2.33),
    line('MSG003', 'C001', 'T001', 'That sounds great! When do you think it will be ready?', 2),
    line('MSG004', 'T001', 'C001', 'I estimate 3-4 more days. I will send you pictures once the main fitting is done.', 1.83),
    line('MSG005', 'C001', 'T001', 'Perfect, thank you so much!', 1.75, false),
  ]);
};
