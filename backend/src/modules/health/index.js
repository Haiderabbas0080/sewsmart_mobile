'use strict';

// GET /api/health tells whether the API is up. Useful for a quick check from
// the browser and, later, for the load balancer.

const { Router } = require('express');

const router = Router();

router.get('/health', (req, res) => {
  res.json({ status: 'ok', time: new Date().toISOString() });
});

module.exports = router;
