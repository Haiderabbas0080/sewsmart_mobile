'use strict';

// Prints a sign-in token for a demo account, so you can try protected routes
// in Postman or curl before the login endpoints exist. For development only.
//
//   npm run token -- T001      token for the tailor T001
//   npm run token -- AD001     token for the admin
//
// Send it as the header `Authorization: Bearer <token>`. It works while the
// server uses the same JWT_SECRET from .env.

const { signToken } = require('../src/middleware/auth');
const users = require('../src/db/seed/users');

const id = (process.argv[2] || '').trim();

if (!id) {
  console.error('Give a demo account ID, for example: npm run token -- C001');
  process.exit(1);
}

if (id === 'AD001') {
  console.log(signToken({ id }, { admin: true }));
} else {
  const user = users.find((candidate) => candidate.id === id);
  if (!user) {
    console.error(`No demo account with ID ${id}. The IDs are in src/db/seed/users.js.`);
    process.exit(1);
  }
  console.log(signToken(user));
}
