# Round 66: desktop pagination, Day Book and Dashboard layout, Outstanding Receivable / Payable split, phone Approvals tabs

Round 66 builds on round 65. It has **no new migration**. Update the app **and** the backend, then restart the server. The new page numbers on Approvals and the Ledger need the round 66 backend. With an older server, Approvals pages the list in the app and the Ledger shows only the latest entries.

Files:
- `plywood_flutter_round66.zip`: the app.
- `account_backend_round66.zip`: the backend.

**Where each change applies:**
- Sections 1–6 apply only to the Windows and Linux app, at a window width of 700 px or more. The phone APK keeps loading more rows as you scroll, exactly as in round 65.
- Section 7 is in the backend, so it applies everywhere: desktop, phone and the AI assistant.
- Section 8 applies only to the phone APK.

## A. Desktop application (Windows & Linux)

| # | Point | Status | What changed |
|---|-------|--------|--------------|
| 1 | Dashboard: From / To on one line | ✅ | **From** and **To** are now one unit, so they can never be split onto separate lines. The date boxes are a little narrower (104 px) and slightly shorter, with smaller text and a smaller calendar icon. The Party box is a little narrower on the Dashboard. In a window about 1,300 px wide or more, the period buttons, From, To and Party all fit on the first row. In a narrower window, From and To move down together onto the next line, side by side. In a very narrow window the period buttons scroll sideways instead of being cut off. Other pages keep their date boxes as before. |
| 2 | Approvals: page numbers | ✅ | **Waiting, Approved, Rejected and All** each have **‹ Previous · 1 2 3 … · Next ›**, the **Show 10 / 25 / 50 / 100** limit and an **S No** column that carries on across pages. Changing tabs goes back to page 1. Approve, Reject, Cancel and View work as before. |
| 3 | Day Book | ✅ | Row 1: period type, the **Year dropdown** (the separate "Year" label is gone), the date boxes for Single date / Date range, Search and Export PDF, all lined up on one row. The **Entries, Receipts, Sales and General entries cards are removed**. The tabs below still show each count. The 12 months stay on one row, and the **dates of the month are now in two rows** (1–16 and 17–31 in a 31-day month), lined up column by column. |
| 4 | Ledger: page numbers | ✅ | The **Ledger** page and the **Party Ledger** have page numbers and the Show N limit. **Page 1 holds the latest entries** (newest first, as before), and the last page holds the oldest entries with the opening balance. Every entry appears once, none is repeated or missing, and the running balance is the same as in the full ledger. Clicking the Closing card opens page 1, and clicking the Opening card opens the last page. A voucher's Dr and Cr lines are never split across two pages. The GST / Cash columns, balances and calculations are unchanged. |
| 5 | Debtors & Creditors: limit fixed | ✅ | The list always showed 30 rows and ignored the limit. It now follows **Show N**, and S No carries on across pages (page 2 at 10 a page starts at 11). Next, Previous and page numbers work, and changing the limit goes back to page 1. **Customers** and **Suppliers** had the same 30-row problem, which is also fixed. |
| 6 | Pagination everywhere | ✅ | See the list below. |

### Point 6: what was checked and changed
- **"Show N" on every list.** Some lists hid the limit, and it is now offered on every desktop list. These are Challans, Sales, Purchases, Quotations, Receipts, Payments, Transfers, General Entry, Expense, Income, Vouchers, Day Book, Activity, Stock, Customers, Suppliers, Debtors & Creditors, Approvals and the Ledgers. A new limit applies to every list and goes back to page 1.
- **Lists that ignored the limit, now fixed:**
  - Stock / Products (always 30)
  - Customers / Suppliers (always 30)
  - Debtors & Creditors (always 30)
  - Expense, Income, Transfer and General Entry lists, and the bank / account statements (always 50)
- **S No was wrong after page 1 when the limit was not 10, now fixed:** Receipts, Payments, Purchases, Quotations and Vouchers.
- **Lists that had no pages at all, now numbered:**
  - Receivables
  - Sales Register
  - Categories
  - Users
  - Opening balance list
  - GST Summary's orders and invoices
  - Pending Actions (Negative stock, Incomplete dealers)
  - The **Pending approval** and **Deleted** tabs of every module
  - Deleted purchases
  - Cheques waiting to be deposited

  On these pages the totals row is still the total of the whole list.
- **Left as they are:**
  - Challan Report, whose rows are grouped and expand under each period.
  - The Godowns list in Settings, which is a short list.
  - Detail pop-ups (one challan's items, one request's fields).
  - Dropdowns, which already load 10 at a time as you scroll.

## B. Accounting logic: Outstanding Receivable and Outstanding Payable (everywhere)

A party's **GST balance and Cash balance are now looked at separately** before the party is put in a list. Before, they were added together and the party went on one side only.

| GST balance | Cash balance | Outstanding Receivable (Dr) | Outstanding Payable (Cr) |
|---|---|---|---|
| We have to receive | We have to pay | ✅ the party, with its **GST** amount | ✅ the party, with its **Cash** amount |
| We have to pay | We have to receive | ✅ the party, with its **Cash** amount | ✅ the party, with its **GST** amount |
| We have to receive | We have to receive | ✅ the party, **combined total** | not shown |
| We have to pay | We have to pay | not shown | ✅ the party, **combined total** |

- The two same-side rows follow your answer on the decision card ("Same side as the balance"). In your original table they were swapped. The rule is in one place (`src/lib/outstanding.js`, `SAME_SIDE`), so it can be switched with one word if ever needed.
- If one of the two balances is nil, the party goes on the side of the other one, with that amount.
- **The rule is used everywhere:**
  - the Dashboard's Outstanding receivable and Outstanding payable cards (GST and Cash split included)
  - Debtors & Creditors: the Debtors, Creditors and Both tabs, the category rows, the PDFs and the server PDF
  - the General Entry's party balances
  - the AI's "customers with dues", "top debtors" and "supplier payables"
- A party with one balance to receive and one to pay is shown **twice in the Both tab**, once as "To receive" and once as "To pay". The category counts and "All parties" still count it once.
- **Not changed:**
  - the Party Ledger, which still shows the GST and Cash entries separately, exactly as before
  - the Ledger's calculation and display
  - every party balance
  - the Customers / Suppliers balance column
  - the bill-wise Receivables page

## C. Phone APK: Approvals tabs

| Point | Status | What changed |
|-------|--------|--------------|
| Tabs fill the row | ✅ | **Waiting, Approved, Rejected and All** now share the whole width evenly, with no blank space on the right. On a very small screen the labels shrink slightly instead of being cut off. This was checked at 320, 360 and 412 px wide. Only the phone's Approvals page uses this. Other phone tab rows are unchanged. |

## Checks
- **Server:** `node scripts/round66_check.js .` runs 27 checks, all passing, with no database needed. They cover:
  - every row of the table above
  - the Dashboard totals matching the Debtors / Creditors lists
  - the Party Ledger being unchanged
  - the Ledger's page numbers: 25 entries at 10 a page means 3 pages, page 1 is the latest, every entry appears once and in order, the running balance is the same, and the phone's answer is unchanged
  - Approvals paging on all four tabs, Show 25, and the plain list for the phone

  `round63_check`, `round64_check` and `round65_check` still pass.
- **App:** 158 tests pass and 3 are skipped as before. 7 of them are new in `round66_test`:
  - Dashboard From / To on one line at 800–1,500 px
  - other pages unchanged
  - whole lists paged, with S No carrying on and a row click opening the right row
  - the phone showing every row
  - Show N on every Pager, with a new limit going back to page 1
  - the Day Book layout
  - the phone Approvals tabs at three screen widths

  `flutter analyze` shows no errors.
- **Limit:** there is no MySQL, Windows / Linux desktop or phone here, so these changes were not run end to end on your data. The layouts were checked in widget tests at desktop and phone sizes. After updating, please check Dashboard, Approvals, Day Book, Ledger, Party Ledger and Debtors & Creditors on the desktop app, and Approvals on the phone.
