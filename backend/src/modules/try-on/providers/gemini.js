'use strict';

// Google's Gemini image editing API, called over REST.
// https://ai.google.dev/gemini-api/docs/generate-content/image-generation
// (checked on 25 December 2026). Nothing here retries, because a second
// request can be charged a second time.

const { ProviderError } = require('./errors');

const ENDPOINT = 'https://generativelanguage.googleapis.com/v1/models';

// Dollars for a million tokens, from https://ai.google.dev/gemini-api/docs/pricing
// (25 December 2026). A model without a price here is refused, because the
// budget could not be kept.
const PRICES = {
  'gemini-nano-banana-3': { input: 1.5, text: 7.5, image: 30 },
};
// Set aside before each call and corrected after it. A 1K picture is $0.0336.
// The rest leaves room for the photos and for the model's thinking, which is
// charged and cannot be switched off.
const RESERVED_USD = 0.1;

// The cost of one answer in dollars, or null when it cannot be worked out.
function costOf(model, usage) {
  const price = PRICES[model];
  if (!price || !Number.isFinite(usage?.promptTokenCount)) return null;
  const output = usage.candidatesTokenCount ?? 0;
  const details = usage.candidatesTokensDetails;
  // Without the details, all of it is taken as picture, the dearest kind.
  const image = Array.isArray(details)
    ? details.filter((d) => d.modality === 'IMAGE').reduce((sum, d) => sum + (d.tokenCount ?? 0), 0)
    : output;
  const text = Math.max(0, output - image) + (usage.thoughtsTokenCount ?? 0);
  return (usage.promptTokenCount * price.input + text * price.text + image * price.image) / 1e6;
}

// The connection was never made, so nothing was carried out or charged.
const NOT_SENT = new Set(['ENOTFOUND', 'EAI_AGAIN', 'ECONNREFUSED', 'UND_ERR_CONNECT_TIMEOUT']);

// The picture shapes to choose from. The model also takes a few very narrow and
// very wide ones, which suit no photo of a person. All cost the same at 1K.
const SHAPES = ['9:16', '2:3', '3:4', '4:5', '1:1', '5:4', '4:3', '3:2', '16:9'];

// The shape closest to the customer's photo. With another one the model has to
// frame the customer anew, and then the cuts do not line up.
function shapeFor(person) {
  if (!(person.width > 0 && person.height > 0)) return '3:4';
  const distance = (shape) => {
    const [width, height] = shape.split(':').map(Number);
    return Math.abs(Math.log((person.width / person.height) / (width / height)));
  };
  return SHAPES.reduce((best, shape) => (distance(shape) < distance(best) ? shape : best));
}

const inline = (image) => ({ inlineData: { mimeType: image.mimeType, data: image.bytes.toString('base64') } });

// The order matters: the prompt calls them image 1, 2 and 3.
function buildRequest({ prompt, person, fabric, reference }) {
  return {
    contents: [{
      role: 'user',
      parts: [{ text: prompt }, inline(person), inline(fabric), ...(reference ? [inline(reference)] : [])],
    }],
    generationConfig: {
      responseModalities: ['TEXT', 'IMAGE'],
      imageConfig: { aspectRatio: shapeFor(person), imageSize: '1K' },
    },
  };
}

function errorForStatus(status) {
  if (status === 429) return new ProviderError('provider_quota', { detail: status });
  if (status === 401 || status === 403 || status === 404) return new ProviderError('provider_setup', { detail: status });
  if (status === 408 || status === 504) return new ProviderError('timeout', { uncertain: true, detail: status });
  if (status >= 500) return new ProviderError('provider_unavailable', { detail: status });
  return new ProviderError('provider_rejected', { detail: status });
}

function readAnswer(data) {
  const usage = data?.usageMetadata ?? null;
  const candidate = data?.candidates?.[0];
  // Text parts and the model's draft pictures ("thought") are skipped.
  const image = candidate?.content?.parts?.find((part) => !part.thought && part.inlineData?.data)?.inlineData;
  if (image) return { bytes: Buffer.from(image.data, 'base64'), mimeType: image.mimeType, usage };

  const blockReason = data?.promptFeedback?.blockReason;
  const finish = candidate?.finishReason;
  // Any other way of ending than these is a refusal, such as a safety block.
  const ordinary = [undefined, 'STOP', 'MAX_TOKENS', 'NO_IMAGE', 'FINISH_REASON_UNSPECIFIED', 'OTHER'];
  if (blockReason || !ordinary.includes(finish)) {
    throw new ProviderError('blocked', { detail: blockReason || finish });
  }
  throw new ProviderError('no_output', { detail: finish });
}

function createGeminiProvider({ apiKey, model, fetch: send = globalThis.fetch }) {
  return {
    name: 'gemini',
    model,
    isMock: false,
    reservedUsd: RESERVED_USD,
    costOf: (usage) => costOf(model, usage),
    shapeFor,
    async render({ prompt, person, fabric, reference, signal }) {
      let res;
      let data;
      try {
        res = await send(`${ENDPOINT}/${encodeURIComponent(model)}:generateContent`, {
          method: 'POST',
          headers: { 'content-type': 'application/json', 'x-goog-api-key': apiKey },
          body: JSON.stringify(buildRequest({ prompt, person, fabric, reference })),
          redirect: 'error',
          signal,
        });
        if (res.ok) data = await res.json();
      } catch (err) {
        const cause = err?.cause?.code;
        if (!signal?.aborted && NOT_SENT.has(cause)) {
          throw new ProviderError('provider_unavailable', { detail: cause });
        }
        throw new ProviderError(signal?.aborted ? 'timeout' : 'connection_lost', { uncertain: true, detail: cause || err?.name });
      }
      if (!res.ok) {
        // Not read, and let go so the connection can be used again.
        await res.body?.cancel?.().catch(() => {});
        throw errorForStatus(res.status);
      }
      return readAnswer(data);
    },
  };
}

module.exports = { createGeminiProvider, buildRequest, costOf, shapeFor, ENDPOINT, PRICES };
