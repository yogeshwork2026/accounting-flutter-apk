# Round 159 – Full Activity Log (A to Z), Manager filter, Purchase gets the Challan fields (app 1.0.161+164)

Phone / desktop app + backend. Tested on a local MariaDB database and in the app's tests. Not yet tried on a real phone,
a real Windows PC or the live server.

## Deploy
1. Backend: `account_backend_round159.zip` → `npm install` → `npx prisma migrate deploy` → `npx prisma generate` → restart.
   One new, additive migration: `20270114100000_round159_activity_purchase_fields`
   - `activity_logs`: new columns `action`, `module`, `page`, `record_id`, `record_label`, `details` (JSON) and two indexes
     (`shop_id, at` and `shop_id, user_id, at`) so a page of the log is read fast however long the log gets.
   - `purchase_invoices`: `transport` (the Freight amount), `claim`, `bilty_photo`.
   No new .env value. `ACTIVITY_AUDIT=off` turns the new detailed logging off (not needed normally).
2. Phone: `Accounting_1.0.161.apk` / `SmartVyapari_1.0.161.apk` (same signing key as before, installs over 1.0.160).
   Play Store: `playstore/SmartVyapari_1.0.161_build164_playstore.aab` (version code 164, live server preset).
   Windows: build from `plywood_flutter_round159.zip` (`flutter build windows --release`).
3. Checks: `node scripts/round159_check.js .` (backend, no database: 19 checks) and `flutter test test/round159_test.dart` (7 tests).

## 1. Activity Log – complete record of every user
Recorded now, each with the user, role, date and time:
- **Login** (with the device: app / browser) and **Logout**.
- **Page views**: every page a user opens (Dashboard, Challans, Purchases …), once per page change.
- **Create / Edit / Delete / Restore** of every record that goes through the server: Challan, Sale, Quotation, Purchase,
  Payment / Receipt / Expense / Income / Journal and other vouchers, Transfer, Party, Product, Category, Bank, Godown,
  User, Party rate, Area / Category, Expense / income heads, Company settings, Bilty photos, WhatsApp sends, imports.
- **Messages** (Pending Orders / SPH Orders chat): sent, edited (old and new text), deleted (the deleted text).
- A Manager's change that waits for approval: "Sent for approval: …" with the values asked for; when the Admin approves
  it, the saved change is logged again "(approved by …)".
- Changes made by the **AI Assistant** and from **group orders** (challan, quotation, purchase, voucher).
- Other actions the app reports (shared, printed …) stay as before.

**View screen** (tap any entry, or the View button): user, date and time, page, module, record, and
- Delete: the whole deleted record (all its fields and product lines) as it was.
- Edit: **What changed** (field – before – after, and product lines added / removed / changed), then the full record
  Before and After.
- Create: the new record with all its values.
- One save that changed several things (e.g. a challan and its sale entry) is one entry; the rest is listed under
  "Also changed in this save".

The details are a copy kept in the log itself, so they stay after the record is edited again or deleted. Passwords,
tokens and secret keys are never written to the log. Entries made before this update have only their message (the
View screen says so).

Save messages ("Saved challan …") are no longer sent by the app as separate entries, because the server now logs the
save itself with its values (no double entries).

## 2. Activity Log – Manager filter and pagination
- **User** dropdown (searchable): All users (default), then every Manager, then the Admins. Picking one shows only that
  user's activity.
- **Action** dropdown: All actions, Login / Logout, Page views, Create, Edit, Delete, Other.
- The list is read one page (20 rows) at a time from the server; the phone and desktop load more as you scroll. The
  list no longer carries the big details – they are read only when an entry is opened.
- The Admin sees everyone's activity; any other user only their own.

## 3. Purchase – the same product fields as a Challan
(Quotations already have all of these since round 154: Create new product, Bilty photo, Freight amount, Claim /
Discount – nothing changed there.)
New Purchase and Edit Purchase now have:
- **Create new product** next to **Add product** (for users who may add products). The new product is added as a line.
- **Freight amount** box (GST at the highest GST % of the products on a GST bill, as on a challan).
- **Other expenses** stays exactly as it was (its own box, same math). Freight and Other expenses are shown as two
  lines on the totals, details and print.
- **Claim / Discount** tabs above the box (₹ or %): Discount takes off the products (as before), Claim adds to them.
- **Bilty photo** (camera / gallery with crop) on Add and Edit, and View Bilty / Add Bilty on the purchase details.
  Same storage and rules as a challan (a Manager may add one; changing or removing is the Admin's).

How it is stored: the Freight is saved inside the purchase's existing freight / other-expenses amount (so every total,
ledger entry, stock value and GST report stays exactly the same) and the new `transport` column says how much of it is
the Freight. Older purchases open with all of it as Other expenses, as before.

## Checks
- Backend: `node scripts/round159_check.js .` – 19 checks pass. Rounds 150–158 checks still pass. Tried on a local
  database: login, logout, page view, product / party / challan create, edit (before → after) and delete, a manager's
  edit sent for approval and approved, chat message send / edit / delete, purchase with Freight + Claim.
- App: flutter analyze – no errors. New `test/round159_test.dart` (7 tests) passes. Full suite: 503 pass, the same 3 old failures as round 158 (round 112 ×2, round 66 Day Book layout).
