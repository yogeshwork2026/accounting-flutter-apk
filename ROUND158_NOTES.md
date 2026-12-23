# Round 158 – Due Debtors: correct parties, Back navigation (app 1.0.160+162)

## 1. Due Debtors / Locked Debtors – which parties (backend)
`src/services/reports.service.js` › `dueDebtorBuckets` (the Dashboard's Due Debtors and Locked Debtors cards):
- A party is in the list only when its **total balance** (opening balance + every entry, GST + STP – the same balance
  as the party ledger's Total balance) is **Dr**. Cr or ₹0 → never in the list.
- Party type does not matter (Customer, Supplier, Both). Personal accounts are still left out.
- Days due: from the oldest debit not yet covered by the party's credits (first in, first out). An unpaid
  opening balance counts from its date. 30–50 days → Due Debtors, more than 50 → Locked Debtors (as before).
- Amount shown = the party's total Dr balance.
- Before: only Customer / Both parties, and only by unpaid challans – an opening balance alone was missed, and a
  party whose total was ₹0 or Cr (e.g. purchases from a Both party) could still show.
- `scripts/round158_check.js`: 9 checks, all pass (Abco Depot Cr → out, Neel Kiran opening ₹9,776 Dr → in,
  Neelkanth ₹0 → out, overpaid Supplier Dr → in, Both party net Cr → out, part-paid days, 55 days → Locked).

## 2. Back navigation (app)
`lib/pages/dashboard.dart` › `openDueDebtors`: the party ledger opens on top of the Due Debtors list (the list is
no longer closed first). Back: Party Ledger → Due Debtors → Dashboard, one step at a time (phone and desktop).
New `test/round158_test.dart`.
