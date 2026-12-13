'use strict';

// Errors that become an HTTP response. Throw one from any route handler and the
// error handler sends `{ "message": "..." }` with its status code, as
// docs/API.md section 1 describes. Express 5 passes thrown errors and rejected
// promises to the error handler, so handlers need no try/catch for this.

class HttpError extends Error {
  constructor(status, message) {
    super(message);
    this.name = 'HttpError';
    this.status = status;
  }
}

const badRequest = (message = 'The request is not valid') => new HttpError(400, message);
const unauthorized = (message = 'Sign in to continue') => new HttpError(401, message);
const forbidden = (message = 'You do not have access to this') => new HttpError(403, message);
const notFound = (message = 'Not found') => new HttpError(404, message);
const conflict = (message = 'This is not allowed right now') => new HttpError(409, message);

module.exports = { HttpError, badRequest, unauthorized, forbidden, notFound, conflict };
