# Round 133: Share Statement on WhatsApp, Monday statements, category names in approvals, Create + Print, AI Sq.Ft

## Deploy
1. Backend: `account_backend_round133.zip` (copy it over the current folder; no `.env`, `.secrets/` or `storage/` in it).
   - `npx prisma migrate deploy` (one new, additive migration: `20270109100000_round133_wa_statements`, a new table
     `wa_statements`)
   - `npx prisma generate`, then `pm2 restart`. No .env change (the MSG91 key, PUBLIC_API_URL and webhook secret are
     the ones you already have).
2. App: version **1.0.131+133** (`plywood_flutter_round133.zip`, APK `plywood_accounts_1.0.131.apk`). Same signing key
   as 1.0.129 / 1.0.130: it installs over 1.0.130. Build the Windows / Linux app from the zip as before.
3. Checks: `node scripts/round133_check.js .` (no database, 23 checks). App: `flutter test test/round133_test.dart`.

## Before the WhatsApp statements can go out
They use the MSG91 template `party_statement_template` (see below). Until it is approved:
- Share Statement sends, but MSG91 / Meta refuse the message (it shows as Failed on WhatsApp Activity).
- The Monday job is OFF by default. Tick it in Settings › WhatsApp Message Settings once the template is approved.

## 1. Share Statement – Debtors & Creditors, Debtors, Creditors
- ⋮ menu → **Share Statement (WhatsApp)** on all three pages (Debtors & Creditors: next to Print / Download / Share;
  Debtors and Creditors: a new ⋮ next to New customer / supplier).
- Step 1, parties: **All Parties** (every party of the list on screen: the category you are in – All Categories by
  default – the Debtors / Creditors / Both tab and the filters) or **Custom Parties** (tick parties, with search, All /
  None). Parties without a mobile number are shown in amber and are left out.
- Step 2: **GST**, **STP** or **GST + STP** (STP choices only in the GST + STP view), and the period From – To, the
  last 90 days by default.
- The PDF: company, party, then each chosen ledger: opening balance on the From date, every entry of the period
  (Date · Type · No · Particulars · Debit · Credit · Balance), totals, closing balance. At the end the **current
  outstanding as on today** of the chosen ledger(s) (GST + STP: GST, STP and the total) – whatever the dates picked.
- The figures come from the same Ledger the app shows (the server's statement of the party, GST / STP book).
- The app does not wait: the server sends one message after another (0.3 s apart) and each one is on
  Administration › WhatsApp Activity.

## 2. Every Monday at 8:30 AM (India time)
- The previous week's statement (Monday to Sunday), GST + STP, with the current total outstanding, to every party that
  has a WhatsApp number AND had an entry that week or has a balance today (a party with nothing to say is skipped).
- Once only per Monday (a restart or a second server sends nothing again). A restart on Monday after 8:30 and before
  9 PM makes up for that Monday.
- Off until the Admin ticks **Weekly Statement** in Settings.

## 3. Settings and WhatsApp Activity
- Settings › WhatsApp Message Settings: one on / off tick for every message the software sends – Challan Approved,
  Birthday, Anniversary, **Share Statement**, **Weekly Statement (Monday 8:30 AM)** – with the template name and
  language for the two statement ones.
- Administration › WhatsApp Activity: types **Statement** and **Weekly Statement** next to the others; each row shows
  the party, number, status (Sent / Failed / Pending, then delivered / read from MSG91's report), the ledger, the period
  and the outstanding that was sent, and who sent it.

## 4. Admin › Approvals: category name
- View: a product request shows the category NAME (it showed the id). Edit: Category is a dropdown of category names.

## 5. Pending Challan and SPH Orders: Create / Create + Print
- The AI challan's buttons are now **Create** and **Create + Print** (also "Checked – Create + Print" and in Make Any
  Changes). Create + Print makes the challan, then opens its print with **2 copies** and the print dialog opens by
  itself. A Copies box (1–5) is on that print screen.

## 6. AI: new product – Sq. Ft. per unit
- Asked only when the unit is Sq.Ft (it was already so in the step-by-step questions). Now also: the AI's opening
  "Optional: …" list no longer names it for other units, and the AI tool itself is told never to ask it for Pcs /
  Sheet / other units (and drops a value given for them).

## MSG91 template: party_statement_template (set as the default)
- Name `party_statement_template`, language `en`, no namespace, Document header (the PDF).
- body_1 party name · body_2 From date · body_3 To date (dd/mm/yyyy) · body_4 current outstanding · body_5 your company
  name (Settings › Company profile).
- body_4 holds only the chosen ledger(s), on ONE line (WhatsApp refuses a line break inside a value):
  GST → `GST balance ₹500.00 Dr` · STP → `STP balance ₹200.00 Dr` · GST + STP → `GST balance ₹500.00 Dr, STP balance ₹200.00 Dr`
  (Dr = the party owes, Cr = advance).
- Nothing to type in Settings: the name is the default. Just keep "Share Statement" ticked, and tick "Weekly
  Statement" once the template is approved.
## Older tests whose expectations changed on purpose
- App `round100_test`: the button texts "Save as shown" / "Checked – Save" are now "Create" / "Checked – Create"
  (updated in the test).
