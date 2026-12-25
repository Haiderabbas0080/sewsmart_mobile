'use strict';

// Virtual try-on, issue #22 (docs/API.md 3.11). Nothing here reaches Google:
// the image service is the mock, a stand-in, or a fake fetch.

const { describe, it, beforeEach, afterEach } = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { randomUUID } = require('node:crypto');
const express = require('express');
const sharp = require('sharp');

const { request, config, store, createApp, freshData, tokenFor, bearer } = require('./helpers');
const { errorHandler } = require('../src/middleware/errors');
const { createTryOnRouter } = require('../src/modules/try-on');
const { buildPrompt, STYLE_IDS } = require('../src/modules/try-on/styles');
const { normalizeUpload, checkOutput, loadReference } = require('../src/modules/try-on/images');
const { createGeminiProvider, costOf } = require('../src/modules/try-on/providers/gemini');
const { createProvider } = require('../src/modules/try-on/providers');
const { ProviderError } = require('../src/modules/try-on/providers/errors');

const URL = '/api/ai/try-on';
const picture = (background, { width = 600, height = 800, format = 'jpeg' } = {}) => (
  sharp({ create: { width, height, channels: 3, background } })[format]().toBuffer());

let person;
let fabric;
let output;

// An image service the test controls. `calls` holds what it was asked.
function standIn(render, extra = {}) {
  const calls = [];
  return {
    name: 'mock', model: 'stand-in', isMock: true, calls, ...extra,
    render(input) {
      calls.push(input);
      return render ? render(input, calls.length) : Promise.resolve({ bytes: output, mimeType: 'image/jpeg', usage: { totalTokenCount: 7 } });
    },
  };
}

const apps = [];
function appWith(provider, changes = {}) {
  const logs = [];
  const router = createTryOnRouter({ provider, settings: { ...config.tryOn, ...changes }, log: (entry) => logs.push(entry) });
  const app = express();
  app.use('/api', router);
  app.use(errorHandler);
  apps.push(router.previews);
  return { app, previews: router.previews, logs };
}

function send(app, { user = 'C001', key = randomUUID(), style = 'frock', consent = 'true', version = 'mock-1', files = {}, omit = [] } = {}) {
  const req = request(app).post(URL).set(bearer(tokenFor(user)));
  if (key) req.set('Idempotency-Key', key);
  const fields = { style, consent, disclosure_version: version };
  for (const [name, value] of Object.entries(fields)) if (!omit.includes(name)) req.field(name, value);
  for (const [name, bytes] of Object.entries({ person, fabric, ...files })) {
    if (!omit.includes(name)) req.attach(name, bytes, { filename: `${name}.jpg`, contentType: 'image/jpeg' });
  }
  return req;
}
const get = (app, url, user = 'C001') => request(app).get(`${URL}${url}`).set(bearer(tokenFor(user)));
const del = (app, id, user = 'C001') => request(app).delete(`${URL}/${id}`).set(bearer(tokenFor(user)));
const kept = () => (fs.existsSync(config.tryOn.privateDir) ? fs.readdirSync(config.tryOn.privateDir) : []);

// A promise the test ends itself.
function gate() {
  let open;
  const promise = new Promise((resolve) => { open = resolve; });
  return { promise, open };
}
async function until(check) {
  for (let i = 0; i < 400; i += 1) {
    if (await check()) return;
    await new Promise((resolve) => { setTimeout(resolve, 5); });
  }
  assert.fail('It never happened');
}

beforeEach(async () => {
  await freshData();
  fs.rmSync(config.tryOn.privateDir, { recursive: true, force: true });
  person ??= await picture('#aa8866');
  fabric ??= await picture('#2255aa', { width: 400, height: 400 });
  output ??= await picture('#118844', { width: 768, height: 1024 });
});
afterEach(async () => {
  await Promise.all(apps.splice(0).map((previews) => previews.idle()));
});

describe('try-on prompt', () => {
  it('describes each cut and mentions image 3 only when there is one', () => {
    assert.deepEqual(STYLE_IDS, ['short_kurti', 'long_kameez', 'frock', 'shalwar', 'trousers', 'sharara_suit']);
    assert.match(buildPrompt('short_kurti'), /hem ends at the top of the thighs/);
    assert.match(buildPrompt('long_kameez'), /hem ends at the middle of the calves.*just below them is too short/);
    assert.match(buildPrompt('frock'), /hem is at the ankles and at least three times as wide as the waist/);
    // The same print size in every cut, or they cannot be compared.
    const printSize = STYLE_IDS.map((style) => buildPrompt(style).match(/Print size: .*? to fill it\./)[0]);
    assert.equal(new Set(printSize).size, 1);
    // Clothes a customer may be wearing, and cloth that is more than a print.
    for (const style of STYLE_IDS) {
      const prompt = buildPrompt(style);
      assert.match(prompt, /Keep a hijab.* exactly as it is/);
      assert.match(prompt, /Never show bare legs/);
      assert.match(prompt, /border along an edge, use it once/);
      assert.match(prompt, /embroidered neck or chest panel, (place it once|leave that panel out)/);
    }
    // Trousers go with the customer's own top, and a set replaces everything.
    for (const style of ['shalwar', 'trousers']) {
      assert.match(buildPrompt(style), /Keep the top of image 1 exactly as it is.* Do not shorten it/);
      assert.match(buildPrompt(style, { hasReference: true }), /grey top in image 3 is not part of the cut, so do not copy its length/);
      assert.doesNotMatch(buildPrompt(style), /Replace the top|neckline/);
    }
    assert.match(buildPrompt('sharara_suit'), /Replace all the clothes in image 1 except the shoes.*two separate legs/);
    // The same framing too, so the cuts line up side by side.
    const framing = STYLE_IDS.map((style) => buildPrompt(style).match(/Framing: .*? to fill it\./)[0]);
    assert.equal(new Set(framing).size, 1);
    assert.doesNotMatch(buildPrompt('frock'), /image 3/);
    assert.match(buildPrompt('frock', { hasReference: true }), /Use image 3 only for the cut, fullness and length of the garment, with its seams and side slits\. End the hem at the same place/);
    assert.throws(() => buildPrompt('constructor'), /Unknown/);
  });
});

describe('try-on pictures', () => {
  it('turns a photo upright, makes it smaller without stretching and drops its EXIF', async () => {
    const sideways = await sharp({ create: { width: 3000, height: 2000, channels: 3, background: '#445566' } })
      .withExif({ IFD0: { Make: 'SecretPhone' } }).withMetadata({ orientation: 6 }).jpeg().toBuffer();
    const clean = await normalizeUpload(sideways, 'person');
    const info = await sharp(clean.bytes).metadata();
    assert.deepEqual([info.format, info.width, info.height], ['jpeg', 1024, 1536]);
    assert.equal(info.exif, undefined);
    assert.equal(info.orientation, undefined);
  });

  it('takes PNG and WebP and refuses anything else', async () => {
    for (const format of ['png', 'webp']) {
      assert.equal((await normalizeUpload(await picture('#fff', { format }), 'fabric')).mimeType, 'image/jpeg');
    }
    const refused = [
      [Buffer.from('not a picture'), 415],
      [await picture('#fff', { format: 'gif' }), 415],
      [Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" width="500" height="500"/>`), 415],
      [(await picture('#aa8866')).subarray(0, 700), 415],
      [await picture('#fff', { width: 100, height: 900 }), 400],
      [await picture('#fff', { width: 5100, height: 5000, format: 'png' }), 413],
    ];
    for (const [bytes, status] of refused) {
      await assert.rejects(normalizeUpload(bytes, 'person'), (err) => err.status === status);
    }
  });

  it('refuses an animated picture', async () => {
    const frames = await sharp({ create: { width: 300, height: 600, channels: 3, background: '#f00' } }).png().toBuffer();
    const animated = await sharp([frames, await sharp(frames).negate().png().toBuffer()], { join: { animated: true } }).webp().toBuffer();
    assert.equal((await sharp(animated).metadata()).pages, 2);
    await assert.rejects(normalizeUpload(animated, 'person'), /animated/);
  });

  it('checks what the model returned', async () => {
    assert.equal(await checkOutput(output), 'image/jpeg');
    assert.equal(await checkOutput(Buffer.from('<html>')), null);
    assert.equal(await checkOutput(output.subarray(0, output.length / 2)), null);
    assert.equal(await checkOutput(Buffer.alloc(0)), null);
  });

  it('works without a picture of the cut and reads one when it is there', async (t) => {
    const dir = fs.mkdtempSync(path.join(config.uploadDir, 'refs-'));
    t.after(() => fs.rmSync(dir, { recursive: true }));
    assert.equal(await loadReference('frock', dir), null);
    fs.writeFileSync(path.join(dir, 'frock.jpg'), person);
    assert.equal((await loadReference('frock', dir)).mimeType, 'image/jpeg');
  });
});

describe('Pictures of the cut', () => {
  it('sends the drawing of the chosen cut from the app', async () => {
    for (const style of STYLE_IDS) {
      const drawing = await loadReference(style);
      assert.ok(drawing, `the ${style} drawing is part of the backend`);
      const provider = standIn();
      const { app, previews } = appWith(provider);
      assert.equal((await send(app, { style })).status, 202);
      await previews.idle();
      const [call] = provider.calls;
      assert.ok(call.reference.bytes.equals(drawing.bytes));
      assert.match(call.prompt, /Use image 3 only for the cut.* at the same place/);
    }
  });
});

describe('Gemini provider', () => {
  const image = (bytes, type = 'image/jpeg') => ({ bytes: Buffer.from(bytes), mimeType: type });
  const input = () => ({ prompt: 'PROMPT', person: image('P'), fabric: image('F') });
  const answer = (body, status = 200) => async () => new Response(JSON.stringify(body), { status });
  const provider = (send) => createGeminiProvider({ apiKey: 'fake-key', model: 'some-model', fetch: send });
  const b64 = (text) => Buffer.from(text).toString('base64');

  it('sends the prompt, the person, the fabric and then the cut', async () => {
    const sent = [];
    const send = async (url, options) => {
      sent.push({ url, options, body: JSON.parse(options.body) });
      return new Response(JSON.stringify({
        candidates: [{ content: { parts: [
          { text: 'Here it is' },
          { thought: true, inlineData: { mimeType: 'image/png', data: b64('draft') } },
          { inlineData: { mimeType: 'image/png', data: b64('final') } },
        ] } }],
        usageMetadata: { totalTokenCount: 12 },
      }));
    };
    const result = await provider(send).render(input());
    assert.equal(result.bytes.toString(), 'final');
    assert.deepEqual(result.usage, { totalTokenCount: 12 });
    assert.equal(sent[0].url, 'https://generativelanguage.googleapis.com/v1/models/some-model:generateContent');
    assert.ok(!sent[0].url.includes('fake-key'));
    assert.equal(sent[0].options.headers['x-goog-api-key'], 'fake-key');
    assert.deepEqual(sent[0].body.generationConfig.imageConfig, { aspectRatio: '3:4', imageSize: '1K' });
    const parts = (index) => sent[index].body.contents[0].parts.map((part) => part.text ?? Buffer.from(part.inlineData.data, 'base64').toString());
    assert.deepEqual(parts(0), ['PROMPT', 'P', 'F']);
    await provider(send).render({ ...input(), reference: image('CUT') });
    assert.deepEqual(parts(1), ['PROMPT', 'P', 'F', 'CUT']);
  });

  it('asks for the shape closest to the photo of the person', async () => {
    const cases = [
      [756, 1344, '9:16'], [1000, 2200, '9:16'], [1000, 1500, '2:3'], [1152, 1536, '3:4'],
      [1000, 1250, '4:5'], [900, 900, '1:1'], [1536, 1152, '4:3'], [1920, 1080, '16:9'],
    ];
    for (const [width, height, shape] of cases) {
      const sent = [];
      const send = async (url, options) => {
        sent.push(JSON.parse(options.body));
        return new Response(JSON.stringify({ candidates: [{ content: { parts: [{ inlineData: { mimeType: 'image/png', data: b64('x') } }] } }] }));
      };
      // The shape of the fabric photo plays no part.
      await provider(send).render({ prompt: 'PROMPT', person: { ...image('P'), width, height }, fabric: { ...image('F'), width: 900, height: 900 } });
      assert.equal(sent[0].generationConfig.imageConfig.aspectRatio, shape, `${width}x${height}`);
    }
  });

  it('measures a sideways phone photo after turning it upright', async () => {
    const sideways = await sharp({ create: { width: 1344, height: 756, channels: 3, background: '#888' } })
      .jpeg().withMetadata({ orientation: 6 }).toBuffer();
    const { width, height } = await normalizeUpload(sideways, 'person');
    assert.deepEqual([width, height], [756, 1344]);
  });

  it('tells a refusal, an empty answer and an error apart', async () => {
    const cases = [
      [answer({ promptFeedback: { blockReason: 'SAFETY' } }), 'blocked', false],
      [answer({ candidates: [{ finishReason: 'IMAGE_SAFETY' }] }), 'blocked', false],
      [answer({ candidates: [{ finishReason: 'STOP', content: { parts: [{ text: 'Sorry' }] } }] }), 'no_output', false],
      [answer({}, 429), 'provider_quota', false],
      [answer({}, 403), 'provider_setup', false],
      [answer({}, 400), 'provider_rejected', false],
      [answer({}, 503), 'provider_unavailable', false],
      [answer({}, 504), 'timeout', true],
      [async () => new Response('{"cut off', { status: 200 }), 'connection_lost', true],
      [async () => { throw Object.assign(new TypeError('fetch failed'), { cause: { code: 'ECONNRESET' } }); }, 'connection_lost', true],
      [async () => { throw Object.assign(new TypeError('fetch failed'), { cause: { code: 'ENOTFOUND' } }); }, 'provider_unavailable', false],
    ];
    for (const [send, code, uncertain] of cases) {
      let calls = 0;
      await assert.rejects(
        provider((...args) => { calls += 1; return send(...args); }).render(input()),
        (err) => err instanceof ProviderError && err.code === code && err.uncertain === uncertain,
        code,
      );
      assert.equal(calls, 1, `${code} is not sent again`);
    }
  });
});

describe('try-on endpoint', () => {
  it('makes a preview with the mock, from the upload to the picture', async () => {
    const app = createApp();
    const options = await get(app, '/options');
    assert.equal(options.body.available, true);
    assert.equal(options.body.is_mock, true);
    assert.equal(options.body.remaining_today, 9);
    assert.deepEqual(options.body.styles.map((s) => s.id), STYLE_IDS);

    const res = await send(app, { version: options.body.disclosure.version });
    assert.equal(res.status, 202);
    assert.equal(res.body.id, 'TRY1001');
    assert.equal(res.body.is_mock, true);
    let latest;
    await until(async () => {
      latest = (await get(app, `/${res.body.id}`)).body;
      return latest.status === 'ready';
    });
    assert.ok(Date.parse(latest.expires_at) > Date.now());
    assert.deepEqual(Object.keys(latest).sort(), ['code', 'created_at', 'expires_at', 'id', 'is_mock', 'message', 'source_id', 'status', 'style']);

    const image = await get(app, `/${res.body.id}/image`);
    assert.equal(image.status, 200);
    assert.equal(image.headers['content-type'], 'image/jpeg');
    assert.equal(image.headers['cache-control'], 'private, no-store');
    const info = await sharp(image.body).metadata();
    assert.equal(info.width / info.height, 3 / 4);
    assert.equal((await get(app, '/options')).body.remaining_today, 8);
  });

  it('sends cleaned photos and logs nothing about the customer', async () => {
    const provider = standIn();
    const { app, previews, logs } = appWith(provider);
    await send(app);
    await previews.idle();
    assert.equal(provider.calls.length, 1);
    assert.equal(provider.calls[0].person.mimeType, 'image/jpeg');
    assert.match(provider.calls[0].prompt, /Anarkali/);
    assert.deepEqual(Object.keys(logs[0]).sort(), ['code', 'cost_usd', 'detail', 'latency_ms', 'model', 'prompt_version', 'status', 'style', 'try_on', 'usage']);
    assert.equal(logs[0].status, 'ready');
    assert.deepEqual(fs.existsSync(path.join(config.uploadDir, 'try-on')), false, 'nothing in the public folder');
  });

  it('refuses a bad request without calling the image service', async () => {
    const provider = standIn();
    const { app } = appWith(provider);
    const big = Buffer.concat([person, Buffer.alloc(config.maxUploadMb * 1024 * 1024)]);
    const cases = [
      [send(app, { omit: ['consent'] }), 400, 'consent_required'],
      [send(app, { consent: 'yes' }), 400, 'consent_required'],
      [send(app, { version: 'google-0' }), 400, 'consent_outdated'],
      [send(app, { style: 'bridal' }), 400],
      [send(app, { style: 'toString' }), 400],
      [send(app, { key: null }), 400],
      [send(app, { key: 'short' }), 400],
      [send(app, { omit: ['person'] }), 400],
      [send(app, { omit: ['fabric'] }), 400],
      [send(app, { files: { extra: person } }), 400],
      [send(app, { files: { person: Buffer.from('text') } }), 415, 'bad_image'],
      [send(app, { files: { fabric: big } }), 413, 'image_too_large'],
      [send(app, { user: 'T001' }), 403],
      [send(app, { user: 'C004' }), 403],
      [request(app).post(URL), 401],
    ];
    for (const [pending, status, code] of cases) {
      const res = await pending;
      assert.equal(res.status, status, res.body.message);
      assert.equal(typeof res.body.message, 'string');
      if (code) assert.equal(res.body.code, code);
    }
    assert.equal(provider.calls.length, 0);
    assert.equal(await store.collection('try_ons').count(), 0);
  });

  it('is off without the switch, the key or a database', async () => {
    const live = { provider: 'gemini' };
    const cases = [
      [appWith(standIn(), { enabled: false }), 'disabled'],
      [appWith(null, live), 'not_configured'],
      [appWith(standIn(null, { name: 'gemini', isMock: false }), live), 'database_required'],
    ];
    for (const [{ app }, code] of cases) {
      const options = await get(app, '/options');
      assert.equal(options.body.available, false);
      assert.equal(options.body.remaining_today, 0);
      const res = await send(app);
      assert.equal(res.status, 503);
      assert.equal(res.body.code, code);
    }
  });
});

describe('try-on duplicates', () => {
  it('makes one preview for requests with the same key at the same time', async () => {
    const provider = standIn();
    const { app, previews } = appWith(provider);
    const key = randomUUID();
    const answers = await Promise.all([1, 2, 3].map(() => send(app, { key })));
    assert.equal(new Set(answers.map((res) => res.body.id)).size, 1);
    await previews.idle();
    const again = await send(app, { key });
    assert.equal(again.status, 200);
    assert.equal(again.body.status, 'ready');
    assert.equal(provider.calls.length, 1);
  });

  it('refuses a key used for something else, and keeps the keys of customers apart', async () => {
    const provider = standIn();
    const { app, previews } = appWith(provider);
    const key = randomUUID();
    await send(app, { key });
    for (const change of [{ style: 'long_kameez' }, { files: { fabric: await picture('#990000') } }]) {
      const res = await send(app, { key, ...change });
      assert.equal(res.status, 409);
      assert.equal(res.body.code, 'key_mismatch');
    }
    assert.equal((await send(app, { key, user: 'C002' })).status, 202);
    await previews.idle();
    assert.equal(provider.calls.length, 2);
  });
});

describe('try-on failures', () => {
  it('keeps the other cuts when one fails, and makes it again with a new key', async () => {
    let broken = true;
    const provider = standIn(async ({ style }) => {
      if (style === 'long_kameez' && broken) throw new ProviderError('blocked');
      return { bytes: output, usage: null };
    });
    const { app, previews } = appWith(provider);
    const key = randomUUID();
    await send(app, { style: 'frock' });
    await send(app, { style: 'long_kameez', key });
    await previews.idle();
    const list = (await get(app, '')).body;
    assert.deepEqual(list.map((p) => [p.style, p.status, p.code]), [['long_kameez', 'failed', 'blocked'], ['frock', 'ready', null]]);
    assert.equal(list[0].source_id, list[1].source_id);
    assert.match(list[0].message, /Try another photo/);

    broken = false;
    assert.equal((await send(app, { style: 'long_kameez', key })).body.status, 'failed', 'the old key keeps its answer');
    await send(app, { style: 'long_kameez' });
    await previews.idle();
    assert.equal((await get(app, '')).body[0].status, 'ready');
    assert.equal(provider.calls.length, 3);
  });

  it('calls a timeout uncertain and does not repeat it', async () => {
    const provider = standIn(() => new Promise(() => {}));
    const { app, previews } = appWith(provider, { timeoutMs: 30 });
    const hold = setInterval(() => {}, 1000);
    const { body } = await send(app);
    await previews.idle();
    clearInterval(hold);
    const latest = (await get(app, `/${body.id}`)).body;
    assert.deepEqual([latest.status, latest.code], ['uncertain', 'timeout']);
    assert.equal(provider.calls.length, 1);
    assert.equal((await get(app, `/${body.id}/image`)).status, 409);
  });

  it('refuses a damaged picture and hides unexpected errors', async () => {
    const { app, previews } = appWith(standIn(async (input, call) => {
      if (call === 1) return { bytes: Buffer.from('<html>') };
      throw new Error('secret detail');
    }));
    await send(app);
    await send(app);
    await previews.idle();
    const list = (await get(app, '')).body;
    assert.deepEqual(list.map((p) => p.code), ['server_error', 'bad_output']);
    assert.ok(!JSON.stringify(list).includes('secret'));
    assert.deepEqual(kept(), []);
  });

  it('settles previews that were open when the server stopped', async () => {
    const { app } = appWith(standIn());
    const old = (id, status) => ({ id, customer_id: 'C001', style: 'frock', status, provider: 'mock', created_at: new Date().toISOString() });
    await store.collection('try_ons').insertMany([old('TRY2001', 'queued'), old('TRY2002', 'generating')]);
    assert.deepEqual((await get(app, '')).body.map((p) => [p.id, p.status, p.code]),
      [['TRY2002', 'uncertain', 'interrupted'], ['TRY2001', 'failed', 'not_started']]);
  });
});

describe('try-on limits', () => {
  it('stops at the daily limit, counting failed attempts too', async () => {
    const provider = standIn(async () => { throw new ProviderError('no_output'); });
    const { app, previews } = appWith(provider, { dailyLimitPerUser: 2 });
    await send(app);
    await send(app);
    await previews.idle();
    const res = await send(app);
    assert.equal(res.status, 429);
    assert.equal(res.body.code, 'daily_limit');
    assert.equal((await send(app, { user: 'C002' })).status, 202);
    await previews.idle();
    assert.equal(provider.calls.length, 3);
  });

  it('never goes over the project limit, even with requests at the same time', async () => {
    const provider = standIn(null, { name: 'limit' });
    const { app, previews } = appWith(provider, { projectLimit: 2 });
    const answers = await Promise.all(['C001', 'C002', 'C003', 'C005'].map((user) => send(app, { user })));
    await previews.idle();
    assert.equal(answers.filter((res) => res.status === 202).length, 2);
    assert.equal(answers.filter((res) => res.body.code === 'project_limit').length, 2);
    assert.equal(provider.calls.length, 2);

    await freshData();
    assert.equal((await send(app)).body.code, 'project_limit', 'seeding does not reset it');
    assert.equal((await previews.spending()).count, 2);
  });

  it('stops at the budget, sets money aside before a call and corrects it after', async () => {
    const { promise, open } = gate();
    const provider = standIn(async () => { await promise; return { bytes: output, usage: { real: 0.04 } }; }, {
      name: 'budget', reservedUsd: 0.1, costOf: (usage) => usage?.real ?? null,
    });
    const { app, previews, logs } = appWith(provider, { budgetUsd: 0.2, concurrency: 1 });
    await send(app);
    const waiting = (await send(app)).body.id;
    assert.equal((await send(app)).body.code, 'project_limit');
    assert.equal((await del(app, waiting)).status, 204);
    assert.deepEqual(await previews.spending(), { count: 1, cost: 0.1 }, 'one that was never sent is given back');
    open();
    await previews.idle();
    const { count, cost } = await previews.spending();
    assert.equal(count, 1);
    assert.ok(Math.abs(cost - 0.04) < 1e-9);
    assert.equal(logs[0].cost_usd, 0.04);
  });

  it('works out the cost from the token counts and refuses a model without a price', () => {
    const usage = {
      promptTokenCount: 2000, candidatesTokenCount: 1150, thoughtsTokenCount: 400,
      candidatesTokensDetails: [{ modality: 'IMAGE', tokenCount: 1120 }],
    };
    assert.ok(Math.abs(costOf('gemini-nano-banana-3', usage) - (0.003 + 0.0336 + 430 * 7.5e-6)) < 1e-9);
    assert.equal(costOf('gemini-nano-banana-3', null), null);
    const settings = { enabled: true, provider: 'gemini', geminiApiKey: 'fake' };
    assert.throws(() => createProvider({ ...settings, model: 'unknown' }), /price/);
    assert.equal(createProvider({ ...settings, model: 'gemini-nano-banana-3' }).isMock, false);
  });

  it('runs a few at a time, three per customer', async () => {
    const { promise, open } = gate();
    let running = 0;
    let most = 0;
    const provider = standIn(async () => {
      running += 1;
      most = Math.max(most, running);
      await promise;
      running -= 1;
      return { bytes: output };
    });
    const { app, previews } = appWith(provider, { concurrency: 5 });
    for (const style of STYLE_IDS.slice(0, 3)) assert.equal((await send(app, { style })).status, 202);
    const fourth = await send(app);
    assert.equal(fourth.body.code, 'too_many_active');
    await until(() => provider.calls.length === 2);
    open();
    await previews.idle();
    assert.equal(most, 2);
    assert.equal(provider.calls.length, 3);
  });
});

describe('try-on privacy', () => {
  it('shows a preview to its owner only', async () => {
    const { app, previews } = appWith(standIn());
    const { body } = await send(app);
    await previews.idle();
    for (const url of [`/${body.id}`, `/${body.id}/image`]) {
      assert.equal((await get(app, url, 'C002')).status, 404);
      assert.equal((await get(app, url, 'T001')).status, 403);
      assert.equal((await request(app).get(`${URL}${url}`)).status, 401);
    }
    assert.equal((await del(app, body.id, 'C002')).status, 404);
    assert.deepEqual((await get(app, '', 'C002')).body, []);
    assert.equal((await get(app, `/${body.id}/image`)).status, 200);
  });

  it('deletes the picture on request and when its time is over', async () => {
    const { app, previews } = appWith(standIn());
    const first = (await send(app)).body.id;
    const second = (await send(app)).body.id;
    const third = (await send(app)).body.id;
    await previews.idle();
    assert.equal(kept().length, 3);
    assert.equal((await del(app, first)).status, 204);
    assert.equal(kept().length, 2);
    assert.equal((await get(app, `/${first}/image`)).status, 409);

    const past = { expires_at: new Date(Date.now() - 1000).toISOString() };
    await store.collection('try_ons').updateById(second, past);
    assert.equal((await get(app, `/${second}/image`)).status, 410);
    await store.collection('try_ons').updateById(third, past);
    fs.writeFileSync(path.join(config.tryOn.privateDir, 'TRY9999.jpg'), output);
    await previews.sweep();
    assert.deepEqual(kept(), []);
    assert.deepEqual((await get(app, '')).body, []);
  });

  it('cancels a waiting preview for free and a running one without keeping it', async () => {
    const { promise, open } = gate();
    const provider = standIn(async () => { await promise; return { bytes: output }; });
    const { app, previews } = appWith(provider, { concurrency: 1 });
    const running = (await send(app, { style: 'frock' })).body.id;
    const waiting = (await send(app, { style: 'long_kameez' })).body.id;
    await until(() => provider.calls.length === 1);
    assert.equal((await del(app, waiting)).status, 204);
    assert.equal((await del(app, running)).status, 204);
    open();
    await previews.idle();
    assert.equal(provider.calls.length, 1);
    assert.equal((await get(app, `/${running}`)).body.status, 'cancelled');
    assert.deepEqual(kept(), []);
    assert.equal((await get(app, '/options')).body.remaining_today, 8, 'only the one that was sent counts');
  });
});

describe('try-on settings', () => {
  const load = (env) => spawnSync(process.execPath, ['-e', "require('./src/config')"], {
    cwd: path.join(__dirname, '..'), env: { ...process.env, ...env }, encoding: 'utf8',
  });

  it('refuses the mock in production and a public folder', () => {
    assert.equal(load({}).status, 0);
    for (const NODE_ENV of ['production', 'prod', 'staging']) assert.match(load({ NODE_ENV }).stderr, /development only/);
    assert.match(load({ SEWSMART_PREVIEW_DIR: path.join(config.uploadDir, 'x') }).stderr, /outside UPLOAD_DIR/);
    assert.match(load({ SEWSMART_PREVIEW_PROVIDER: 'other' }).stderr, /gemini or mock/);
    assert.match(load({ SEWSMART_PREVIEW_PROJECT_LIMIT: '-1' }).stderr, /whole number/);
  });
});
