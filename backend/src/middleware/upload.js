'use strict';

// File uploads with multer. Files are saved on the server's disk under
// UPLOAD_DIR and served at /uploads/<folder>/<file>. They can move to Amazon S3
// later without changing the routes that use this helper.
//
//   const upload = createUpload({ folder: 'portfolio' });
//   router.post('/tailors/:id/portfolio', requireRole('tailor'), upload.single('image'),
//     checkFiles, async (req, res) => {
//       const imageUrl = fileUrl(req, req.file);
//       ...
//     });
//
// Each file gets a random name. Only images are accepted, and PDF too when
// `allow: 'documents'` is set. checkFiles makes sure a file really is the type
// it claims to be.

const fs = require('node:fs');
const fsp = require('node:fs/promises');
const path = require('node:path');
const { randomUUID } = require('node:crypto');
const multer = require('multer');

const config = require('../config');
const { badRequest } = require('../common/errors');

const IMAGE_TYPES = {
  'image/jpeg': '.jpg',
  'image/png': '.png',
  'image/webp': '.webp',
};
const DOCUMENT_TYPES = { ...IMAGE_TYPES, 'application/pdf': '.pdf' };

// The first bytes of each file type.
const SIGNATURES = {
  'image/jpeg': (head) => head[0] === 0xff && head[1] === 0xd8 && head[2] === 0xff,
  'image/png': (head) => head.subarray(0, 8).equals(Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])),
  'image/webp': (head) => head.toString('latin1', 0, 4) === 'RIFF' && head.toString('latin1', 8, 12) === 'WEBP',
  'application/pdf': (head) => head.toString('latin1', 0, 5) === '%PDF-',
};

// Files of a `private: true` upload go to PRIVATE_UPLOAD_DIR, which has no
// public address. The module that takes them must send them itself.
function createUpload({ folder, allow = 'images', maxFiles = 10, private: isPrivate = false }) {
  if (!/^[a-z0-9-]+$/.test(folder)) throw new Error(`Upload folder "${folder}" must be lowercase letters, digits or dashes`);
  const types = allow === 'documents' ? DOCUMENT_TYPES : IMAGE_TYPES;
  const allowedText = allow === 'documents' ? 'a JPG, PNG, WebP or PDF file' : 'a JPG, PNG or WebP image';
  const directory = path.join(isPrivate ? config.privateUploadDir : config.uploadDir, folder);
  fs.mkdirSync(directory, { recursive: true });

  return multer({
    storage: multer.diskStorage({
      destination: directory,
      filename: (req, file, done) => done(null, `${randomUUID()}${types[file.mimetype]}`),
    }),
    limits: { fileSize: config.maxUploadMb * 1024 * 1024, files: maxFiles, fields: 50 },
    fileFilter: (req, file, done) => {
      if (types[file.mimetype]) return done(null, true);
      return done(badRequest(`${file.fieldname} must be ${allowedText}`));
    },
  });
}

// Every file multer saved on this request, as one list.
function uploadedFiles(req) {
  if (req.file) return [req.file];
  if (Array.isArray(req.files)) return req.files;
  if (req.files && typeof req.files === 'object') return Object.values(req.files).flat();
  return [];
}

async function readHead(filePath) {
  const handle = await fsp.open(filePath, 'r');
  try {
    const head = Buffer.alloc(16);
    await handle.read(head, 0, 16, 0);
    return head;
  } finally {
    await handle.close();
  }
}

// Middleware that runs after multer. Refuses a file whose content does not
// match its type, for example a text file sent as image/png.
async function checkFiles(req, res, next) {
  for (const file of uploadedFiles(req)) {
    const looksRight = SIGNATURES[file.mimetype];
    if (!looksRight || !looksRight(await readHead(file.path))) {
      throw badRequest(`${file.fieldname} is not a real ${path.extname(file.filename).slice(1).toUpperCase()} file`);
    }
  }
  next();
}

// Deletes the files saved on this request. The error handler calls it when a
// request fails, so a refused upload leaves nothing behind.
async function removeUploadedFiles(req) {
  await Promise.all(uploadedFiles(req).map((file) => fsp.rm(file.path, { force: true })));
}

// The address the apps reach this server at.
const baseUrl = (req) => config.publicBaseUrl || `${req.protocol}://${req.get('host')}`;

// The link the apps use to open an uploaded file.
function fileUrl(req, file) {
  const relative = path.relative(config.uploadDir, file.path).split(path.sep).join('/');
  return `${baseUrl(req)}/uploads/${relative}`;
}

// A stored link as the apps need it. The demo pictures are stored as a path on
// this server, such as /demo/portfolio/PF001.jpg, and get its address here.
const fileLink = (req, link) => (link && link.startsWith('/') ? `${baseUrl(req)}${link}` : link || '');

module.exports = { createUpload, checkFiles, fileUrl, fileLink, baseUrl, uploadedFiles, removeUploadedFiles };
