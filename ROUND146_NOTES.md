# Round 146 – desktop keyboard, Global Search, Ledger and Debtors & Creditors fixes

App version 1.0.148 (build 150). **Backend and app both change** (one small backend change: the Account Ledger's STP
filter). Round 146 includes rounds 136 to 145.

## Deploy
1. Backend: `account_backend_round146.zip` → `npm install` → restart (no database change, no new .env value).
2. Windows: build from `plywood_flutter_round146.zip` as before (`flutter build windows --release`).
   Phone: `Accounting_1.0.148.apk` / `SmartVyapari_1.0.148.apk` (same package id and saved signing key as 1.0.147, so
   it installs over it as an update).
3. Checks: `node scripts/round146_check.js .` (backend, no database: 8 checks) and `flutter test test/round146_test.dart`
   (7 tests).

## 1. Global Search (Find, Ctrl + F) – keyboard
- As soon as results show, the **first result is picked** (purple box and the ↵ mark).
- **↑ / ↓** move the pick (Page Up / Page Down jump 6), the list scrolls with it. **Enter opens** the picked entry.
- The cursor stays in the search box the whole time, so you can keep typing to narrow the results; a click on a filter
  chip (All / Party / Challan / … / STP) or on empty space in the search no longer takes the cursor away.
- Enter pressed straight after typing (before the short pause) searches first, then opens the first result.
- Moving the mouse over a result picks it too; Esc closes the search.

## 2. Global Search – Cash / STP entries
- New result type **STP**: every entry that puts money into or takes money out of the STP account (cash in hand) and is
  not a receipt / payment – expenses, incomes, transfers (STP ↔ bank), general entries in STP, the STP opening balance.
  Found by the other side (expense / income category, party, bank), the number, the narration, the amount, or by
  typing "STP" / "Cash". A click / Enter opens it over the STP ledger.
- Receipts and payments are also found by their account: "STP" (or "cash") lists the receipts taken and payments made in
  STP; a bank's name lists the ones through that bank.
- The search now looks through **all entries**: since round 119 only the rows of parties already opened were on the
  device, so many entries (Cash / STP ones above all) could never be found. The search loads all entries when it opens
  (a small "Loading all entries…" line shows meanwhile; results fill in when they arrive).
- In GST mode STP stays hidden, as everywhere else.

## 3. Party Ledger – Tab to the Custom date range
- **Tab** goes through the period choices (All → Till Today → Till Yesterday → **Custom**); Enter / Space picks one.
- Picking **Custom** (keyboard or mouse) puts the keyboard straight into the **From** date. Type the date (5, 5/12 or
  05/12/2026), ↑ / ↓ change it by a day, Space / F4 opens the calendar. **Tab** goes on to the **To** date.
- Same on the Day Book: picking "Single date" / "Date range" puts the keyboard in the date box.
- Date boxes everywhere in the desktop app can now be reached with Tab and typed into (before, only inside entry forms).

## 4. Account Ledger – STP filter
- **Bill type › STP** now shows only the money that went through STP: **payments made in STP and receipts received
  in STP** (also STP expenses, incomes, transfers and general entries paid / received in STP).
- No longer shown under STP: STP challans / sales, receipts or payments of an STP bill that went through a **bank**,
  general-entry journals between parties. A payment made in STP for a GST purchase is now shown (it is STP money).
- Totals, opening / closing, Share PDF, Export and the Debit / Credit lists follow the same filter.
- Server: `GET /api/reports/ledger?…&via=Cash` (the app also still sends `bill=CASH`, so an older server keeps the old
  list). The party ledger's GST / STP cards are not changed (they are the STP **bill** balance).

## 5. Keyboard after mouse clicks (desktop app)
- A click on a button, a choice or a tab gives it the keyboard, so Tab / the arrows go on **from what was clicked**
  (before they went on from wherever the keyboard had been, or from the top of the page). No ring is drawn after a
  click until a key is pressed.
- A click on a row of a list (Ledger, Challans, Day Book …) puts the keyboard on that list at that row: ↑ / ↓ go on
  from it, and it is back on that row when the entry that opened is closed.
- When a click leaves nothing with the keyboard (a table cell, empty space, out of a text box), the control under the
  click gets it; else the control that had it last (if still on the screen); only then the first control of the page.
- If the keyboard is ever lost, any **arrow key** brings it back at once to that control.

## 6. Debtors & Creditors – Receivable / Payable filters
- The filter tabs are now **Receivable / Payable / Both** – on the party list **and on the category rows** (the page
  opened from the Dashboard's Outstanding receivable / payable cards opens on that filter).
- Category rows with Receivable show only the debtors and the amount to receive; Payable only the creditors and the
  amount to pay.
- A click on a category's **To receive** / **To pay** amount opens that category's receivable / payable parties.
- **Print, Download and Share print only the filtered data**: Receivable prints a "RECEIVABLE" report with only the
  parties to receive from (and its totals); Payable likewise. Both prints the full report as before. The filter is
  written on the report.

## 7. General Entry – party search
- The search at the top of each General Entry section showed only the first 10 matches in book order (each party
  counted twice – GST and STP), so a party could be missing when other names matched first. Now every match is listed
  (up to 60, in a list that scrolls with ↑ / ↓), **best first**: a name that starts with what was typed, then a word of
  the name that starts with it, then the rest.
- A party is also found by its company, code, mobile numbers, city and area / category.

## Checks
- `flutter analyze`: no errors (the same 3 old warnings). `flutter test`: all pass except the old round 66 "desktop Day
  Book layout" test (as before). Round 116's Debtors & Creditors test now expects the new "Receivable (3)" tab name.
- Backend: `node scripts/round146_check.js .` – 8 checks pass.
- Not tested here: a real Windows build (built and tested on Linux with Flutter 3.50.3) or a phone.
