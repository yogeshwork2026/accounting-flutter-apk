# Round 69: General Entry as a Debit / Credit journal, and Challan Claim / Discount

Round 69 builds on round 68. Update the backend **and** the app, run the migrations, then restart the server.

Files:
- `plywood_flutter_round69.zip`: the app.
- `account_backend_round69.zip`: the backend.

## Database change (needed)

- **New:** `20261129100000_round69_challan_claim` adds one column to challans: `claim` (true = Claim, false = Discount, default false).
- **From round 68, if not run yet:** `20261128100000_round68_ge_from_expense` makes the General Entry From party optional.

Run `npx prisma migrate deploy`, then `npx prisma generate`, then restart. Existing challans stay Discount and their totals do not change. Until the migration is run, a Claim is not saved (the server leaves the column out).

The new General Entry needs **no** database change. Its lines are kept in the existing JSON columns.

## 1. New General Entry (Debit / Credit)

### A. UI structure

| Point | Status | What you see |
|-------|--------|--------------|
| 1. Credit (Cr.) – To | ✅ | First section, with **Add Party · Add Expense · Add Income · Add Bank**. |
| 2. Debit (Dr.) – By | ✅ | Second section, with the same four options. |

### B. Selection and functionality

| # | Point | Status | What happens |
|---|-------|--------|--------------|
| 1 | Nothing open or selected by default | ✅ | Both sections start empty with "Nothing added yet". |
| 2 | All four options in both sections | ✅ | |
| 3 | Clicking an option opens its fields | ✅ | Party picker / expense category / income category (each with ➕ new category) / Bank or Cash (with its balance), plus the amount. |
| 4 | Several options together | ✅ | For example Add Party and Add Bank on the same side. You can add any number of lines on either side. |
| 5 | Sections independent | ✅ | Each side has its own lines and its own total. |
| 6 | Nothing opens by itself | ✅ | |

The "Bank" option lists **Cash** and every bank / OD / UPI account, with its balance.

### C. Accounting (Tally rules)

| Line | Debit (Dr) – By | Credit (Cr) – To |
|------|-----------------|------------------|
| Party | Owes you more / you owe them less | Owes you less / you owe them more |
| Expense | Expense up, **profit down** | Expense down, **profit up** |
| Income | Income down, **profit down** | Income up, **profit up** |
| Bank / Cash | Money comes in | Money goes out |

- **Total Debit must equal total Credit** before saving. A bar shows Total Debit, Total Credit and the Difference, with one-tap buttons to add the difference on the short side. The server checks it again.
- The form shows "Profit goes up / down by ₹X" before you save.
- Each entry has one GE number. It is posted as balanced journals: Dr account / Cr account, all with that number. Account (GST / Cash) chooses which account of each party is used.
- **Ledgers updated:** Party ledger (one line per entry with its amount), Expense and Income ledgers (under their category), Cash ledger and Bank ledger (money in / out, the Day Book keeps these as separate rows), and the P&L and Balance sheet.
- **Refused, with a message:**
  - Debit ≠ Credit.
  - The same account on both sides, or twice on one side.
  - An unknown bank or category.
  - Paying out more than the Cash / bank balance (the same check as the Payment form).
  - An expense or income line with no party or bank on the other side, for example Dr Rent / Cr Commission only. Our books hold two-sided entries with one category each, so two categories cannot share one posting. Add a party or bank line, or use two entries.

**Examples (all checked):**
- Dr Greenply / Cr Cash ₹1,000: Cash ₹5,000 → ₹4,000, payable ₹8,000 → ₹7,000, profit unchanged.
- Dr Rent ₹300 + Dr Greenply ₹200 / Cr HDFC ₹500: profit −₹300, HDFC −₹500.
- Dr Sharma / Cr Commission ₹400: profit +₹400, Sharma owes ₹400 more.
- Dr Cash / Cr Freight ₹100: profit +₹100 (expense recovered).

### Existing General Entries

Entries saved before round 69 keep their posting and open in the older From / To form for editing. A new entry always uses the Dr / Cr form. The AI assistant's General Entry is unchanged.

## 2. Challan Create: Claim and Discount

| Point | Status | What changed |
|-------|--------|--------------|
| Two tabs above the box | ✅ | **Claim** and **Discount**. |
| Discount selected by default | ✅ | New challans and every existing challan. |
| Tab name above the box | ✅ | The box label is "Discount (₹)" or "Claim (₹)" (or %). |
| One input field | ✅ | One box for both. The ₹ / % switch is kept. |
| Discount | ✅ | Taken off the total (−). It cannot be more than the products. |
| Claim | ✅ | Added to the total (+). |
| Switching tabs | ✅ | The totals update at once. |
| Saved data | ✅ | The amount / % is saved as before, plus `claim` = true / false. Totals, GST, profit, the party ledger and the print all use it. The view and the print show "Claim + ₹X" or "Discount − ₹X". |

**Example:** products ₹1,000 · Discount 500 → ₹500 · Claim 500 → ₹1,500 · Claim 10% → ₹1,100. On a GST bill with rates including GST, the claim is spread over the products like the discount, and GST is worked out on the amount after it.

**AI challan:** the AI now has the same box. Say "discount 500", "5% discount", "claim 500" or "500 ka claim". The final form has **Discount / Claim** (Discount by default) and the amount. The summary shows the line and the right total. It uses the same maths and saved fields as the manual form.

## Checks
- **Server:** `node scripts/round69_check.js .` runs 38 checks, all passing, on an in-memory database. They cover every General Entry example above, the ledgers, profit and P&L, Cash and Bank, each refusal, edit and delete, old entries unchanged, Claim / Discount maths, and the AI challan (claim 500, discount 500, 5% discount, and the saved challan). `round63_check` to `round68_check` still pass.
- **App:** 176 tests pass and 3 are skipped as before (9 new in `round69_test`). `flutter analyze` shows no errors.
- **Limit:** no MySQL, desktop or phone here, so not run end to end on your data. Please try one Dr / Cr entry with a bank line and one challan with a Claim after updating.
