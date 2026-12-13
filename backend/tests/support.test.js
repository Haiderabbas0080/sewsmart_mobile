'use strict';

// Verifications (M6), disputes (M9) and content reports (M11): the mobile
// endpoints in docs/API.md 3.22 and 3.23 and the admin side in 4.5, 4.8, 4.10.

const { describe, it, beforeEach } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const { request, config, store, createApp, freshData, tokenFor, bearer, FILES } = require('./helpers');

const app = createApp();
const asUser = (id) => bearer(tokenFor(id));
const asAdmin = () => bearer(tokenFor('AD001'));

const documentsOnDisk = () => {
  const dir = path.join(config.uploadDir, 'documents');
  return fs.existsSync(dir) ? fs.readdirSync(dir).length : 0;
};

const notificationsFor = (userId, type) => store.collection('notifications').find({ user_id: userId, type });

beforeEach(async () => {
  await freshData();
});

describe('M6 verification documents (mobile)', () => {
  it('shows the signed-in tailor or rider their latest request', async () => {
    const sana = await request(app).get('/api/verifications/me').set(asUser('T001'));
    assert.equal(sana.status, 200);
    assert.equal(sana.body.id, 'VR001');
    assert.equal(sana.body.status, 'approved');
    assert.deepEqual(sana.body.documents.map((doc) => doc.type), ['cnicFront', 'cnicBack', 'businessProof']);

    const usman = await request(app).get('/api/verifications/me').set(asUser('R003'));
    assert.equal(usman.body.status, 'pending');
    assert.equal((await request(app).get('/api/verifications/me').set(asUser('C001'))).status, 403);
  });

  it('answers 404 when nothing was sent yet', async () => {
    await store.collection('verifications').deleteMany({ user_id: 'T007' });
    const res = await request(app).get('/api/verifications/me').set(asUser('T007'));
    assert.equal(res.status, 404);
  });

  it('takes the documents and replaces the pending request', async () => {
    const res = await request(app)
      .post('/api/verifications')
      .set(asUser('T005'))
      .field('cnic_number', '3310089012349')
      .attach('cnicFront', FILES.jpg, 'front.jpg')
      .attach('cnicBack', FILES.png, 'back.png')
      .attach('businessProof', FILES.pdf, 'proof.pdf');
    assert.equal(res.status, 201);
    assert.equal(res.body.status, 'pending');
    assert.equal(res.body.cnic_number, '33100-8901234-9');
    assert.deepEqual(res.body.documents.map((doc) => doc.type), ['cnicFront', 'cnicBack', 'businessProof']);
    assert.ok(res.body.documents.every((doc) => /\/uploads\/documents\/[0-9a-f-]{36}\.(jpg|png|pdf)$/.test(doc.url)));
    assert.equal(await store.collection('verifications').findById('VR009'), null);

    const file = await request(app).get(new URL(res.body.documents[2].url).pathname);
    assert.equal(file.status, 200);
  });

  it('refuses a request with a missing document and keeps no files', async () => {
    const before = documentsOnDisk();
    const res = await request(app)
      .post('/api/verifications')
      .set(asUser('R003'))
      .field('cnic_number', '35202-9012345-1')
      .attach('cnicFront', FILES.jpg, 'front.jpg')
      .attach('cnicBack', FILES.jpg, 'back.jpg');
    assert.equal(res.status, 400);
    assert.equal(res.body.message, 'Send these documents too: drivingLicence');
    assert.equal(documentsOnDisk(), before);
  });

  it('checks the CNIC and the document types', async () => {
    const badCnic = await request(app)
      .post('/api/verifications')
      .set(asUser('R003'))
      .field('cnic_number', '12345')
      .attach('cnicFront', FILES.jpg, 'front.jpg');
    assert.equal(badCnic.status, 400);
    assert.equal(badCnic.body.message, 'cnic_number must have 13 digits');

    const wrongDocument = await request(app)
      .post('/api/verifications')
      .set(asUser('R003'))
      .field('cnic_number', '3520290123451')
      .attach('cnicFront', FILES.jpg, 'front.jpg')
      .attach('cnicBack', FILES.jpg, 'back.jpg')
      .attach('businessProof', FILES.jpg, 'proof.jpg');
    assert.equal(wrongDocument.status, 400);
    assert.equal(wrongDocument.body.message, 'A rider does not send businessProof');
  });

  it('stops customers before any file is saved', async () => {
    const before = documentsOnDisk();
    const res = await request(app)
      .post('/api/verifications')
      .set(asUser('C001'))
      .field('cnic_number', '3520212345671')
      .attach('cnicFront', FILES.jpg, 'front.jpg');
    assert.equal(res.status, 403);
    assert.equal(documentsOnDisk(), before);
  });
});

describe('M6 verifications (admin)', () => {
  it('lists requests by status, newest first', async () => {
    const res = await request(app).get('/api/admin/verifications?status=pending').set(asAdmin());
    assert.equal(res.status, 200);
    assert.deepEqual(res.body.map((row) => row.id), ['VR012', 'VR009', 'VR010', 'VR011']);
    const farah = res.body.find((row) => row.id === 'VR009');
    assert.equal(farah.name, 'Farah Fashion');
    assert.equal(farah.role, 'tailor');
    assert.equal(farah.documents_submitted, true);
    assert.equal(res.body.find((row) => row.id === 'VR010').documents_submitted, false);
    assert.equal((await request(app).get('/api/admin/verifications').set(asAdmin())).body.length, 13);
    assert.equal((await request(app).get('/api/admin/verifications?status=old').set(asAdmin())).status, 400);
  });

  it('approves a request, verifies the account and tells the applicant', async () => {
    const res = await request(app).put('/api/admin/verifications/VR009/approve').set(asAdmin());
    assert.equal(res.status, 200);
    assert.equal(res.body.status, 'approved');
    assert.equal((await store.collection('users').findById('T005')).is_verified, true);
    assert.equal((await notificationsFor('T005', 'verified')).length, 1);
    assert.equal((await request(app).get('/api/admin/stats').set(asAdmin())).body.pending_verifications, 3);

    const again = await request(app).put('/api/admin/verifications/VR009/approve').set(asAdmin());
    assert.equal(again.status, 409);
  });

  it('rejects a request with a reason', async () => {
    const noReason = await request(app).put('/api/admin/verifications/VR011/reject').set(asAdmin()).send({});
    assert.equal(noReason.status, 400);

    const res = await request(app)
      .put('/api/admin/verifications/VR011/reject')
      .set(asAdmin())
      .send({ reason: 'CNIC photo is not readable.' });
    assert.equal(res.status, 200);
    assert.equal(res.body.status, 'rejected');
    assert.equal(res.body.rejection_reason, 'CNIC photo is not readable.');
    const [note] = await notificationsFor('T007', 'account');
    assert.match(note.body, /^CNIC photo is not readable\. You can send/);

    const mine = await request(app).get('/api/verifications/me').set(asUser('T007'));
    assert.equal(mine.body.rejection_reason, 'CNIC photo is not readable.');
  });

  it('asks for more documents and keeps the request pending', async () => {
    const res = await request(app)
      .post('/api/admin/verifications/VR010/request-documents')
      .set(asAdmin())
      .send({ message: 'Please upload your driving licence' });
    assert.equal(res.status, 204);
    const mine = await request(app).get('/api/verifications/me').set(asUser('R003'));
    assert.equal(mine.body.status, 'pending');
    assert.equal(mine.body.admin_message, 'Please upload your driving licence');
    assert.equal((await notificationsFor('R003', 'account')).length, 1);

    const noMessage = await request(app).post('/api/admin/verifications/VR012/request-documents').set(asAdmin());
    assert.equal(noMessage.status, 204);
    assert.equal((await store.collection('verifications').findById('VR012')).admin_message, 'Please send your documents again.');
    assert.equal((await request(app).post('/api/admin/verifications/VR001/request-documents').set(asAdmin())).status, 409);
    assert.equal((await request(app).put('/api/admin/verifications/VR999/approve').set(asAdmin())).status, 404);
  });
});

describe('M9 disputes (mobile)', () => {
  const report = (userId, body) => request(app).post('/api/disputes').set(asUser(userId)).send(body);
  const details = 'The sleeves are two inches shorter than the measurements I gave.';

  it('lets the customer report a problem with their order', async () => {
    const res = await report('C001', { order_id: 'ORD-1002', reason: 'Wrong measurements', details });
    assert.equal(res.status, 201);
    assert.deepEqual(
      { ...res.body, id: undefined, created_at: undefined },
      {
        id: undefined, order_id: 'ORD-1002', reason: 'Wrong measurements', details, status: 'open',
        resolution: null, resolution_notes: null, created_at: undefined,
      },
    );
    assert.equal(res.body.id, 'DIS-1006');
  });

  it('lets the tailor report a problem with the reasons for tailors', async () => {
    const asCustomerReason = await report('T004', { order_id: 'ORD-1010', reason: 'Late delivery', details });
    assert.equal(asCustomerReason.status, 400);
    const res = await report('T004', { order_id: 'ORD-1010', reason: 'Payment problem', details });
    assert.equal(res.status, 201);
  });

  it('checks the input, the order and earlier disputes', async () => {
    assert.equal((await report('C001', { order_id: 'ORD-1002', reason: 'Other', details: 'Too short' })).status, 400);
    assert.equal((await report('C001', { order_id: 'ORD-9999', reason: 'Other', details })).status, 404);
    assert.equal((await report('C001', { order_id: 'ORD-1003', reason: 'Other', details })).status, 403);
    assert.equal((await report('C002', { order_id: 'ORD-1004', reason: 'Other', details })).status, 409);
    assert.equal((await report('T003', { order_id: 'ORD-1004', reason: 'Other', details })).status, 409);
    assert.equal((await report('R001', { order_id: 'ORD-1012', reason: 'Other', details })).status, 403);
  });

  it('lists the disputes on the user\'s own orders', async () => {
    const customer = await request(app).get('/api/disputes').set(asUser('C008'));
    assert.deepEqual(customer.body.map((row) => row.id), ['DIS-1001', 'DIS-1005']);
    const tailor = await request(app).get('/api/disputes').set(asUser('T004'));
    assert.deepEqual(tailor.body.map((row) => row.id), ['DIS-1004']);
    assert.equal((await request(app).get('/api/disputes').set(asUser('C003'))).body.length, 0);
  });
});

describe('M9 disputes (admin)', () => {
  it('lists disputes with the joined issue and the order amount', async () => {
    const res = await request(app).get('/api/admin/disputes').set(asAdmin());
    assert.equal(res.status, 200);
    assert.equal(res.body.length, 5);
    const refund = res.body.find((row) => row.id === 'DIS-1001');
    assert.equal(refund.customer_name, 'Rabia Siddiqui');
    assert.equal(refund.tailor_name, 'Mehak Boutique');
    assert.equal(refund.amount, 7800);
    assert.match(refund.issue, /^Payment or refund: The order was cancelled/);
    assert.equal((await request(app).get('/api/admin/disputes?status=open').set(asAdmin())).body.length, 3);
  });

  it('resolves with a refund, refunds the payment and tells both sides', async () => {
    const res = await request(app)
      .put('/api/admin/disputes/DIS-1001/resolve')
      .set(asAdmin())
      .send({ resolution: 'refund', notes: 'Full refund issued' });
    assert.equal(res.status, 200);
    assert.equal(res.body.status, 'resolved');
    assert.equal(res.body.resolution, 'refund');
    assert.equal(res.body.resolution_notes, 'Full refund issued');
    const payment = await store.collection('payments').findOne({ order_id: 'ORD-1009' });
    assert.equal(payment.status, 'refunded');
    assert.equal((await notificationsFor('C008', 'issue_resolved')).length, 1);
    assert.equal((await notificationsFor('T002', 'issue_resolved')).length, 1);

    const mobile = await request(app).get('/api/disputes').set(asUser('C008'));
    assert.equal(mobile.body.find((row) => row.id === 'DIS-1001').resolution, 'refund');
    const again = await request(app).put('/api/admin/disputes/DIS-1001/resolve').set(asAdmin()).send({ resolution: 'dismiss' });
    assert.equal(again.status, 409);
  });

  it('checks the resolution', async () => {
    const res = await request(app).put('/api/admin/disputes/DIS-1003/resolve').set(asAdmin()).send({ resolution: 'ban' });
    assert.equal(res.status, 400);
    const warning = await request(app).put('/api/admin/disputes/DIS-1003/resolve').set(asAdmin()).send({ resolution: 'warning' });
    assert.equal(warning.status, 200);
    assert.equal(warning.body.resolution_notes, '');
  });
});

describe('M11 content reports', () => {
  const send = (userId, body) => request(app).post('/api/content-reports').set(asUser(userId)).send(body);

  it('takes a report and flags the design', async () => {
    const res = await send('C001', { target_type: 'design', target_id: 'PF001', reason: 'Copied from someone else', details: '' });
    assert.equal(res.status, 201);
    assert.equal(res.body.status, 'pending');
    assert.equal((await store.collection('portfolio').findById('PF001')).status, 'flagged');

    const list = await request(app).get('/api/admin/content/reports?status=pending').set(asAdmin());
    const row = list.body.find((report) => report.id === res.body.id);
    assert.equal(row.reporter_name, 'Ayesha Khan');
    assert.equal(row.reported_item, 'Design "Royal Bridal Lehenga" by Sana\'s Couture');
  });

  it('takes reports on reviews and tailor profiles, twice too', async () => {
    assert.equal((await send('C002', { target_type: 'review', target_id: 'REV001', reason: 'Spam or advertising' })).status, 201);
    assert.equal((await send('C002', { target_type: 'review', target_id: 'REV001', reason: 'Spam or advertising' })).status, 201);
    const profile = await send('C003', { target_type: 'profile', target_id: 'T004', reason: 'Scam or fraud', details: 'Nadia Creations, live stream "Bridal embroidery Q&A"' });
    assert.equal(profile.status, 201);
    const stored = await store.collection('content_reports').findById(profile.body.id);
    assert.equal(stored.reported_item, 'Profile: Nadia Creations');
  });

  it('checks the target', async () => {
    assert.equal((await send('C001', { target_type: 'stream', target_id: 'LIVE001', reason: 'Other' })).status, 400);
    assert.equal((await send('C001', { target_type: 'design', target_id: 'PF999', reason: 'Other' })).status, 404);
    assert.equal((await send('C001', { target_type: 'profile', target_id: 'C002', reason: 'Other' })).status, 404);
    assert.equal((await send('C001', { target_type: 'review', target_id: 'REV001' })).status, 400);
  });

  it('removes a reported design', async () => {
    const res = await request(app).put('/api/admin/content/reports/CR001/resolve').set(asAdmin()).send({ action: 'remove' });
    assert.equal(res.status, 200);
    assert.equal(res.body.status, 'resolved');
    assert.equal(res.body.action, 'remove');
    assert.equal(await store.collection('portfolio').findById('PF007'), null);
    const again = await request(app).put('/api/admin/content/reports/CR001/resolve').set(asAdmin()).send({ action: 'dismiss' });
    assert.equal(again.status, 409);
  });

  it('removes a reported review and updates the rating', async () => {
    const sent = await send('C001', { target_type: 'review', target_id: 'REV002', reason: 'Fake or misleading' });
    const res = await request(app).put(`/api/admin/content/reports/${sent.body.id}/resolve`).set(asAdmin()).send({ action: 'remove' });
    assert.equal(res.status, 200);
    assert.equal(await store.collection('reviews').findById('REV002'), null);
    assert.equal((await store.collection('users').findById('T001')).rating, 5);
  });

  it('warns the owner and clears the flag when nothing else is pending', async () => {
    const sent = await send('C002', { target_type: 'review', target_id: 'REV001', reason: 'Offensive language' });
    assert.equal((await store.collection('reviews').findById('REV001')).status, 'flagged');
    const res = await request(app).put(`/api/admin/content/reports/${sent.body.id}/resolve`).set(asAdmin()).send({ action: 'warn' });
    assert.equal(res.status, 200);
    assert.equal((await store.collection('reviews').findById('REV001')).status, 'published');
    const [note] = await notificationsFor('C005', 'account');
    assert.match(note.body, /Offensive language/);
  });

  it('dismisses a report and refuses to remove a profile', async () => {
    const dismissed = await request(app).put('/api/admin/content/reports/CR002/resolve').set(asAdmin()).send({ action: 'dismiss' });
    assert.equal(dismissed.status, 200);
    assert.equal((await store.collection('reviews').findById('REV006')).status, 'published');

    const sent = await send('C001', { target_type: 'profile', target_id: 'T006', reason: 'Fake business' });
    const remove = await request(app).put(`/api/admin/content/reports/${sent.body.id}/resolve`).set(asAdmin()).send({ action: 'remove' });
    assert.equal(remove.status, 400);
    assert.equal((await request(app).put('/api/admin/content/reports/CR002/resolve').set(asAdmin()).send({ action: 'ban' })).status, 400);
  });
});
