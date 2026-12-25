'use strict';

// A stand-in for the image model, for development and tests. It costs nothing
// and sends nothing anywhere. It draws the fabric in a rough outline of the cut
// next to a small copy of the photo, under a banner that says it is not an AI
// picture, so nobody can take it for a real result. The same photos and cut
// always give the same picture.

const sharp = require('sharp');

const WIDTH = 768;
const HEIGHT = 1024;

const OUTLINES = {
  short_kurti: 'M300 250 L468 250 L640 520 L575 560 L490 420 L505 640 L263 640 L278 420 L193 560 L128 520 Z',
  long_kameez: 'M300 250 L468 250 L640 520 L575 560 L490 420 L515 880 L253 880 L278 420 L193 560 L128 520 Z',
  frock: 'M300 250 L468 250 L640 520 L575 560 L480 420 L470 500 L680 940 L88 940 L298 500 L288 420 L193 560 L128 520 Z',
  shalwar: 'M290 300 L478 300 Q590 520 500 880 L410 880 L384 560 L358 880 L268 880 Q178 520 290 300 Z',
  trousers: 'M290 300 L478 300 L490 880 L410 880 L384 480 L358 880 L278 880 Z',
  sharara_suit: 'M300 250 L468 250 L640 520 L575 560 L490 420 L500 560 L680 940 L400 940 L384 600 L368 940 L88 940 L268 560 L278 420 L193 560 L128 520 Z',
};

const svg = (inside) => Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" width="${WIDTH}" height="${HEIGHT}">${inside}</svg>`);

function createMockProvider({ delayMs = 0 } = {}) {
  return {
    name: 'mock',
    model: 'mock',
    isMock: true,
    async render({ style, person, fabric, signal }) {
      if (delayMs) await new Promise((resolve) => { setTimeout(resolve, delayMs); });
      signal?.throwIfAborted();

      const garment = await sharp(await sharp(fabric.bytes).resize(WIDTH, HEIGHT, { fit: 'cover' }).png().toBuffer())
        .composite([{ input: svg(`<path d="${OUTLINES[style]}" fill="#fff"/>`), blend: 'dest-in' }])
        .png()
        .toBuffer();
      const photo = await sharp(person.bytes).resize(168, 224, { fit: 'contain', background: '#ffffff' }).png().toBuffer();
      const marks = svg(`
        <path d="${OUTLINES[style]}" fill="none" stroke="#333" stroke-width="4"/>
        <rect width="${WIDTH}" height="96" fill="#B45309"/>
        <text x="50%" y="42" text-anchor="middle" font-family="sans-serif" font-size="32" font-weight="bold" fill="#fff">MOCK PREVIEW</text>
        <text x="50%" y="78" text-anchor="middle" font-family="sans-serif" font-size="24" fill="#fff">Not an AI picture</text>`);

      const bytes = await sharp({ create: { width: WIDTH, height: HEIGHT, channels: 3, background: '#e9e6ef' } })
        .composite([{ input: garment }, { input: photo, left: 24, top: 120 }, { input: marks }])
        .jpeg({ quality: 85 })
        .toBuffer();
      return { bytes, mimeType: 'image/jpeg', usage: null };
    },
  };
}

module.exports = { createMockProvider };
