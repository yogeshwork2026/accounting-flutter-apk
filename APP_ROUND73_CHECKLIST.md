# Round 73 – App checklist

Changed files:
- lib/pages/transfers.dart – General Entry: GST ↔ Cash no longer refused (both directions); help text updated
- lib/pages/bilty.dart – Bilty share sends only the photo (no "Bilty · GST-…" text)
- lib/pages/assistant.dart – AI General Entry shows the manual Credit / Debit form; AI Purchase totals show Claim
  discount, round off and Cash for party; Inclusive / Exclusive GST switch on the AI Purchase form
- test/round70_test.dart (updated), test/round73_test.dart (new)

Test steps:
1. General Entry: Cr party (GST) ₹1,099 / Dr Expense ₹1,099 → saves; party's GST balance changes.
2. General Entry: Dr party A (GST) / Cr party B (Cash) → saves; A's GST and B's Cash balances change, Cash stays same.
3. Bilty → Share on WhatsApp → only the image goes.
4. AI: photo of the Virgo / Jindal bill → supplier = seller, Invoice No., rates; Jindal: Claim discount 2%, total ₹25,203.
5. AI: "Greenply se GST bill aaj, 10 pcs Hinges SS @ 100, discount 5%, cash for party 500" → form with all manual boxes.
6. AI: "general entry 1099 from <party> expense Purchase Exp" → the manual Credit / Debit form inside the chat → Save entry.
   As a manager it goes to Pending; the admin can edit and approve it there.

`flutter test` – all 186 tests pass.
