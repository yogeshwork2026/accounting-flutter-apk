# Round 154 – Quotations get the Challan fields, every new category waits for the Admin, GST name = trade_name, no text selected after coming back to the app (version 1.0.156, build 158)

Phone and desktop app + backend. Not yet tried on a real phone, a real Windows PC or the live GST API.

## Deploy
1. Backend: `account_backend_round154.zip` → `npm install` → `npx prisma migrate deploy` → restart.
   One new, additive migration: `20270112100000_round154_quotation_fields` (new columns on `quotations`: delivery,
   delivery_gst, narration, round_off, discount, discount_pct, claim, bilty_photo). No new .env value.
2. Phone / Windows: build from `plywood_flutter_round154.zip` (`flutter build apk --release` / `flutter build windows --release`); version 1.0.156+158. No APK was built for this round.
3. Checks: `node scripts/round154_check.js .` (backend, no database: 23 checks) and `flutter test test/round154_test.dart`
   (5 tests).

## 1. Quotations – the same fields and form as a Challan
New Quotation and Edit Quotation now use the Challan's fields, with the same look and the same rules:
- **Narration** (optional), under the customer. It is printed on the quotation and shown on its details.
- **Bilty photo**: camera or gallery, with crop, on Add and Edit. A Manager may add one; changing or removing it is the
  Admin's job, as on challans. The quotation's details have **View Bilty / Add Bilty / Edit Bilty** while it is Open.
  It uses the same Wasabi storage (`/api/quotations/:id/bilty`).
- **Freight amount**: GST is added on it on a Tax quotation, at the highest GST % of the products.
- **Claim / Discount** tabs, in ₹ or %.
- **Inclusive / Exclusive GST** on a Tax quotation (as before, now in the same box as Freight and Discount).
- **Add product + Create new product** side by side under the products, as on a challan.
- The total is rounded to whole rupees, like a challan. The print and the PDF show the Freight, Discount / Claim and
  Narration.
- **Make challan** from a quotation carries its Freight, Claim / Discount, Narration and Inclusive GST to the new
  challan (also the AI's "convert quotation"). The bilty photo is **not** copied: add it on the challan.
- A Manager's new quotation that waits for the Admin's approval is not on the server yet, so its bilty photo cannot be
  sent yet. The app says so; add the photo with Edit once the quotation is approved.
- Older quotations open as before (no freight / discount / narration). Saving one again rounds its total, as challans do.

## 2. Area / Category: every new one waits for the Admin's approval
- Round 153 approved the Admin's own new category at once. Now **every** new Area / Category (Admin or Manager, party
  form or AI Assistant) goes to **Approvals › New Area / Category** as waiting. It cannot be picked until the Admin
  approves it there. The Admin is not sent a push for their own request.
- The Admin saving a party (manual or AI) with a category that is not approved yet is refused with the same message,
  "This category has not yet been approved by the Admin."
- As you decided in this thread, product categories are unchanged (only the party Area / Category).

## 3. GST number → Party Name = trade_name
- When a GSTIN is typed on the Debtor / Creditor form, the **Party Name** is now filled from `trade_name` (it was
  `legal_name`). The Company Name stays `trade_name`. If the answer has no trade name, `legal_name` is used. Both boxes
  can still be changed by hand.

## 4. Back in the app: the text is no longer selected
- Typing in a box, leaving the app (another app, or another window on the computer) and coming back used to select the
  whole text of that box. Now nothing is selected: the text stays as it is and the cursor stays where it was (at the end
  if the whole text had been selected).
- Inside the app nothing changes: on the computer, moving to a box with Tab / Enter still selects its text so typing
  replaces it (round 102).
- Also when Android had closed the app in the background and it opens the same box again (round 139): only the cursor
  comes back, never a selection.

## Checks
- Backend: `node scripts/round154_check.js .` – 23 checks pass. The older checks that tested the old rules were updated:
  round 153 (Admin's category approved at once) and round 111 (Party Name = legal_name). All other round checks give
  the same result as on round 153's code.
- App: flutter analyze – no errors. New `test/round154_test.dart` (5 tests) passes. The 5 older tests that checked the old rules (quotation buttons, GST Party Name = legal name) were updated. The full suite has 36 other failing tests on this build machine, the same 36 that fail on round 153's unchanged code here, so none are new.
