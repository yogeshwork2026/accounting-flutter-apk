# Round 117: load only what each page needs (step A, masters first)

Deploy: there is **no migration**. Replace the backend code, restart it, then install the new APK (1.0.117+118).
Check: `node scripts/round116_check.js . ../plywood_flutter` (35 checks, all pass).
Older apps still work with this backend. `/api/data` without `part` sends the whole book as before. The new app also
works with an older backend: if the server sends the whole book, the app uses it.

## What changed
| Before | Now |
|---|---|
| After sign-in and after every GST ⇄ GST+STP switch, the app downloaded the **whole book** (every challan, voucher and purchase), then spent about 3–4 s working through it on the phone. The screen stayed on the loader for all of that. | First comes `GET /api/data?part=masters`: settings, categories, parties, products, users and the products' opening stock. There are no challans, vouchers or purchases. **The Dashboard opens as soon as this arrives.** |
| Every page waited for the whole book. | The Dashboard, Debtors & Creditors, Sales Register, Day Book, Activity Log, Pending Orders, SPH Orders, Capital, GST Summary, Challan Report and Users use their own server APIs, so they open at once. The other pages show a small "Loading entries…" inside the page until the rest of the book has come in the background. The menu and the other pages keep working meanwhile. |
| | Forms and detail screens (New challan, Purchase, Party ledger, a document, a pending edit…) wait for the book behind the usual loader, then open. |
| | **A save always waits for the whole book**, because a save compares the book with the server's copy, so nothing can be lost. |
| `order-chat/info` was called 3 times and the chat messages twice after sign-in (your local log). | Each of these runs only once at a time: order-chat info, alerts page 1 and the chat prefetch. |

## API
- `GET /api/data?part=masters` → `{settings, cats, parties, products, users, purchases (opening stock only), quotes: [], challans: [], vouchers: [], logs: [], part: 'masters'}`.
- `GET /api/data` without `part` is unchanged.

## Next steps (same goal)
- B: the Challan list and forms on their own APIs, with direct saves.
- C: Payments / Receipts and Purchases.
- D: Stock, Parties, details and documents. After that the app no longer loads the whole `/api/data` at all.

## Tests
- App: the full suite passes (338), apart from the old `round66 desktop Day Book layout` test, which has been failing since round 89. There are 4 new tests in `test/round117_test.dart`: masters first then the whole book, no second load, a save waits for the whole book, and a page shows its own small loader.
- Backend: `scripts/round116_check.js` now has 35 checks, including masters and the duplicate-call checks.
