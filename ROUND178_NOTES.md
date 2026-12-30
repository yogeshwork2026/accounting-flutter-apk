# Round 178 – app 1.0.178 (build 183) + backend

Four requests, one build: point 17 (Party-wise Product Rates, saved party details), point 18 (lists keep their place
after an edit), point 19 (three debtor cards, PDF, reminders) and the Manager's Add / Edit / Delete ticks for
Party-wise Product Rates. Built on round 177, so everything up to it is included.

## Deploy
1. Backend: upload `account_backend_round178.zip`. Keep your `.env`, `uploads/` and `storage/hindi-names.json`, then
   run `npm install`, then `npx prisma migrate deploy`, then restart. **No migration and no `.env` change.**
2. App: install `Accounting_1.0.178.apk` / `SmartVyapari_1.0.178.apk`. Same key and package as before, so they
   install over 1.0.177 (or older).
3. MSG91: no new template. Check once that `payment_due_reminder` uses its variables in this order (point 19 below).
4. Deploy the server and the app together. The Manager party-rate ticks and the new debtor cards need both.

## Point 18 – lists keep their place after an edit (whole app)
**Cause.** Every save anywhere bumps the app's "data changed" signal. Every list then loaded again:
- On a phone, a list that had loaded more rows as you scrolled went back to **page 1** (rule from round 11). A long
  list shrank to its first 10–30 rows, jumped to the top, and the rows you had scrolled to were gone.
- The Party Ledger (rule from round 165) also reset its dates to **All** whenever a page opened on top of it (an
  entry, its Edit) was closed. That was Rahul's example.
- Party Summary, Product Summary and a party's challans / purchases on its Details page cleared their list and
  showed a spinner, then loaded only the first 20 again.
- The Product Ledger and the Dashboard's debtor-card list did not update at all after an edit.

**Now.**
- The page number stays. All the rows already shown come again **in one call** (up to 200 rows a call), replacing
  the rows on screen. Every row gets its new details, a deleted row leaves, and the totals and balances are the
  server's new figures. A long list is fetched in a few calls of 200.
- **Order:** rows already on screen keep their order. An edited row stays where it was even if its new date would
  sort it elsewhere. A new row goes where the server puts it, for example a new receipt at the top. The Day Book,
  the account statement and the Product Ledger keep the server's order, because their date groups and running
  balances depend on it.
- **Filters, search, tabs, selected dates and scroll position stay.** There is no spinner over a list that is
  already on screen.
- **Party Ledger:** open an entry, edit it, save, Back → the same Custom dates, the same GST / STP / Total card,
  the same entries loaded and the same scroll place. The entries and the balance cards reload once for the edit, so
  the running balance and closing figure are correct. Closing the ledger, or going to another page from the menu,
  still opens it fresh next time (round 156).
- Pages covered: Receipts, Payments, Expenses, Incomes, Transfers, General Entry, Purchases, Quotations, Challans and
  Sales (all tabs; round 71 had done it for Pending only), Debtors / Creditors lists, Debtors & Creditors, Products &
  Stocks, Sales Register, Day Book, statements, Vouchers, Activity Log, WhatsApp Activity, Party Ledger, Product
  Ledger, Party Summary, Product Summary, a party's challans / purchases on its Details page, and the three debtor
  card lists. Incomplete Dealers (round 177) and Today's Sales (round 175) already worked this way.
- The new party-rate lists (point 17) are built from the saved rates on the phone, so they keep their order and
  place after an edit.
- On the computer app, page numbers already stayed on their page (round 65). That is unchanged.

## Point 17 – Party-wise Product Rates, saved party details
- A saved party opens to only the **categories** where a rate was changed, each with how many products. A category
  opens to only its **changed products**. A "changed rate" is a saved party rate (incl. or excl. GST) that differs
  from the product's default selling rate.
- **Share, Edit, Delete** at both levels. Category: share the PDF of that category's rates, edit them all on the
  rate page, or delete only that category's changed rates. Product: share, edit or delete that one product's rate.
  Each action touches only what was picked.
- The first page shows "N categories · N products" for each saved party.

## Point 19 – three debtor cards, PDF, reminders
| Card | Days due | Colour |
|---|---|---|
| Due Debtors (30–45 Days) | 30 to 45 | orange |
| High Due Debtors (46–59 Days) | 46 to 59 | orange, the card blinks |
| Locked Debtors (60+ Days) | 60 and more | red |

- The account lock that stops new challans starts on day 60 and is unchanged. So day 60 is Locked, which is why the
  cards say 46–59 and 60+.
- A party that pays (zero or Cr balance, or back under 30 days) leaves its card at once. An open card list now
  follows this too: the paid party leaves the list and the others stay in place.
- Each card's list has **Share** and **Download PDF** next to the search box. Both ask **All parties** or **Custom
  parties** (tick the ones wanted, with search and Select all).
- **Payment Due Reminder:** the schedule is unchanged (Tue, Thu, Sat 10:30 AM). It goes to the parties of all three
  cards with a WhatsApp number, worked out at the moment of sending, so a party that has paid gets nothing. Creditors
  are not sent reminders.
  - All three cards get the **same** existing `payment_due_reminder` message with the statement PDF. No new
    template and no "account will be locked on (date)" line.
  - The app sends: {{1}} party name, {{2}} amount (₹550), {{3}} days as a number (e.g. 20), {{4}} shop name
    (e.g. SHREE TIMBERS AND PLYWOOD).
  - **Please check in MSG91** that the template body uses {{3}} for the days and {{4}} after "Regards,". The text
    you pasted shows "overdue by 20/12/2026 days": a date there means either that was the template's sample value,
    or {{3}} in the template is placed where the old lock date went. If the live message still shows a date after
    this update, open the template in MSG91 and send me its body with the {{n}} marks.
  - Settings › WhatsApp no longer has a separate Locked Debtors tick.
  - The amount in the message is now the card amount (the total balance).

## Manager permissions – Party-wise Product Rates
- Users › Permissions › **Party-Wise Product Rates** now has all four ticks: Add, View, Edit, Delete (it had View
  only). "Select all" ticks all four.
- **Add**: the Manager can set a rate for a product that has none. **Edit**: change a saved rate (the Edit icons and
  the rate page). **Delete**: the Delete icons and press-and-hold multi-select delete.
- The server checks the same ticks, so a Manager without a tick is refused even from an older app: a new rate needs
  Add, a change to a saved rate needs Edit, a removal needs Delete. A Save that mixes new and changed rates needs both.
- A Manager's party-rate change is saved at once, the same as the Admin's. It does not wait on Approvals, because
  party rates were never part of Approvals. Every change is in the Activity Log with its old and new rates.
- Managers start with no Add / Edit / Delete ticks here. The Admin grants them.

## Files
- App: `lib/pages/common.dart` (`pageKeeping`, `keepRowOrder`, `keepPage`), `parties.dart`, `payments.dart`,
  `expenses.dart`, `transfers.dart`, `purchases.dart`, `doc.dart`, `challans.dart`, `stock.dart`, `statement.dart`,
  `daybook.dart`, `admin_pages.dart`, `activity.dart`, `challan_activity.dart`, `reports_more.dart`,
  `extra_pages.dart`, `details.dart`, `party_summary.dart`, `product_summary.dart`, `product_ledger.dart`,
  `dashboard.dart`, `party_rates.dart`, `core/logic.dart`, `ui/widgets.dart`, `app/shell.dart`.
- Backend: `src/routes/partyRates.routes.js`, `src/lib/roles45.js` (Manager ticks); `reports.service.js`,
  `waDueReminder.service.js`, `whatsapp.service.js`, `lib/modules.js` (point 19).

## Tests
- App: `flutter analyze lib` shows no errors. New `test/round178_test.dart` (12 tests): one call for all rows shown,
  same length, the edited row updated, the order kept, a deleted row leaving, 200-row calls for long lists, the
  fallback for a server with a smaller limit, the Party Ledger keeping Custom dates after an entry is edited over
  it, and the Manager's party-rate ticks. Also `round178_party_rates_test.dart`, `round178_debtor_cards_test.dart`.
  `round156_test` now expects the ledger to keep its dates after an entry is closed (round 178), and still resets
  on another menu page.
- Backend: new `scripts/round178_party_rate_perms_check.js` (17 checks: View only, Add only, Edit only, Delete only,
  Admin). `round178_debtor_cards_check.js` passes. `round169_whatsapp_check.js` had a typing slip in one message
  (it would not start). That is fixed, and it passes. `round134`, `round153` and `round169` checks updated for the
  same message to all three cards. `round177`, `round175` and `round140` checks pass.
- Not tried on a real phone.
