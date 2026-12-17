# Round 134: AI quantities, no "add more products?", Dashboard order, WhatsApp payment reminders, Edit Party, Monday batches

## Deploy
1. Backend: `account_backend_round134.zip` (copy it over the current folder; no `.env`, `.secrets/` or `storage/` in it).
   - No migration and no `.env` change. `npx prisma generate`, then `pm2 restart`.
   - The payment reminders use the existing `wa_statements` table (kind `due`).
2. App: version **1.0.136+138** (`plywood_flutter_round134.zip`, APK `plywood_accounts_1.0.136.apk`). Same signing key as
   1.0.129 to 1.0.135: it installs over 1.0.134 / 1.0.135. Build the Windows / Linux app from the zip as before.
3. Checks: `node scripts/round134_check.js .` (no database, 42 checks). Every older `scripts/round*_check.js` gives the
   same result as on round 133 (two older checks changed on purpose, see the end).

## 1. AI: the exact quantity of every product line (Pending Challan, SPH Orders, AI Assistant)
**Cause.** All three read the message through the same reader (`challanFlow.readTextAI`): the rules read each line, the AI
model reads it too, and the rules' qty is put on the model's line *of the same name*. The rule lines were kept in a map by
product name, so when one product was written twice (`7205 SF .72 Liner 05 pc` and `… 02 pc`) the map kept only the
last line (qty 2) and gave it to **both** lines. VED 409 also got 2, and every line showed × 2.
**Fix.**
- Each line keeps its own qty: line 1 of a name takes rule line 1 of that name, line 2 takes rule line 2, in order. When
  the model wrote a name a little differently, the line in the same place is used. A qty the model copied from another
  line is replaced by the qty written on that line.
- A product written twice stays as two lines (same qty or a different one). Lines are never merged.
- A line that starts with a saved product's name (`VED 409 2 pcs`) takes that product, and 409 is never read as the rate
  or the qty. Before this fix, one of the readings took "VED" × 2 @ ₹409.
- Party, unit and rate matching are unchanged: the party is matched to the saved one (`Kamal Shyam Plywood` → `Shyam
  Plywood Kamal`), and the rate is the one written, else the saved selling price.
- Your example now reads: VED 409 × 2 @ ₹611 · 7205 SF .72 LINER × 5 @ ₹218.3 · 7205 SF .72 LINER × 2 @ ₹218.3.

## 2. No "Would you like to add more products, or is that all?"
- Pending Challan and SPH Orders (Dispatch): never asked. All the products in the message are taken and the challan goes
  on (Tax / STP → date → the form with Create / Create + Print).
- AI Assistant: not asked either when the products came with the message. It is still asked when products are added one
  by one in the chat (no products in the first message).
- Also fixed: the challan's Activity › AI conversation no longer shows the raw `{"ok":true,"message":"Challan …"}` bubble.
  The AI's own message after it says the same thing.

## 3 + 4. Dashboard (desktop, web and phone, the same order)
- Row 1: Challan · Day Book · Stock in Godown · Due Debtors (30 & 40 Days) · Locked Debtors (50 to 60 Days)
- Row 2: Outstanding Receivable · Outstanding Payable · Receipt · Payment
- Row 3, GST view: Total Sale · Total Purchase · Bank Balance · GST
- Row 3, GST + STP view: Total Sale · Total Purchase · Bank Balance · STP · GST
- Phone: the same cards two to a row, one after another, so there is no half-empty row in the middle (Locked Debtors
  sits next to Outstanding Receivable). Due Debtors and Locked Debtors show on the phone too.
- **Net Profit** and **Capital** are no longer cards. They are in the left menu under **Reports** (Admin): Net Profit
  opens Reports › Profit & Loss, and Capital opens the Capital page.

## 3a. A new Area / Category made with a party waits for the Admin
- **AI** (AI Assistant: create customer / supplier, edit party): when a Manager gives an Area / Category that no party has
  yet, the party is NOT made. It goes to **Approvals** as "Create customer: … · NEW Area / Category: …", and it is made
  (with the new area) only when the Admin approves it. With an existing area (also a small spelling difference, e.g.
  "pandari" = Pandri) the party is made at once, as before.
- **Manual** (Debtors / Creditors form): a Manager's new or edited party already waits for the Admin (round 56). The
  approval line now says **NEW Area / Category: …** when the area is new, so the Admin sees it.
- The Admin's own saves are made at once, because the Admin is the approver.

## 5. WhatsApp Payment Due Reminder (template `payment_due_reminder`)
- Who: Debtors whose oldest unpaid challan is **40 days** old or more and who are not locked yet (under 60 days), with a
  WhatsApp number and something to pay. Suppliers and Personal parties get no reminder.
- When: **Monday, Wednesday and Friday at 9:00 AM** (India time). One reminder per party per day. If the server was off
  at 9:00, it catches up later that day (until 9 PM), and a party already reminded that day is never sent to again.
- Until: day 59. At 60 days the account is locked exactly as before (`dueStop`, not changed), and the reminders stop.
  The reminders never change or delay the lock.
- The message (MSG91 bulk API, from your number, language `en`, no header):

  | Value | What we send | Example |
  |---|---|---|
  | body_1 | party name | Shiv Shakti Jaipur Himansu Bhai |
  | body_2 | outstanding amount (GST + STP) | ₹12,500.50 |
  | body_3 | days the payment is pending | 45 |
  | body_4 | the date the account will be locked (60 days) | 01/01/2027 |
  | body_5 | Warm Regards text from Settings (empty = company name) | Shree Timbers |

  Suggested template text (use this order when you create / edit it in MSG91):
  *"Dear {{1}}, your payment of {{2}} is pending for {{3}} days. Please clear the pending payment at the earliest. If it
  is not cleared, your account will be locked on {{4}} (60 days). Thank you, {{5}} Team"*
- Admin panel: **Settings › WhatsApp Message Settings › Payment Due Reminder – Mon, Wed, Fri 9:00 AM**
  - an on / off tick (on by default) and Warm Regards + Save (body_5)
  - the rule, how many parties are due 40 to 59 days now, and the next run date
  - **View parties**: each party with days pending, lock date, amount and its last reminder (Sent / Failed and the reason)
  - **Send now**: sends today's reminders at once. A party already reminded today gets nothing again.
- Every reminder is on **Administration › WhatsApp Activity** with the type **Payment Due Reminder**. MSG91's delivery
  report updates it (Sent / Delivered / Read / Failed). A send MSG91 did not take is tried again on the next hourly
  check that day, up to 3 times.
- Until MSG91 / Meta approve `payment_due_reminder`, the reminders show as Failed in WhatsApp Activity. Untick it in
  Settings if you want to wait.

## 6. Debtors & Creditors: Edit Party
- In each party's ⋮ menu (phone) and its action icons (desktop), after Details: **Edit Party**. It opens the same Edit page
  as Debtors / Creditors and saves the same way. It is shown only to a user who may edit customers (Debtors) or
  suppliers (Creditors).

## 7. Monday statements in batches of 100
- The Monday 8:30 AM `party_statement_template` run now sends **100 parties at a time** (340 = 100 + 100 + 100 + 40;
  250 = 100 + 100 + 50). A batch starts only after the previous one has finished, with a 5 s pause between batches.
- A failed message is written on its row in WhatsApp Activity (Failed + reason) and in the WhatsApp API log. A failure in
  one batch never stops the next one. The hourly catch-up on Monday sends again only the parties that failed (up to
  3 tries).
- No party gets the statement twice: each party is in one batch only, and the once-only row (party, that Monday) is
  checked before every send.
- The API log has one line per batch (`weekly statements batch 2 of 4: 100 parties – 99 sent, 1 failed`), and the
  Activity Log line says how many batches ran.

## Older checks whose expectations changed on purpose
- `scripts/round102_check.js`: the test chat no longer answers "done" to the "add more products?" question, because
  that question is no longer asked.
- `scripts/round131_check.js`: "R / Remove removes the product" now runs as the Admin. Without the "more?" step the answer
  goes on to the final form, which checks the user's rights.
