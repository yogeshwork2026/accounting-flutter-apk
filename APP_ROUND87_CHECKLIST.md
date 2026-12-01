# App round 87 checklist – Approvals Alter, Pending Challan time, group chats, AI suggestions, ledger edit, banks

Backend first: replace the code and restart (no new migration). Then install the new app on every phone / PC.
Optional once: `node scripts/fixAiChallanTimes.js --apply` puts the old AI-made challans on the right time.

## 1. Alter on the Approvals page (Admin)
- [ ] A Manager saves a General Entry → Admin › Approvals › Waiting shows it with **View · Alter · Approve · Reject · Delete**.
- [ ] Alter → the General Entry form opens over the Approvals page, filled with the Manager's entry.
- [ ] Change the amount / party → Save entry → "Request changed" and the Approve box shows the NEW figures.
- [ ] Approve → the entry is in the books with the changed figures (once). Cancel instead → it keeps waiting, changed.
- [ ] Same for Receipt, Payment, Transfer, Expense, Income, Purchase and Quotation requests.

## 2. Pending Challan time (IST)
- [ ] Pending Orders › Dispatch → AI makes the challan → Challans › Pending shows the real India time (e.g. 3:50 pm, not 9:20 pm).

## 3. Edit / Delete for everybody
- [ ] A Manager sees Edit and Delete on every message (also the Admin's and other Managers') in Pending Orders and SPH Orders.

## 4. AI suggestions
- [ ] Type "3102 DG-SYG" when only "3101 DG-SYG" exists → the AI thread shows **3101 DG-SYG** as a button to pick
      (with Create new as the last choice). Picking it goes on with that product.
- [ ] A party name slightly wrong → close party names as buttons.

## 5. Party Ledger edit (Admin)
- [ ] Ledger of a party → every entry has an Edit pencil (phone: at the end of the line; desktop: Action column).
- [ ] Edit → the entry's form → Update → "Sent to Approvals" → the ledger does NOT change yet.
- [ ] Approvals › Approve → the ledger and balances show the new figures.

## 6. Group chat layout
- [ ] Every message box is the full width of the chat, all the same size (yours with a small gap on the left, others on the right).

## 7. Dashboard counts
- [ ] Pending Challan / SPH Orders cards: Dispatch Remaining = messages in that group without a challan; Pending Challan =
      challans made from that group still Pending. Send / delete / dispatch / approve → the numbers change at once.

## 8. Bank accounts by amount
- [ ] New Transfer: type an amount → "From account" lists Cash and only the banks that can pay it, plus every OD account always.
- [ ] General Entry › Credit side › + Bank: the accounts that can pay the line's amount, plus every OD account. Debit side: all.
