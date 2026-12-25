'use strict';

// Starts the API. With MONGODB_URI set it connects to MongoDB, loads the data,
// and fills an empty database with the demo data once. Without it the demo
// data is loaded into memory on every start. Then it listens.
// Run it with `npm run dev` (restarts on every change) or `npm start`.

let config;
try {
  config = require('./config');
} catch (err) {
  // A missing or wrong setting in .env. Show the message without a stack trace.
  console.error(err.message);
  process.exit(1);
}

const store = require('./db/store');
const { createApp } = require('./app');
const { seed } = require('./db/seed');
const { upgradeData } = require('./db/upgrade');

function seedDemoData() {
  return seed({
    adminEmail: config.seed.adminEmail,
    adminPassword: config.seed.adminPassword,
    userPassword: config.seed.userPassword,
    bcryptRounds: config.bcryptRounds,
  });
}

function describe(counts) {
  return `${counts.users} users, ${counts.orders} orders, ${counts.payments} payments, ${counts.reviews} reviews`;
}

async function loadData() {
  if (!config.mongodbUri) {
    const counts = await seedDemoData();
    console.log(`Demo data loaded: ${describe(counts)}.`);
    console.log('The data is kept in memory. Every restart loads the demo data again. Set MONGODB_URI in .env to keep it.');
    return;
  }

  const loaded = await store.connect(config.mongodbUri);
  if (store.isEmpty()) {
    const counts = await seedDemoData();
    console.log(`MongoDB database "${store.databaseName}" was empty, so the demo data was saved in it: ${describe(counts)}.`);
  } else {
    console.log(`Loaded ${loaded} documents from MongoDB database "${store.databaseName}". Run npm run seed to start again from the demo data.`);
  }
}

async function main() {
  if (config.usesExampleJwtSecret) {
    console.warn('JWT_SECRET still has the example value from .env.example. Change it before you deploy.');
  }

  await loadData();
  const upgraded = await upgradeData();
  if (upgraded.orders) console.log(`Added the payment status to ${upgraded.orders} older orders.`);
  if (upgraded.pictures) console.log(`Added pictures to ${upgraded.pictures} demo portfolio samples.`);
  if (upgraded.documents) console.log(`Made the documents of ${upgraded.documents} verification requests private.`);

  const app = createApp();
  // Express 5 calls this with the error too when listening fails. The error
  // handler below reports it.
  const server = app.listen(config.port, (err) => {
    if (err) return;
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

  // Ctrl+C: finish the writes in progress, then close the database connection.
  process.once('SIGINT', () => {
    server.close();
    store.close().finally(() => process.exit(0));
  });
}

main().catch((err) => {
  console.error(err.message || err);
  process.exit(1);
});
