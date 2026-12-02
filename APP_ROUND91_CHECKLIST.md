# App round 91 checklist – Cash is now STP, and the GST only / GST + STP view

Backend first: replace it with account_backend_round91 and restart (no migration, nothing to add in .env).
Then install the round 91 app on every phone and PC.

## 1. Cash is called STP
- [ ] Challan form: the bill types are **Tax Challan** and **STP Challan** (in GST + STP view).
- [ ] Dashboard (GST + STP view): the card **STP** (was Cash in hand); Outstanding cards say "GST ₹… · STP ₹…".
- [ ] Receipt / Payment: Account **GST account / STP account**; Received in / Paid from lists **STP** (was Cash).
- [ ] Ledger, Party ledger, Debtors & Creditors (screen and PDF), Opening Balance, Capital, Purchases ("STP for party",
      "STP purchase"), General Entry ("GST / STP"), prints: STP everywhere Cash was shown.
- [ ] AI Assistant: "Tax Challan or STP Challan?"; typing "stp" works like "cash".

## 2. The view switch (top bar, every page, phone and desktop)
- [ ] After login (and after closing and opening the app) the top bar shows a green **GST only** pill.
- [ ] Tap it → **GST only** / **GST + STP**. Pick GST + STP → the pill turns amber **GST + STP**, the books reload.
- [ ] Activity Log: "Switched to GST + STP view" and "Switched to GST only view", with the user and the time.

## 3. GST only shows GST only
- [ ] Dashboard: receipts, payments, outstanding, profit, stock and GST cards count GST entries only; no STP card.
- [ ] Challans / Sales / Quotations / Purchases: no STP bills; Receipts / Payments: no STP account entries; Ledger, Party
      ledger, Debtors & Creditors, Day Book, Opening Balance, Bank, General Entry, Reports: no STP entries or balances.
- [ ] New challan / purchase / receipt: only the GST choice; no STP part on approval, no STP for party, no STP
      opening balance on the party form; expenses, incomes and transfers do not offer the STP account.
- [ ] Switch to GST + STP → everything is back exactly as before round 91 (totals, balances, STP entries).

## 4. STP View permission
- [ ] Users › a Manager › Permissions › **STP Permission › STP View**. Off: the Manager's GST + STP choice is greyed out
      ("Needs the STP View permission") and the server gives GST only. On: the Manager can switch.
- [ ] Take the tick away while that Manager is in GST + STP → their next screen shows GST only and the pill says so.
- [ ] The Admin can always switch.

## 5. Things that need the GST + STP view
- [ ] In GST only, editing or deleting a Tax challan that has an STP part, or a purchase with STP for party, says
      "This entry has an STP part. Switch to GST + STP view…". Taking a receipt against such a challan still works.

Note: stock in GST only is worked out from GST purchases and GST sales only, like every other figure in that view.
