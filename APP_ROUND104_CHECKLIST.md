# App round 104 – desktop keyboard / pop-ups, server address, AI purchase units

Files: `plywood_flutter_round104.zip` (app), `account_backend_round104.zip` (backend – no migration, replace and
restart). Phone app: no change for the phone (everything below is the desktop app) – keep
`apps/plywood-accounts-round102.apk`. Windows: build on Windows / CI from the app zip as before (version 1.0.104; the
setup installs over the old version).

| # | Asked | Done |
|---|---|---|
| 1 | General Entry – deleted entries not in the Deleted tab | Server fix (backend round 104): in GST mode the Deleted tab hid every Dr / Cr General Entry (its expense / income lines are stored as "CASH", which was taken as STP). Now listed; the copy keeps all its journals so Restore is exact. The app's Pending / Deleted tabs also refresh at once after a delete (no need to leave the page). |
| 2 | Enter in pop-ups (GST + STP password …) | Every pop-up on the desktop: the first input gets the cursor; **Enter → next input**; Enter in the last input → the **OK / Save button gets the keyboard (dark ring)**, Enter presses it. A pop-up with **one input** (the GST + STP password, a name) → Enter presses OK at once. A pop-up with no input (Delete? / Confirm) opens with the ring on OK – Enter presses it. On the buttons ← / → / Tab move between them, Backspace goes back to the input. |
| 3 | General Entry layout | **Party and Amount on one line** in the two-column (Credit / Debit) layout too. |
| 4 | Focus after Save | Save (button, Ctrl + S, Enter) that stops with a message → the cursor goes to that input: the input the message names ("Select the party", "Enter quantity for line 2" → line 2's Qty), else the first required input that is empty. Challan, Sale, Quotation, Purchase, Receipt, Payment, General Entry. |
| 5 | Keyboard focus lost | When nothing has the keyboard any more (a click on an empty part of the window, a button that went away, a pop-up closed) it goes back to the input last used in the open pop-up / entry form. |
| 6 | Challan and Purchase | 2, 4 and 5 work on both. |
| 7 | Server URL (desktop) | **Double-click the logo** next to "Accounting" on the sign-in page (or the logo above "Welcome back") → *Server address* box (cursor in it, Enter = Use). The **Default admin login** box is gone and the username box says "Your username". |
| 8 | Select Product opens by itself | Challan / Purchase: the first time the cursor reaches an empty Product box, the **Select Product** list opens without Enter or a click; ↑ / ↓ choose, Enter adds and closes (cursor on Qty), Esc closes. |
| 9 | GST Inclusive by default | Challan was already Inclusive; **Purchase now starts on Inclusive GST** on the desktop. With the cursor on *GST on the rates*, **→ (Right arrow)** switches to Exclusive (← back). The totals, GST, saved purchase and print follow the choice (the same maths as before). |
| AI 1–2 | AI purchase PCS / SQFT | Backend round 104: the AI takes each qty in the **product's own unit** (PCS → PCS, SQFT → SQFT); a unit the message / bill says is converted (12 pcs of an 8x4 laminate → 384 sq.ft, ₹800 / sheet → ₹25 / sq.ft; 64 sqft of a PCS board → 2 pcs). Saved like a manual purchase, so amount, stock and print match. The AI form's qty box is in the product's unit. |

## Tests
* `flutter test` – 282 pass, 3 skipped; the one failure (`round66 desktop Day Book layout`) was already failing in
  rounds 89–103. New `test/round104_keys_test.dart` (9 tests: password pop-up Enter → OK, two inputs → Save ring →
  Enter, confirm box Enter, cursor on the missing input after Save, keyboard given back after a click, Purchase
  Inclusive by default + → Exclusive, product list opens by itself, General Entry Party + Amount on one line, sign-in
  page: no default login + double-click → Server address).
* Backend: `node scripts/round104_check.js .` – 12 pass; rounds 91–102 checks pass.
* `flutter build linux --release` built with no errors (Flutter 3.50.2). The Windows setup could not be built here
  (no Windows) – build it on CI / Windows as before.
