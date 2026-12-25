'use strict';

// Picks the image provider from the settings. A provider is an object with
//   name, model, isMock
//   render({ style, prompt, person, fabric, reference, signal })
//     -> { bytes, mimeType, usage }, or throws a ProviderError
// and, when it costs money,
//   reservedUsd         set aside before each call
//   costOf(usage)       dollars, or null when unknown
// To use another service, add a file next to gemini.js and a line below. There
// is no fallback from one provider to another: photos go only to the service
// the customer agreed to.

const { createGeminiProvider, PRICES } = require('./gemini');
const { createMockProvider } = require('./mock');

function createProvider(settings) {
  if (!settings.enabled) return null;
  if (settings.provider === 'mock') return createMockProvider({ delayMs: settings.mockDelayMs });
  if (!settings.geminiApiKey) return null;
  if (!Object.hasOwn(PRICES, settings.model)) {
    throw new Error(`The price of SEWSMART_IMAGE_MODEL=${settings.model} is not known. Add it to PRICES in src/modules/try-on/providers/gemini.js.`);
  }
  return createGeminiProvider({ apiKey: settings.geminiApiKey, model: settings.model });
}

module.exports = { createProvider };
