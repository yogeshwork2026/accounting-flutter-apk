# Round 175 – app 1.0.175 (build 180) + backend

Today's Sales (page and Dashboard card) no longer calls the server on every small change. Everything in round 174 is included.

## Deploy
- **Backend changed. Please deploy it together with the app.** Upload `account_backend_round175.zip`, keep your `.env`, `uploads/` and `storage/hindi-names.json`, then run `npm install`, then `npx prisma migrate deploy`, then restart. There is no migration and no `.env` change.
- Backend files changed:
  - `src/lib/rev.js`: new sales change number
  - `src/db.js`: passes the kind of write to it
  - `src/lib/security.js`: lets the app read the new `X-Sales-Rev` header
  - `scripts/round175_sales_rev_check.js`: new check
- App files changed:
  - `lib/pages/today_sales.dart`
  - `lib/pages/dashboard.dart`
  - `lib/core/api.dart`
  - `lib/app/ctl.dart`
  - `test/round175_test.dart`: new
- With the old backend, the new app still works, but it reloads on any change, as before.

## Why it called the server again and again
The page, and the Dashboard card, loaded again whenever **anything** changed in the app, not only sales. That included:
- a receipt or payment saved,
- the 30-second "has anything changed" check finding any change in the shop,
- the full book finishing loading in the background,
- a pull-to-refresh.

Each time, the page started again from the first 10 categories. It also folded every open category and showed the loader, which is what the screenshot shows (the header filled in, the list still on a spinner).

## Now
- **The server is asked only when:**
  1. the page opens,
  2. the date, date range, month or search changes,
  3. **a sale changes**: a challan or sale without challan is added, edited, approved, cancelled or deleted, or a product, category or party name it shows changes.
- **Loading as you go:** scrolling to the next 10, or opening a category or product for the first time, asks once for those rows. They are then kept until (2) or (3). Folding and opening again asks nothing.
- **Things that no longer reload it:**
  - receipts and payments,
  - money received on a challan,
  - driver, vehicle or bilty changes,
  - other entries,
  - the activity log,
  - redraws.
- **When a sale changes**, the page reloads its figures and the lists that are open. **What you had open stays open.**
- **How the app knows a sale changed:**
  - The server now keeps a second change number for sales only, and sends it with every answer (`X-Sales-Rev`), in `GET /api/rev`, and in the live update it already pushes to every open app.
  - **A sale made on another phone or computer shows by itself.** The server's live update reaches the app within a second.
  - If the live connection is down, the app's regular check (every 30 seconds, or when the app comes back to the front) picks it up.
- The Dashboard's Today's Sales card follows the same rules. It also loads again when the day turns.

## Tests
- App: new `test/round175_test.dart`.
  - Page: opening it is 1 call, then 1 call each for a category and a product. Folding and opening again, plus three "something else changed" events, make no calls. A sale change reloads the page and the open lists, which stay open.
  - Card: other changes make no call; a sale change makes 1 call.
  - On round 174 this test **fails**: 6 calls instead of 3 on the page, and 3 instead of 1 on the card.
- App: `round173_test` (9), `round170_test` and `round134_test` pass. `flutter analyze lib` shows no errors.
- Backend: new `round175_sales_rev_check.js` (8 checks) checks that:
  - a receipt, a challan's paid amount, driver / vehicle and the activity log don't move the sales number,
  - a new challan, an approval and line changes do,
  - each shop has its own number,
  - `/api/rev` sends it.
- Backend: `round173_today_sales_check.js` passes.
