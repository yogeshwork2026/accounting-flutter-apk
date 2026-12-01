# App round 88 checklist – Dashboard counts, Approvals Edit, Party Ledger Edit

Backend first: replace the code and restart (no migration). Install the new app.

## 1. Dashboard – Pending Challan / SPH Orders cards
- [ ] Dispatch Remaining = chats in that group nobody has dispatched yet. Send a message → +1.
- [ ] Pending Challan = chats whose Dispatch stopped at **Pending** (AI still needs something). Press Dispatch and let it stop
      at Pending → Dispatch Remaining −1, Pending Challan +1.
- [ ] Challan made → the chat leaves the group → it leaves both counts. Delete a chat → it leaves its count. All phones update at once.

## 2. Approvals › Waiting › Edit (Admin)
- [ ] Every waiting entry has **View · Edit · Approve · Reject** (Product, Customer, Supplier, Category, General Entry, Receipt …).
- [ ] General Entry / Receipt / Payment / Transfer / Expense / Income / Purchase / Quotation / Challan edits: the module's own form.
- [ ] Product, Customer, Supplier, Category and others: a box with the request's fields (name, price, opening qty …).
- [ ] Save → the request shows the new details → Approve → saved in the books with the changes (once).

## 3. Party Ledger (Admin)
- [ ] Full names on every line: Payment, Purchase, Receipt, Sale, Journal … (no "Pay…").
- [ ] Edit pencil on every line except the opening balance; it opens every time (also for entries older than the app has loaded).
- [ ] Purchase → Purchase edit form · Payment → Edit payment · Receipt → Edit receipt · Sale → Sale (or Challan) edit page ·
      General entry → General Entry form · Expense / Income / Transfer → their forms.
- [ ] Save → "Sent to Approvals" → approve → the ledger, balances and reports show the change, no duplicate entry.
