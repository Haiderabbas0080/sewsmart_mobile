'use strict';

// Makes one try-on preview from the command line, with the same code, limits
// and budget as the API (docs/TRY_ON.md).
//
//   npm run tryon:test -- --person private/inputs/persons/a.jpg \
//     --fabric private/inputs/fabrics/b.jpg --style short_kurti
//
//   --reference <path>   a picture of the cut
//   --out <folder>       inside backend/private, private/outputs by default
//   --live               sends the photos to Google and costs money
//   --new-attempt        makes another one from photos that were used before
//
// Without --live it is a dry run: it checks everything, shows what would be
// sent and what is left of the limits, and sends nothing. A live run makes one
// attempt and never repeats it. Giving the same command again shows the
// earlier result instead of paying twice.

const { createHash, randomUUID } = require('node:crypto');
const fs = require('node:fs/promises');
const path = require('node:path');
const { parseArgs } = require('node:util');
const sharp = require('sharp');

const PRIVATE_DIR = path.join(__dirname, '..', 'private');
const YEARS_10_HOURS = 24 * 3650;

class UsageError extends Error {}

function readArgs(argv) {
  let values;
  try {
    ({ values } = parseArgs({
      args: argv,
      options: {
        person: { type: 'string' },
        fabric: { type: 'string' },
        style: { type: 'string' },
        reference: { type: 'string' },
        out: { type: 'string' },
        live: { type: 'boolean', default: false },
        'dry-run': { type: 'boolean', default: false },
        'new-attempt': { type: 'boolean', default: false },
      },
    }));
  } catch (err) {
    throw new UsageError(err.message);
  }
  for (const name of ['person', 'fabric', 'style']) {
    if (!values[name]) throw new UsageError(`--${name} is required`);
  }
  if (values.live && values['dry-run']) throw new UsageError('Choose --live or --dry-run, not both');
  return values;
}

// Results show a person, so they may only go where git and the API do not look.
function privateFolder(folder, root) {
  const inside = path.relative(root, folder);
  if (inside.startsWith('..') || path.isAbsolute(inside)) throw new UsageError(`--out must be inside ${root}`);
  return folder;
}

// Used by the command below and by the tests, which pass a stand-in provider.
async function run(argv, {
  config, store, provider, root = PRIVATE_DIR, cwd = process.env.INIT_CWD || process.cwd(), print = console.log,
}) {
  const { Previews } = require('../src/modules/try-on/previews');
  const { STYLE_IDS, PROMPT_VERSION, buildPrompt } = require('../src/modules/try-on/styles');
  const { normalizeUpload, loadReference } = require('../src/modules/try-on/images');

  const args = readArgs(argv);
  if (!STYLE_IDS.includes(args.style)) throw new UsageError(`--style must be one of ${STYLE_IDS.join(', ')}`);
  const out = privateFolder(path.resolve(cwd, args.out ?? path.join(root, 'outputs')), root);
  const settings = config.tryOn;

  const read = (name) => fs.readFile(path.resolve(cwd, args[name])).catch(() => {
    throw new UsageError(`--${name}: cannot read ${args[name]}`);
  });
  const raw = { person: await read('person'), fabric: await read('fabric') };
  const person = await normalizeUpload(raw.person, 'person');
  const fabric = await normalizeUpload(raw.fabric, 'fabric');
  if (args.reference) raw.reference = await read('reference');
  const reference = raw.reference ? await normalizeUpload(raw.reference, 'reference') : await loadReference(args.style);
  const prompt = buildPrompt(args.style, { hasReference: Boolean(reference) });

  const previews = provider && new Previews({
    provider,
    // The result is kept until you delete it.
    settings: { ...settings, privateDir: out, resultHours: YEARS_10_HOURS },
    collection: 'try_on_tests',
    newId: () => `TEST-${new Date().toISOString().replace(/\D/g, '').slice(0, 14)}-${randomUUID().slice(0, 4)}`,
  });

  const size = async (image) => {
    const { width, height } = await sharp(image.bytes).metadata();
    return `${width}x${height}, ${Math.round(image.bytes.length / 1024)} KB`;
  };
  const used = previews && store.persistent ? await previews.spending() : null;
  print(`Mode          ${args.live ? 'LIVE, one paid attempt' : 'dry run, nothing is sent'}`);
  print(`Service       ${settings.provider}, model ${provider?.model ?? settings.model}`);
  print(`Cut           ${args.style}, prompt ${PROMPT_VERSION}`);
  print(`Image 1       person, ${await size(person)}`);
  print(`Image 2       fabric, ${await size(fabric)}`);
  print(`Image 3       ${reference ? `cut, ${await size(reference)}` : 'none'}`);
  if (provider?.shapeFor) print(`Shape         ${provider.shapeFor(person)}, the closest to image 1`);
  print(`Results in    ${out}`);
  print(`Used so far   ${used ? `${used.count} of ${settings.projectLimit} attempts, $${used.cost.toFixed(4)} of $${settings.budgetUsd.toFixed(2)}` : 'unknown, MongoDB is not connected'}`);
  print(`Set aside     $${(provider?.reservedUsd ?? 0).toFixed(2)} for this attempt, corrected afterwards`);
  print(`Prompt        ${prompt}`);

  const problems = [];
  if (!settings.enabled) problems.push('SEWSMART_PREVIEW_ENABLED is not true');
  else if (!provider) problems.push('GEMINI_API_KEY is empty');
  else if (provider.isMock) problems.push('SEWSMART_PREVIEW_PROVIDER is mock, which makes no AI picture');
  if (!store.persistent) problems.push('MongoDB is not connected');
  if (used && used.count >= settings.projectLimit) problems.push('No attempts are left (SEWSMART_PREVIEW_PROJECT_LIMIT)');
  if (used && used.cost + provider.reservedUsd > settings.budgetUsd + 1e-9) problems.push('The budget is used up (SEWSMART_PREVIEW_BUDGET_USD)');
  for (const problem of problems) print(`Not ready     ${problem}`);
  if (!args.live) {
    print(problems.length ? 'A live run would be refused.' : 'Ready for a live run with --live.');
    return { mode: 'dry-run', ready: problems.length === 0 };
  }

  const hash = createHash('sha256');
  for (const part of [raw.person, raw.fabric, raw.reference ?? '', args.style, prompt, provider?.model ?? '']) {
    hash.update(createHash('sha256').update(part).digest());
  }
  if (args['new-attempt']) hash.update(randomUUID());
  const request = { userId: 'test-command', key: hash.digest('hex'), fingerprint: Previews.fingerprint(raw.person, raw.fabric, args.style) };
  const earlier = store.persistent && previews ? await previews.findByKey(request) : null;
  if (earlier) {
    print(`These photos were already used for this cut: ${earlier.id}, ${earlier.status}. Nothing was sent. Add --new-attempt to pay for another one.`);
    return { mode: 'live', repeated: true, id: earlier.id, status: earlier.status };
  }
  if (problems.length) throw new UsageError('Not ready for a live run, see above');

  const { record } = await previews.reserve({
    ...request,
    style: args.style,
    sourceId: Previews.sourceId(raw.person, raw.fabric),
    person,
    fabric,
    reference,
    disclosureVersion: 'test-command',
  });
  print(`Sent as ${record.id}. This can take a minute.`);
  await previews.idle();

  const done = await previews.records.findById(record.id);
  const picture = done.status === 'ready' ? await previews.image(done.id, request.userId) : null;
  const dimensions = picture ? await sharp(picture.bytes).metadata() : null;
  const report = {
    id: done.id,
    status: done.status,
    code: done.error_code ?? null,
    model: done.model,
    prompt_version: done.prompt_version,
    prompt,
    style: args.style,
    inputs: { person: path.basename(args.person), fabric: path.basename(args.fabric), reference: args.reference ? path.basename(args.reference) : null },
    started_at: done.attempted_at,
    latency_ms: done.latency_ms,
    input_tokens: done.usage?.promptTokenCount ?? null,
    output_tokens: done.usage?.candidatesTokenCount ?? null,
    thinking_tokens: done.usage?.thoughtsTokenCount ?? null,
    usage: done.usage ?? null,
    estimated_cost_usd: done.cost_usd ?? null,
    output: picture ? { file: `${done.id}.${dimensions.format === 'jpeg' ? 'jpg' : dimensions.format}`, width: dimensions.width, height: dimensions.height } : null,
    project_after: await previews.spending(),
  };
  const reports = path.join(root, 'reports');
  await fs.mkdir(reports, { recursive: true, mode: 0o700 });
  const file = path.join(reports, `${done.id}.json`);
  await fs.writeFile(file, `${JSON.stringify(report, null, 2)}\n`, { mode: 0o600 });
  print(`Status        ${report.status}${report.code ? ` (${report.code})` : ''}`);
  print(`Time          ${(report.latency_ms / 1000).toFixed(1)} s`);
  print(`Tokens        ${report.input_tokens ?? '?'} in, ${report.output_tokens ?? '?'} out, ${report.thinking_tokens ?? 0} thinking`);
  print(`Cost          ${report.estimated_cost_usd === null ? 'unknown, the amount set aside stays counted' : `about $${report.estimated_cost_usd.toFixed(4)}`}`);
  if (report.output) print(`Picture       ${path.join(out, report.output.file)}, ${report.output.width}x${report.output.height}`);
  print(`Report        ${file}`);
  return { mode: 'live', repeated: false, ...report };
}

async function main() {
  const config = require('../src/config');
  const store = require('../src/db/store');
  const { createProvider } = require('../src/modules/try-on/providers');
  if (config.mongodbUri) await store.connect(config.mongodbUri).catch((err) => console.error(err.message));
  try {
    const result = await run(process.argv.slice(2), { config, store, provider: createProvider(config.tryOn) });
    if (result.mode === 'live' && result.status !== 'ready') process.exitCode = 1;
  } finally {
    await store.close();
  }
}

if (require.main === module) {
  main().catch((err) => {
    console.error(err.message);
    process.exitCode = 1;
  });
}

module.exports = { run };
