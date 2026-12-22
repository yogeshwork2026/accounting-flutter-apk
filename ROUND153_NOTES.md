# Round 153 – Party categories with Admin approval, Account Name, Share Statement, Back steps (version 1.0.155, build 157)

Phone and desktop app + backend. Not yet tried on a real phone, a real Windows PC or the live MSG91 account.

## Deploy
1. Backend: `account_backend_round153.zip` → `npm install` → `npx prisma migrate deploy` → restart.
   One new, additive migration: `20270111100000_round153_party_areas_account` (a new column `parties.account` and a new
   table `party_areas`). No new .env value.
2. Phone: `Accounting_1.0.155.apk` / `SmartVyapari_1.0.155.apk` (same package id and saved signing key – installs over
   1.0.154). Windows: build from `plywood_flutter_round153.zip` (`flutter build windows --release`).
3. Checks: `node scripts/round153_check.js .` (backend, no database: 35 checks) and `flutter test test/round153_test.dart`
   (7 tests).

## 1. Area / Category: a dropdown, and new categories wait for the Admin (manual and AI party forms)
- The Area / Category box on the Debtor / Creditor form (new and edit) is now a **dropdown** of the existing categories
  (the ones your parties already have – today the 5 you see on Debtors & Creditors) plus any new one the Admin approved.
- Under it: **Create New** → a name box and **Create**.
  - A Manager's new category goes to the **Admin for approval** (a push to the Admin, and a yellow
    "New Area / Category · N waiting" box at the top of **Approvals** with Approve / Reject). The Manager sees
    "Category … sent to the Admin for approval".
  - Until it is approved it shows in the dropdown as "Churu · waiting for Admin approval"; picking it shows
    **"This category has not yet been approved by the Admin."** and it is not taken. The server refuses a party saved
    with it too (409, same message), so it cannot slip in from another device.
  - Once the Admin approves it, it is in the dropdown for everyone. A rejected one cannot be used (its reason shows).
  - The Admin's own Create New is approved at once and picked (the Admin is the approver).
- **AI Assistant** (create customer / supplier, edit party): the same list; its "Create new" sends the category to the
  Admin the same way. A Manager who types a new or waiting category in the chat gets the same message and the party is
  not made until the category is approved (round 134's "the party waits in Approvals with the new category" is replaced
  by this). An existing category (also a small spelling difference) works at once, as before.

## 2. Account Name (GST / STP) on the party
- New optional dropdown **Account Name** on the Debtor / Creditor form (Address section, next to Area / Category):
  Not set (GST by default) · GST · STP. It is also in the AI party form and on the party's Details.
- **Receipt** and **Payment** forms: when the party is picked (or the form opens for a party, e.g. from its ledger),
  the Account starts on the party's Account Name – STP → STP account, GST or not set → GST account. It is only the
  starting choice: the Account can still be changed on every entry.
- The AI Receipt / Payment use it too (they no longer ask "which account?" when the party has an Account Name).
- In the GST-only view the STP default is not used (only GST exists there).

## 3. ₹0.00 warning on Payment and Receipt
- When the Account picked has a balance of ₹0.00 while the other account has a balance, a yellow note shows right
  under the Account box, e.g. *"The selected GST account has a balance of ₹0.00, while the other account (STP) has a
  balance of ₹10,000.00."* It changes as soon as the Account is changed. Only a note – saving is not stopped.
- Receipts use the account's outstanding (the "due" figure the dropdown shows); Payments the party's balance on that
  account (the "payable" figure). Also on the edit forms of a receipt / payment. Not shown in the GST-only view.

## 4. Debtors & Creditors – Receivable / Payable tabs and their ⋮ menu
- The Receivable / Payable / Both tabs now share one row equally (no tab cut off on the phone, as in the screenshot),
  each with its count of parties under the name; the selected tab is a white card (green Receivable, amber Payable).
  The same bar is used on the category rows and on the party list.
- A **⋮** at the end of that row: **Share Statement (WhatsApp)**, **Print**, **Share** (phone; Download on the computer)
  – for exactly the parties the open tab shows (its category, Receivable / Payable / Both, search and filters).
- Share Statement: the usual window (All Parties / Custom Parties, GST / STP / GST + STP, period) opens with the
  `party_statement_template`; each party gets **its own** statement PDF on its own WhatsApp number (as before).
  New: after **Send on WhatsApp** the window stays open and shows the **sending status** – Sending / Sent / Delivered /
  Failed, and each failed party with its reason (no number, refused by Meta …), with **Send again to failed**. It can be
  closed at any time; the sending goes on and everything is still on Administration › WhatsApp Activity.

## 5. Debtors & Creditors – Back goes one step at a time
- Every change inside the page is a step: tab (Receivable / Payable / Both), category, category rows ↔ party list.
  The back arrow, the phone's Back button and Backspace (desktop) undo them one by one, newest first, and only then
  leave the page: Dashboard → Debtors & Creditors → Receivable → Payable → Back = Receivable → Back = the page as it
  opened → Back = Dashboard.

## 6. WhatsApp `payment_due_reminder` – updated template with the statement PDF
- The message now has the party's **account statement PDF** as the document header (header_1) – the same statement as
  Share Statement: GST + STP, the last 90 days (covers the 40–59 days the payment is due), with the current outstanding.
- Values, as in the MSG91 code you sent: `header_1` the PDF (filename + link) · `body_1` party name · `body_2`
  outstanding (GST + STP, e.g. ₹12,500.50) · `body_3` days pending (e.g. 45) · `body_4` the date the account will be
  locked (dd/mm/yyyy). Namespace `f9f5334b_1ff3_4698_b402_c4c52fe1bba2`, language `en` / deterministic, from
  919358500150 (or your number in Settings). The old `body_5` (Warm Regards) is no longer sent, and its box is gone from
  Settings › WhatsApp for this template.
- **Assumption:** body_1 … body_4 keep the meaning and order the reminder already had (party, outstanding, days, lock
  date). If the approved template text uses them differently, tell me the text and I will change the order.
- Same days and rules as before (Mon / Wed / Fri 9:00 AM, 40–59 days, once a day, lock untouched). The PDF is kept only
  until WhatsApp has downloaded it. If the PDF cannot be made, that party's reminder is not sent and WhatsApp Activity
  says why.

## Checks
- Backend: `node scripts/round153_check.js .` – 35 checks pass (categories, the party save check, AI, Account Name,
  the reminder body, the PDF, the Share Statement status). round 133 / 134 checks still pass (round 134's updated for
  the new template and the new category rule).
- App: flutter analyze – no errors. New `test/round153_test.dart` (7 tests). Full suite: the older tests that
  checked the old area box, the D&C tabs and the reminder's body_5 were updated and pass; the only failure left is the
  round 66 "desktop Day Book layout" test, which already failed before this round.
- APKs: Accounting_1.0.155.apk and SmartVyapari_1.0.155.apk, versionCode 157, same signing certificate.
