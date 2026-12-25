'use strict';

// Virtual try-on, issue #22 (docs/API.md 3.11, docs/TRY_ON.md). Customers only.
// One preview shows the customer in one cut, sewn from their own fabric.
//   GET    /api/ai/try-on/options      whether it is on, the cuts, the consent text
//   POST   /api/ai/try-on              person, fabric, style, consent, disclosure_version
//   GET    /api/ai/try-on              the customer's previews of the last day
//   GET    /api/ai/try-on/:id          the status, asked again until it is done
//   GET    /api/ai/try-on/:id/image    the picture, for its owner only
//   DELETE /api/ai/try-on/:id          cancels it and deletes the picture

const { Router } = require('express');
const multer = require('multer');

const config = require('../../config');
const validate = require('../../common/validate');
const { HttpError, badRequest } = require('../../common/errors');
const { requireRole } = require('../../middleware/auth');
const { STYLES, STYLE_IDS } = require('./styles');
const { normalizeUpload } = require('./images');
const { createProvider } = require('./providers');
const { Previews } = require('./previews');

const KEY_PATTERN = /^[A-Za-z0-9_-]{16,64}$/;
const MAX_UPLOADS = 6;
const SWEEP_MS = 10 * 60 * 1000;

// What the customer agrees to. Change the version with the text: the app then
// has to show it and ask again.
const DISCLOSURES = {
  gemini: {
    version: 'google-1',
    text: 'I am 18 or older and have permission to use these photos. SewSmart will send them to Google to create an AI preview. '
      + 'Google may keep limited safety logs for a time. SewSmart does not keep the photos, and deletes the preview after {hours} hours. '
      + 'I decide whether to share the result.',
  },
  mock: {
    version: 'mock-1',
    text: 'I am 18 or older and have permission to use these photos. This is a development build: the photos go to the SewSmart server only, '
      + 'and the result is a marked placeholder, not an AI picture. It is deleted after {hours} hours.',
  },
};

const UNAVAILABLE = {
  disabled: 'Previews are switched off right now',
  not_configured: 'Previews are not set up yet',
  database_required: 'Previews are not set up yet',
};

function createTryOnRouter({ settings = config.tryOn, provider = createProvider(settings), log } = {}) {
  const previews = new Previews({ provider, settings, log });
  const router = Router();
  const customersOnly = requireRole('customer');
  const disclosure = DISCLOSURES[provider?.isMock ? 'mock' : 'gemini'];

  // The photos are kept in memory and never written to disk.
  const receive = multer({
    storage: multer.memoryStorage(),
    limits: { fileSize: config.maxUploadMb * 1024 * 1024, files: 2, fields: 5, fieldSize: 1024, parts: 7 },
  }).fields([{ name: 'person', maxCount: 1 }, { name: 'fabric', maxCount: 1 }]);

  function requireAvailable(req, res, next) {
    const { problem } = previews;
    if (problem) throw new HttpError(503, UNAVAILABLE[problem], problem);
    next();
  }

  // Limits how many photos are in memory at once.
  let uploads = 0;
  function receivePhotos(req, res, next) {
    if (uploads >= MAX_UPLOADS) throw new HttpError(503, 'Many previews are being made right now. Try again in a minute.', 'busy');
    uploads += 1;
    let open = true;
    const done = () => {
      if (open) uploads -= 1;
      open = false;
    };
    res.once('close', done);
    receive(req, res, (err) => {
      if (err?.code === 'LIMIT_FILE_SIZE') {
        next(new HttpError(413, `Each photo must be ${config.maxUploadMb} MB or smaller`, 'image_too_large'));
      } else if (err && !(err instanceof multer.MulterError) && !(err instanceof HttpError)) {
        next(badRequest('The photos could not be read. Send them again.'));
      } else {
        next(err);
      }
    });
  }

  // GET /api/ai/try-on/options
  router.get('/ai/try-on/options', customersOnly, async (req, res) => {
    const { problem } = previews;
    res.json({
      available: !problem,
      message: problem ? UNAVAILABLE[problem] : null,
      is_mock: Boolean(provider?.isMock),
      styles: STYLE_IDS.map((id) => ({ id, label: STYLES[id].label })),
      disclosure: { version: disclosure.version, text: disclosure.text.replace('{hours}', settings.resultHours) },
      remaining_today: problem ? 0 : await previews.remainingToday(req.user.id),
    });
  });

  // POST /api/ai/try-on
  // 202 while it is being made, 200 when the same key was already answered.
  router.post('/ai/try-on', customersOnly, requireAvailable, receivePhotos, async (req, res) => {
    const key = req.get('idempotency-key') || '';
    if (!KEY_PATTERN.test(key)) throw badRequest('Send an Idempotency-Key header of 16 to 64 letters, digits, - or _');
    const body = validate.body(req);
    const style = validate.oneOf(body.style, 'style', STYLE_IDS);
    if (body.consent !== 'true') throw new HttpError(400, 'Agree to the photo terms first', 'consent_required');
    if (body.disclosure_version !== disclosure.version) {
      throw new HttpError(400, 'The photo terms have changed. Read them and agree again.', 'consent_outdated');
    }
    const person = req.files?.person?.[0]?.buffer;
    const fabric = req.files?.fabric?.[0]?.buffer;
    if (!person?.length) throw badRequest('person is required');
    if (!fabric?.length) throw badRequest('fabric is required');

    const request = { userId: req.user.id, key, fingerprint: Previews.fingerprint(person, fabric, style) };
    let record = await previews.findByKey(request);
    if (!record) {
      // One after the other, so one request never decodes two big photos at once.
      const cleanPerson = await normalizeUpload(person, 'person');
      const cleanFabric = await normalizeUpload(fabric, 'fabric');
      ({ record } = await previews.reserve({
        ...request,
        style,
        sourceId: Previews.sourceId(person, fabric),
        person: cleanPerson,
        fabric: cleanFabric,
        disclosureVersion: disclosure.version,
      }));
    }
    const pending = record.status === 'queued' || record.status === 'generating';
    res.status(pending ? 202 : 200).json(previews.view(record));
  });

  // GET /api/ai/try-on
  router.get('/ai/try-on', customersOnly, async (req, res) => {
    res.json((await previews.list(req.user.id)).map((record) => previews.view(record)));
  });

  // GET /api/ai/try-on/:id
  router.get('/ai/try-on/:id', customersOnly, async (req, res) => {
    res.json(previews.view(await previews.get(req.params.id, req.user.id)));
  });

  // GET /api/ai/try-on/:id/image
  router.get('/ai/try-on/:id/image', customersOnly, async (req, res) => {
    const { bytes, mimeType } = await previews.image(req.params.id, req.user.id);
    res.set({ 'Cache-Control': 'private, no-store', 'X-Content-Type-Options': 'nosniff' }).type(mimeType).send(bytes);
  });

  // DELETE /api/ai/try-on/:id
  router.delete('/ai/try-on/:id', customersOnly, async (req, res) => {
    await previews.remove(req.params.id, req.user.id);
    res.status(204).end();
  });

  router.previews = previews;
  return router;
}

const router = createTryOnRouter({
  // Never the photos, the prompt, the answer or the customer.
  log: config.env === 'test' ? undefined : (entry) => console.log(JSON.stringify(entry)),
});

if (config.env !== 'test') {
  const sweep = () => router.previews.sweep().catch((err) => console.error('Try-on clean-up:', err.message));
  sweep();
  setInterval(sweep, SWEEP_MS).unref();
}

module.exports = router;
module.exports.createTryOnRouter = createTryOnRouter;
