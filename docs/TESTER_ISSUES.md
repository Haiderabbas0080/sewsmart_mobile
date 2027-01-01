# Tester issues

Every issue the testers have reported, what was changed for it and how it was checked. Add each new round here, and move an item out of "Still open" when it is done.

**State on 26 December 2026:** all reported issues are fixed on `feature/22-virtual-try-on`. The work is not committed or released yet, and the testers are still on a build from before 25 December, so they will see the old behaviour until they get a new one.

"Seen on screen" means checked in the iPhone simulator with demo data, unless it says otherwise. Nothing has been checked on a real phone yet.

## Round 1: sign-up (25 December 2026)

| # | Reported | Now | Checked |
| --- | --- | --- | --- |
| 1.1 | The contact number has no limit | Digits only, 11 at most. A pasted `+92 300 1234567` becomes `03001234567`. | App tests |
| 1.2 | The password needs an uppercase letter, a lowercase letter, a digit and a special character | Required, with at least 8 characters. The error says which part is missing. Reset Password has the same rule. Old passwords still sign in. | App and backend tests |
| 1.3 | The button should say something like "register account" | "Register Account", then "Verify & Register" after the emailed code | App tests |
| 1.4 | City should be compulsory | Required for customers and tailors, in the app and the backend | App and backend tests |

## Round 2: customer side and verification (25 December 2026)

| # | Reported | Now | Checked |
| --- | --- | --- | --- |
| 2.1 | A tailor cannot be saved or shared | Both buttons work. Saved tailors are in Profile, Saved Designs & Tailors. Sharing sends text only, because tailors have no public web page. | Seen on screen |
| 2.2 | A customer cannot leave a review | The tailor's Reviews tab has "Write a Review" once an order is delivered | Seen on screen |
| 2.3 | Portfolio samples have no pictures | The demo samples have pictures. They are drawings, not photos. | Seen on screen |
| 2.4 | Two chats with the same tailor | One chat per tailor. A message about an order carries its order number. | Seen on screen, backend tests |
| 2.5 | The "Children" category is blank | It shows the tailors who do Kids wear | Seen on screen |
| 2.6 | Searching "s" shows items that do not start with s | It matches the start of words, tailor names first | Seen on screen, app tests |
| 2.7 | The location is typed by hand, not the real one | "Use my current location" fills in the area and city. The customer types the house and street. It is not live tracking. | Seen on screen |
| 2.8 | Where are saved measurements? | Saved to the account. Open them from Profile, My Measurements. They fill in on the next order. | Seen on screen |
| 2.9 | Should verification have an edit option? | "Update Documents" sends new papers to the admin. The CNIC number stays locked and the badge stays while the admin checks. | Seen on screen, backend tests |
| 2.10 | Found while checking 2.9: anyone with the link could open a CNIC picture | Only the tailor and the admin can open them | Backend tests |

## Round 3: tailor side (25 and 26 December 2026)

| # | Reported | Now | Checked |
| --- | --- | --- | --- |
| 3.1 | The Earnings cards are not clickable, such as the rating and Repeat Customers | All four open something. The rating opens the reviews, Repeat Customers opens the list with their orders. | Seen on screen, except the Withdrawn card |
| 3.2 | Where is the balance for a withdrawal? | An "Available Balance" card on Earnings, earned minus withdrawn. Withdraw asks for confirmation. | Card seen on screen, the confirmation was not |
| 3.3 | A tailor cannot add a profile picture | Take, choose or remove a photo. It also shows on the dashboard. | Seen on screen |
| 3.4 | What happens to the payment when an order is cancelled? | See [Refund rules](#refund-rules). Customers read the rule under Cancel Order. | Seen on screen, backend tests |
| 3.5 | The dashboard photo and cards are not clickable | The photo opens the tailor's Profile tab, and each card opens its own list | Seen on screen, except the New Orders card |
| 3.6 | The "3" on the bell stays after reading | It clears once read. Opening a chat clears its notifications too. New ones appear within about 30 seconds. | Seen on screen, backend tests |
| 3.7 | Samples opens the main profile | It opens the Portfolio tab | Seen on screen |
| 3.8 | The text of a live reply is white on white | It is visible | Seen on screen |
| 3.9 | Only one item can be pinned, and it is not on top | Up to 5, newest on top. Customers can order each one from the stream. | Seen on screen, backend tests |
| 3.10 | The camera goes black or closes when it is flipped | It switches between front and back | Android emulator only |
| 3.11 | A tailor cannot share the stream | A Share button. It sends text only, because streams have no web page. | Seen on screen |

Also fixed, not reported by the testers:

- Tab names were cut off on the tailor's Orders screen. Seen on the Android emulator.
- The clock and battery icons stayed white on light screens after leaving a live stream. Seen on screen.
- The admin cancelling a paid order did not refund the customer. It now does. Seen on screen, backend tests.
- After a refund through a dispute, the order still said "Paid". It now says refunded. Backend tests.

## Full app check (26 December 2026)

A live run of 77 API steps passed (sign-up for both roles, verification, order, payment, delivery, review, earnings, withdrawal, dispute, live stream, admin lists), and all 148 API calls in the two apps match a backend route. On screen: recommendations, try-on (test image service), measurements, explore, chat list, profile, place order, pay, tailor accept and status steps, delivery scheduling.

| Found | Now | Checked |
| --- | --- | --- |
| Recommendations only matched keywords | A trained model (TF-IDF and matrix factorization), see [RECOMMENDATIONS.md](RECOMMENDATIONS.md) | Backend tests. On demo data it ties with "most popular". |
| Three text fields showed a box inside a box | One box | Recommendations search and Measure seen on screen |
| Chat list cards touched each other | Spaced | Not seen after the change |
| The order list kept old statuses until pulled down | The Orders tab loads again when opened | Not seen after the change |
| "Schedule Delivery" stayed after a slot was booked | It says "View Delivery" | Not seen after the change |
| The app smoke test failed | Passes | App tests |

### Second pass: admin panel and remaining screens

On screen, on throwaway data: all 11 admin pages, a document request, a dispute refund and a new coupon; customer addresses, saved items, a review (the tailor's rating updated), payment methods, notifications, problem report form and city change; tailor profile, portfolio, pricing, earnings, a withdrawal, payout accounts, live setup and chat. The chat spacing, the Orders tab reload and the Live title field from the first pass are confirmed.

| Found | Now | Checked |
| --- | --- | --- |
| A customer could not change their city after sign-up | City is in Edit Profile | Saved and read back from the server |
| Running the backend tests with an email key in `.env` could send real emails | The tests blank the email settings | Backend tests |

Not checked in this pass: completing the sign-up form and its email code, uploading a photo, and the Android app. The next section covers the first two.

## QA pass over every screen (27 December 2026)

Every customer and tailor screen was drawn by an automated test against a test server: on a small phone, with large text and in dark mode. This is not the same as a phone, and the throwaway test scripts are not in the repository.

| Found | Now | Checked |
| --- | --- | --- |
| Text ran off the screen with large text or on a small phone: home, Explore, orders, order tracking, AI designs, payment, payment methods, payout accounts, live setup and the tailor's order tabs | Text wraps or is shortened, and cards grow with the text size | No layout errors on the three phone setups |
| The keyboard had no Next button on forms | Next moves to the following field and skips the show password button | Sign-up form |
| The chat message box had a second box inside it | One rounded box | Picture of the screen |
| A long shop name touched both edges of the tailor's profile | It has a margin | Picture of the screen |
| Weight showed its unit twice | The name is "Weight", with "kg" beside it | Picture of the screen |

Also checked, with nothing to fix:

- Sign-up with its code, for a customer and a tailor.
- Forgot password, the code and the new password.
- Uploads: profile picture, chat picture, design picture on an order, try-on, portfolio sample and verification documents. The files were sent by the test, so the phone's own photo and file pickers were not used.
- Tapping the controls first visible on each screen: every screen they open has a way back.

## Round 4 (27 December 2026)

| Reported | What was done | State |
| --- | --- | --- |
| Mirha Fatima's email already had an account, but sign-up with it went ahead. Email and phone should each be unique. | The server already refused the second account at the last step, but sent a code and moved on first. It now refuses at the first step, with "An account with this email already exists" or "... phone number already exists". Two sign-ups sent at the same moment can no longer both succeed. The team database holds no duplicate emails or phones. | Fixed, covered by tests |
| Design recommendations should work like Pinterest: searching "shalwar qameez" or "frock" shows many such designs. | The screen is now a search box, idea and recent-search chips, and a two-column picture grid. A tap opens the design with "Find Tailors" and "More like this". `qameez` and plurals are understood. The catalogue grew from 24 to 45 designs. | Fixed, checked on screen |
| Design pictures do not show. | The catalogue never had pictures. The app and server now show `backend/src/db/seed/pictures/designs/<design id>.jpg`. | **Open: the picture files are still to be added** |
| Remove the try-on attached to recommendations. | The "Preview on me" button is gone from recommendations. Try-On is still on the home screen. | Fixed |

## Round 5 (1 January 2027)

| Reported | What was done | State |
| --- | --- | --- |
| An order placed without paying showed no way to pay once the tailor accepted it. | "Pay Now" stays on the order's tracking screen until the order is paid, including orders already delivered unpaid. It is hidden for rejected and cancelled orders. | Fixed |
| An unpaid order could be marked delivered. | The server refuses "Delivered" until the customer pays, and the tailor's order screen says so. The "your order is ready" notification also asks an unpaid customer to pay. | Fixed, covered by tests |

| AI Recommendations said "Could not load designs: limit must be a whole number from 1 to 24". | The new app was talking to a server with the old code. The app now asks for 24 when a server refuses more. **Update the team server** to get all 45 designs, search by type and "More like this". `lahnga` and `lengha` are also understood. | Fixed in the app; the server still needs the update |

## Refund rules

| What happens | Payment |
| --- | --- |
| The customer cancels before the tailor accepts | Refunded in full at once |
| The tailor rejects the order | Refunded in full at once |
| The admin cancels the order | Refunded in full at once |
| The customer wants to stop after the tailor accepts | They cannot cancel. They use "Report a problem", and the admin decides: refund in full, warning or dismiss. |

The customer and the tailor are told each time. **No real money moves yet.** There is no payment gateway, so a refund is only a status in the app. The API rules are decisions 4 and 19 in [API.md](API.md#6-decisions-to-confirm).

Paid orders the admin cancelled before this change were not refunded, and this change does not go back to them.

## Still open

- **New build for the testers.** Release the backend, the app and the admin panel together. An old app cannot sign up on the new backend if the city is blank or the password is weak.
- **Real phone check.** Try the camera flip (3.10) and the location button (2.7) on a real phone.
- **Not seen on screen yet.** The Withdrawn and New Orders cards, the Withdraw confirmation, a tailor's rating changing right after a review, and the admin panel's message after it approves a document update.
- **Server setting.** Set `PRIVATE_UPLOAD_DIR` to a permanent folder, or CNIC files can be lost on a redeploy.
- **Design photos.** Add one picture per design, named after its ID (the list is in `backend/src/db/seed/designs.js`). Until then each design shows a hanger tile.
- **Portfolio photos.** To replace the drawings, put photos in `backend/src/db/seed/pictures/portfolio/` with the same names.
- **Camera message in the log.** Flipping very fast on Android can log "CameraController was used after being disposed". It comes from inside the camera package, and the camera kept working.
- **Payment screen wording.** It says "Payments are secured and encrypted", but no payment gateway is connected. Decide what it should say.
- **Home screen "Active Order".** It can show an older order while a newer one is waiting for the customer to schedule delivery.
