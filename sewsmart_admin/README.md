# SewSmart Admin Panel

The Flutter web panel where the SewSmart team runs the marketplace. It gets all its data from the backend in `../backend` (endpoints in `docs/API.md` section 4).

## Run it

Start the backend first (see the main README), then:

```bash
cd sewsmart_admin
flutter pub get
flutter run -d chrome
```

Sign in with `admin@sewsmart.com` and the `SEED_ADMIN_PASSWORD` from `backend/.env`. Another API address: `flutter run -d chrome --dart-define=API_URL=http://192.168.1.5:5000/api`.

## What each part does

| Part | What the admin does there |
| --- | --- |
| Dashboard | Platform totals with this month's change, revenue chart, recent orders, top tailors, pending verifications |
| Customers, Tailors | Search, view, suspend and remove accounts. Export customers as CSV. The tailor View shows payouts and the latest orders |
| Orders | Filter by status and by date, see each order's timeline, cancel an order |
| Payments | Customers' payments, and the Payouts tab: send a tailor's withdrawal, then mark it paid or failed. Export as CSV |
| Coupons | Make discount codes for all tailors or one, with a smallest order and a last day. Turn them off or delete them |
| Verifications | Look at the CNIC and business documents, approve, reject or ask for more |
| Reports | Figures for today, this week, this month or any range, compared with the period before. Export as PDF |
| Disputes, Content | Resolve disputes, remove designs and reviews, handle content reports |
| Settings | Commission, categories, what the notification bell shows, session timeout, password, two-factor sign-in, server status |

The search icon in the top bar finds customers, tailors and orders. The bell lists what waits: withdrawals to pay, content reports, and the kinds switched on in Settings.

## Two-factor sign-in

Settings → Security → Two-Factor Authentication. Scan the QR code with Google Authenticator or a similar app and type the code it shows. From then on, sign-in asks for the current 6-digit code after the password. If the phone is lost, `npm run seed` in `backend` resets the demo data, admin included.

## Session timeout

The panel signs out after the Session Timeout set in Settings without a click, key press or scroll.
