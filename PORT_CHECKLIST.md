# React → Flutter port checklist

Checked against the round-6 backend (unchanged). Every page in the menu now opens a working Flutter screen;
no "coming in the next stage" screens are left.

## Round 2 — your feedback
- [x] Login: theme button works
- [x] Loader text "Loading your data…"
- [x] Category and sub-category create no longer fails (worked around the backend's code lookup, backend untouched)
- [x] Dashboard: Top Debtors, Top Creditors, Cash & Bank, Recent Payments and all graphs removed
- [x] Dashboard: every card opens its module with the dashboard's dates / party; date filters fixed (date picker crash)
- [x] Graphs removed everywhere (Dashboard, Party Ledger, Expenses summary shows plain percentages)
- [x] Desktop: Create forms open inside the app, the top header and left sidebar stay visible
- [x] Activity Log: filter bar reworked for phones, all filters work
- [x] Mobile (APK) redesign:
  - app bar with back arrow and the page title (no breadcrumbs, no page header tile)
  - Android back button goes to the previous page, then exits from Home
  - bottom navigation (Home, Challans, Receipt, Day Book, Menu) and a round + button for Create
  - alerts, create and the account menu (theme, text size, settings, users, server, sign out) as bottom sheets
  - every table shows as cards on a phone (title, amount, label/value pairs, action buttons)
  - pop-ups slide up as bottom sheets; full-page forms use a native app bar with back
  - stat cards two to a row, filters stack, search boxes full width

## Round 3 — your 16 points
- [x] 1. A "Saving, please wait…" loader for every create / update / delete / submit (page loading skeletons unchanged)
- [x] 2. Settings: company name and logo; "Show company name & logo on Cash (Kachha) challan" now really reaches the print (it was never loaded before)
- [x] 3. Settings: second company phone, printed next to the first (needs the round 7 backend)
- [x] 4. Default godown: the admin sets it per user on Users; every user can change their own (drawer / account menu → My default godown). New challan and purchase lines start with it
- [x] 4 / 13. Permissions: the app reloads the user's role and pages from the server at start, on every page open and on pull-to-refresh, so granted pages appear at once. Managers get a Create list for the pages they were given
- [x] 5. Toasts: modern card, on a phone a little lower and at the right
- [x] 6. Desktop dashboard: Party search with Refresh and New Challan on one row, wider party dropdown; Refresh keeps the filters
- [x] 7. Phone dashboard: full-width party picker; pull down on any page to refresh
- [x] 8. Customer / supplier form: the bank dropdown works for every user (an existing bank only; adding banks stays admin)
- [x] 9 / 11. Dropdowns: on a phone they open as a picker sheet above the keyboard; on desktop a tap on an option always selects it
- [x] 10. Purchases / quotations by managers and godown users: every save used to re-send every challan (118 writes), which the server refused for non-admin users, so the entry was lost. Now only real changes are sent, and a refused save keeps the form open with the server's message
- [x] 12. Day Book: the phone page crashed while drawing its tabs (blank screen); fixed. Loads on desktop and phone with every filter
- [x] 14. Offline mode removed: no business data is kept on the device; every page loads from the server when it opens
- [x] 15. Phone: title only in the top bar, tabs as scrollable pills, tighter cards, new app-style login, side drawer with the user's name, role, company and godown (theme, text size, server, sign out live there too)
- [x] 16. Pvc Moulding category + 21 products with opening quantity: backend `npm run seed:pvc -- <server> <admin> <password>`

## Pages
- [x] Dashboard, Day Book
- [x] Categories & Sub-Category, Products & Stocks
- [x] Debtors, Creditors (+ party ledger), Debtors & Creditors report
- [x] Quotations, Challans (new / edit / approve / return / payments / print), Sale without challan
- [x] Purchases (new, accept, alter, reject, view, CSV)
- [x] Receipt (customer payments, cheques in hand, deposit), Payment (supplier payments)
- [x] Opening Balance (date, cash & bank opening balances, edit, delete)
- [x] Expenses, Incomes (categories, Direct / Indirect, register, summary)
- [x] Transfer (cash / bank / OD / UPI), General Entry (party to party, GST / Cash account)
- [x] Ledger, Receivables, Bank Details
- [x] Challan Report (daily / weekly / monthly, expand, CSV, PDF), GST Summary (month-wise, orders, CSV, PDF)
- [x] Reports (P&L, Sales & GST, Expenses, Balance Sheet, Trial Balance, Debtors & Creditors; CSV, PDF), Sales Register
- [x] Users (add, reset password, delete, manager permissions, godown role permissions)
- [x] Settings (company profile + logo upload, bank / OD / UPI accounts, godowns)
- [x] Vouchers (journal entry + day book; hidden from the menu as in React)
- [x] Create menu: Sale, Purchase, Receipt, Payment, Expense / income / transfer, General entry (F5–F9 too)
- [x] Print / PDF for challans, quotations, receipts, payments and the report pages

## Not ported yet (honest list)
- [ ] Purchase "Import from PDF bill" (React uses pdf.js in the browser)
- [ ] Import from Excel buttons
- [ ] AI Assistant page (hidden from the menu in React; needs the backend /ai service)
- [ ] WhatsApp share after approving a challan
- [ ] Voice and camera input
- [ ] Superadmin screens

## Round 4 — APK & software points (needs the round 8 backend)
### UI
- [x] i. No page numbers on the phone: lists load more rows as you scroll ("Loading more…" / "All N records shown"). The desktop keeps its pager
- [x] ii. Tighter spacing on the phone, slightly larger phone text and touch-sized inputs; KPI cards two to a row (Debtors / Creditors too)
- [x] iii. The total card at the end of phone lists is gone (Sales Register and every list)
- [x] iv. A thin progress bar under the top bar whenever the app is waiting for the server (plus the "Saving…" loader for writes)
- [x] v. Phone cards show the key details first; "More details" opens the rest
- [x] vi. Debtors / Creditors cards: name, firm, full address, mobile, GST due, Cash due, area, GSTIN
- [x] vii. Row buttons became one ⋮ button that opens a bottom sheet with the actions
- [x] viii. Page opens no longer reload the whole book (at most once a minute in the background); see "Speed" below
- [x] ix. Debtor / Creditor ledger on the phone: only the GST account and Cash account tiles (tap to filter) and the table, loading more as you scroll
- [x] x. Short inputs (amounts, quantities, dates, codes, GST %, pincode) take half the width on the phone, two to a row
- [x] xi. The server address is no longer shown anywhere. To change it: long-press the logo on the sign-in page (or "Change server" on the connection error screen)
### Functionality
- [x] i. Codes cannot be edited (category / sub-category edit shows the code read-only; party and product codes were already fixed)
- [x] ii. Settings → Company logos: several logos, each ticked "GST invoice" and / or "Cash invoice"; the print uses the ticked one
- [x] iii. Numbers show at most 2 digits after the dot, rounded (tables, cards, quantities, prints). Rates per sq.ft keep their precision inside the forms so totals do not drift
- [x] iv. Purchases tabs: the counts now come from the server with the same filters as the list, so "Accepted (n)" always lists n rows. Challans already worked this way
- [x] v. Settings → Kachha challan company details (name, address, phones, email): printed on Cash challans instead of the company profile
- [x] vi. STP on GST challan approval (admin): the tax challan becomes (total − STP) with GST worked out on that amount, the STP goes to the party's Cash account. Ledgers, dues, receipts, Debtors, P&L (cash sales) and the print follow it
- [x] vii. "Invalid database query parameter or payload structure": now the message names the field; dates typed as dd/mm/yyyy are accepted; numbers sent for text fields are stored as text; an OD limit with commas (5,00,000) is read correctly
- [x] viii. Invoice preview: pinch, double-tap or the + / − buttons to zoom (sharper pages). Export now makes a real Excel (.xlsx) file; on Android the system "Save as" screen opens (Downloads, Drive, WhatsApp…)
- [x] ix. Every dropdown on the phone has a search box (General Entry parties and all others)
### Speed (point 3)
- [x] Backend: the book used by all reports is cached and refreshed only after a write (reports 2–10x faster); responses are gzip-compressed (/data 593 KB → 115 KB)
- [x] App: no full reload on every page open, no double "settle" on save, no redraw when nothing changed. Release APK / desktop builds are faster than the debug builds used for testing

## Round 9 — APK points (needs the round 11 backend)
- [x] i. Challan / quotation / sale without challan: no GST % input on a line. The product's GST % (Products & Stock) is used and shown read-only next to the rate. A Tax challan has **Inclusive GST / Exclusive GST** (Inclusive by default). Inclusive: the rate you type has GST in it, the total is qty × rate exactly, GST is worked back out of it. Exclusive: as before, GST is added on the rate. Older challans open as Exclusive and keep their totals. The rate hints (selling price, last rate, avg cost) are shown with GST when Inclusive
- [x] i. Invoice print: "Rate (incl. GST)" or "Rate (excl. GST)" column, "GST on rates: Inclusive / Exclusive" in the totals and a one-line note on how the GST was worked out
- [x] ii. Categories & Sub-Category: tap a category (card on the phone, row or "Products" button on desktop) → Products & Stocks with only that category's products (sub-categories included); "Show all" clears it on the phone
- [x] iii. Dashboard "Stock in godown" opens Categories & Sub-Category (users without that page still get Products & Stocks)
- [x] iv. Categories: stock count shows "piece" after the number
- [x] v. Mic button in every text / number input, search box, dropdown search and prompt on the Android app: tap, speak, the value is typed in (numbers for number fields, digits for phone / mobile, capitals for GSTIN / PAN / vehicle no). Uses the phone's Google voice typing; not shown on desktop

## Round 10 — app + desktop points (backend round 12 recommended; round 11 still works)
- [x] i. Phone bottom bar: the last button opens **Purchase** instead of Menu (the menu is the ☰ on the home page). A user without Purchases keeps Menu
- [x] ii. The round + (Create) button shows on the Dashboard only
- [x] iii / ix. Products & Stocks, Categories and Sub-categories: Sq.Ft products show stock in sq.ft (with the pieces under it); piece products unchanged. A category with both shows "120 piece · 1,920 sq.ft"; Excel export has both columns
- [x] iv. Share as PDF (Android share sheet → WhatsApp, mail…; desktop opens the PDF preview with Share / Save / Print): Account ledger, Debtor / Creditor ledger (phone and desktop), a product's stock, the listed / filtered products, a category's or sub-category's stock
- [x] vi. New challan: "Exclusive GST" is greyed out (Inclusive only). An older Exclusive challan opened for editing keeps both choices so its totals do not change
- [x] vii. Challan line: under the rate it says "per sq.ft" for a sq.ft product (plus the price of one piece) and "per piece" for a piece product (plus the price per sq.ft when the product has a size). "Rate per" is fixed on per piece and read-only
- [x] viii. Product form: "Selling price per … (₹, incl. GST)" (text only)
- [x] x. Users: the "Godown roles" button is gone; every Godown Manager / Godown Worker has a **Permissions** button for that one person (Can create / Can view). Someone never set keeps the role's old permissions. Enforced on the server (round 12 backend)
- [x] xi. Product form: with Primary unit Sq.Ft the opening rate reads "Rate per square feet (₹)"
- [x] xii. Desktop (Windows / Linux app): Category dropdown before Product on challan / quotation / sale lines; every list loads more rows as you scroll (no page buttons, serial numbers run on); ledgers and bank details start from the oldest entry like the phone; plus everything above
- [x] xiii. Debtor / Creditor opening balance: no "Capital – no bank / cash change" choice; "Paid from / Received in" is required when there is an amount. A party saved earlier with Capital keeps it
- [x] xiv. Dashboard "Stock in godown": "Unit: n pcs" (piece products) and "Sq.ft: n" (Sq.Ft products) shown apart

## Round 11 — speed and corrections (no backend change; use backend round 12)
- [x] Add product on a challan (1,700 products): stock for the product list is worked out in one pass of the book and kept until the book changes (it used to scan the whole book once per product, on every key press); product options, category filter and product look-ups are cached; the product dropdown asks the server for 5 products at a time
- [x] Products kept in pieces / sheets: no sq.ft under the quantity, no "per piece" note under the rate, no "Rate per" choice, no sq.ft on the challan line, the invoice or the stock list (older lines priced per sq.ft still show it)
- [x] Sale without challan: Exclusive GST disabled, like a new challan (phone and desktop)
- [x] Dashboard and every list reload by themselves after any save or delete (+ menu entries, General Entry delete …); lists start again from page 1 so a deleted row does not stay on screen
- [x] Categories: skeleton until the categories and stock are in (one draw, no jump); phone "All" shows each category as one card with its sub-categories inside
- [x] Phone back: Categories → Products → back → Categories → back → Dashboard (no double Categories)
- [x] Products & Stocks: skeleton until the server's first page arrives (no longer draws all 1,700 products first)
- [x] Desktop: no Refresh / New Challan on the Dashboard; dropdown lists open upwards or shrink so they are never cut off at the bottom of the window
