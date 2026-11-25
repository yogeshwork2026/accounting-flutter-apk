# Round 70: General Entry GST / Cash lines, and a faster AI challan

Round 70 builds on round 69. Update the backend **and** the app, then restart the server.

Files:
- `plywood_flutter_round70.zip`: the app.
- `account_backend_round70.zip`: the backend.

## Database change

**None for round 70.** The GST / Cash choice of each General Entry line is kept in the existing JSON line columns. If the round 68 and 69 migrations are not run yet, run them first: `npx prisma migrate deploy`, then `npx prisma generate`.

## 1. General Entry

### A. UI changes

| Point | Status | What you see |
|-------|--------|--------------|
| Remove the Mode dropdown and the Reference input | ✅ | Only Date is above the two sections. When you edit an older entry, its saved Mode / Reference are kept but not shown. |
| Remove the GST / Cash Account field below the sections | ✅ | GST / Cash is now picked on each party line. |
| A + (Plus) icon in Credit (Cr.) – To and in Debit (Dr.) – By | ✅ | Tap **+** to see **Add Party · Add Expense · Add Income · Add Bank**. |
| Several entries on both sides | ✅ | Each tap of + adds one more line. |

### B. Add Party

| Point | Status | What happens |
|-------|--------|--------------|
| Two tabs, GST and Cash | ✅ | They are shown under the party picker on the line. |
| GST or Cash must be selected | ✅ | Nothing is picked at first. Saving without a choice shows "Select GST or Cash for the party". The server refuses it too. |
| The party's balances shown separately | ✅ | **GST Balance: ₹… Dr/Cr** and **Cash Balance: ₹… Dr/Cr**. The selected one is in bold. |
| The selection decides the ledger | ✅ | GST posts to the party's GST ledger and Cash posts to its Cash ledger. |
| One party with a GST line and a Cash line on the same side | ✅ | This is allowed. It posts one GST journal and one Cash journal. |

### C. Add Expense and Add Income

| Point | Status | What happens |
|-------|--------|--------------|
| Only Cash is available | ✅ | The GST tab is greyed out and cannot be picked ("Cash only (GST not available)"). The server refuses a GST expense / income line. |
| Correct Cash ledger and Profit & Loss | ✅ | The journal is posted as Cash with its category. Dr Expense lowers the profit and Cr Income raises it. |

### D. Add Bank

| Point | Status | What happens |
|-------|--------|--------------|
| No GST / Cash option | ✅ | You pick only the bank or Cash account, which shows its balance. |
| Correct bank ledger | ✅ | Dr adds money and Cr takes money out (checked against the balance). |

### E. Accounting and ledgers

| Point | Status | Notes |
|-------|--------|-------|
| A GST party line goes to the GST ledger, a Cash line to the Cash ledger | ✅ | Each journal carries its own bill. The entry's other ledger does not change. |
| GST and Cash kept separate | ✅ | One journal never mixes GST and Cash. A GST party line goes against a GST party line or a bank. A Cash party, expense or income line goes against a Cash party line or a bank. |
| Lines that cannot be posted are refused | ✅ | For example, Dr Party (GST) / Cr Party (Cash) shows "₹… cannot be posted …" on the form and on the server. Nothing is saved. |
| Best pairing | ✅ | For example, Dr Sharma (GST) 600 + Freight 400 / Cr HDFC 600 + Verma (Cash) 400 posts Sharma↔HDFC as GST and Freight↔Verma as Cash. |
| Total Debit = Total Credit before saving | ✅ | Same as round 69. |
| Party, GST, Cash, Bank, Expense, Income ledgers and P&L | ✅ | Checked in `scripts/round70_check.js`: balances, profit, edit (GST → Cash moves the amount between the party's two ledgers) and delete (all journals removed). |
| No duplicates or missing postings | ✅ | Each entry's journals add up to its total. Saving the same entry twice is blocked. An edit replaces the old journals. |
| Same party on both sides | ✅ | Refused, even with GST on one side and Cash on the other. |
| Pending, Print, list and entry view | ✅ | A party line shows "(GST)" or "(Cash)". |
| Older entries | ✅ | Round 69 entries read their lines with the entry's own bill and post exactly as before. A round 69 app that sends one Account still works. |

## 2. AI Assistant: challan creation

| Point | Status | What happens |
|-------|--------|--------------|
| Bill type not understood → ask for it | ✅ | First question: Tax Challan or Cash Challan. |
| Then Date, Party Name, Product Details | ✅ | They are asked in that order, and only when they are missing. |
| Details from a PDF, image or chat are used automatically | ✅ | Everything the message or document gives is filled in, with no field-by-field confirmation. You see one final form. |
| Rate from the document / message | ✅ | It is used as given. With no rate, the product's saved rate is used. With no saved rate either, the line is left for the admin to fill in at approval. |
| No "Keep or Change rate" question | ✅ | Removed for challans. |
| No "GST Inclusive or Exclusive" question | ✅ | GST Inclusive by default. "plus GST", "GST extra" or "exclusive" in the message makes it Exclusive without asking. |
| The admin can change details at approval | ✅ | The Approve window has a new **Edit details** button. It opens the challan form, where you can change rates, the GST Inclusive / Exclusive switch, the party, products and anything else. After saving, the Approve window opens again. A missing rate can still be typed straight into the Approve window. |
| Rest of the workflow unchanged | ✅ | Purchase, direct sale (still needs every rate) and quotation are unchanged. Vehicle, driver, Discount / Claim, photo reading and the final Confirm step work as before. |

## Tests

- Backend: `node scripts/round70_check.js .` passed 30 of 30. The round 63–69 checks all pass. Round 63's challan checks were updated for the new no-question flow.
- App: `flutter test` passed 183 tests, 3 skipped, including the new `test/round70_test.dart` (7). `flutter analyze` shows no errors.
