# Round 137 – Debtors & Creditors colours, Due Debtors search, General Entry STP → GST

App version 1.0.139 (build 141). Backend and app both changed: deploy the backend first.
Round 137 includes round 136. If round 136 was never deployed, deploying this round brings it in too.

## Deploy
1. Backend: `account_backend_round137.zip` over the current folder. No migration, no `.env` change.
   `npx prisma generate`, then `pm2 restart`.
2. App: APK `plywood_accounts_1.0.139.apk` (same signing key, installs over 1.0.137 / 1.0.138).
3. Checks: `node scripts/round137_check.js .` (5 checks) and `node scripts/round136_check.js .` (13 checks).

## 1. Debtors & Creditors – party name colours
- The colours come from the server's rows (round 136): every row of Debtors & Creditors / Receivables carries the
  party's due step. A server without round 136 sends none, and a phone without the whole book then had nothing to
  colour with. That is what the screenshot shows (Nanda Hardware: 37 days on Due Debtors, black on Debtors & Creditors).
- Now the app also uses the Dashboard's **Due Debtors / Locked Debtors** lists (the same server rules), so a name is
  coloured whenever the Dashboard shows that party, even before the whole book is in.
- Rules: 30 days orange · more than 40 red · more than 50 blinking · 60 days red **🔒 Locked** tag. Personal
  categories are left out.
- Server: the answer tag now includes the day, so the colours move on at midnight without any save.

## 2. Due Debtors / Locked Debtors – search bar
- A search box at the top of the list (Dashboard › Due Debtors (30 & 40 Days) and Locked Debtors). Type part of the
  party name (or the area). Every word must match, in any order.

## 3. General Entry – STP → GST for the same party
- Cause: the form and the server treated the party as ONE account, so the same party on Credit (STP) and Debit (GST)
  was refused ("On both Debit and Credit – an account can be on one side only").
- Now a party's STP and GST are two ledgers: **Cr party (STP) / Dr same party (GST)** saves. Posting: Dr party (GST) /
  Cr Cash and Dr Cash / Cr party (STP), same amount, so Cash nets to zero. The party's STP balance goes down and the
  GST balance goes up by the amount. The reverse (GST → STP) works the same way.
- The same party in the **same** ledger on both sides is still refused.
- Example from the screenshot: Balaji Plywood, Cr STP ₹1,00,000, Dr GST ₹1,00,000 → STP ₹1,51,134 Dr → ₹51,134 Dr,
  GST ₹1,32,000 Dr → ₹2,32,000 Dr.

## Checks
- Backend: round 137 (5) and round 136 (13) checks pass. `round70_check` test 7 changed on purpose (STP → GST of one
  party is now saved and checked: GST +₹100, STP −₹100). Its other 3 failures are the same as on round 135, and so are
  the failures of round64_check and round69_check.
- App: `flutter test` passes, except the old round66 "desktop Day Book layout" test (same as before).
