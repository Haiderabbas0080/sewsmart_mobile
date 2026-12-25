'use strict';

// Makes the previews: reserves each one, runs them a few at a time, and keeps
// the finished pictures for a day.
//
// Money is spent when the image model is called, so the rules here are strict:
//   - A preview is saved in the store before anything is sent. The same
//     Idempotency-Key gives back that preview and never makes a second one.
//   - The attempt is written down before the call, and counts towards the
//     limits even when the call fails. The count for the whole project is kept
//     apart from the previews, so `npm run seed` does not reset it.
//   - Nothing is repeated automatically. A call that broke off, or was running
//     when the API stopped, becomes `uncertain`.
//
// The customer's photos stay in memory and are dropped when the preview ends.
// Only the finished picture is written to disk, in a folder that is not served.
//
// Status: queued -> generating -> ready | failed | uncertain | cancelled.
// A ready preview becomes `expired` when its picture is deleted.

const { createHash, randomUUID } = require('node:crypto');
const fs = require('node:fs/promises');
const path = require('node:path');

const store = require('../../db/store');
const { HttpError, notFound, conflict } = require('../../common/errors');
const { nextId, defineIdKind } = require('../../common/ids');
const { newestFirst } = require('../../common/lists');
const { nowIso, DAY_MS } = require('../../common/time');
const { PROMPT_VERSION, buildPrompt } = require('./styles');
const { checkOutput, loadReference } = require('./images');
const { ProviderError } = require('./providers/errors');

defineIdKind('tryOn', { collection: 'try_ons', prefix: 'TRY', digits: 4, start: 1001 });

const HOUR_MS = 60 * 60 * 1000;
const ACTIVE = new Set(['queued', 'generating']);
const MAX_ACTIVE_PER_USER = 3;
const MAX_RUNNING_PER_USER = 2;
const MAX_QUEUE = 20;
const EXTENSIONS = { 'image/jpeg': 'jpg', 'image/png': 'png', 'image/webp': 'webp' };

// What the customer reads for each code.
const MESSAGES = {
  blocked: 'The image service would not make this preview. Try another photo.',
  no_output: 'No preview came back. Try again, or use a clearer photo.',
  bad_output: 'The preview came back damaged. Try again.',
  provider_quota: 'The image service is busy. Try again later.',
  provider_unavailable: 'The image service cannot be reached. Try again later.',
  provider_rejected: 'The image service could not use these photos. Try other photos.',
  provider_setup: 'Previews are not set up correctly. Tell the SewSmart team.',
  timeout: 'The preview took too long, so we cannot tell if it was made.',
  connection_lost: 'The connection broke off, so we cannot tell if the preview was made.',
  interrupted: 'The server restarted while this preview was being made.',
  not_started: 'The server restarted before this preview began. Try again.',
  server_error: 'The preview could not be saved. Try again.',
};

const sha256 = (...parts) => {
  const hash = createHash('sha256');
  for (const part of parts) hash.update(createHash('sha256').update(part).digest());
  return hash.digest('hex');
};

class Previews {
  // Previews waiting or running in this process, by ID.
  #jobs = new Map();
  #waiting = [];
  #reserving = Promise.resolve();

  // The test command keeps its previews in a collection of its own.
  constructor({ provider, settings, log = () => {}, collection = 'try_ons', newId = () => nextId('tryOn') }) {
    this.provider = provider;
    this.settings = settings;
    this.log = log;
    this.newId = newId;
    this.records = store.collection(collection);
  }

  get #account() {
    return `try_on:${this.provider.name}`;
  }

  // What the whole project has used, on the running server and before.
  spending() {
    return store.spending(this.#account);
  }

  #reserveAttempt() {
    return store.reserveSpending(this.#account, {
      cost: this.provider.reservedUsd ?? 0,
      maxCount: this.settings.projectLimit,
      maxCost: this.settings.budgetUsd,
    });
  }

  // Gives back an attempt that was never sent. When this fails the attempt
  // stays counted, which can only make the limit stricter.
  async #returnAttempt() {
    await store.adjustSpending(this.#account, { count: -1, cost: -(this.provider.reservedUsd ?? 0) })
      .catch((err) => console.error('Try-on spending:', err.message));
  }

  // Why previews cannot be made now, or null when they can.
  get problem() {
    if (!this.settings.enabled) return 'disabled';
    if (!this.provider) return 'not_configured';
    // Without a database a restart would forget what was already spent.
    if (!this.provider.isMock && !store.persistent) return 'database_required';
    return null;
  }

  // Identifies one set of photos, without keeping them.
  static sourceId(person, fabric) {
    return sha256(person, fabric).slice(0, 24);
  }

  view(record) {
    return {
      id: record.id,
      style: record.style,
      status: record.status,
      source_id: record.source_id,
      is_mock: record.provider === 'mock',
      code: record.error_code ?? null,
      message: record.error_code ? MESSAGES[record.error_code] : null,
      created_at: record.created_at,
      expires_at: record.expires_at ?? null,
    };
  }

  // ── Reading ───────────────────────────────────────────────────────────────

  // Brings a record up to date when its process stopped or its time is over.
  // `wasActive` must be read before the record was, because a preview can end
  // in between.
  async #refresh(record, wasActive) {
    if (ACTIVE.has(record.status) && !wasActive) {
      return this.records.updateById(record.id, record.status === 'generating'
        ? { status: 'uncertain', error_code: 'interrupted' }
        : { status: 'failed', error_code: 'not_started' });
    }
    if (record.status === 'ready' && Date.parse(record.expires_at) <= Date.now()) {
      await this.#removeFile(record);
      return this.records.updateById(record.id, { status: 'expired' });
    }
    return record;
  }

  // Another customer's preview looks the same as one that does not exist.
  async get(id, userId) {
    const wasActive = this.#jobs.has(id);
    const record = await this.records.findById(id);
    if (!record || record.customer_id !== userId) throw notFound('Preview not found');
    return this.#refresh(record, wasActive);
  }

  // The customer's previews of the last day, newest first.
  async list(userId) {
    const active = new Set(this.#jobs.keys());
    const since = Date.now() - this.settings.resultHours * HOUR_MS;
    const own = await this.records.find((r) => r.customer_id === userId && Date.parse(r.created_at) >= since);
    const fresh = await Promise.all(own.map((record) => this.#refresh(record, active.has(record.id))));
    return fresh.filter((r) => !['expired', 'cancelled'].includes(r.status)).sort((a, b) => newestFirst()(a, b)
      || b.id.localeCompare(a.id, 'en', { numeric: true }));
  }

  async image(id, userId) {
    const record = await this.get(id, userId);
    if (record.status === 'expired') throw new HttpError(410, 'This preview has expired', 'expired');
    if (record.status !== 'ready') throw conflict('This preview is not ready');
    try {
      return { bytes: await fs.readFile(this.#file(record)), mimeType: record.mime_type };
    } catch {
      throw new HttpError(410, 'This preview is no longer kept', 'expired');
    }
  }

  // ── Sharing ───────────────────────────────────────────────────────────────

  // Copies a preview for the order chat, where it stays after the preview has
  // expired. The folder is not served: the chat checks who asks. Returns the
  // name of the copy.
  async share(id, userId) {
    const { bytes, mimeType } = await this.image(id, userId);
    const name = `${randomUUID()}.${EXTENSIONS[mimeType]}`;
    await fs.mkdir(this.#sharedDir, { recursive: true, mode: 0o700 });
    await fs.writeFile(path.join(this.#sharedDir, name), bytes, { mode: 0o600 });
    return { name, mimeType };
  }

  // The bytes of a shared copy, or null when it is gone.
  async shared(name) {
    return fs.readFile(path.join(this.#sharedDir, path.basename(name))).catch(() => null);
  }

  async unshare(name) {
    await fs.rm(path.join(this.#sharedDir, path.basename(name)), { force: true });
  }

  get #sharedDir() {
    return path.join(this.settings.privateDir, 'shared');
  }

  async usedToday(userId) {
    const since = Date.now() - DAY_MS;
    return this.records.count((r) => r.customer_id === userId && Date.parse(r.created_at) >= since && this.#counts(r));
  }

  async remainingToday(userId) {
    return Math.max(0, this.settings.dailyLimitPerUser - await this.usedToday(userId));
  }

  // An attempt that was sent, or is about to be. Mock previews and real ones
  // are counted apart.
  #counts(record) {
    return record.provider === this.provider.name && (Boolean(record.attempted_at) || this.#jobs.has(record.id));
  }

  // ── Reserving ─────────────────────────────────────────────────────────────

  // The preview an earlier request with this key made, or null. A key that was
  // used for other photos or another cut is refused.
  async findByKey({ userId, key, fingerprint }) {
    const existing = await this.records.findOne({ customer_id: userId, idempotency_key: key });
    if (!existing) return null;
    if (existing.fingerprint !== fingerprint) {
      throw new HttpError(409, 'This Idempotency-Key was used for another preview', 'key_mismatch');
    }
    return this.get(existing.id, userId);
  }

  static fingerprint(person, fabric, style) {
    return sha256(person, fabric, style);
  }

  // Reservations run one after another, so two requests at the same moment
  // cannot both pass the checks.
  reserve(request) {
    const run = this.#reserving.then(() => this.#reserve(request));
    this.#reserving = run.catch(() => {});
    return run;
  }

  async #reserve({ userId, key, fingerprint, sourceId, style, person, fabric, reference, disclosureVersion }) {
    const existing = await this.findByKey({ userId, key, fingerprint });
    if (existing) return { record: existing, created: false };

    const own = [...this.#jobs.values()].filter((job) => job.userId === userId);
    if (own.length >= MAX_ACTIVE_PER_USER) {
      throw new HttpError(429, 'Wait for your other previews to finish', 'too_many_active');
    }
    if (this.#waiting.length >= MAX_QUEUE) {
      throw new HttpError(503, 'Many previews are being made right now. Try again in a minute.', 'busy');
    }
    if (await this.usedToday(userId) >= this.settings.dailyLimitPerUser) {
      throw new HttpError(429, 'You have used all your previews for today. Try again tomorrow.', 'daily_limit');
    }
    if (!await this.#reserveAttempt()) {
      throw new HttpError(429, 'SewSmart has reached its limit of previews', 'project_limit');
    }

    const job = {
      id: this.newId(), userId, style, person, fabric, reference, running: false, cancelled: false, abort: new AbortController(),
    };
    this.#jobs.set(job.id, job);
    let record;
    try {
      record = await this.records.insert({
        id: job.id,
        customer_id: userId,
        idempotency_key: key,
        fingerprint,
        source_id: sourceId,
        style,
        status: 'queued',
        provider: this.provider.name,
        model: this.provider.model,
        prompt_version: PROMPT_VERSION,
        disclosure_version: disclosureVersion,
        attempted_at: null,
        created_at: nowIso(),
      });
    } catch (err) {
      this.#jobs.delete(job.id);
      await this.#returnAttempt();
      throw err;
    }
    this.#waiting.push(job);
    this.#startNext();
    return { record, created: true };
  }

  // ── Making ────────────────────────────────────────────────────────────────

  #startNext() {
    const running = [...this.#jobs.values()].filter((job) => job.running);
    for (const job of [...this.#waiting]) {
      if (running.length >= this.settings.concurrency) return;
      if (running.filter((other) => other.userId === job.userId).length >= MAX_RUNNING_PER_USER) continue;
      this.#waiting.splice(this.#waiting.indexOf(job), 1);
      job.running = true;
      running.push(job);
      this.#run(job).catch((err) => console.error(`Try-on ${job.id}:`, err.message)).finally(() => {
        this.#jobs.delete(job.id);
        this.#startNext();
      });
    }
  }

  async #run(job) {
    const started = Date.now();
    let usage = null;
    let sent = false;
    let detail;
    let changes;
    try {
      const reference = job.reference ?? await loadReference(job.style);
      if (job.cancelled) throw new ProviderError('cancelled');
      // Saved before the call. When this fails nothing is sent.
      await this.records.updateById(job.id, { status: 'generating', attempted_at: nowIso() });
      // From here on the customer may cancel, but the attempt still counts.
      sent = true;
      const result = await this.#render(job, reference);
      usage = result.usage ?? null;
      const mimeType = await checkOutput(result.bytes);
      if (!mimeType) throw new ProviderError('bad_output');
      if (job.cancelled) throw new ProviderError('cancelled');
      changes = {
        status: 'ready',
        mime_type: mimeType,
        expires_at: new Date(Date.now() + this.settings.resultHours * HOUR_MS).toISOString(),
      };
      await this.#writeFile({ id: job.id, ...changes }, result.bytes);
    } catch (err) {
      const known = err instanceof ProviderError;
      detail = known ? err.detail : err.message;
      if (job.cancelled) changes = { status: 'cancelled' };
      else changes = { status: known && err.uncertain ? 'uncertain' : 'failed', error_code: known ? err.code : 'server_error' };
    }
    job.person = null;
    job.fabric = null;
    job.reference = null;
    changes.latency_ms = Date.now() - started;
    changes.usage = usage;
    // Without a known cost the reserved amount stays counted.
    changes.cost_usd = this.provider.costOf?.(usage) ?? null;
    if (!sent) {
      await this.#returnAttempt();
    } else if (changes.cost_usd !== null) {
      await store.adjustSpending(this.#account, { cost: changes.cost_usd - this.provider.reservedUsd })
        .catch((err) => console.error('Try-on spending:', err.message));
    }

    await this.records.updateById(job.id, changes);
    // Cancelled while the picture was being saved.
    if (job.cancelled && changes.status === 'ready') {
      await this.#removeFile({ id: job.id, ...changes });
      await this.records.updateById(job.id, { status: 'cancelled' });
    }
    this.log({
      try_on: job.id,
      model: this.provider.model,
      style: job.style,
      prompt_version: PROMPT_VERSION,
      status: job.cancelled ? 'cancelled' : changes.status,
      code: changes.error_code,
      detail,
      latency_ms: changes.latency_ms,
      usage,
      cost_usd: changes.cost_usd,
    });
  }

  // Ends at the deadline even when a provider ignores the signal.
  async #render(job, reference) {
    const deadline = AbortSignal.timeout(this.settings.timeoutMs);
    const signal = AbortSignal.any([deadline, job.abort.signal]);
    let onAbort;
    const aborted = new Promise((resolve, reject) => {
      onAbort = () => reject(new ProviderError('timeout', { uncertain: true }));
      signal.addEventListener('abort', onAbort, { once: true });
    });
    try {
      return await Promise.race([
        this.provider.render({
          style: job.style,
          prompt: buildPrompt(job.style, { hasReference: Boolean(reference) }),
          person: job.person,
          fabric: job.fabric,
          reference,
          signal,
        }),
        aborted,
      ]);
    } finally {
      signal.removeEventListener('abort', onAbort);
    }
  }

  // ── Removing ──────────────────────────────────────────────────────────────

  // Stops a preview and deletes its picture. One that is still waiting costs
  // nothing. The record stays, without any picture, because it counts towards
  // the limits.
  async remove(id, userId) {
    const job = this.#jobs.get(id);
    const record = await this.get(id, userId);
    if (job && this.#jobs.has(id)) {
      job.cancelled = true;
      job.abort.abort();
      const place = this.#waiting.indexOf(job);
      if (place === -1) return;
      this.#waiting.splice(place, 1);
      this.#jobs.delete(id);
      await this.#returnAttempt();
      await this.records.updateById(id, { status: 'cancelled' });
      return;
    }
    // It may have ended since it was read above.
    const latest = job ? await this.records.findById(id) : record;
    await this.#removeFile(latest);
    await this.records.updateById(id, { status: 'cancelled' });
  }

  #file(record) {
    return path.join(this.settings.privateDir, `${record.id}.${EXTENSIONS[record.mime_type]}`);
  }

  async #writeFile(record, bytes) {
    await fs.mkdir(this.settings.privateDir, { recursive: true, mode: 0o700 });
    await fs.writeFile(this.#file(record), bytes, { mode: 0o600 });
  }

  async #removeFile(record) {
    if (record.mime_type) await fs.rm(this.#file(record), { force: true });
  }

  // Deletes pictures whose time is over, and any without a ready preview, for
  // example after `npm run seed`.
  async sweep() {
    const names = await fs.readdir(this.settings.privateDir).catch(() => []);
    for (const name of names) {
      const match = name.match(/^(TRY\d+)\.(jpg|png|webp)$/);
      if (!match || this.#jobs.has(match[1])) continue;
      const record = await this.records.findById(match[1]);
      if (record?.status === 'ready' && Date.parse(record.expires_at) > Date.now()) continue;
      await fs.rm(path.join(this.settings.privateDir, name), { force: true });
      if (record?.status === 'ready') await this.records.updateById(record.id, { status: 'expired' });
    }
  }

  // Resolves when nothing is waiting or running. For the tests.
  async idle() {
    while (this.#jobs.size) await new Promise((resolve) => { setTimeout(resolve, 5); });
  }
}

module.exports = { Previews };
