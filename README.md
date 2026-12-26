# SewSmart

SewSmart is an AI-powered tailoring marketplace that connects customers and tailors. Customers browse tailors, place and track orders, get AI design recommendations and preview garments with a virtual try-on. It is a university Final Year Project.

## Repository layout

| Path | What it is | Status |
| --- | --- | --- |
| `lib/` | Flutter mobile app for customers and tailors | Connected to the API |
| `sewsmart_admin/` | Flutter web admin panel | Connected to the API |
| `backend/` | Node.js + Express REST API | All modules built, data kept in MongoDB |
| `docs/API.md` | API contract between the apps and the backend | Admin panel and new mobile endpoints designed |
| `docs/RECOMMENDATIONS.md` | How the recommendation model works and how well it does | Trained model, tested on demo data |
| `docs/TESTER_ISSUES.md` | Every issue the testers reported, what changed and what is still open | Updated with each round of feedback |
| `docs/TRY_ON.md` | Setup, costs and demo of the virtual try-on | Tested with the mock image service, and with the real one on one photo and one fabric |

## Run the backend

Both apps get their data from the backend, so start it first. Copy `backend/.env.example` to `backend/.env` and fill it in, then:

```bash
cd backend
npm install
npm run dev
```

[backend/README.md](backend/README.md) explains MongoDB, the demo data, sign-in tokens and how to add a module.

## Run the mobile app

```bash
flutter pub get
flutter run
```

The app looks for the API at `http://localhost:5000/api`, or `http://10.0.2.2:5000/api` on the Android emulator. On a real phone, use the computer's address on the same Wi-Fi:

```bash
flutter run --dart-define=API_URL=http://192.168.1.5:5000/api
```

Demo accounts such as `ayesha@email.com` sign in with the `SEED_USER_PASSWORD` from `backend/.env`.

## Run the admin panel

```bash
cd sewsmart_admin
flutter pub get
flutter run -d chrome
```

Sign in with `admin@sewsmart.com` and the `SEED_ADMIN_PASSWORD` from `backend/.env`. `--dart-define=API_URL=...` works here too.

Every screen of the panel works against the API: the dashboard and reports with their change figures, customers, tailors, orders, payments with the Payouts tab where tailors' withdrawals are paid, coupons, verifications, disputes, content and settings. The top bar searches customers, tailors and orders, and its bell shows what waits for the admin. Exports download as CSV, and the report as a PDF. [sewsmart_admin/README.md](sewsmart_admin/README.md) has the details, including two-factor sign-in.

## Working on this project

All work goes through issues, short-lived branches and pull requests into `develop`. Read [CONTRIBUTING.md](CONTRIBUTING.md) before your first commit.

| Branch | Purpose |
| --- | --- |
| `main` | Stable, demo-ready |
| `develop` | Integration branch and repository default |
| `feature/*` | One branch per issue |
