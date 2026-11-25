# Round 68: General Entry From → Add Expense, and profit checked everywhere

Round 68 builds on round 67. It has **one small database change** (below). Update the backend **and** the app, run the migration, then restart the server.

Files:
- `plywood_flutter_round68.zip`: the app.
- `account_backend_round68.zip`: the backend.

## Database change (needed)

One new migration: `prisma/migrations/20261128100000_round68_ge_from_expense`. It makes the **From party** column of General Entries optional, because an entry can now take its whole amount from an expense with no From party:

```sql
ALTER TABLE `party_transfers` MODIFY `from_party_id` VARCHAR(36) NULL;
```

Run `npx prisma migrate deploy` (or `npm run migrate:deploy`), then `npx prisma generate`, then restart. No data changes. Every old entry stays as it is.

## 1. From section (Received)

| Point | Status | What changed |
|-------|--------|--------------|
| Add Party | ✅ Unchanged | Amount received from the party. |
| Add Expense | ✅ New | The From box ("From parties / Expenses", *Received*) now has **Add Party** and **Add Expense**. You can use both together, and use either as many times as you need. An expense line asks for an expense category (with ➕ new category) and an amount. |
| From → Expense adds to profit | ✅ | The amount is taken **out of** that expense, so the expense goes down and **profit goes up**. |

**How we read "From → Add Expense" (please confirm):** this is an expense you paid that is now recovered or charged to someone, for example freight you paid, then charged to the customer, or a cost a supplier agreed to bear. In the books it is **Dr the To party / Cr Expense (that category)**.

- An expense on the From side can only go to a **To party**. From Expense → To Expense or From Expense → To Income has no party to post to (both sides would be expense / income), so the form refuses it with a clear message. The same category on both sides is refused too.
- **Example:** From Freight ₹500 → To Sharma Traders ₹500. Freight expense ₹500 lower, profit +₹500, Sharma Traders owes ₹500 more. Cash and Bank do not change.
- **Example:** From Sharma ₹1,000 + Freight ₹300 → To Greenply ₹1,300. What you owe Greenply goes down by ₹1,300, Sharma's due goes down by ₹1,000, and profit goes up by ₹300.

## 2. To section (Paid)

| Option | Status | Effect |
|--------|--------|--------|
| Add Party | ✅ Unchanged | Amount paid to the party (Dr To party / Cr From party). |
| Add Expense | ✅ Unchanged | Profit goes down (Dr Expense / Cr From party). |
| Add Income | ✅ Unchanged | Profit goes up (Dr From party / Cr Income). |

## 3. Profit calculation and where it shows

| Place | Status | Result |
|-------|--------|--------|
| General Entry form | ✅ New line | "Profit goes up / down by ₹X: +From expense, +income, −expense", worked out before you save. |
| Profit & Loss (Reports) | ✅ Checked | A From expense lowers that expense category, so net profit goes up. To expense / To income work as before. |
| Expenses page and register | ✅ Checked | A From expense shows as a **credit** (minus) under its category. |
| Balance sheet (retained profit) | ✅ Checked | Uses the same totals as the P&L. |
| **Dashboard** | ✅ **Changed** | The profit card used to show only the **profit on sales** (sale rate − average cost). It did not change with **any** expense or income, manual or General Entry. It is now **Net profit** = profit on sales − expenses + incomes for the period, with "Sales ₹ · Exp ₹ · Inc ₹" under it. Tap it to open the P&L. With an older server the card shows the old figure. |

The P&L is still the exact figure (it values stock as opening and closing stock). The dashboard card is a quick view built from the sales margin, so the two can differ slightly when stock changed.

## 4. Ledgers

| Ledger | Status | What it shows |
|--------|--------|---------------|
| To party's ledger | ✅ | One line per entry (Debit). With several From lines it lists "From: Sharma Traders ₹1,000, Freight (expense) ₹300". |
| From party's ledger | ✅ Unchanged | Its own amount (Credit). |
| Expense account / register | ✅ | Credit under the category, "General entry GE-…: expense Freight charged to …". |
| Day Book, General Entry list, Pending / Print, detail page | ✅ | The From expense is named "Freight (expense)". The detail page has a "From parties / Expenses" table. |
| Edit / delete | ✅ | The journal changes or goes with its entry. It can only be edited on the General Entry page, like the other General Entry lines. |
| Trash restore | ✅ Fixed too | A deleted General Entry now keeps **all** its journals in the trash. Before this round, restoring an entry with an **income** line (round 64) lost that line. |

## Unchanged General Entry behaviour (checked)

Entries with no From expense are paired and posted exactly as before (round 60 order). This covers party, expense and income lines, several From parties, and the duplicate-save guard. The AI assistant's General Entry still uses a From party only. From Expense is on the manual form.

## Checks
- **Server:** `node scripts/round68_check.js .` runs 33 checks, all passing, with no database needed. It runs the real General Entry code on an in-memory database. It checks the journals, each rule, the profit (+₹500, +₹300, and a mixed entry: +300 −200 +300 = +₹400), the P&L, the party balances and ledgers, Cash unchanged, edit and delete, and that the old kinds post as before. `round63_check` to `round67_check` still pass.
- **App:** 167 tests pass and 3 are skipped as before (8 new in `round68_test`). Three `round60_test` checks were updated for the new From buttons and wording. `flutter analyze` shows no errors.
- **Limit:** there is no MySQL, Windows / Linux desktop or phone here, so this was not run end to end on your data. After updating, please make one From Expense → To Party entry and look at the party ledger, the Expenses page, the P&L and the Dashboard card.
