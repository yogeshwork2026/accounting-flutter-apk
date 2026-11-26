# Round 75 – App checklist

Changed files:
- lib/core/store.dart – the challan sent to the server now carries "claim" (a Claim was saved as a Discount, so the
  total went down instead of up after saving). Add and Edit challan.
- lib/pages/doc.dart – Edit challan always rounds off (as Add), so the preview total = the saved total.
- lib/pages/purchases.dart – the purchase round off is worked out again on Add, Edit and Approve (an edit kept the old
  round off).
- lib/pages/dashboard.dart – desktop: 4 / 5 / 5 cards; phone: Capital next to Net profit.
- test/round75_test.dart (new). `flutter test` – all 190 tests pass.

Note: challans saved earlier with a Claim were stored as a Discount. Open such a challan, pick Claim again and save.
Purchases saved earlier with a wrong round off: open, Save once.

Test steps:
1. New challan: 10 × 47.30 + 3 × 1,450, Tax, Claim ₹500 → preview ₹6,281 → save → list / print ₹6,281. Edit → still ₹6,281.
2. Same with Discount ₹500 → ₹5,101.
3. Purchase: edit a line → Round off and Total change, saved total = preview.
4. AI: "Sharma ko tax challan … claim 500" → form ₹6,281 → Confirm → saved ₹6,281; AI edit keeps the Claim.
5. Dashboard on desktop: rows of 4, 5, 5; on phone Capital is next to Net profit.
