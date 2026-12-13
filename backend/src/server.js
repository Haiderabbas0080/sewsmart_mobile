'use strict';

// Starts the API: loads the demo data into the in-memory store, then listens.
// Run it with `npm run dev` (restarts on every change) or `npm start`.

let config;
try {
  config = require('./config');
} catch (err) {
  // A missing or wrong setting in .env. Show the message without a stack trace.
  console.error(err.message);
  process.exit(1);
}

const { createApp } = require('./app');
const { seed } = require('./db/seed');

async function main() {
  if (config.usesExampleJwtSecret) {
    console.warn('JWT_SECRET still has the example value from .env.example. Change it before you deploy.');
  }

  const counts = await seed({
    adminEmail: config.seed.adminEmail,
    adminPassword: config.seed.adminPassword,
    userPassword: config.seed.userPassword,
    bcryptRounds: config.bcryptRounds,
  });
  console.log(
    `Demo data loaded: ${counts.users} users, ${counts.orders} orders, ${counts.payments} payments, ${counts.reviews} reviews.`,
  );
  console.log('The data is kept in memory. Every restart loads the demo data again.');

  const app = createApp();
  const server = app.listen(config.port, () => {
    console.log(`SewSmart API is running at http://localhost:${config.port}/api`);
  });
  server.on('error', (err) => {
    if (err.code === 'EADDRINUSE') {
      console.error(`Port ${config.port} is already in use. Stop the other program or set another PORT in .env.`);
    } else {
      console.error(err);
    }
    process.exit(1);
  });
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
