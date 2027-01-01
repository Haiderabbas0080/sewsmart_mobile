# SewSmart API contract

Draft 5, 19 December 2026. Every endpoint now has its request and response details. The 21 mobile endpoints that the app named first are described in 3.3, 3.4 and 3.25 to 3.28, and one endpoint was added, `GET /api/orders/:id`. Draft 4, earlier the same day, removed the rider role and the AI design studio, so their 17 endpoints are gone and sections 3.10, 3.15 and 3.21 only say so. Draft 3, of 11 October 2026, added the endpoints behind the screens built that day (3.18 to 3.24).

This file is the agreement between the Flutter apps and the backend. Every endpoint below has a matching `// TODO: METHOD /path` comment above the service method that will call it. To change an endpoint, change this file and that comment in the same pull request.

## Contents

1. [Conventions](#1-conventions)
2. [Values](#2-values)
3. [Mobile app endpoints](#3-mobile-app-endpoints)
4. [Admin panel endpoints](#4-admin-panel-endpoints)
5. [Not designed yet](#5-not-designed-yet)
6. [Decisions to confirm](#6-decisions-to-confirm)

## 1. Conventions

| Topic | Rule |
| --- | --- |
| Base path | `/api`. Admin routes sit under `/api/admin`. |
| Format | JSON request and response bodies. An endpoint that takes a file uses `multipart/form-data` and says so. |
| Field names | snake_case, for example `created_at`, `is_verified`, `total_orders`. The mobile models already read these names. |
| IDs | Every object has a string `id`. Do not return MongoDB's `_id`. Orders, payments and disputes show their ID to people, so give them short readable IDs such as `ORD-1042`. |
| Dates | ISO 8601 in UTC, for example `2024-06-01T09:30:00.000Z`. |
| Money | Plain numbers in PKR. No currency symbol and no separators. |
| Values | Status, role and method values are lower camelCase and listed in section 2. The mobile app parses them with `values.byName`, which throws on any other spelling. |
| Lists | A JSON array, newest first unless the endpoint says otherwise. Filters are optional query parameters. Leave one out to get everything. |
| Authentication | `Authorization: Bearer <token>` on every route except login, register, OTP and forgot password. Admin routes need an admin token. |
| Success | `200` with the object or array, `201` when something is created, `204` with no body when there is nothing to return, such as delete and logout. An action such as approve, cancel or resolve returns the updated object. |
| Errors | The status code plus `{ "message": "..." }`. `400` invalid input, `401` missing or expired token or wrong credentials, `403` wrong role, `404` not found, `409` not allowed in the current state, `429` too many wrong attempts (the admin's two-factor codes, 4.2) or a try-on limit (3.11). Some errors also carry a `code` for the app to act on. |

## 2. Values

The API always sends and accepts the values in the middle column. The admin panel shows them as labels. Its mock data holds the labels today, so the conversion belongs in the admin models' `fromJson` when the screens are connected. The mobile screens also hold labels such as Bank Account and Cash on Delivery, and convert the same way.

| Field | API values | Admin panel label |
| --- | --- | --- |
| `role` | `customer`, `tailor` | Same word, capitalised |
| Account `status` | `active`, `suspended` | Same word, capitalised |
| Verification `status` | `pending`, `approved`, `rejected` | Same word, capitalised |
| Order `status` | `pending`, `accepted`, `rejected`, `inProgress`, `qualityCheck`, `readyForDelivery`, `delivered`, `completed`, `cancelled` | Four tabs, see the next table |
| Payment `status` | `pending`, `completed`, `failed`, `refunded` | `pending` is Processing, `completed` is Paid, `refunded` is Refunded. `failed` has no label yet. |
| Payment `method` | `jazzCash`, `easyPaisa`, `bank`, `card` | JazzCash, EasyPaisa, Bank, Card |
| Dispute `status` | `open`, `resolved` | Same word, capitalised |
| Dispute `resolution` | `refund`, `warning`, `dismiss` | Same word, capitalised |
| Design `status`, also a portfolio sample | `active`, `flagged` | Same word, capitalised |
| Review `status` | `published`, `flagged` | Same word, capitalised |
| Content report `status` | `pending`, `resolved` | Same word, capitalised |
| Content report `action` | `remove`, `warn`, `dismiss` | Remove Content, Issue Warning, Dismiss Report |
| Report `range` | `today`, `thisWeek`, `thisMonth`, `custom` | Today, This Week, This Month, Custom |
| Saved payment method `type` | `jazzCash`, `easyPaisa`, `bank`, `card`, `cashOnDelivery` | Not shown in the admin panel |
| Payout account `type` | `jazzCash`, `easyPaisa`, `bank` | JazzCash, EasyPaisa, Bank |
| Withdrawal `status` | `pending`, `paid`, `failed` | Same word, capitalised |
| Coupon `status` | `active`, `inactive`, `expired` | Same word, capitalised |
| Message `type` | `text`, `image`, `document` | Not shown in the admin panel |
| Stream `status` | `live`, `ended` | Not shown in the admin panel |
| Measurement `unit` | `cm`, `in` | Not shown in the admin panel |
| Delivery schedule `status` | `pending_reply`, `confirmed`, `rescheduled` | Not shown in the admin panel |
| Notification `type` | `order`, `payment`, `chat`, `delivery`, `new_order`, `message`, `verified`, `issue_resolved`, `account` | Not shown in the admin panel |

Notification types are the one exception to the camelCase rule. The two notification screens already compare these exact strings to pick an icon, and an unknown type gets a default icon. The customer screen expects `chat` for a new message and the tailor screen expects `message`. `account` is for news about the account itself: a rejected verification, a request for more documents and a warning after a content report. The screens have no icon for it yet and show the default one.

The admin Orders screen has four tabs for the nine order statuses. The grouping follows how the customer app already splits active and finished orders.

| Admin tab | Order statuses |
| --- | --- |
| Pending | `pending` |
| In Progress | `accepted`, `inProgress`, `qualityCheck`, `readyForDelivery` |
| Completed | `delivered`, `completed` |
| Cancelled | `rejected`, `cancelled` |

## 3. Mobile app endpoints

The mobile app needs 89 endpoints. The service files already named 21 of them as TODO comments. 46 more were added on 7 October 2026 for the features that had no endpoint at all, 16 on 11 October 2026 for the screens that were missing, and `GET /api/orders/:id` on 19 December 2026. On 25 December 2026 the try-on went from two endpoints to six (3.11) and shared previews got one (3.13). Each added one is a mock-backed method with its endpoint as a TODO comment. The screens built on 11 October 2026 call their methods. Most older screens still read mock data directly, and connecting them is part of the backend work.

A user keeps one ID across the app. The tailor `T001` in `/api/tailors/T001` is the user `T001`.

### 3.1 Endpoints the app already named

Their methods and paths are fixed by the app. Their details are in 3.3 (auth), 3.4 (tailors and the price list), 3.14 (notifications), 3.19 (reviews), 3.25 (orders), 3.26 (delivery), 3.27 (payment) and 3.28 (earnings).

#### Auth

Service: `lib/core/services/auth_service.dart`

| Endpoint | Service method | Purpose |
| --- | --- | --- |
| `POST /api/auth/login` | `login` | Sign in with email and password. Returns a token and the user. |
| `POST /api/auth/register` | `register` | Create a customer or tailor account. |
| `POST /api/auth/send-otp` | `sendOtp` | Email a 4-digit sign-up code to a new customer or tailor. |
| `POST /api/auth/verify-otp` | `verifyOtp` | Check the code. |
| `POST /api/auth/forgot-password` | `forgotPassword` | Email a password reset link. |
| `POST /api/auth/logout` | `logout` | End the session. |

#### Customer

Service: `lib/modules/customer/services/customer_service.dart`

| Endpoint | Service method | Purpose |
| --- | --- | --- |
| `GET /api/tailors?category=&city=&rating=&price=` | `getTailors` | Search and filter tailors. |
| `GET /api/tailors/:id` | `getTailorById` | One tailor's public profile. |
| `GET /api/orders?customerId=` | `getMyOrders` | The customer's orders. |
| `POST /api/orders` | `placeOrder` | Place an order. |
| `PUT /api/orders/:id/cancel` | `cancelOrder` | Cancel a pending order. |
| `GET /api/delivery-slots` | `getDeliverySlots` | The time slots to choose from. |
| `PUT /api/orders/:id/delivery-schedule` | `setDeliverySchedule` | Choose pickup and delivery dates and time slots. |
| `POST /api/payments` | `makePayment` | Pay for an order. |
| `POST /api/reviews` | `submitReview` | Rate a tailor. |
| `GET /api/notifications?userId=` | `getNotifications` | The user's notifications. |
| `GET /api/garments/pricing` | `getGarmentPricing` | Garment price list. |

#### Tailor

Service: `lib/modules/tailor/services/tailor_service.dart`

| Endpoint | Service method | Purpose |
| --- | --- | --- |
| `GET /api/orders?tailorId=&status=` | `getOrders` | The tailor's orders, optionally by status. |
| `PUT /api/orders/:id/accept` | `acceptOrder` | Accept a pending order. |
| `PUT /api/orders/:id/reject` | `rejectOrder` | Reject a pending order. |
| `PUT /api/orders/:id/status` | `updateOrderStatus` | Move an order to its next status. |
| `POST /api/orders/:id/delivery-request` | `sendDeliveryRequest` | Ask the customer to schedule delivery. |
| `GET /api/tailors/:id/earnings` | `getEarnings` | Earnings totals and monthly chart. |

### 3.2 Endpoints added by this contract

Three services are new and sit in `lib/core/services/` because more than one role uses them: `NotificationService`, `ChatService` and `PayoutService`.

| Endpoint | Service method | Screen that needs it |
| --- | --- | --- |
| `POST /api/auth/reset-password` | `AuthService.resetPassword` | Reset password |
| `GET /api/users/me` | `AuthService.getProfile` | Customer profile |
| `PUT /api/users/me` | `AuthService.updateProfile` | Customer profile |
| `PUT /api/tailors/:id` | `TailorService.updateProfile` | Tailor profile |
| `GET /api/tailors/:id/portfolio` | `TailorService.getPortfolio`, `CustomerService.getTailorPortfolio` | Tailor profile, tailor public profile |
| `POST /api/tailors/:id/portfolio` | `TailorService.addPortfolioSample` | Tailor profile |
| `DELETE /api/tailors/:id/portfolio/:itemId` | `TailorService.removePortfolioSample` | Tailor profile |
| `GET /api/tailors/:id/garments` | `TailorService.getGarments`, `CustomerService.getTailorGarments` | Tailor profile, place order, tailor public profile |
| `POST /api/tailors/:id/garments` | `TailorService.addGarment` | Tailor profile |
| `PUT /api/tailors/:id/garments/:garmentId` | `TailorService.updateGarment` | Tailor profile |
| `DELETE /api/tailors/:id/garments/:garmentId` | `TailorService.removeGarment` | Tailor profile |
| `GET /api/tailors/:id/reviews` | `CustomerService.getTailorReviews` | Tailor public profile |
| `GET /api/categories` | `CustomerService.getCategories` | Browse tailors |
| `POST /api/coupons/validate` | `CustomerService.validateCoupon` | Place order |
| `GET /api/measurements` | `CustomerService.getMeasurements` | Measure |
| `PUT /api/measurements` | `CustomerService.saveMeasurements` | Measure |
| `GET /api/payment-methods` | `CustomerService.getPaymentMethods` | Payment methods |
| `POST /api/payment-methods` | `CustomerService.addPaymentMethod` | Payment methods |
| `PUT /api/payment-methods/:id` | `CustomerService.updatePaymentMethod` | Payment methods |
| `PUT /api/payment-methods/:id/default` | `CustomerService.setDefaultPaymentMethod` | Payment methods |
| `DELETE /api/payment-methods/:id` | `CustomerService.removePaymentMethod` | Payment methods |
| `GET /api/wishlist` | `CustomerService.getWishlist` | Customer profile, saved designs, AI recommendations |
| `POST /api/wishlist` | `CustomerService.addToWishlist` | AI recommendations |
| `DELETE /api/wishlist/:designId` | `CustomerService.removeFromWishlist` | Saved designs |
| `GET /api/saved-tailors` | `CustomerService.getSavedTailors` | Customer profile, saved tailors, tailor public profile |
| `POST /api/saved-tailors` | `CustomerService.saveTailor` | Tailor public profile |
| `DELETE /api/saved-tailors/:id` | `CustomerService.unsaveTailor` | Tailor public profile, saved tailors |
| `POST /api/searches` | `CustomerService.recordSearch` | AI recommendations, browse tailors |
| `GET /api/searches` | `CustomerService.getMySearches` | AI recommendations |
| `GET /api/searches/trending` | `CustomerService.getTrendingSearches` | AI recommendations |
| `GET /api/ai/recommendations` | `CustomerService.getRecommendations` | AI recommendations |
| `GET /api/ai/try-on/options` | `TryOnService` | Virtual try-on |
| `POST /api/ai/try-on` | `TryOnService` | Virtual try-on |
| `GET /api/ai/try-on` | `TryOnService` | Virtual try-on |
| `GET /api/ai/try-on/:id` | `TryOnService` | Virtual try-on |
| `GET /api/ai/try-on/:id/image` | `TryOnService` | Virtual try-on |
| `DELETE /api/ai/try-on/:id` | `TryOnService` | Virtual try-on |
| `GET /api/payout-accounts` | `PayoutService.getPayoutAccounts` | Tailor payment |
| `POST /api/payout-accounts` | `PayoutService.addPayoutAccount` | Tailor payment |
| `PUT /api/payout-accounts/:id` | `PayoutService.updatePayoutAccount` | Tailor payment |
| `PUT /api/payout-accounts/:id/default` | `PayoutService.setDefaultPayoutAccount` | Tailor payment |
| `DELETE /api/payout-accounts/:id` | `PayoutService.removePayoutAccount` | Tailor payment |
| `GET /api/withdrawals` | `PayoutService.getWithdrawals` | Tailor payment |
| `POST /api/withdrawals` | `PayoutService.requestWithdrawal` | Tailor earnings, live stream |
| `GET /api/conversations` | `ChatService.getConversations` | Chat tab for customers and tailors |
| `GET /api/orders/:id/messages` | `ChatService.getMessages` | Chat |
| `POST /api/orders/:id/messages` | `ChatService.sendMessage`, `ChatService.sendFile`, `ChatService.sendPreview` | Chat |
| `GET /api/orders/:id/messages/:messageId/file` | `ApiClient.picture` | Chat |
| `PUT /api/orders/:id/messages/read` | `ChatService.markMessagesRead` | Chat |
| `PUT /api/notifications/:id/read` | `NotificationService.markRead` | Tailor notifications |
| `PUT /api/notifications/read-all` | `NotificationService.markAllRead` | Both notification screens |
| `POST /api/streams` | `TailorService.startStream` | Live stream |
| `GET /api/streams/:id` | `TailorService.getStream` | Live stream |
| `GET /api/streams/:id/messages` | `TailorService.getStreamMessages` | Live stream |
| `PUT /api/streams/:id/pin` | `TailorService.pinStreamItem` | Live stream |
| `PUT /api/streams/:id/end` | `TailorService.endStream` | Live stream |
| `POST /api/streams/:id/frame` | `TailorService.sendStreamFrame` | Live stream (camera) |
| `GET /api/streams/:id/frame` | `CustomerService.getStreamFrame` | Live stream viewer |

### 3.3 Account

Sign-up, sign-in and the user's own profile. Send-otp, verify-otp, register, login, forgot password and reset password need no token.

Phone numbers are accepted as `03001234567`, `0300-1234567`, `+92 300 1234567` or `923001234567`, and are always returned as `0300-1234567`.

**`POST /api/auth/send-otp`**

```json
{
  "phone": "0300-1234567",
  "email": "customer@example.com",
  "name": "Hina"
}
```

Emails a 4-digit code to a customer or tailor who is signing up. `phone` and `email` are required, `name` is optional. The code is emailed through Brevo when the server is set up for it (`BREVO_API_KEY` and `BREVO_SENDER_EMAIL` in `backend/.env`), and is also written to the server log so the team can test without email. The code belongs to this phone and email: sign-up must use the same email. The code expires after 10 minutes, and sending again replaces it. `400` when the phone or the email is missing or not valid. `409` when the email or the phone number already has an account, and no code is sent.

Returns `200` with where the code went:

```json
{ "sent": true, "channel": "email", "destination": "c***@example.com" }
```

`channel` is `"email"` when it was emailed, or `"log"` when the email could not be sent and the code is only in the server log. `destination` is the masked email.

**`POST /api/auth/verify-otp`**

```json
{
  "phone": "0300-1234567",
  "otp": "4821"
}
```

Returns `204` when the code is right, and `400` "The code is wrong or has expired" otherwise. After 5 wrong tries the code stops working. A confirmed phone stays confirmed for 30 minutes, enough to finish the register screen.

**`POST /api/auth/register`**

```json
{
  "role": "tailor",
  "name": "Sana Fatima",
  "email": "sana@couture.com",
  "phone": "0302-3456789",
  "password": "Secret@123",
  "city": "Lahore",
  "experience_years": 8,
  "specialties": ["Bridal", "Heavy Embroidery"]
}
```

`role` is `customer` or `tailor`, and `city` is required. The password needs at least 8 characters with an uppercase letter, a lowercase letter, a number and a special character. `experience_years` and `specialties` are for tailors and optional. `specialties` takes up to 10 names. Customers and tailors both confirm their email with the code first (send-otp, then verify-otp, within 30 minutes), or get `400` "Confirm your email with the code we sent first". The email must be the one the code went to. A customer's account is verified at once. A tailor's waits for the admin, and the tailor sends the verification documents afterwards (3.22). Returns `201` with the same body as login. `409` when the email or the phone number already has an account.

**`POST /api/auth/login`**

```json
{
  "email": "ayesha@email.com",
  "password": "secret1"
}
```

```json
{
  "token": "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...",
  "user": {
    "id": "C001",
    "name": "Ayesha Khan",
    "email": "ayesha@email.com",
    "phone": "0300-1234567",
    "role": "customer",
    "is_verified": true,
    "avatar": null,
    "city": "Lahore",
    "created_at": "2026-01-22T00:00:00.000Z"
  }
}
```

`401` "Wrong email or password" for an unknown email and for a wrong password alike. `403` for a suspended account. The app opens the home screen of `user.role`.

**`POST /api/auth/logout`**

No body. Returns `204`, and the token stops working.

**`POST /api/auth/forgot-password`**

```json
{
  "email": "ayesha@email.com"
}
```

Always returns `204`, so the screen does not show which emails have an account. When the email has one, a reset code of 8 letters and digits is sent. It works once and expires after 15 minutes. Until an email service is set up, the server writes the code to its log. The code is the `token` of reset password below, and capitals do not matter.

**`GET /api/users/me`**

Returns the signed-in user, the same object that login returns.

```json
{
  "id": "C001",
  "name": "Ayesha Khan",
  "email": "ayesha@email.com",
  "phone": "0300-1234567",
  "role": "customer",
  "is_verified": true,
  "avatar": null,
  "city": "Lahore",
  "created_at": "2025-01-15T00:00:00.000Z"
}
```

**`PUT /api/users/me`**

Send any of `name`, `phone` and `city`. Returns the updated user. `400` when `name` is empty and `409` when the phone number belongs to another account. The edit dialog has only name and phone today.

```json
{
  "name": "Ayesha Khan",
  "phone": "0300-1234567"
}
```

**`POST /api/users/me/avatar`**

A profile picture (JPG, PNG or WebP, up to 5 MB) as multipart form data with the file field `avatar`. Returns the updated user, with `avatar` now a link. `400` when no file is sent or it is not an image. **`DELETE /api/users/me/avatar`** removes it and returns the user with `avatar` null. Both customers and tailors can use these.

**`POST /api/auth/reset-password`**

```json
{
  "token": "token-from-the-reset-link",
  "new_password": "New-password1"
}
```

Returns `204`. `400` when the token is wrong or older than 15 minutes, or the password does not follow the rule of register above. The app does not open links yet, so the email must also show the token as a code. The customer types it on the Reset Password screen, which opens from Enter Reset Code after the email is sent. When the app can open links, the link passes the token to the same screen and the code box is hidden.

### 3.4 Tailor profile, portfolio and price list

Only the tailor who owns the profile may change it. Any other token gets `403`.

**`GET /api/tailors?category=&city=&rating=&price=&q=`**

The tailors customers can see: active and not deleted. Highest rated first, then the most finished orders. Every filter is optional. `category` is one of the categories in 3.17, and `All` means no filter. `city` matches the whole city name, without regard to capitals. `rating` is the lowest rating wanted and `price` the highest starting price wanted. `q` looks for the text in the name, city, category and specialties.

```json
[
  {
    "id": "T001",
    "name": "Sana's Couture",
    "category": "Bridal",
    "city": "Lahore",
    "bio": "Expert in bridal and formal wear with 8+ years of experience.",
    "avatar": "",
    "rating": 4.7,
    "review_count": 3,
    "price_from": 1700,
    "total_orders": 3,
    "specialties": ["Bridal", "Formal", "Heavy Embroidery"],
    "is_verified": true,
    "portfolio": [],
    "experience_years": 8
  }
]
```

`name` is the business name. `price_from` is the lowest price in the tailor's price list, and 0 when the list is empty. `total_orders` counts delivered and completed orders.

`q` and `category` match the start of a word, so `q=s` finds "Sana's Couture" but not "Mehak Boutique". `category` looks at the tailor's category and specialties, and Children and Kids count as the same.

**`GET /api/tailors/:id`**

One tailor, the same object. `404` for a tailor that customers cannot see.

**`GET /api/garments/pricing`**

The lowest price of each garment among the tailors customers can see, sorted by name. The `id` is made from the garment name. Each tailor's own list, `GET /api/tailors/:id/garments`, is the real one (decision 9).

```json
[
  {
    "id": "bridal-lehenga",
    "garment": "Bridal Lehenga",
    "price": 18500,
    "estimated_time": "10-14 days"
  }
]
```

**`PUT /api/tailors/:id`**

Send any of these fields. Returns the tailor object from `GET /api/tailors/:id`, which now also carries `experience_years`.

```json
{
  "name": "Sana's Couture",
  "phone": "0302-3456789",
  "city": "Lahore",
  "experience_years": 8,
  "bio": "Expert in bridal and formal wear with 8+ years of experience."
}
```

`name` is the business name. `phone` is stored on the user account.

**`GET /api/tailors/:id/portfolio`**

```json
[
  {
    "id": "PF001",
    "tailor_id": "T001",
    "title": "Royal Bridal Lehenga",
    "image_url": "https://example.com/uploads/portfolio/pf001.jpg",
    "status": "active",
    "created_at": "2026-05-01T00:00:00.000Z"
  }
]
```

These are the items the admin panel lists as designs. The `portfolio` field inside the tailor object stays a plain array of the `image_url` values, because `TailorModel` reads it that way.

**`POST /api/tailors/:id/portfolio`**

Multipart form data with `image` as the file and an optional `title`. Returns `201` with the new item.

**`DELETE /api/tailors/:id/portfolio/:itemId`**

Returns `204`.

**`GET /api/tailors/:id/garments`**

The tailor's own price list. Anyone signed in may read it.

```json
[
  {
    "id": "G001",
    "garment": "Shalwar Kameez",
    "price": 1800,
    "estimated_time": "3-4 days"
  }
]
```

**`POST /api/tailors/:id/garments`**

```json
{
  "garment": "Abaya",
  "price": 2800,
  "estimated_time": "4-5 days"
}
```

Returns `201` with the new item.

**`PUT /api/tailors/:id/garments/:garmentId`**

Send any of the three fields. Returns the updated item.

**`DELETE /api/tailors/:id/garments/:garmentId`**

Returns `204`.

**`GET /api/tailors/:id/reviews`**

The tailor's published reviews, newest first.

```json
[
  {
    "id": "REV001",
    "customer_id": "C001",
    "tailor_id": "T001",
    "customer_name": "Ayesha K.",
    "comment": "Amazing bridal work! Exactly as I imagined.",
    "rating": 5,
    "created_at": "2026-09-23T10:00:00.000Z"
  }
]
```

### 3.5 Coupons

**`POST /api/coupons/validate`**

```json
{
  "code": "EID20",
  "amount": 5000,
  "tailor_id": "T001"
}
```

Response `200`:

```json
{
  "code": "EID20",
  "valid": true,
  "discount_percent": 20,
  "discount_amount": 1000,
  "message": "20% discount applied!"
}
```

For customers. `tailor_id` is optional. `code` is not case-sensitive and comes back in capitals. A coupon can be limited to one tailor, need a smallest order amount and expire. A code that does not apply also returns `200`, with `valid` false, both discounts 0 and one of these messages: Invalid coupon code, This coupon has expired, This coupon is for another tailor, This coupon is for one tailor only, This coupon needs an order of at least Rs 2000.

When the order is placed, send the code as `coupon_code` in `POST /api/orders`. `placeOrder` has an optional `couponCode` parameter for it. The server works out the discount again and never trusts the amount the app sends. Nothing in the admin panel creates coupons, so they start as seed data: `EID20` (20%, orders from Rs 2000), `WELCOME10` (10%), `SANA15` (15%, Sana's Couture only) and `SUMMER25`, which has expired.

### 3.6 Saved measurements

One set per customer.

**`GET /api/measurements`**

```json
{
  "unit": "cm",
  "height": 165,
  "weight": 60,
  "chest": 36,
  "waist": 30,
  "hips": 38,
  "shoulder": 15,
  "arm_length": 24,
  "inseam": 28,
  "neck": 14,
  "wrist": 6,
  "updated_at": "2026-10-01T09:30:00.000Z"
}
```

`404` when the customer has saved nothing yet. `weight` is always in kilograms. The other nine values are in `unit`.

**`PUT /api/measurements`**

Send the same fields without `updated_at`. Every field is required, and each value is a number from 1 to 300. Creates the set the first time and replaces it afterwards. Returns the saved set.

These measurements are separate from an order. The place order screen still sends its own five values, in inches, as one string.

### 3.7 Saved payment methods

**`GET /api/payment-methods`**

```json
[
  {
    "id": "PM001",
    "type": "jazzCash",
    "detail": "0301-2345678",
    "account_name": "Ayesha Khan",
    "expiry": null,
    "is_default": true
  }
]
```

`expiry` is a card's expiry as `MM/YY`, or null. `detail` is the text the list shows: the wallet or bank account number, `•••• 1234` for a card, and an empty string for cash on delivery. For customers only.

**`POST /api/payment-methods`**

```json
{
  "type": "easyPaisa",
  "account_number": "0345-1112223",
  "account_name": "Ayesha Khan"
}
```

Returns `201` with the new item. The first method a customer saves becomes the default. `account_number` is the mobile number for `jazzCash` and `easyPaisa`, 8 to 24 digits for `bank` and 13 to 19 digits for `card`. A card may send `expiry` as `MM/YY`: `400` for another shape or a month outside 1 to 12, and `400` "This card has expired" for a past month (a card works until the end of its expiry month). Cash on delivery needs neither field. `409` when the same method is already saved. Never store a full card number or the CVV. Keep the last four digits only.

**`PUT /api/payment-methods/:id`**

```json
{
  "account_number": "4111111111111111",
  "account_name": "Ayesha Khan",
  "expiry": "08/29"
}
```

Changes a saved method. Every field is optional and checked as in POST. Returns the updated item. `400` "Send the details to change" for an empty body. `409` for cash on delivery, which has nothing to change, and when the change would repeat another saved method.

**`PUT /api/payment-methods/:id/default`**

No body. Returns the updated item. The previous default loses the flag.

**`DELETE /api/payment-methods/:id`**

Returns `204`. `409` when it is the default method and the customer has other methods.

### 3.8 Wishlist

The wishlist holds designs from the recommendation catalogue in 3.9. The Saved number on the customer profile counts these and the saved tailors.

**Saved tailors** (customers only)

- `GET /api/saved-tailors`: tailor objects as in 3.1, the latest saved first. Suspended and deleted tailors are left out.
- `POST /api/saved-tailors` with `{ "tailor_id": "T001" }`: `204`, also when it is saved already. `404` for an unknown tailor.
- `DELETE /api/saved-tailors/:id`: `204`, also when it was not saved.

**`GET /api/wishlist`**

An array of design objects, as in 3.9.

**`POST /api/wishlist`**

```json
{
  "design_id": "D001"
}
```

Returns `204`. Saving a design twice is not an error. `404` for a design that is not in the catalogue.

**`DELETE /api/wishlist/:designId`**

Returns `204`, also when the design was not saved.

### 3.9 Searches and AI recommendations

**`POST /api/searches`**

The app sends every search of three characters or more, from the recommendations search bar and from the browse tailors search bar.

```json
{
  "query": "bridal lehenga"
}
```

Returns `201`. `query` is 3 to 100 characters. The same search sent again by the same customer within 10 minutes is not counted twice. The server works out the category: the one with the most matching words, such as lehenga for Bridal or lawn for Casual, and General when no word matches.

```json
{
  "query": "bridal lehenga",
  "category": "Bridal",
  "created_at": "2026-10-07T04:50:00.000Z"
}
```

**`GET /api/searches`**

The signed-in customer's own searches, newest first, as an array of the object above.

**`GET /api/searches/trending?limit=10`**

The searches made by the most customers in the last seven days, highest count first. `count` is the number of different customers, so one customer searching the same words again does not raise it. Searches are counted together without regard to capitals, and each shows the spelling used most. The app saves a search only when it found tailors and is not a tailor's name. `limit` is 1 to 50 and defaults to 10.

```json
[
  { "query": "Bridal Lehenga", "count": 14 }
]
```

**`GET /api/ai/recommendations?query=&like=&limit=`**

With `query`, the designs that have every word typed (a word counts from its first letters; `qameez` and plurals are read as the usual spelling), or else the ones of the same kind of clothing, ordered by text similarity and then by the customer's taste. With `like` (a design id), the designs closest to that one, without it; `404` for an unknown id. With neither, every design, the ones the model scores highest for the customer first, then the most popular. `limit` is 1 to 100 and defaults to 6. `image_url` is the design's picture, `db/seed/pictures/designs/<id>.jpg` served at `/demo/designs/`, or null when there is none. The model is trained on the server from orders, saved designs and searches (TF-IDF and matrix factorization), without an outside AI service. See [RECOMMENDATIONS.md](RECOMMENDATIONS.md).

```json
[
  {
    "id": "D001",
    "name": "Heavy Bridal Lehenga",
    "category": "Bridal",
    "price_min": 4500,
    "price_max": 8000,
    "image_url": null
  }
]
```

`category` is Bridal, Formal, Eastern, Casual, Western or General. The screen picks a colour from it.

### 3.10 AI design studio

Removed on 19 December 2026. The team dropped the AI design studio, so `POST /api/ai/designs` and `POST /api/ai/designs/:id/send` are gone.

### 3.11 Virtual try-on

For customers. One preview shows the customer in one cut, sewn from the fabric in their photo. A customer can have three being made at a time. The Node API calls the image service, and the app never does. Setup, costs and the demo are in [TRY_ON.md](TRY_ON.md).

**`GET /api/ai/try-on/options`**

```json
{
  "available": true,
  "message": null,
  "is_mock": false,
  "styles": [
    { "id": "short_kurti", "label": "Short Kurti" },
    { "id": "long_kameez", "label": "Long Kameez" },
    { "id": "frock", "label": "Anarkali Frock" },
    { "id": "shalwar", "label": "Shalwar" },
    { "id": "trousers", "label": "Straight Trousers" },
    { "id": "sharara_suit", "label": "Sharara Suit" }
  ],
  "disclosure": { "version": "google-1", "text": "I am 18 or older and have permission to use these photos. ..." },
  "remaining_today": 9
}
```

`available` is false when previews are switched off or not set up, and `message` says why. `is_mock` is true when the server draws placeholders for development. The app must mark those as not AI pictures.

**`POST /api/ai/try-on`**

Multipart form data with the files `person` and `fabric`, and the fields `style`, `consent` (`true`) and `disclosure_version` from the options. The header `Idempotency-Key` holds 16 to 64 letters, digits, `-` or `_`, new for every preview. Sending the same request again with the same key returns the same preview and makes no second one.

Returns `202` at once while the preview is being made, or `200` when the key belongs to one that has ended.

```json
{
  "id": "TRY1001",
  "style": "long_kameez",
  "status": "queued",
  "source_id": "9f2c1a0b7d3e4f5a6b7c8d9e",
  "is_mock": false,
  "code": null,
  "message": null,
  "created_at": "2026-12-25T04:55:00.000Z",
  "expires_at": null
}
```

`source_id` is the same for previews made from the same two photos. `status` is one of these:

| Status | Meaning |
| --- | --- |
| `queued`, `generating` | Ask again in a few seconds |
| `ready` | The picture can be fetched until `expires_at` |
| `failed` | No preview was made. `code` and `message` say why |
| `uncertain` | The call broke off, so it may have been made and paid for. It is never repeated by itself |
| `cancelled`, `expired` | The picture is gone |

Errors carry a `code` beside the `message`:

| Status | `code` |
| --- | --- |
| `400` | `consent_required`, `consent_outdated`, `image_too_small`. A missing field or file has no code |
| `409` | `key_mismatch`: the key was used with other photos or another cut |
| `413` | `image_too_large` |
| `415` | `bad_image`: not a readable JPG, PNG or WebP photo |
| `429` | `too_many_active`, `daily_limit`, `project_limit` |
| `503` | `busy`, `disabled`, `not_configured`, `database_required` |

**`GET /api/ai/try-on`** returns the customer's previews of the last day, newest first. **`GET /api/ai/try-on/:id`** returns one.

**`GET /api/ai/try-on/:id/image`** returns the picture itself, to its owner only. It is not under `/uploads`. `410` with the code `expired` when it is gone.

**`DELETE /api/ai/try-on/:id`** cancels the preview and deletes its picture. Returns `204`. A preview that had already started still counts towards the limits.

Someone else's preview answers `404`. To share one, the app sends its `id` as a chat message (3.13) after the customer confirms.

### 3.12 Payout accounts and withdrawals

For tailors.

**`GET /api/payout-accounts`**

```json
[
  {
    "id": "PA001",
    "type": "bank",
    "account_number": "0123-4567890",
    "account_name": "Shahid Tailor",
    "bank_name": "HBL",
    "iban": null,
    "is_default": true
  }
]
```

**`POST /api/payout-accounts`**

```json
{
  "type": "bank",
  "account_number": "0123-4567890",
  "account_name": "Shahid Tailor",
  "bank_name": "HBL",
  "iban": "PK36HABB0000123456789012"
}
```

Returns `201` with the new account. `bank_name` is required for `bank` and `iban` is optional. An IBAN is a Pakistani one such as PK36HABB0000123456789012, and spaces are allowed. For `jazzCash` and `easyPaisa`, `account_number` is the mobile number. For `bank` it is 8 to 24 digits. The first account becomes the default. `409` when the same account is already saved.

**`PUT /api/payout-accounts/:id`**

```json
{
  "account_number": "0301-2345678",
  "account_name": "Sana Fatima"
}
```

Changes a saved account. The fields and checks are those of POST; a bank account also sends `bank_name`, and an empty `iban` removes it. The type stays as it is, and a `type` in the body is ignored. Returns the updated account. `409` when the change would repeat another saved account, `404` for another tailor's account.

**`PUT /api/payout-accounts/:id/default`**

No body. Returns the updated account.

**`DELETE /api/payout-accounts/:id`**

Returns `204`. `409` when it is the default account and the tailor has other accounts.

**`GET /api/withdrawals`**

The user's withdrawals, newest first. The payout history on the tailor payment screen shows the `paid` ones.

```json
[
  {
    "id": "WD004",
    "amount": 12400,
    "status": "paid",
    "requested_at": "2026-05-20T09:00:00.000Z",
    "paid_at": "2026-05-25T06:00:00.000Z",
    "failed_at": null,
    "failure_reason": null,
    "account": {
      "id": "PA001",
      "type": "bank",
      "account_number": "0123-4567890",
      "account_name": "Sana Fatima",
      "bank_name": "HBL",
      "iban": "PK36HABB0000123456789012",
      "is_default": true
    }
  }
]
```

`account` is the payout account the withdrawal is paid to, as it was when the tailor asked. `failed_at` and `failure_reason` are set when the admin could not send the money (4.12).

**`POST /api/withdrawals`**

```json
{
  "amount": 4200
}
```

`amount` is optional. The Withdraw button sends none, which means the whole available balance, `available` in 3.28. It is paid to the default payout account. Returns `201` with the withdrawal as `pending`. `400` when the amount is below Rs 500 or above the available balance. `409` when the user has no payout account.

The app says payouts are processed every Monday. The admin sends the money and marks the withdrawal `paid` in the Payouts tab of the admin panel, or `failed` when it could not be sent (4.12). A withdrawal stays `pending` until then. A `failed` one no longer counts against the balance, so the tailor can ask again. The tailor gets a `payment` notification either way (decision 21).

### 3.13 Chat

A customer and a tailor have one conversation, which holds the messages from before any order and those of all their orders. It opens with the ID of any of their orders or with the other user's ID, and both show the same messages. A message sent through an order keeps that `order_id`; the others have `order_id` null.

**`GET /api/conversations`**

One entry per person the signed-in user has an order or a message with, most recent activity first.

```json
[
  {
    "order_id": "ORD001",
    "garment_type": "Bridal Lehenga",
    "other_user_id": "T001",
    "other_user_name": "Sana's Couture",
    "last_message": "Perfect, thank you so much!",
    "last_message_at": "2026-10-07T03:05:00.000Z",
    "unread_count": 0
  }
]
```

`order_id` and `garment_type` are those of the latest order. An entry with no messages has an empty `last_message` and a null `last_message_at`, and is sorted by its latest order's date. `other_user_name` is the tailor's business name or the customer's name. Without an order, `order_id` and `garment_type` are both null, and the app opens the chat by the other user's ID.

**`GET /api/orders/:id/messages`**

The whole conversation of the order's customer and tailor, oldest first.

```json
[
  {
    "id": "MSG001",
    "order_id": "ORD-1001",
    "sender_id": "C001",
    "receiver_id": "T001",
    "text": "Hello! I wanted to check on my order ORD-1001.",
    "type": "text",
    "file_url": null,
    "is_read": true,
    "created_at": "2026-10-07T02:20:00.000Z"
  }
]
```

**`POST /api/orders/:id/messages`**

```json
{
  "text": "When will it be ready?",
  "type": "text"
}
```

Returns `201` with the new message. `403` when the user is neither the order's customer nor its tailor, here and in the other two chat calls. `404` for an unknown order.

To send a picture or a PDF, use multipart form data with the file as `file` and an optional `text`. `type` then becomes `image` or `document`, and `file_url` is the file's link. It is null for text. `type` `image` or `document` without a file gets `400`.

The other side gets a notification: `chat` for a customer and `message` for a tailor (section 2), carrying this `order_id` so the app opens this chat when it is tapped.

To share a try-on preview, send `{ "try_on_id": "TRY1001", "text": "..." }` instead. The API copies the picture into the chat, and the message has the type `image`. `404` when the preview is not the sender's own, `410` when it has expired.

**`GET /api/orders/:id/messages/:messageId/file`**

The picture of a shared preview. Its message has this address as `file_url`. It needs the sign-in token, and only the customer and the tailor of the order can open it (`403` for anyone else). Other chat files keep their public `/uploads/...` link.

**`PUT /api/orders/:id/messages/read`**

No body. Marks every message from the other side to the signed-in user as read, with the notifications about those messages. Returns `204`.

**By the other user's ID**

`GET /api/chats/:otherId/messages`, `POST /api/chats/:otherId/messages`, and `PUT /api/chats/:otherId/messages/read` work like the calls above, for the same conversation. `:otherId` is the tailor (for a customer) or the customer (for a tailor); the two must be one customer and one tailor, or the call gets `404`. Messages sent here have `order_id` null. The notification carries `chat_with` (the sender's ID) instead of `order_id`, so the app opens the chat by user ID. This `POST` does not take a `try_on_id`, as a try-on preview belongs to an order.

### 3.14 Notifications

**`GET /api/notifications?userId=`**

The signed-in user's notifications, newest first. `NotificationService.getNotifications` calls it without `userId`. Any `userId` other than the user's own gets `403`. The tailor notification screen needs it too, because it builds its list locally today.

```json
[
  {
    "id": "N001",
    "title": "Order Update",
    "body": "Your bridal lehenga is In Progress!",
    "type": "order",
    "order_id": "ORD-1001",
    "chat_with": null,
    "is_read": false,
    "created_at": "2026-10-07T04:40:00.000Z"
  }
]
```

`order_id` is set for notifications about an order (order updates, payments, delivery, an order's chat message); tapping one opens that order (its chat for a chat notification, its tracking otherwise). `chat_with` is set for a direct chat message (the other user's ID); tapping it opens that direct chat. Account notifications (verification, withdrawal) have both null.

**`PUT /api/notifications/:id/read`**

No body. Returns `204`. `404` for another user's notification.

**`PUT /api/notifications/read-all`**

No body. Returns `204`.

### 3.15 Rider

Removed on 19 December 2026 with the rider role, together with every other rider endpoint.

### 3.16 Live stream

These endpoints cover the tailor's side. The customer's side is in 3.24. Every stream object also carries `tailor_name`, the business name, so the customer app can list streams without loading each tailor.

**`POST /api/streams`**

```json
{
  "title": "Bridal Lehenga Live Stitching Session",
  "category": "Bridal Work",
  "gifts_enabled": true
}
```

`gifts_enabled` is optional and true when left out. Returns `201` with the stream. `409` when the tailor is already live.

```json
{
  "id": "LIVE1001",
  "tailor_id": "T001",
  "title": "Bridal Lehenga Live Stitching Session",
  "category": "Bridal Work",
  "status": "live",
  "gifts_enabled": true,
  "viewers": 0,
  "peak_viewers": 0,
  "likes": 0,
  "earnings": 0,
  "duration_seconds": 0,
  "pinned_garments": [],
  "pinned_garment_id": null,
  "pinned_garment": null,
  "started_at": "2026-10-07T18:00:00.000Z",
  "ended_at": null,
  "gifts": [],
  "recent_gifts": []
}
```

`tailor_name` is the business name. `gifts` lists the gifts received so far, one entry per gift type. `recent_gifts` holds the latest five gifts, oldest first, each with who sent it, for the pop-ups on the host's and the viewers' screens:

```json
{
  "id": "SG004",
  "viewer_name": "Fatima K.",
  "gift": "Rose",
  "amount": 50,
  "mine": false,
  "created_at": "2026-10-07T18:05:31.000Z"
}
```

`mine` is `true` for the caller's own gifts, so the app does not pop up their own gift a second time.

`category` is the text the tailor picks: Bridal Work, Stitching Tutorial, Design Showcase or Q&A Session.

**`GET /api/streams/:id`**

The same object with the current numbers, for anyone signed in. The app asks again every few seconds while the stream is live.

**`GET /api/streams/:id/messages`**

The latest 40 chat lines, oldest first.

```json
[
  {
    "id": "LM001",
    "viewer_name": "Fatima K.",
    "text": "Can you make this for me?",
    "mine": false,
    "created_at": "2026-10-07T18:02:10.000Z"
  }
]
```

`mine` is `true` for the lines the caller wrote, which the app shows as "You".

**`PUT /api/streams/:id/pin`**

```json
{
  "garment_ids": ["G002", "G001"]
}
```

Pins up to 5 items from the tailor's price list so viewers can order them, the first on top. The list replaces what was pinned, and `[]` unpins everything. Returns the updated stream, whose `pinned_garments` carry each item's `id`, `garment`, `price` and `estimated_time`, so the viewer's Order buttons need no other call. `400` for more than 5, `404` when an item is not in the tailor's list.

App versions from before several items could be pinned send `{ "garment_id": "G002" }`, which pins that item alone (`null` unpins), and read `pinned_garment_id` and `pinned_garment`, the item on top.

**`PUT /api/streams/:id/end`**

No body. Returns the stream with `status` `ended`, `ended_at`, the final numbers, and one `gifts` entry per gift type received. The viewers leave with it. `409` when it has already ended. Pin and end are for the stream's own tailor, and another tailor gets `403`.

A live stream that has sent no camera frame for six hours (from its start when it never sent one) is ended the same way the next time it is read, so a stream left open when the app closed does not stay in the live list.

```json
{
  "id": "LIVE1001",
  "tailor_id": "T001",
  "title": "Bridal Lehenga Live Stitching Session",
  "category": "Bridal Work",
  "status": "ended",
  "gifts_enabled": true,
  "viewers": 0,
  "peak_viewers": 212,
  "likes": 1840,
  "earnings": 700,
  "duration_seconds": 1260,
  "pinned_garment_id": "G002",
  "started_at": "2026-10-07T18:00:00.000Z",
  "gifts": [
    { "name": "Rose", "amount": 50, "count": 4 },
    { "name": "Crown", "amount": 500, "count": 1 }
  ]
}
```

`earnings` is the total of the gifts and is added to the tailor's earnings (3.28). The gift types are fixed in the app: Star Rs 10, Rose Rs 50, Diamond Rs 100 and Crown Rs 500.

**`POST /api/streams/:id/frame`**

The live picture is sent as camera snapshots, about one a second, instead of a full video stream. The host's app posts the latest frame here as multipart form-data under the field `frame` (a JPG, PNG or WebP, 5 MB max). Only the newest frame is kept: the previous one is deleted as this arrives. Returns `204`, no body. Only the stream's own tailor may send frames, and another tailor gets `403`; a frame to a stream that has ended gets `409`.

**`GET /api/streams/:id/frame`**

The latest frame for a viewer to show (3.24). Signed-in customers and tailors may read it.

```json
{
  "frame_url": "https://.../uploads/streams/9f3c....jpg",
  "frame_at": "2026-10-07T18:03:11.000Z"
}
```

`frame_url` and `frame_at` are `null` before the first frame and once the stream has ended. The viewer refreshes this every second or so, adding the `frame_at` value to the picture's URL so the newest frame is loaded rather than a cached one.

### 3.17 Garment categories

**`GET /api/categories`**

The list the admin manages in settings (4.11), for the category chips on the browse tailors screen. The screen adds its own All chip in front.

```json
["Bridal", "Eastern", "Western", "Casual", "Children"]
```

### 3.18 Endpoints added on 11 October 2026

These serve the screens built on 11 October 2026. Each one is a mock-backed method with its endpoint as a TODO comment, and the new screens call these methods. Two services are new in `lib/core/services/`: `SupportService` for disputes and content reports, and `VerificationService` for tailor documents.

| Endpoint | Service method | Screen that needs it |
| --- | --- | --- |
| `GET /api/addresses` | `CustomerService.getAddresses` | Addresses |
| `POST /api/addresses` | `CustomerService.addAddress` | Addresses |
| `PUT /api/addresses/:id` | `CustomerService.updateAddress` | Addresses |
| `PUT /api/addresses/:id/default` | `CustomerService.setDefaultAddress` | Addresses |
| `DELETE /api/addresses/:id` | `CustomerService.removeAddress` | Addresses |
| `GET /api/verifications/me` | `VerificationService.getMyVerification` | Verification, tailor dashboard |
| `POST /api/verifications` | `VerificationService.submitVerification` | Verification |
| `POST /api/disputes` | `SupportService.raiseDispute` | Report a problem, for customers and tailors |
| `GET /api/disputes` | `SupportService.getMyDisputes` | Order tracking, tailor order detail |
| `POST /api/content-reports` | `SupportService.reportContent` | Tailor profile, live stream viewer |
| `GET /api/streams?status=live` | `CustomerService.getLiveStreams` | Customer home, Live Now |
| `POST /api/streams/:id/join` | `CustomerService.joinStream` | Live stream viewer |
| `POST /api/streams/:id/leave` | `CustomerService.leaveStream` | Live stream viewer |
| `POST /api/streams/:id/messages` | `CustomerService.sendStreamMessage` | Live stream viewer |
| `POST /api/streams/:id/like` | `CustomerService.likeStream` | Live stream viewer |
| `POST /api/streams/:id/gifts` | `CustomerService.sendGift` | Live stream viewer |
| `GET /api/streams/:id/frame` | `CustomerService.getStreamFrame` | Live stream viewer |

One older endpoint changed: `POST /api/reviews` now takes the order (3.19). The viewer screen also reads `GET /api/streams/:id/messages`, through `CustomerService.getStreamMessages`.

### 3.19 Reviews

**`POST /api/reviews`**

```json
{
  "order_id": "ORD002",
  "tailor_id": "T002",
  "rating": 5,
  "comment": "Lovely fitting.\nPerfect fitting · On-time delivery"
}
```

`rating` is a whole number from 1 to 5. `comment` may be empty, and the tags the customer picked arrive as its last line. The customer comes from the token. The service also passes `customerId` and `customerName` for the mock, and the backend ignores both. Returns `201` with the review, and the tailor gets a notification. `403` when the order is not the customer's. `400` when `tailor_id` is sent and is not the order's tailor. `409` when the order is not `delivered` or `completed`, or already has a review. Recalculate the tailor's `rating` afterwards.

The review object, as `GET /api/tailors/:id/reviews` returns it, now carries `order_id`:

```json
{
  "id": "REV004",
  "order_id": "ORD002",
  "customer_id": "C001",
  "tailor_id": "T002",
  "customer_name": "Ayesha K.",
  "rating": 5,
  "comment": "Lovely fitting.",
  "created_at": "2026-10-11T09:30:00.000Z"
}
```

`customer_name` is the first name and an initial. `GET /api/tailors/:id/reviews` shows `published` reviews only, so a review the admin flagged is hidden. The order tracking screen finds the customer's own review of an order in that list by `order_id`, and shows Rate until there is one.

### 3.20 Addresses

**`GET /api/addresses`**

```json
[
  {
    "id": "ADR001",
    "label": "home",
    "street": "House 12, Street 5",
    "area": "Gulberg III",
    "city": "Lahore",
    "phone": "0300-1234567",
    "landmark": "Near Liberty Market",
    "is_default": true
  }
]
```

`label` is `home`, `work` or `other`. `landmark` may be `null`. The default comes first. Address IDs start with `ADR`, because `AD` is the admin's prefix.

**`POST /api/addresses`**

The fields above without `id` and `is_default`. Returns `201` with the new address. `400` when `street`, `area` or `city` is empty, or `phone` is not a mobile number. The first address becomes the default.

**`PUT /api/addresses/:id`**

The same body as `POST`. Returns the updated address. `is_default` does not change here.

**`PUT /api/addresses/:id/default`**

No body. Returns the updated address. The previous default loses the flag.

**`DELETE /api/addresses/:id`**

Returns `204`. `409` when it is the default address and the customer has other addresses.

### 3.21 Riders of a tailor

Removed on 19 December 2026 with the rider role. Tailors deliver their own orders.

### 3.22 Verification documents

Tailors send these, and the admin decides on the Verifications screen (4.5).

**`GET /api/verifications/me`**

The signed-in user's latest request. `404` when they have not sent one.

```json
{
  "id": "VR001",
  "status": "pending",
  "cnic_number": "35202-1234567-1",
  "documents": [
    { "type": "cnicFront", "url": "https://example.com/api/verifications/VR001/documents/cnicFront", "content_type": "image/jpeg" },
    { "type": "cnicBack", "url": "https://example.com/api/verifications/VR001/documents/cnicBack", "content_type": "image/jpeg" },
    { "type": "businessProof", "url": "https://example.com/api/verifications/VR001/documents/businessProof", "content_type": "application/pdf" }
  ],
  "submitted_at": "2026-10-11T09:00:00.000Z",
  "rejection_reason": null,
  "admin_message": null,
  "is_verified": false
}
```

`is_verified` is the account's badge, which is also `true` while an update waits or after one is rejected. `url` is empty for the demo requests, which have no files. `status` is `pending`, `approved` or `rejected`. `rejection_reason` is the reason the admin gave with `PUT /api/admin/verifications/:id/reject`. `admin_message` is the message sent with `POST /api/admin/verifications/:id/request-documents`, while the request stays `pending`. The screen offers Send Documents Again in both cases.

**`POST /api/verifications`**

Multipart form data: `cnic_number`, plus one file for each document type, named `cnicFront`, `cnicBack` and `businessProof`. Returns `201` with the new request as `pending`. A new request replaces an open one, and a document left out is taken from it. `400` when the CNIC is not 13 digits, a document is missing or another file field is sent.

A verified tailor can update the documents with the same call. `cnic_number` can be left out and cannot change (`400`), at least one file is needed, and the others are taken from the approved request. The tailor stays verified while the update is `pending`. When it is rejected, the approved documents stay on file.

**`GET /api/verifications/:id/documents/:type`**

One document's file. It needs the sign-in token, and only the tailor who sent it and the admin can open it (`404` for other tailors). The files are in `PRIVATE_UPLOAD_DIR`, never under the public `/uploads`. Files saved there by older versions are moved when the server starts.

### 3.23 Disputes and content reports

**`POST /api/disputes`**

```json
{
  "order_id": "ORD002",
  "reason": "Wrong measurements",
  "details": "The sleeves are two inches shorter than the measurements I gave."
}
```

The order's customer or its tailor sends it. `reason` is one of the choices on the screen. A customer picks from Wrong measurements, Poor stitching quality, Late delivery, Damaged or stained, Not as described, Payment or refund, and Other. A tailor picks from Customer not responding, Delivery refused, Wrong measurements given, Payment problem, Abusive behaviour, and Other. `details` has at least 20 characters. Returns `201`:

```json
{
  "id": "DIS-101",
  "order_id": "ORD002",
  "reason": "Wrong measurements",
  "details": "The sleeves are two inches shorter than the measurements I gave.",
  "status": "open",
  "resolution": null,
  "resolution_notes": null,
  "created_at": "2026-10-11T09:40:00.000Z"
}
```

`403` when the user is neither the order's customer nor its tailor. `409` when the order already has an open dispute.

**`GET /api/disputes`**

Disputes on the signed-in user's orders, whoever raised them, newest first, as an array of the object above. For a customer these are their own orders; for a tailor, the orders placed with them. The customer's order tracking screen and the tailor's order detail screen show the latest one for their order, open or resolved, in place of the "Report a problem" link.

**`POST /api/content-reports`**

```json
{
  "target_type": "review",
  "target_id": "REV002",
  "reason": "Fake or misleading",
  "details": ""
}
```

`target_type` is `review`, `design` or `profile`. `details` may be empty. Returns `201`. Reporting the same item twice is not an error. The person reported is not told who reported them.

### 3.24 Watching a live stream

The customer's side of 3.16. The live picture is the camera snapshots of `GET /api/streams/:id/frame` (3.16), refreshed about once a second — a lightweight stand-in for a full video stream (decision 12). Until the API sends live updates (section 5), the viewer screen moves the numbers and plays other viewers' chat by itself, as the tailor's live screen does.

**`GET /api/streams?status=live`**

The streams that are live now, most viewers first, as an array of the stream object in 3.16. `status` may also be `ended`, and is `live` when left out.

**`POST /api/streams/:id/join`**

No body. Counts the viewer and returns the stream. A viewer is counted once, however often they join, and `peak_viewers` keeps the highest count. A stream that has ended comes back with `status` `ended`, and the screen says so.

**`POST /api/streams/:id/leave`**

No body. Returns `204`. Sent when the viewer closes the screen.

**`POST /api/streams/:id/messages`**

```json
{
  "text": "Can you make this in blue?"
}
```

Returns `201` with the new chat line, in the shape of `GET /api/streams/:id/messages`. `viewer_name` comes from the token: the first name and an initial, such as Ayesha K. The stream's tailor may chat too, under the business name, and other tailors get `403`. `409` when the stream has ended.

**`POST /api/streams/:id/like`**

No body. Returns `204`. A viewer can like many times. `409` when the stream has ended.

**`POST /api/streams/:id/gifts`**

```json
{
  "gift": "Rose"
}
```

`gift` is Star, Rose, Diamond or Crown. The backend charges the viewer's default payment method (3.7) and adds the amount to the stream's `earnings`. Returns `204`. `409` when gifts are off, the stream has ended, or the customer's default method is missing or is cash on delivery.

A pinned item's Order button opens the place order screen with that garment selected.

### 3.25 Orders

The order endpoints of 3.1, and `GET /api/orders/:id`. An order moves through these statuses:

`pending` → `accepted` → `inProgress` → `qualityCheck` → `readyForDelivery` → `delivered` → `completed`

The tailor can also reject a `pending` order, the customer can cancel their own `pending` order, and the admin can cancel an open one (4.6). Who makes each step:

| Step | Who | Endpoint |
| --- | --- | --- |
| `pending` to `accepted` or `rejected` | Tailor | `PUT /api/orders/:id/accept`, `PUT /api/orders/:id/reject` |
| `pending` to `cancelled` | Customer | `PUT /api/orders/:id/cancel` |
| To `inProgress` or `qualityCheck` | Tailor | `PUT /api/orders/:id/status`. A step forward may skip `inProgress`. |
| To `readyForDelivery` | Tailor | `POST /api/orders/:id/delivery-request` (3.26) |
| `readyForDelivery` to `delivered` | Tailor | `PUT /api/orders/:id/status` |
| `delivered` to `completed` | Customer | `PUT /api/orders/:id/status`, which confirms receiving the order (decision 20) |

The order object:

```json
{
  "id": "ORD-1025",
  "customer_id": "C001",
  "tailor_id": "T001",
  "customer_name": "Ayesha Khan",
  "tailor_name": "Sana's Couture",
  "garment_type": "Shalwar Kameez",
  "status": "pending",
  "payment_status": "unpaid",
  "amount": 1530,
  "subtotal": 1800,
  "discount": 270,
  "coupon_code": "SANA15",
  "measurements": "C:36 W:30 H:38 L:42 S:15",
  "notes": "Short sleeves",
  "has_design_ref": false,
  "design_ref_url": null,
  "delivery_schedule": null,
  "created_at": "2026-12-19T09:30:00.000Z",
  "updated_at": "2026-12-19T09:30:00.000Z"
}
```

`payment_status` is `unpaid` until the order is paid (3.4), then `paid`, and `refunded` when a paid order is rejected or cancelled. `amount` is what the customer pays: `subtotal`, the tailor's price for the garment, less the `discount` of `coupon_code`. `design_ref_url` is the design picture, or null. `delivery_schedule` is null until the tailor sends a delivery request (3.26). `tailor_name` is the business name. `OrderModel.fromJson` reads the fields it knows and ignores the rest.

**`GET /api/orders?customerId=&tailorId=&status=`**

The signed-in user's orders, newest first: a customer gets their orders and a tailor theirs. The app sends the user's own ID, which is allowed, and any other ID in that place gets `403` (decision 6). The other ID narrows the list, for example a customer's orders with one tailor. `status` is one order status.

**`GET /api/orders/:id`**

One order, for its customer and its tailor. Anyone else gets `404`. Added on 19 December 2026 so a screen can load one order again, for example after a notification. No service method calls it yet.

**`POST /api/orders`**

```json
{
  "tailor_id": "T001",
  "garment_type": "Shalwar Kameez",
  "measurements": "C:36 W:30 H:38 L:42 S:15",
  "notes": "Short sleeves",
  "has_design_ref": false,
  "coupon_code": "SANA15"
}
```

For customers. Returns `201` with the order as `pending` and `unpaid`. The tailor gets a `new_order` notification, and the customer an `order` notification "Order placed" that asks them to pay. `garment_type` must be in the tailor's own price list, without regard to capitals, and the price comes from that list (decision 9). `notes`, `has_design_ref` and `coupon_code` are optional. The coupon is checked again as in 3.5, and a code that does not apply gets `400` with its message. An `amount` sent by the app is ignored. `400` for a garment the tailor does not make. `404` when the tailor is suspended, deleted or not a tailor.

To send a design picture, use multipart form data with the same fields and the picture as `designRef`, a JPG, PNG or WebP image. `has_design_ref` is then true.

**`PUT /api/orders/:id/accept`**

No body. For the order's tailor. Returns the order as `accepted`, and the customer gets an `order` notification. `409` when the order is not `pending`.

**`PUT /api/orders/:id/reject`**

```json
{
  "reason": "Fully booked this month."
}
```

For the order's tailor. `reason` is optional and is shown to the customer. Returns the order as `rejected`. A completed payment for the order is refunded in full (decision 19), and `payment_status` becomes `refunded`. `409` when the order is not `pending`.

**`PUT /api/orders/:id/cancel`**

No body. For the order's customer, while the tailor has not accepted it. Returns the order as `cancelled` with `cancelled_at`. A completed payment is refunded in full and `payment_status` becomes `refunded`. The tailor gets an `order` notification "Order cancelled", and when a payment was refunded the customer gets a `payment` notification "Refund on its way". `409` when the order is no longer `pending`.

**`PUT /api/orders/:id/status`**

```json
{
  "status": "inProgress"
}
```

Makes one of the steps in the table above. Returns the updated order, and the other side gets a notification: `order`, or `delivery` for `delivered`. Sending the status the order already has changes nothing. `400` for `accepted`, `rejected`, `readyForDelivery`, `pending` and `cancelled`, which have their own action. `403` when the step belongs to the other side. `409` when the order cannot move there from its current status, for example back to an earlier step, and for `delivered` while the order is not paid.

### 3.26 Delivery scheduling

The tailor delivers the order to the customer (decision 15). The schedule is kept on the order as `delivery_schedule`:

```json
{
  "status": "confirmed",
  "requested_at": "2026-12-18T09:30:00.000Z",
  "pickup_date": "2026-12-20",
  "delivery_date": "2026-12-21",
  "pickup_slot": "9:00 AM - 11:00 AM",
  "delivery_slot": "2:00 PM - 4:00 PM",
  "address": {
    "id": "ADR003",
    "label": "home",
    "street": "Flat 7, Block B",
    "area": "Clifton",
    "city": "Karachi",
    "phone": "0301-2345678",
    "landmark": "Opposite Dolmen Mall"
  },
  "updated_at": "2026-12-19T09:30:00.000Z"
}
```

`status` is `pending_reply` after the tailor's request, `confirmed` once the customer chooses, and `rescheduled` when the customer changes the choice. The dates, slots and address are null until the customer chooses. `DeliveryScheduleModel` uses the same status values.

**`POST /api/orders/:id/delivery-request`**

No body. For the order's tailor. Moves an `accepted`, `inProgress` or `qualityCheck` order to `readyForDelivery`, starts a `pending_reply` schedule and sends the customer a `delivery` notification. Returns the order. `409` from any other status.

**`PUT /api/orders/:id/delivery-schedule`**

```json
{
  "pickup_date": "2026-12-20",
  "delivery_date": "2026-12-21",
  "pickup_slot": "9:00 AM - 11:00 AM",
  "delivery_slot": "2:00 PM - 4:00 PM",
  "address_id": "ADR003"
}
```

For the order's customer while the order is `readyForDelivery`, so the time can change until the tailor marks the order delivered. Dates are calendar days in Pakistan time, from today up to 30 days ahead, and the delivery date cannot be before the pickup date. The slots are the five the order tracking screen offers: `9:00 AM - 11:00 AM`, `11:00 AM - 1:00 PM`, `2:00 PM - 4:00 PM`, `4:00 PM - 6:00 PM` and `6:00 PM - 8:00 PM`. `address_id` is optional and picks one of the customer's addresses (3.20). Without it the default address is used. Returns the order, and the tailor gets a `delivery` notification. `409` when the order is in another status or the customer has no address. `404` for an address that is not the customer's.

**`GET /api/delivery-slots`**

The five slots above, in the order the app shows them, for any signed-in customer or tailor.

```json
["9:00 AM - 11:00 AM", "11:00 AM - 1:00 PM", "2:00 PM - 4:00 PM", "4:00 PM - 6:00 PM", "6:00 PM - 8:00 PM"]
```

### 3.27 Order payment

**`POST /api/payments`**

```json
{
  "order_id": "ORD-1025",
  "method": "jazzCash"
}
```

For the order's customer, right after placing it. `method` is `jazzCash`, `easyPaisa`, `bank` or `card` (decision 8). There is no payment gateway yet, so the payment succeeds at once. The amount is the order's `amount`, and an `amount`, `customer_id` or `tailor_id` from the app is ignored. Returns `201`:

```json
{
  "id": "PAY-1025",
  "transaction_id": "TXN-8025",
  "order_id": "ORD-1025",
  "customer_id": "C001",
  "tailor_id": "T001",
  "amount": 1530,
  "method": "jazzCash",
  "status": "completed",
  "created_at": "2026-12-19T09:31:00.000Z"
}
```

`PaymentModel.fromJson` reads it. A payment left `pending` for the order is completed instead of adding a second one. Both sides get a `payment` notification. `409` when the order is already paid, `rejected` or `cancelled`. `404` for another customer's order.

### 3.28 Tailor earnings

**`GET /api/tailors/:id/earnings`**

The signed-in tailor's own figures (decision 6). Any other ID gets `403`.

```json
{
  "total": 33124,
  "this_month": 0,
  "pending": 25895,
  "withdrawn": 22200,
  "requested": 0,
  "available": 10924,
  "commission_rate": 8.5,
  "monthly": [
    { "month": "2026-07", "label": "Jul", "amount": 0, "orders": 0 },
    { "month": "2026-08", "label": "Aug", "amount": 0, "orders": 0 },
    { "month": "2026-09", "label": "Sep", "amount": 0, "orders": 0 },
    { "month": "2026-10", "label": "Oct", "amount": 1556, "orders": 1 },
    { "month": "2026-11", "label": "Nov", "amount": 31568, "orders": 2 },
    { "month": "2026-12", "label": "Dec", "amount": 0, "orders": 0 }
  ]
}
```

A tailor earns an order's payment less the platform commission (decision 2) once the order is `completed` (decision 20). Each payment keeps the commission rate of the day it was made. Live stream gifts count in full when they are sent (decision 22). `total` and `monthly` add up the earnings. `pending` is the tailor's share of paid orders that are still open. `withdrawn` is the total of paid withdrawals, `requested` the total still waiting for Monday, and `available` is `total` less both. `monthly` covers the last six months, oldest first, and `label` is the month name the chart shows. The mock map in `TailorService.getEarnings` uses `thisMonth`, so the service has to read `this_month`, and convert the amounts with `toDouble()` because whole numbers arrive as integers.

## 4. Admin panel endpoints

All 44 endpoints are called from `sewsmart_admin/lib/core/services/admin_service.dart`. Every route except login needs an admin token. The About box of the admin settings also reads `GET /api/health`, which needs no token:

```json
{
  "status": "ok",
  "time": "2026-12-20T10:00:00.000Z",
  "version": "0.1.0",
  "started_at": "2026-12-20T08:15:00.000Z",
  "database": "mongodb",
  "database_name": "sewsmart"
}
```

`database` is `mongodb` when the data is kept in MongoDB and `memory` when `MONGODB_URI` is empty, and `database_name` is then `null`.

### 4.1 Overview

| Endpoint | Service method | Used by |
| --- | --- | --- |
| `POST /api/admin/auth/login` | `login` | Login |
| `POST /api/admin/auth/logout` | `logout` | Sidebar |
| `PUT /api/admin/auth/password` | `changePassword` | Settings |
| `POST /api/admin/auth/2fa/setup` | `startTwoFactor` | Settings |
| `POST /api/admin/auth/2fa/enable` | `enableTwoFactor` | Settings |
| `POST /api/admin/auth/2fa/disable` | `disableTwoFactor` | Settings |
| `GET /api/admin/stats` | `getStats` | Dashboard |
| `GET /api/admin/revenue/monthly` | `getMonthlyRevenue` | Dashboard |
| `GET /api/admin/tailors/top` | `getTopTailors` | Dashboard |
| `GET /api/admin/users` | `getUsers` | Customers |
| `PUT /api/admin/users/:id/status` | `suspendUser` | Customers |
| `DELETE /api/admin/users/:id` | `deleteUser` | Customers |
| `GET /api/admin/tailors` | `getTailors` | Tailors |
| `PUT /api/admin/tailors/:id/status` | `suspendTailor` | Tailors |
| `DELETE /api/admin/tailors/:id` | `removeTailor` | Tailors |
| `GET /api/admin/verifications` | `getPendingVerifications`, `getAllVerifications` | Verifications, Tailors, Dashboard |
| `PUT /api/admin/verifications/:id/approve` | `approveVerification` | Verifications, Tailors, Dashboard |
| `PUT /api/admin/verifications/:id/reject` | `rejectVerification` | Verifications, Tailors, Dashboard |
| `POST /api/admin/verifications/:id/request-documents` | `requestMoreDocuments` | Verifications, Tailors |
| `GET /api/admin/orders` | `getAllOrders`, `getRecentOrders` | Orders, Dashboard |
| `PUT /api/admin/orders/:id/cancel` | `cancelOrder` | Orders |
| `GET /api/admin/payments` | `getAllPayments` | Payments |
| `GET /api/admin/payments/summary` | `getPaymentSummary` | Payments |
| `GET /api/admin/withdrawals` | `getWithdrawals` | Payments (Payouts tab), Tailors |
| `PUT /api/admin/withdrawals/:id/pay` | `payWithdrawal` | Payments (Payouts tab) |
| `PUT /api/admin/withdrawals/:id/fail` | `failWithdrawal` | Payments (Payouts tab) |
| `GET /api/admin/disputes` | `getDisputes` | Disputes |
| `PUT /api/admin/disputes/:id/resolve` | `resolveDispute` | Disputes |
| `GET /api/admin/reports` | `getReports` | Reports |
| `GET /api/admin/content/designs` | `getDesigns` | Content |
| `DELETE /api/admin/content/designs/:id` | `removeDesign` | Content |
| `GET /api/admin/content/reviews` | `getReviews` | Content |
| `DELETE /api/admin/content/reviews/:id` | `removeReview` | Content |
| `GET /api/admin/content/reports` | `getFlaggedContent` | Content |
| `PUT /api/admin/content/reports/:id/resolve` | `resolveFlaggedContent` | Content |
| `GET /api/admin/settings` | `getSettings` | Settings |
| `PUT /api/admin/settings` | `updateSettings` | Settings |
| `POST /api/admin/settings/categories` | `addCategory` | Settings |
| `DELETE /api/admin/settings/categories/:name` | `removeCategory` | Settings |
| `GET /api/admin/notifications` | `getNotifications` | Top bar (notification bell) |
| `GET /api/admin/coupons` | `getCoupons` | Coupons |
| `POST /api/admin/coupons` | `createCoupon` | Coupons |
| `PUT /api/admin/coupons/:code` | `setCouponActive` | Coupons |
| `DELETE /api/admin/coupons/:code` | `deleteCoupon` | Coupons |

### 4.2 Auth

There is no admin sign-up. Create the first admin with a seed script and store the password hashed. `admin` is not a role in the mobile app, so an admin must not be able to sign in through `/api/auth/login`.

**`POST /api/admin/auth/login`**

Request:

```json
{
  "email": "admin@sewsmart.com",
  "password": "your-password"
}
```

Response `200`:

```json
{
  "token": "eyJhbGciOiJIUzI1NiJ9.example",
  "admin": {
    "id": "ad001",
    "name": "Admin",
    "email": "admin@sewsmart.com"
  }
}
```

`401` when the email or password is wrong.

**Two-factor sign-in.** An admin can turn on a second step in Settings. Sign-in then also needs the six-digit code from an authenticator app such as Google Authenticator (TOTP, RFC 6238, a new code every 30 seconds). When the email and password are right but the request has no `code`, the answer is `200` with no token:

```json
{
  "two_factor_required": true
}
```

The login screen then asks for the code and sends the email, the password and `"code": "492039"` again. `401` when the code is wrong or has expired. The code of the step before and the step after are accepted too, for phone clocks that are a little off, and each code works once. After five wrong codes in a row, codes are refused with `429` for five minutes.

**`POST /api/admin/auth/2fa/setup`**

No body. Starts turning two-factor sign-in on for the signed-in admin. Response `200`:

```json
{
  "secret": "JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP",
  "otpauth_url": "otpauth://totp/SewSmart%20Admin%3Aadmin%40sewsmart.com?secret=JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP&issuer=SewSmart%20Admin&algorithm=SHA1&digits=6&period=30",
  "qr_code": "data:image/gif;base64,R0lGODdh..."
}
```

`qr_code` is the QR code of `otpauth_url` as an image to show; `secret` is for typing into the app by hand. Nothing changes until `2fa/enable` gets a right code made from this secret. `409` when two-factor sign-in is already on.

**`POST /api/admin/auth/2fa/enable`**

Request `{ "code": "492039" }`. Returns `200` with `{ "two_fa_enabled": true }`. `400` when the code is wrong, `409` when setup was not called first or it is already on.

**`POST /api/admin/auth/2fa/disable`**

Request `{ "password": "your-password" }`, because an open session alone must not turn it off. Returns `200` with `{ "two_fa_enabled": false }`. `400` when the password is wrong.

If the phone with the codes is lost, `npm run seed` in the backend resets the demo data, admin included.

**`POST /api/admin/auth/logout`**

No body. Returns `204`.

**`PUT /api/admin/auth/password`**

Request:

```json
{
  "current_password": "old-password",
  "new_password": "new-password"
}
```

Returns `204`. `400` when the current password is wrong or the new one is shorter than 8 characters. The app must compare the Confirm Password box itself. It is not sent.

### 4.3 Dashboard

**`GET /api/admin/stats`**

Response `200`:

```json
{
  "total_users": 1248,
  "total_orders": 3874,
  "total_revenue": 2845600,
  "active_orders": 142,
  "pending_verifications": 7,
  "registered_tailors": 312,
  "open_disputes": 4,
  "pending_withdrawals": 2,
  "pending_reports": 3,
  "this_month_revenue": 184200,
  "last_month_revenue": 162500,
  "average_tailor_rating": 4.6,
  "new_users": 54,
  "new_tailors": 6,
  "new_orders": 212,
  "orders_change": 8.2,
  "revenue_change": -3.5
}
```

| Field | Meaning |
| --- | --- |
| `total_users` | All customer and tailor accounts |
| `total_orders` | All orders ever placed |
| `total_revenue` | Sum of `completed` payments, before commission |
| `active_orders` | Orders that are `accepted`, `inProgress`, `qualityCheck` or `readyForDelivery` |
| `pending_verifications` | Verification requests with status `pending` |
| `registered_tailors` | Tailor accounts |
| `open_disputes` | Disputes with status `open` |
| `pending_withdrawals` | Withdrawals with status `pending`, waiting for the admin to pay them (4.12) |
| `pending_reports` | Content reports with status `pending` |
| `this_month_revenue`, `last_month_revenue` | `total_revenue` limited to the current and the previous calendar month |
| `average_tailor_rating` | Average rating across tailors that have at least one review, to one decimal |
| `new_users`, `new_tailors` | Accounts, and tailor accounts, that joined in the period |
| `new_orders` | Orders placed in the period |
| `orders_change`, `revenue_change` | `new_orders` and the period's `completed` payments against the same stretch of the period before, as a percentage with one decimal, such as `8.2` or `-3.5`. `null` when that stretch had none, so there is nothing to compare with. |

The period is the current calendar month here, and the report's range in 4.9. "The same stretch of the period before" matches only the part of the period that has passed: on 20 December, 1 to 20 December compares with 1 to 20 November until the same time of day, never with all of November. A calendar month compares with the month before it, and any other range with the same number of days right before it. The stat cards show these figures in their small badges, such as "+3 this month" next to Total Users and "+8.2%" next to the revenue.

**`GET /api/admin/revenue/monthly?months=6`**

`months` defaults to 6. The array is oldest first, because the chart draws it left to right. `month` is `YYYY-MM` and the app shows the short month name.

```json
[
  { "month": "2024-05", "revenue": 162500 },
  { "month": "2024-06", "revenue": 184200 }
]
```

**`GET /api/admin/tailors/top?limit=5`**

`limit` defaults to 5. Highest revenue first.

```json
[
  {
    "id": "ta001",
    "name": "Noor Stitching Studio",
    "city": "Lahore",
    "total_orders": 156,
    "rating": 4.8,
    "revenue": 284500,
    "completion_rate": 97.4
  }
]
```

`completion_rate` is a percentage: done orders out of the tailor's finished orders. Done means `delivered` or `completed`, the two statuses of the Completed tab, and finished means done, `cancelled` or `rejected`. Tailors without orders are left out of the list.

The Recent Orders card uses `GET /api/admin/orders?limit=5`, described in 4.6.

### 4.4 Customers and tailors

The two lists follow one pattern. Each has its own endpoint because the rows carry different fields.

**`GET /api/admin/users?role=&status=`**

`role` defaults to `customer`, which is the only value the Customers screen uses. `status` is `active` or `suspended`.

```json
[
  {
    "id": "cu001",
    "name": "Ayesha Malik",
    "email": "ayesha.malik@email.com",
    "phone": "+92-300-1234567",
    "city": "Lahore",
    "role": "customer",
    "status": "active",
    "created_at": "2024-01-15T00:00:00.000Z",
    "total_orders": 12,
    "total_spent": 45600
  }
]
```

`total_orders` and `total_spent` are calculated from the customer's orders and completed payments.

**`GET /api/admin/tailors?status=`**

```json
[
  {
    "id": "ta001",
    "name": "Noor Stitching Studio",
    "email": "noor.studio@email.com",
    "phone": "+92-300-9991234",
    "city": "Lahore",
    "category": "Bridal",
    "status": "active",
    "is_verified": true,
    "created_at": "2023-11-10T00:00:00.000Z",
    "total_orders": 156,
    "rating": 4.8,
    "revenue": 284500
  }
]
```

**`PUT /api/admin/users/:id/status`**, **`PUT /api/admin/tailors/:id/status`**

Request:

```json
{
  "status": "suspended"
}
```

Returns the updated object. The body carries the status you want, not a toggle, so a repeated request cannot undo itself. A suspended account cannot sign in.

**`DELETE /api/admin/users/:id`**, **`DELETE /api/admin/tailors/:id`**

Returns `204`. Keep the account's orders, payments and reviews. Mark the account as deleted instead of removing the document, so order history and revenue totals stay correct.

### 4.5 Verifications

A request is created by the mobile flows: when a tailor registers, and when a tailor sends documents with `POST /api/verifications` (3.22). The admin API only reads requests and decides them.

**`GET /api/admin/verifications?status=`**

`status` is `pending`, `approved` or `rejected`. The screens filter by role themselves.

```json
[
  {
    "id": "pv001",
    "name": "Modern Stitching Co.",
    "phone": "+92-301-2223334",
    "city": "Karachi",
    "role": "tailor",
    "submitted_at": "2024-06-01T00:00:00.000Z",
    "status": "pending",
    "documents_submitted": true
  }
]
```

`documents_submitted` is `true` when the business proof is on file. Each row also carries `user_id`, `cnic_number`, `documents` (as in 3.22; the panel loads the files with the admin's token), `is_update` (new documents of a verified tailor), `rejection_reason` and `admin_message`. Approve and reject return the updated row. All three actions answer `409` when the request is no longer `pending`.

**`PUT /api/admin/verifications/:id/approve`**

No body. Sets the request to `approved`, sets the account's `is_verified` to `true` and notifies the applicant.

**`PUT /api/admin/verifications/:id/reject`**

Request:

```json
{
  "reason": "CNIC photo is not readable"
}
```

Sets the request to `rejected` and notifies the applicant with the reason.

**`POST /api/admin/verifications/:id/request-documents`**

Request, where `message` is optional:

```json
{
  "message": "Please upload a clearer photo of your CNIC"
}
```

Returns `204`. The request stays `pending` and the applicant gets a notification.

### 4.6 Orders

**`GET /api/admin/orders?status=&limit=`**

`status` is one order status. The Orders screen loads every order once and filters its tabs and search box locally, so it sends no filter. The dashboard sends `limit=5`.

```json
[
  {
    "id": "ORD-002",
    "customer_id": "cu002",
    "customer_name": "Sara Ahmed",
    "tailor_id": "ta002",
    "tailor_name": "Karachi Fashion House",
    "garment_type": "Evening Gown",
    "amount": 8400,
    "status": "inProgress",
    "measurements": "Chest 36, Waist 30",
    "notes": null,
    "created_at": "2024-06-01T00:00:00.000Z",
    "updated_at": "2024-06-03T11:20:00.000Z",
    "accepted_at": "2024-06-01T08:00:00.000Z",
    "started_at": "2024-06-02T09:15:00.000Z",
    "checked_at": null,
    "ready_at": null,
    "delivered_at": null,
    "completed_at": null,
    "rejection_reason": null,
    "cancelled_by": null,
    "city": "Karachi"
  }
]
```

This is the mobile order object plus `city`, the customer's city, and the time of each step for the timeline of the order details dialog: accepted, started (`inProgress`), quality check, ready for delivery (the delivery request), delivered and completed. A step the order has not reached, or skipped, is `null`. A rejected or cancelled order says when in `updated_at`.

**`PUT /api/admin/orders/:id/cancel`**

No body. Sets the order to `cancelled`. A completed payment is refunded in full, `payment_status` becomes `refunded`, and the customer and the tailor are told (decision 4). `409` when the order is already `delivered`, `completed`, `rejected` or `cancelled`.

### 4.7 Payments

**`GET /api/admin/payments?method=&status=`**

```json
[
  {
    "id": "PAY-0421",
    "transaction_id": "TXN-8821",
    "order_id": "ORD-001",
    "customer_name": "Ayesha Malik",
    "tailor_name": "Noor Stitching Studio",
    "amount": 12500,
    "method": "jazzCash",
    "status": "completed",
    "created_at": "2024-05-28T00:00:00.000Z"
  }
]
```

This is the mobile payment object plus the two names. The admin table shows `transaction_id`.

**`GET /api/admin/payments/summary`**

```json
{
  "total_revenue": 18900,
  "this_month": 5670,
  "this_month_change": 12.4,
  "pending": 26400,
  "refunded": 7800
}
```

| Field | Meaning |
| --- | --- |
| `total_revenue` | Sum of `completed` payments |
| `this_month` | Sum of `completed` payments in the current calendar month |
| `this_month_change` | `this_month` against the same days of last month, as `revenue_change` in 4.3. `null` when there is nothing to compare with. |
| `pending` | Sum of `pending` payments |
| `refunded` | Sum of `refunded` payments |

### 4.8 Disputes

**`GET /api/admin/disputes?status=`**

`status` is `open` or `resolved`.

```json
[
  {
    "id": "DIS-002",
    "order_id": "ORD-004",
    "customer_name": "Nadia Hussain",
    "tailor_name": "Islamabad Couture",
    "issue": "Garment measurements not matching specifications",
    "amount": 4600,
    "created_at": "2024-05-22T00:00:00.000Z",
    "status": "resolved",
    "resolution": "refund",
    "resolution_notes": "Partial refund of Rs. 1200 issued"
  }
]
```

`resolution` and `resolution_notes` are `null` while the dispute is open. Disputes come from `POST /api/disputes` (3.23). `issue` joins the `reason` and `details` the user sent, and `amount` is the order amount.

**`PUT /api/admin/disputes/:id/resolve`**

Request:

```json
{
  "resolution": "refund",
  "notes": "Full refund issued and tailor warned"
}
```

Sets the dispute to `resolved` and stores both values. `409` when it is already resolved.

### 4.9 Reports

**`GET /api/admin/reports?range=thisMonth`**

`range` is `today`, `thisWeek`, `thisMonth` or `custom`. A `custom` range also needs `from` and `to` as `YYYY-MM-DD`.

| Field | Content |
| --- | --- |
| `range` | The range that was applied |
| `stats` | The object from `GET /api/admin/stats` |
| `monthly_revenue` | The array from `GET /api/admin/revenue/monthly`, always the last six months |
| `revenue_by_category` | Array of `{ "category": "Bridal", "amount": 742000 }`, largest first, grouped by the tailor's main category. The app picks the chart colours. |
| `top_tailors` | The array from `GET /api/admin/tailors/top` |
| `order_status_distribution` | Order count for each of the nine statuses, zeros included, for example `{ "pending": 287, "accepted": 12, "rejected": 31, "inProgress": 142, "qualityCheck": 18, "readyForDelivery": 9, "delivered": 40, "completed": 2801, "cancelled": 573 }`. The app groups them into its four tabs as in section 2. |

The range applies to `total_orders` and `total_revenue` inside `stats`, to its period figures (`new_users` to `revenue_change`, 4.3), and to `revenue_by_category`, `top_tailors` and `order_status_distribution`. Every other number is a current total. The response also has `from` and `to`, the start of the range and the end that is not included, as ISO dates. Today, this week (from Monday) and this month cover the whole day, week or month in Pakistan time. `range` defaults to `thisMonth`.

### 4.10 Content moderation

Designs are the portfolio samples that tailors upload.

**`GET /api/admin/content/designs`**

```json
[
  {
    "id": "d005",
    "creator_name": "Raza Tailoring Works",
    "title": "Men's Casual Wear",
    "type": "design",
    "status": "flagged",
    "created_at": "2024-05-25T00:00:00.000Z"
  }
]
```

**`DELETE /api/admin/content/designs/:id`**

Returns `204`.

**`GET /api/admin/content/reviews`**

```json
[
  {
    "id": "r002",
    "customer_name": "Sara Ahmed",
    "tailor_name": "Karachi Fashion House",
    "rating": 2,
    "comment": "Very disappointed with the quality and late delivery.",
    "created_at": "2024-06-02T00:00:00.000Z",
    "status": "published"
  }
]
```

`rating` is a number from 1 to 5.

**`DELETE /api/admin/content/reviews/:id`**

Returns `204`. Recalculate the tailor's average rating afterwards.

**`GET /api/admin/content/reports?status=`**

`status` is `pending` or `resolved`.

```json
[
  {
    "id": "f001",
    "reporter_name": "Amna Butt",
    "reported_item": "Design by Raza Works",
    "target_type": "design",
    "target_id": "d005",
    "reason": "Inappropriate image content",
    "created_at": "2024-06-01T00:00:00.000Z",
    "status": "pending"
  }
]
```

`reported_item` is the text the admin reads. `target_type` is `design`, `review` or `profile`, and with `target_id` it tells the backend what the report points at. Reports come from `POST /api/content-reports` (3.23), and the backend fills in `reporter_name` and `reported_item`.

**`PUT /api/admin/content/reports/:id/resolve`**

Request:

```json
{
  "action": "remove"
}
```

Sets the report to `resolved` and returns it. `remove` deletes the reported design or review and resolves the other reports on it, `warn` notifies its owner, and `dismiss` closes the report with no other effect. `remove` on a profile answers `400` (decision 7). `409` when the report is already resolved.

A design or review that gets a report is marked `flagged`. After `warn` or `dismiss` it goes back to `active` or `published` once no other report on it is pending. Deleting a design or review with the two delete endpoints above also resolves its reports.

### 4.11 Settings

**`GET /api/admin/settings`**

```json
{
  "commission_rate": 8.5,
  "categories": ["Bridal", "Eastern", "Western", "Casual", "Children"],
  "notify_new_order": true,
  "notify_order_complete": true,
  "notify_new_verification": true,
  "notify_dispute": true,
  "notify_payment": false,
  "notify_marketing": false,
  "two_fa_enabled": false,
  "session_timeout": 30
}
```

| Field | Meaning |
| --- | --- |
| `commission_rate` | Percentage the platform keeps from each transaction, from 2 to 20 in steps of 0.5 |
| `categories` | Garment categories. Change them with the two category endpoints. |
| `notify_*` | Which kinds the notification bell shows (4.13): new orders, completed orders, verification requests, disputes, payments received and, for `notify_marketing`, tailors who are live |
| `two_fa_enabled` | Whether the signed-in admin has two-factor sign-in on. It belongs to the admin's account and changes only through `/api/admin/auth/2fa` (4.2). |
| `session_timeout` | Minutes of inactivity before the admin is signed out: 15, 30, 60 or 120 |

**`PUT /api/admin/settings`**

Send any of the fields above except `categories`. Fields that are left out keep their value. `two_fa_enabled` is accepted but does not change anything. Returns the full settings object. The panel signs the admin out after `session_timeout` minutes without a click, key press or scroll.

**`POST /api/admin/settings/categories`**

Request:

```json
{
  "name": "Formal"
}
```

Returns `201` with the updated list of category names. `400` when the name is empty and `409` when it already exists.

**`DELETE /api/admin/settings/categories/:name`**

URL-encode the name. Returns `204`. Tailors that already use the category keep it.

### 4.12 Payouts

Tailors ask for withdrawals in the app (3.12). The admin sends the money by JazzCash, EasyPaisa or bank transfer, outside SewSmart, and then marks the withdrawal here.

**`GET /api/admin/withdrawals?status=`**

`status` is `pending`, `paid` or `failed`. Newest request first.

```json
[
  {
    "id": "WD003",
    "tailor_id": "T001",
    "tailor_name": "Sana's Couture",
    "owner_name": "Sana Fatima",
    "phone": "0300-1234567",
    "amount": 4200,
    "status": "pending",
    "requested_at": "2026-12-18T09:00:00.000Z",
    "paid_at": null,
    "failed_at": null,
    "failure_reason": null,
    "account": {
      "id": "PA001",
      "type": "bank",
      "account_number": "0123-4567890",
      "account_name": "Sana Fatima",
      "bank_name": "HBL",
      "iban": "PK36HABB0000123456789012",
      "is_default": true
    }
  }
]
```

`account` is where the tailor asked for the money to go, as in 3.12.

**`PUT /api/admin/withdrawals/:id/pay`**

No body. The admin has sent the money. Sets `paid` and `paid_at`, tells the tailor "Rs 4,200 was sent to your bank account 0123-4567890.", and returns the updated row. `409` when the withdrawal is not `pending`.

**`PUT /api/admin/withdrawals/:id/fail`**

Request `{ "reason": "The account number is wrong." }`. `reason` is optional and the tailor reads it. Sets `failed`, `failed_at` and `failure_reason`, so the amount is back in the tailor's available balance, tells the tailor, and returns the updated row. `409` when the withdrawal is not `pending`.

### 4.13 Notification bell

**`GET /api/admin/notifications`**

What waits for the admin and what happened today, counted when asked. The panel asks when it opens and whenever the admin moves to another screen.

```json
{
  "total": 9,
  "items": [
    { "type": "verifications", "count": 2 },
    { "type": "disputes", "count": 3 },
    { "type": "withdrawals", "count": 1, "amount": 4200 },
    { "type": "new_orders", "count": 3 }
  ]
}
```

| `type` | Counts | Shown when |
| --- | --- | --- |
| `verifications` | Verification requests that are `pending` | `notify_new_verification` is on |
| `disputes` | Disputes that are `open` | `notify_dispute` is on |
| `withdrawals` | Withdrawals that are `pending`, with their total `amount` | Always |
| `content_reports` | Content reports that are `pending` | Always |
| `new_orders` | Orders placed today | `notify_new_order` is on |
| `completed_orders` | Orders completed today | `notify_order_complete` is on |
| `payments` | `completed` payments made today, with their total `amount` | `notify_payment` is on |
| `live_streams` | Tailors who are live now | `notify_marketing` is on |

Kinds with nothing to count are left out, and `total` adds up the counts. Today starts at midnight in Pakistan time.

### 4.14 Coupons

Customers type a coupon code when they place an order (3.5). The admin makes the codes.

**`GET /api/admin/coupons`**

Newest first. The demo coupons have no creation date and come last.

```json
[
  {
    "code": "EID20",
    "percent": 20,
    "tailor_id": null,
    "tailor_name": null,
    "min_amount": 2000,
    "expires_at": "2027-01-19T19:00:00.000Z",
    "active": true,
    "status": "active",
    "times_used": 3,
    "created_at": "2026-12-20T10:00:00.000Z"
  }
]
```

`status` is `inactive` when the admin turned the coupon off, `expired` when it is on but past `expires_at`, and `active` otherwise. `tailor_id` limits a coupon to one tailor's orders, and `null` means every tailor. `times_used` counts the orders that used the code.

**`POST /api/admin/coupons`**

```json
{
  "code": "WINTER30",
  "percent": 30,
  "tailor_id": null,
  "min_amount": 2500,
  "expires_on": "2027-01-31"
}
```

`code` is 3 to 20 letters or digits and is saved in capitals. `percent` is a whole number from 1 to 90. `tailor_id`, `min_amount` (default 0) and `expires_on`, the last day the code works, are optional. Returns `201` with the coupon. `400` when a field is not valid, `409` when the code already exists.

**`PUT /api/admin/coupons/:code`**

Request `{ "active": false }` turns the coupon off, and `true` turns it on again. Returns the coupon.

**`DELETE /api/admin/coupons/:code`**

Returns `204`. Orders that used the code keep it.

### 4.15 Left for later

- An `image_url` for most demo designs. Uploaded designs have one, and the cards show a coloured placeholder for the rest.
- Files for the demo verification requests. Requests sent from the app have them, and the admin dialogs show them.

## 5. Not designed yet

Every feature in both apps now has its endpoints, with their details. These parts are still open.

| Open part | Why |
| --- | --- |
| File uploads | The portfolio, verification and chat endpoints take multipart form data, and so does an order with a design picture. Until Amazon S3 is set up, the API saves files on its own disk and serves them at `/uploads/...`: JPG, PNG or WebP images, plus PDF for verification documents and chat, up to 5 MB each. The app picks files with the `file_picker` package and sends each with its content type, which the API checks against the file's first bytes. The try-on also takes two photos, but never saves them (3.11). |
| Live video | Tailors and viewers have their endpoints (3.16 and 3.24). The video itself needs a streaming service (decision 12). |
| Completing an order | The customer completes a delivered order with `PUT /api/orders/:id/status` (3.25), but the order tracking screen has no button for it yet. |
| Live updates | Chat, notifications and stream numbers are read by asking again. Socket.IO can deliver them live later without changing these endpoints. |
| Push notifications | Nothing registers a device for push yet. |

The screens that were missing were built on 11 October 2026: Reset Password, Rate Your Tailor, Saved Designs, Addresses, Report a Problem (customer and tailor), reporting a review or a tailor profile, Live Now and the live stream viewer, and Verification for tailors. My Riders and the AI design studio were built that day too and removed on 19 December 2026.

## 6. Decisions to confirm

Each item states what this draft assumes. Change the draft if the team decides otherwise.

1. **One set of values for both apps.** The mobile app reads `inProgress`, `completed` and `jazzCash`. The admin panel shows In Progress, Paid and JazzCash. This draft makes the API use the mobile spelling everywhere, and the admin panel converts values to labels.
2. **Commission rate.** Admin settings start at 8.5%, while the tailor payout screen says "Platform fee: 5% per completed order". This draft treats `commission_rate` as the only source, so the mobile text should read it from the API.
3. **Garment categories.** The mobile app lists Bridal, Eastern, Western, Casual and Formal. Admin settings list Bridal, Eastern, Western, Casual and Children. This draft treats admin settings as the only list, and the mobile app reads it with `GET /api/categories`.
4. **Refunds.** The resolve dialog has no amount field, so a `refund` resolution refunds the full dispute amount. Cancelling a paid order also refunds it in full at once, whether the customer or the admin cancels it (changed on 26 December 2026; an admin cancellation did not refund before).
5. **Revenue.** Every revenue figure is the gross amount customers paid, as the Payments screen calculates it today, not the commission the platform earned.
6. **Whose data.** Several mobile endpoints take a user ID from the app, such as `?customerId=`, `?userId=` and `/tailors/:id/earnings`. The backend should read the user from the token and check the ID against it, so one user cannot read another user's data.
7. **Reports against a profile.** `remove` is defined for designs and reviews only. What it does to a reported profile is open.
8. **Cash on delivery.** The payment methods screen lets a customer save Cash on Delivery, but the payment screen and the `PaymentMethod` enum do not offer it. This draft allows `cashOnDelivery` as a saved method only, so an order cannot be paid that way yet.
9. **Price lists.** `GET /api/garments/pricing` is one shared list, while each tailor edits their own list. This draft treats the tailor's own list as the real one, so the place order and tailor profile screens should load `GET /api/tailors/:id/garments`.
10. **Recommended designs.** The recommendations come from a catalogue of designs with a name, a category and a price range. This draft seeds the catalogue with the 24 designs of the mobile mock. Building it from the tailors' portfolio samples instead is still open.
11. **Try-on result.** Settled on 25 December 2026: one flat picture per cut, made in the background while the app asks for its status, and deleted after 24 hours. The 3D viewer, the free-text command and saving a result were dropped. A hosted image model replaces the planned Python service, which the team should confirm with the supervisor.
12. **Live video.** The stream endpoints carry the title, the numbers and the chat. The video needs a streaming service, and the response to `POST /api/streams` will have to carry that service's channel and token once one is chosen.
13. **Password length.** Settled: every password, customer, tailor and admin, needs at least 8 characters. A new customer or tailor password also needs an uppercase letter, a lowercase letter, a number and a special character.
14. **One review per order.** A customer reviews each delivered or completed order once, and cannot edit it afterwards.
15. **Delivery address.** The tailor delivers the order. The customer picks one of their addresses when choosing the delivery time (3.26), and the default address is used when they pick none.
16. **Rider assignment.** Dropped on 19 December 2026 with the rider role.
17. **Gifts.** A gift is charged to the viewer's default payment method when it is sent and is not refunded.
18. **Reset code.** The reset email shows the token as a code as well as a link, because the app does not open links yet.
19. **Rejected orders.** When a tailor rejects an order, its completed payment is refunded in full at once. Cancelled orders are refunded the same way (decision 4).
20. **Completing an order.** The customer completes a delivered order, which confirms receiving it. The tailor's earnings count an order only once it is completed.
21. **Monday payouts.** The admin pays withdrawals by hand from the Payouts tab (4.12), and the app tells tailors this happens every Monday. Until 20 December 2026 the server marked them paid on Monday by itself.
22. **Gift earnings.** Live stream gifts go to the tailor in full. No commission is taken from them.
