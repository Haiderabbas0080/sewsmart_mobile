'use strict';

// GET /api/health tells whether the API is up, and whether the data is kept in
// MongoDB or only in memory. Useful for a quick check from the browser, for the
// About box of the admin settings and, later, for the load balancer.

const { Router } = require('express');

const store = require('../../db/store');
const { version } = require('../../../package.json');

const router = Router();
const startedAt = new Date().toISOString();

router.get('/health', (req, res) => {
  res.json({
    status: 'ok',
    time: new Date().toISOString(),
    version,
    started_at: startedAt,
    database: store.persistent ? 'mongodb' : 'memory',
    database_name: store.databaseName,
  });
});

module.exports = router;
