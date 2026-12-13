'use strict';

// Mounts every module under /api. A module is a folder in src/modules with an
// index.js that exports an Express router. The router uses the full path after
// /api, as docs/API.md writes it:
//
//   // src/modules/orders/index.js
//   const router = require('express').Router();
//   router.get('/orders', requireAuth, listOrders);       // GET /api/orders
//   module.exports = router;
//
// A new module is picked up by itself, so nobody has to edit a shared file.

const fs = require('node:fs');
const path = require('node:path');

const MODULES_DIR = path.join(__dirname, 'modules');

function mountModules(app) {
  const names = fs
    .readdirSync(MODULES_DIR, { withFileTypes: true })
    .filter((entry) => entry.isDirectory())
    .map((entry) => entry.name)
    .sort();

  for (const name of names) {
    const entry = path.join(MODULES_DIR, name, 'index.js');
    if (!fs.existsSync(entry)) continue;
    const router = require(entry);
    if (typeof router !== 'function') {
      throw new Error(`src/modules/${name}/index.js must export an Express router`);
    }
    app.use('/api', router);
  }
  return names;
}

module.exports = { mountModules };
