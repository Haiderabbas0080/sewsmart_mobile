'use strict';

// Builds the Express app. server.js starts it, and the tests use it directly.

const express = require('express');
const cors = require('cors');
const morgan = require('morgan');

const config = require('./config');
const { mountModules } = require('./routes');
const { notFoundHandler, errorHandler } = require('./middleware/errors');

function corsOptions() {
  if (config.corsOrigin.trim() === '*') return { origin: true };
  return { origin: config.corsOrigin.split(',').map((origin) => origin.trim()).filter(Boolean) };
}

// `extraRouters` are mounted under /api after the modules. The tests use it to
// add routes that exist only for testing.
function createApp({ extraRouters = [] } = {}) {
  const app = express();
  app.disable('x-powered-by');

  if (config.env !== 'test') app.use(morgan('dev'));
  app.use(cors(corsOptions()));
  app.use(express.json({ limit: '1mb' }));
  app.use('/uploads', express.static(config.uploadDir, { index: false, dotfiles: 'deny' }));

  mountModules(app);
  for (const router of extraRouters) app.use('/api', router);

  app.use(notFoundHandler);
  app.use(errorHandler);
  return app;
}

module.exports = { createApp };
