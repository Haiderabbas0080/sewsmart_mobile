'use strict';

// Turns every error into `{ "message": "..." }` with a status code, as
// docs/API.md section 1 describes.

const multer = require('multer');

const config = require('../config');
const { HttpError } = require('../common/errors');
const { removeUploadedFiles } = require('./upload');

function notFoundHandler(req, res) {
  res.status(404).json({ message: `No route for ${req.method} ${req.path}` });
}

function describe(err) {
  if (err instanceof HttpError) return { status: err.status, message: err.message, code: err.code };
  if (err.type === 'entity.parse.failed') {
    return { status: 400, message: 'The request body is not valid JSON' };
  }
  if (err.type === 'entity.too.large') {
    return { status: 413, message: 'The request body is too large' };
  }
  if (err instanceof multer.MulterError) {
    const messages = {
      LIMIT_FILE_SIZE: `Each file must be ${config.maxUploadMb} MB or smaller`,
      LIMIT_FILE_COUNT: 'Too many files',
      LIMIT_UNEXPECTED_FILE: `Unexpected file field "${err.field}"`,
    };
    return { status: 400, message: messages[err.code] || err.message };
  }
  return null;
}

// Express knows this is the error handler because it takes four arguments.
// eslint-disable-next-line no-unused-vars
async function errorHandler(err, req, res, next) {
  await removeUploadedFiles(req).catch(() => {});
  const known = describe(err);
  if (known) {
    res.status(known.status).json({ message: known.message, code: known.code });
    return;
  }
  console.error(err);
  res.status(500).json({ message: 'Something went wrong on the server' });
}

module.exports = { notFoundHandler, errorHandler };
