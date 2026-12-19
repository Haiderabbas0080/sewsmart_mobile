'use strict';

// Replaces everything in the MongoDB database with the demo data.
//
//   npm run seed
//
// Every account, order and message added since is deleted. Uses MONGODB_URI
// from .env. Stop `npm run dev` first, because a running server keeps its own
// copy of the data and would not see the change until it restarts.

let config;
try {
  config = require('../src/config');
} catch (err) {
  console.error(err.message);
  process.exit(1);
}

const store = require('../src/db/store');
const { seed } = require('../src/db/seed');

async function main() {
  if (!config.mongodbUri) {
    console.error('MONGODB_URI is empty in .env, so there is no database to fill. The server loads the demo data into memory by itself.');
    process.exit(1);
  }
  await store.connect(config.mongodbUri);
  const counts = await seed({
    adminEmail: config.seed.adminEmail,
    adminPassword: config.seed.adminPassword,
    userPassword: config.seed.userPassword,
    bcryptRounds: config.bcryptRounds,
  });
  console.log(
    `MongoDB database "${store.databaseName}" now holds the demo data: ${counts.users} users, ${counts.orders} orders, ${counts.payments} payments, ${counts.reviews} reviews.`,
  );
  await store.close();
}

main().catch(async (err) => {
  console.error(err.message || err);
  await store.close().catch(() => {});
  process.exit(1);
});
