# SewSmart backend

The REST API behind the SewSmart mobile app and admin panel, built with Node.js and Express. Every endpoint follows [docs/API.md](../docs/API.md).

MongoDB keeps the data. When the API starts it loads the data into memory and answers reads from there, and it writes every change to MongoDB before it answers the request, so nothing is lost on a restart. Without MongoDB the API still runs, with the demo data in memory only. Every module reads and writes through `src/db/store.js`, so no route talks to the database directly.

## Run it

You need Node.js 20.19 or newer (`node -v`) and MongoDB Community Server, which runs as a Windows service after it is installed. MongoDB Compass shows the data.

```bash
cd backend
npm install
```

Copy `.env.example` to `.env`:

| Terminal | Command |
| --- | --- |
| PowerShell | `Copy-Item .env.example .env` |
| Command Prompt | `copy .env.example .env` |
| macOS or Linux | `cp .env.example .env` |

Open `.env` and set `JWT_SECRET`, `SEED_ADMIN_PASSWORD` and `SEED_USER_PASSWORD`. Keep `MONGODB_URI=mongodb://127.0.0.1:27017/sewsmart`, or leave it empty to run without MongoDB. Never commit `.env`. Then start the API:

```bash
npm run dev
```

On the first start the database `sewsmart` is empty, so the API fills it with the demo data. Later starts load what is saved. Open http://localhost:5000/api/health. It answers `{"status":"ok",...}`.

Use `127.0.0.1` in `MONGODB_URI`, not `localhost`: Node tries the IPv6 address of `localhost` first, and MongoDB listens on IPv4 only by default.

| Command | What it does |
| --- | --- |
| `npm run dev` | Starts the API and restarts it when you save a file |
| `npm start` | Starts the API |
| `npm test` | Runs the tests. They keep their data in memory and never touch your database. |
| `npm run seed` | Replaces everything in MongoDB with the demo data, except what the try-on has spent. Stop `npm run dev` first. |
| `npm run tryon:test -- ...` | Checks one try-on preview, and makes it with `--live`, which costs money. See [docs/TRY_ON.md](../docs/TRY_ON.md) |
| `npm run token -- C001` | Prints a sign-in token for a demo account |

## Demo data

The shared demo data is in `src/db/seed`, one file per collection, and a module adds its own in `src/modules/<name>/seed.js`. Its IDs match the mobile app's mock data, so `C001` is Ayesha Khan and `T001` is Sana's Couture.

| Accounts | IDs | Password |
| --- | --- | --- |
| Admin | `AD001`, email from `SEED_ADMIN_EMAIL` | `SEED_ADMIN_PASSWORD` |
| Customers | `C001` to `C008` (`C004` is suspended) | `SEED_USER_PASSWORD` |
| Tailors | `T001` to `T008` (`T005`, `T007` and `T008` are not verified, `T006` is suspended) | `SEED_USER_PASSWORD` |

The emails are in `src/db/seed/users.js`. The orders, payments, reviews, disputes and the rest cover the last six months, so the admin charts have something to show.

## Sign-in tokens

Protected routes need the header `Authorization: Bearer <token>`. Once the auth module is in (`POST /api/auth/login`, docs/API.md 3.3), sign in with a demo email and `SEED_USER_PASSWORD`. Until then, or to skip the sign-in, print a token for any demo account and paste it into Postman:

```bash
npm run token -- T001
```

## Admin panel API

All 41 endpoints of issue #24 are built: the 36 admin endpoints of docs/API.md section 4 and the 5 mobile endpoints for sending verification documents, reporting a problem with an order and reporting content (3.22 and 3.23). The code is in `src/modules/admin`, `src/modules/verifications`, `src/modules/disputes` and `src/modules/content-reports`.

Sign in with the admin email and password from your `.env`, then send the token with every admin call. In PowerShell:

```powershell
$body = @{ email = 'admin@sewsmart.com'; password = 'your SEED_ADMIN_PASSWORD' } | ConvertTo-Json
$login = Invoke-RestMethod -Method Post -Uri http://localhost:5000/api/admin/auth/login -ContentType 'application/json' -Body $body
Invoke-RestMethod -Uri http://localhost:5000/api/admin/stats -Headers @{ Authorization = "Bearer $($login.token)" }
```

In Postman, call `POST /api/admin/auth/login` with that JSON body, copy `token`, and add it under Authorization as a Bearer Token.

## Modules

Each feature area is one folder in `src/modules` with its own tests, and arrives in its own pull request. The modules after the admin panel follow docs/API.md draft 5.

| Folder | Issue | Owner | What it does |
| --- | --- | --- | --- |
| `admin`, `verifications`, `disputes`, `content-reports` | #24 | Haider | Admin panel API, verification documents, disputes and content reports |
| `auth` | #15 | Memouna | OTP, register, login, logout, password reset, own profile |
| `tailors` | #16 | Aleeza | Tailor search, profiles, portfolio, price lists, categories |
| `orders` | #17 | Noman | Orders, coupons, saved measurements, addresses |
| `delivery` | #18 | Noman | Delivery request and delivery schedule. The tailor delivers. |
| `payments` | #19 | Memouna | Order payment, saved payment methods, earnings, payout accounts, withdrawals |
| `notifications`, `chat`, `reviews` | #20 | Memouna | Notifications, order chat, reviews |
| `ai` | #21 | Aleeza | Searches, trending searches, recommendations, wishlist |
| `streams` | #23 | Aleeza | Live streams, live chat, likes and gifts |
| `try-on` | #22 | | Virtual try-on with a hosted image model. Off by default, see [docs/TRY_ON.md](../docs/TRY_ON.md) |

Some modules read data that another module creates, so they go in this order. `auth`, `tailors`, `ai` and `notifications`, `chat` and `reviews` can go in any time. `orders` needs `tailors`, because an order is priced from the tailor's price list. `delivery` and `payments` need `orders`. `streams` needs `tailors` for pinned items and `payments` for gifts.

## Folder layout

```text
backend/
  src/
    server.js       connects to MongoDB, loads the data and starts the API
    app.js          builds the Express app
    config.js       settings from .env
    routes.js       mounts every module under /api
    common/         errors, IDs, dates, input checks, notifications
    middleware/     sign-in checks, file uploads, error responses
    db/store.js     the store: data in memory, saved in MongoDB
    db/seed/        demo data, one file per collection
    modules/        one folder per feature area: index.js with the routes, seed.js with demo data
  tests/            npm test runs every *.test.js file here
  scripts/          developer tools
```

## Add your module

Make a folder in `src/modules` with an `index.js` that exports an Express router. It is mounted under `/api` by itself, so you do not edit any shared file. Write each path as it appears in docs/API.md after `/api`. Demo data for the module's own collections goes in `seed.js` in the same folder, so your pull request touches only your folder and your test file.

```js
'use strict';

const { Router } = require('express');

const store = require('../../db/store');
const { nextId } = require('../../common/ids');
const { notFound, forbidden } = require('../../common/errors');
const { requireRole } = require('../../middleware/auth');
const validate = require('../../common/validate');

const router = Router();
const orders = store.collection('orders');

// GET /api/orders/:id
router.get('/orders/:id', requireRole('customer', 'tailor'), async (req, res) => {
  const order = await orders.findById(req.params.id);
  if (!order) throw notFound('Order not found');
  if (order.customer_id !== req.user.id && order.tailor_id !== req.user.id) {
    throw forbidden('This is not your order');
  }
  res.json(order);
});

module.exports = router;
```

| Need | Use |
| --- | --- |
| Read or save data | `store.collection('name')` with `find`, `findOne`, `findById`, `count`, `insert`, `updateById`, `deleteById`. Every call needs `await`. |
| A new ID | `nextId('order')` gives `ORD-1025`. Add a kind of your own with `defineIdKind` at the top of your module's `index.js`. |
| Demo data | `src/modules/<name>/seed.js` exports `async ({ store, at, usersById, ordersById }) => {}`. It runs after the shared demo data in `src/db/seed`, before every test, when the database is empty and on `npm run seed`. `at(5)` is the date five days ago. Write the IDs out. Data added by a new module's seed reaches an existing database only with `npm run seed`. |
| Only signed-in users | `requireAuth`, `requireRole('tailor')` or `requireAdmin` from `middleware/auth.js`. The account is in `req.user`. |
| Refuse a request | `throw badRequest('...')`, `notFound`, `forbidden` or `conflict` from `common/errors.js`. The client gets `{ "message": "..." }`. |
| Check input | `validate.text`, `validate.oneOf`, `validate.integer`, `validate.number`, `validate.boolean`, `validate.email` and `validate.phone`. They throw 400 with a clear message, and `validate.phone` returns a mobile number as `0300-1234567`. |
| Tell a user something | `notify(userId, { title, body, type })` from `common/notify.js`. |
| Take a file | `createUpload`, `checkFiles` and `fileUrl` from `middleware/upload.js`. |

A few rules from docs/API.md that every module follows:

- JSON keys are snake_case, every object has a string `id`, and status values are the ones in section 2.
- Take the user from `req.user`, never from a query parameter such as `?customerId=` (decision 6).
- Lists are arrays, newest first.
- Add tests in `tests/<your-module>.test.js`. `tests/helpers.js` loads fresh demo data and makes tokens.

## File uploads

Uploaded files are saved in `backend/uploads` (git ignores it) and served at `/uploads/...`. Images can be JPG, PNG or WebP, and verification documents can also be PDF. The limit is `MAX_UPLOAD_MB` per file, 5 MB unless you change it. Anyone with a file's link can open it, and the random file names keep the links hard to guess. The files move to Amazon S3 later.

The try-on is different. The customer's photos are never saved. The finished previews, and the copies shared in a chat, are in `backend/private`, which git ignores. The API gives them only to the people they belong to.

## Still to come

- Amazon S3 for uploads.
- Socket.IO for live chat and notifications.
