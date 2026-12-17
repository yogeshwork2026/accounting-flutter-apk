# Round 136 – Pending Challan / SPH Orders: Create and Create + Print every time · Debtor Aging colours

App version 1.0.138 (build 140). Backend and app both changed: deploy the backend first.

## Deploy
1. Backend: `account_backend_round136.zip` over the current folder. No migration, no `.env` change.
   `npx prisma generate`, then `pm2 restart`.
2. App: `plywood_flutter_round136.zip`, APK `plywood_accounts_1.0.138.apk` (same signing key: installs over 1.0.137).
3. Checks: `node scripts/round136_check.js .` (no database, 13 checks). `flutter test test/round136_test.dart` (3 tests).

## 1. Pending Challan and SPH Orders – Create / Create + Print for text, photo and PDF
- Cause: a challan made from a **normal text message** was saved by the server on its own as soon as the AI had it
  ready, so the thread never showed Create / Create + Print. Only photo / PDF orders stopped for them.
- Now every AI challan stops with its details and the two buttons, whatever the order was (text, photo, PDF), in both
  Pending Challan and SPH Orders:
  - **Create** – makes the challan as before (Pending approval).
  - **Create + Print** – makes the challan, then its print opens by itself (2 copies).
  - **Make Any Changes** is there too.
- If Create is pressed and something still has to be fixed, the AI's message is shown above the challan again
  (no loop, nothing saved).
- Note: a text order is no longer saved without a tap. This is the change asked for.

## 2. Debtor Aging and Debtors & Creditors – name colours and Locked
Rules (unchanged numbers, Debtors and Creditors alike): 30 days orange · more than 40 red · more than 50 blinking ·
60 days **Locked** (no new challan / purchase unless the admin makes it).
- **Every Personal category** is left out now ("Personal", "Personal A/c", "Staff Personal" …), not only a category
  named exactly "Personal". "Personalised …" is not Personal.
- Debtors & Creditors (opened from the Outstanding receivable / payable cards): every row now comes from the server
  with the party's due step, worked out on the whole book (not the chosen period). The names show orange / red /
  blinking on the phone cards and the desktop table, and a red **🔒 Locked** tag after the name at 60 days. Before,
  the colours showed only when the phone held the whole book, and the phone card never blinked or showed the lock.
- Debtor Aging (Receivables: Unpaid bills and Party-wise 0–30 / 31–60 / 60+): the same colours, blinking and Locked tag.
- The Due Debtors / Locked Debtors dashboard lists and every other party name with a due step show "Locked" in words
  now (it was only a small lock icon).
- Server: `GET /api/reports/debtors-creditors` and `GET /api/reports/receivables` rows carry `dueDays`, `dueSince`,
  `dueLevel` (orange | red | blink | lock) and `locked`.

## Where the due days come from (for testing)
Nothing is stored: the days are worked out each time.
- Debtor: today − the `date` of the party's **oldest Approved challan that still has money due** (table `challans`,
  not deleted, not a return). Receipts (table `vouchers`) clear the oldest challans first.
- Creditor: today − the date of the oldest purchase bill / opening credit not yet covered by payments (table `vouchers`).

To test (today 17-12-2026), take a debtor that is not in a Personal category and has one unpaid approved challan:
```sql
-- 55 days → blinking (use INTERVAL 65 DAY for Locked)
UPDATE challans SET date = CURDATE() - INTERVAL 55 DAY WHERE no = 'GST-2026-27-XXXX';
UPDATE vouchers SET date = CURDATE() - INTERVAL 55 DAY WHERE challan_id = (SELECT id FROM (SELECT id FROM challans WHERE no = 'GST-2026-27-XXXX') t);
```
Then `pm2 restart` (the server keeps the book in memory until the next write) and pull to refresh in the app.

## Checks
- Backend: `node scripts/round136_check.js .` – 13 checks pass. Round 98, 99, 100, 116, 131–135 checks still pass.
- App: `flutter test` – everything passes except the old round66 "desktop Day Book layout" test (same as round 133–135).
