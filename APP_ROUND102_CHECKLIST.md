# App round 102 (needs backend round 102)

Files: `plywood_flutter_round102.zip` (app), `account_backend_round102.zip` (backend, no migration – replace and
restart), `apps/plywood-accounts-round102.apk`. Windows: build on Windows / CI from the app zip (same build files as
round 101).

## Purchase & AI Assistant (desktop and phone)

| # | Asked | Done |
|---|---|---|
| 1 | Purchase print like the Challan print | Same layout as the challan print: title bar, company block, bill details box, Supplier / Supply row, item table (HSN, Qty, Rate excl. GST, Taxable, GST %, Amount), amount in words, a totals box (Total Qty, Taxable value, CGST + SGST or IGST, Round off, Grand total), then the payment rows the challan way: one row per payment ("STP paid · PAY-12 (05-12-2026)", "Bank paid · HDFC …"), advance adjusted, **Total paid** (only when there is more than one row) and **Balance due**. No separate STP Paid / Bank Paid / Total Paid block any more. |
| 2 | AI GST / STP confirmation | A photo / PDF that does not say GST or STP is never taken as STP (the Jindal bill was read as "Type: STP"). **GST mode:** "The current software mode is GST. Do you want to create this entry in GST mode?" is asked first. **GST + STP:** GST or STP is asked. The reading card shows "Bill type: not shown on the bill – I will ask GST or STP". Only a bill that shows GST, or itself says Cash Memo / Estimate / Kachha / STP, is taken as that. |
| 3 | PDF with 54 products gave 49 | Every row of every page is read: the AI counts the rows, reads again when some are missing, then asks only for the missing S.No; a text PDF's own rows are used when they add up to the bill. If any row still cannot be read the reply says "only 49 of the 54 item rows … add them on the form" and the card shows "(the bill shows 54)". |
| 4 | AI purchase qty in PCS / SQFT | The document's unit is kept and worked out like a manual purchase: 12 pcs of an 8x4 laminate (Sq.Ft product) at ₹800 a sheet → 384 sq.ft × ₹25 = ₹9,600; 100 sqft → 100 sq.ft; 64 sqft of a Pcs board → 2 pcs × ₹1,600. |
| – | Screenshot 3 | "1 Chalan create karo Gautam Buddh bhap party name hai product Hai 72 linear white mate aur quantity Hai 5" → a **Challan** for **Gautam Budh Baap** with **.72 Linear White Matt × 5** (it was creating a new product). GST mode asks the mode first; GST + STP makes it STP (Gautam Budh Baap is an STP party). |

## Desktop app only (Windows / Linux) – keyboard entry

Nothing below runs on the phone app: every part checks that it is the desktop app, and the phone screens are drawn as
in round 101.

| # | Asked | Done |
|---|---|---|
| 1 | First input focused, Tab / Enter next | General Entry, Receipt, Payment, Challan and Purchase: the cursor is in the first input when the page opens. **Enter** or **Tab** → next input, **Shift + Enter / Shift + Tab** → previous, in screen order (delete buttons and icons are skipped, the microphone too). The text of a field is selected when you come in, so typing replaces it (Tally). |
| 2 | Tally-like shortcuts | **Enter on the last input → "Accept? Yes / No"** (Y or Enter saves, N or Esc stays). **Ctrl + S** or **Ctrl + Enter** saves, **Alt + N** adds products / lines. The F1 list shows them all. |
| 3 | Whole entry by keyboard | **Dropdowns** open by themselves when the cursor comes in; type to search, ↑ / ↓, Enter picks and goes on, Tab picks what you typed. **Party** (Customer / Supplier / GE party) is a type-to-search dropdown in place of the selection page. **Date:** type 5, 5/12, 05/12/2026 or 051226 and Enter; ↑ / ↓ a day; F4 or Space opens the calendar. **Tax / STP** and **GST / STP** choices: ← / → or Space. **Product selection:** the search has the cursor, ↑ / ↓ choose, Enter ticks, Ctrl + Enter adds; back on the form the cursor is on the new line's Qty. |
| 4 | General Entry search | A search between "Credit (Cr.) – To" and its (+), and the same in "Debit (Dr.) – By". It finds parties (GST and STP shown as two results), expense heads, income heads and bank / cash accounts, each with its category ("Party · GST · Debtor", "Expense", "Bank" …). Enter or a click adds the line filled in (the amount still short on that side is put in) and the cursor goes to its Amount; Enter there goes back to the same search for the next line. Enter on an empty Credit search → the Debit search; on an empty Debit search → Narration → Accept?. |
| 5 | Dropdowns by keyboard | See 3. F4 still opens / closes a dropdown, Esc closes it. |
| 6 | Same on all five pages | General Entry, Receipt, Payment, Challan (also Sale / Quotation, which use the same form) and Purchase. |

## Tests

* App: `flutter test` – 253 pass, 3 skipped. New: `test/round102_keys_test.dart` (8 tests: typed dates, the GE search
  list, the phone app has no search, a whole General Entry by keyboard with Accept?, Receipt party dropdown + Shift + Tab,
  first input / Tab on Challan, Purchase and Payment) and `test/round102_print_test.dart` (purchase print rows). The one
  failure (`round66 desktop Day Book layout`) was already failing in rounds 89–101.
* `flutter build linux --release` and `flutter build apk --release` built with no errors.
* Backend: `node scripts/round102_check.js .` – 21 checks pass; rounds 91–101 checks still pass.
