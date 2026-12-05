# App round 99 (needs backend round 99 for the AI changes)

Files: `plywood_flutter_round99.zip` (app) and `account_backend_round99.zip` (backend, no migration – replace and restart).

| # | Asked | Done |
|---|---|---|
| 1 | New Challan product buttons | No "No products yet…" text on a challan. **Add product** (left) and **Create new product** (right) are always in **one row**, with or without products. On a phone they fill the row (Create new product gets the wider part) and the full labels show – on a very narrow phone the text gets a little smaller, it is never cut with "…". On a wide screen they sit at the two ends of the row. The "select the challan type first" hint stays. |
| 2 | Filter dropdown position | Tapping **Filters** opens the GST / GST + STP dropdown **beside** the title (to the right, a little higher), in the empty space before the X – no longer over Period and the date chips. |
| 3 | Mic with an image attached | In Pending Challan / SPH Orders the Mic is **inside the input box** (right end) once a photo is attached. Speak and it is sent with the photo. |
| 4 | Debtor / Creditor labels in the AI thread | The AI thread party list shows **Debtor** / **Creditor** on the right of each name again (also for lists the server sends). Picking a party works as before; the All / Debtors / Creditors chips stay off. |
| 5 | Server / internet error | The error screen shows **"Please check your internet connection and try again."** (no internet) or **"There may be a server issue. Please try again later."** (internet works, the server does not answer), and only **Refresh** and **Logout**. Change server is gone from this screen (still on the sign-in page, long-press the logo). |

## AI – image reading (Pending Challan and SPH Orders)
- **Root cause found** (backend): Gemini's answers for photos were limited to 8192 tokens and Gemini 3's own "thinking" used most of that, so on a busy page the answer was **cut off in the middle of the product list**. Nothing checked for that, so products and quantities went missing. Photos were also shrunk twice (phone and server) to 1600 px, blurring small codes and digits.
- Fixed: a 4× bigger answer budget with a set thinking level, a cut answer is asked again, order photos are sent at 2400 px (phone) and read at Gemini's highest resolution.
- Every photo is now **read twice at the same time** and the two readings are compared row by row. The AI first writes every row of the page as a line, then one product per line.
- The **product code** on each row is matched to the product name or the product's Code field. Not exact → the similar products as buttons, plus **➕ Create new product** and Remove product.
- Party: from the message under the photo or from the photo; not exact → the similar parties as buttons plus **➕ Create new party**. Create new is offered to everyone with the Add tick (not only the Admin).
- **Nothing is saved when something may be missed:** the confirmation lists what to check (e.g. "1404 HG: qty 3 or 5?", "seen in one reading only", "no qty", "photo shows 8 rows, challan has 7"). The button becomes **Checked – Save**, which asks once more with that list; or type the correction / press **Try Again**. With nothing to check it is **Save as shown** as before.

Tests: `flutter test` gives 232 of 233 passing (5 new round 99 tests pass). The one failure (`round66 desktop Day Book layout`) was already failing in rounds 89 to 98. The round 86 and 98 tests were changed for the restored labels and the one-row buttons.
Backend: `node scripts/round99_check.js .` passes (24 checks) with a stand-in for Gemini; rounds 91 to 98 checks pass. The real Gemini reading needs your key and was not run here – please try a few real slips after updating and watch the server log lines `🪙 [vision] tokens … finish …` (finish should be STOP, not MAX_TOKENS).
