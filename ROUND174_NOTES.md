# Round 174 – app 1.0.174 (build 179) + backend

This round fixes Today's Sales showing a category (and its products) twice, and changes the challan list to show date, party and qty. Everything in round 173 is included.

## Deploy
- **The fix is in the app only. The backend has not changed since round 173.** `account_backend_round174.zip` is the same code as round 173. If round 173 is already on the server, you don't need to deploy anything there. Otherwise, deploy it as usual: `npm install`, then `npx prisma migrate deploy`, then restart. There is no migration.
- App: build version 1.0.174, build 179, the same way as 1.0.172 / 1.0.173.

## Why categories came twice
- Each list (categories, then a category's products, then a product's challans) loads 10 rows at a time. When you scroll near the end, the next 10 are asked for.
- The shared "load more" helper is meant to remember that it has already asked for the next page. But whenever the page redrew while that page was still on its way, it forgot. The page also redraws just from starting the load.
- On a real phone the answer takes a moment, and scrolling keeps the page redrawing. So the same page (say, page 2) was asked for again, and both answers were added to the list. A whole block of categories, for example "Virgo Mica GLX-5 … Wolis Laminate Texture", then came round a second time with the same figures.
- Both copies opened together because they were the same category. The products and challan lists could repeat the same way.
- The server totals and quantities were correct. Only the list on the phone held the copies.

## Fix (lib/pages/today_sales.dart)
- Only the next page is asked for, and only one page per list at a time.
- Each page is placed in its own position in the list (the rows of the earlier pages, then this page), so the same page is never added twice.
- A category, product or challan that is already in the list is never added again (checked by its id).
- The same rules apply to categories, to a category's products and to a product's challans.
- Quantities are unchanged. Each category's qty is the total of the chosen date, date range or month, and so is each product's. Each challan shows the qty of that product in that challan.

## Challan list (when a product is tapped)
- Each challan now shows the **party name**, the **challan date** (e.g. "29 Dec 2026") with the challan number, and on the right the **quantity of this product** in that challan. Tap it to open the challan. It still loads 10 at a time as you scroll.

## Tests
- New test in `test/round173_test.dart` uses a slow server (0.4 s per answer) and scrolls down while pages are loading, on phone and computer.
  - On round 173 it **fails** with "Duplicate keys found", which is the same category shown twice.
  - On round 174 it passes: every category appears once, and no page is asked for twice.
- All of `round173_test.dart` (9 tests), `round170_test.dart` and `round134_test.dart` pass. `flutter analyze lib` shows no errors.
- Backend: unchanged; `round173_today_sales_check.js` still passes (22 checks).
