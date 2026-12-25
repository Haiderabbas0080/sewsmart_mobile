'use strict';

// Checks and cleans every picture that goes to or comes from the image model.
// The pictures are really decoded, so a broken file or a file that only starts
// like a picture is refused before anything is paid for.

const fs = require('node:fs/promises');
const path = require('node:path');
const sharp = require('sharp');

const { HttpError } = require('../../common/errors');

const MAX_PIXELS = 25_000_000;
const MAX_SIDE = 1536;
const MIN_SIDE = 256;
const MAX_NORMALIZED_BYTES = 3 * 1024 * 1024;
const MAX_OUTPUT_BYTES = 10 * 1024 * 1024;
const FORMATS = { jpeg: 'image/jpeg', png: 'image/png', webp: 'image/webp' };
const REFERENCES_DIR = path.join(__dirname, 'references');

const open = (bytes) => sharp(bytes, { limitInputPixels: MAX_PIXELS, failOn: 'error' });

// Turns an upload into a plain JPEG: upright, sRGB, at most 1536 pixels on the
// long side, never stretched, and without EXIF, so no location or phone details
// leave the server.
async function normalizeUpload(bytes, field) {
  const bad = (status, message, code) => new HttpError(status, message, code);

  let info;
  try {
    info = await sharp(bytes, { limitInputPixels: false }).metadata();
  } catch {
    throw bad(415, `The ${field} photo could not be read. Choose a JPG, PNG or WebP photo.`, 'bad_image');
  }
  if (!FORMATS[info.format]) {
    throw bad(415, `The ${field} photo must be a JPG, PNG or WebP photo`, 'bad_image');
  }
  if ((info.pages || 1) > 1) {
    throw bad(415, `The ${field} photo is animated. Choose a still photo.`, 'bad_image');
  }
  if (info.width * info.height > MAX_PIXELS) {
    throw bad(413, `The ${field} photo has too many pixels. Choose a smaller one.`, 'image_too_large');
  }
  if (Math.min(info.width, info.height) < MIN_SIDE) {
    throw bad(400, `The ${field} photo is too small. Choose one at least ${MIN_SIDE} pixels wide and high.`, 'image_too_small');
  }

  let clean;
  let size;
  try {
    ({ data: clean, info: size } = await open(bytes)
      .rotate()
      .resize({ width: MAX_SIDE, height: MAX_SIDE, fit: 'inside', withoutEnlargement: true })
      .flatten({ background: '#ffffff' })
      .toColourspace('srgb')
      .jpeg({ quality: 90 })
      .toBuffer({ resolveWithObject: true }));
  } catch {
    throw bad(415, `The ${field} photo is damaged. Choose another one.`, 'bad_image');
  }
  if (clean.length > MAX_NORMALIZED_BYTES) {
    throw bad(413, `The ${field} photo is too detailed to send. Choose a smaller one.`, 'image_too_large');
  }
  return { bytes: clean, mimeType: 'image/jpeg', width: size.width, height: size.height };
}

// The real type of a picture the model returned, or null when it is not one
// complete still picture.
async function checkOutput(bytes) {
  if (!Buffer.isBuffer(bytes) || bytes.length === 0 || bytes.length > MAX_OUTPUT_BYTES) return null;
  try {
    const info = await open(bytes).metadata();
    if (!FORMATS[info.format] || (info.pages || 1) > 1) return null;
    if (Math.min(info.width, info.height) < MIN_SIDE) return null;
    // Decodes every pixel, which fails on a picture that was cut off.
    await open(bytes).stats();
    return FORMATS[info.format];
  } catch {
    return null;
  }
}

// An optional picture of the cut alone, references/<style>.jpg. The try-on
// works without one.
async function loadReference(style, directory = REFERENCES_DIR) {
  let bytes;
  try {
    bytes = await fs.readFile(path.join(directory, `${style}.jpg`));
  } catch (err) {
    if (err.code === 'ENOENT') return null;
    throw err;
  }
  return normalizeUpload(bytes, 'reference');
}

module.exports = { normalizeUpload, checkOutput, loadReference, MAX_SIDE };
