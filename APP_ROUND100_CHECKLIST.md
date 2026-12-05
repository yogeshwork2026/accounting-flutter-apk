# App round 100 (needs backend round 100)

Files: `plywood_flutter_round100.zip` (app) and `account_backend_round100.zip` (backend, no migration – replace, add
`STP_IDLE_MINUTES=10` to `.env` if you want a different time, restart).

| # | Asked | Done |
|---|---|---|
| 1 | Sq. Ft. products in AI challans (Pending Challan, SPH Orders, AI Assistant) | The unit of each product is checked. **Pcs** products: qty as entered. **Sq.Ft** products: the qty entered is pieces and is turned into sq.ft with the product's *Sq.ft per piece* (or the sheet size in its name, 8x4 → 32): 2 Pcs × 32 = **64 sq.ft**, amount = 64 × selling price per sq.ft, **64 sq.ft** leave the godown. Stored exactly like the manual Challan form (2 Pcs shown on the challan). A qty typed in sq.ft ("100 sqft") is taken as sq.ft. A rate that is clearly a piece price (₹809 for a 32 sq.ft sheet at ₹25/sq.ft) becomes the rate per sq.ft. The AI confirmation, the final form and the thread show "2 Pcs (64 sq.ft) @ ₹25/sq.ft". |
| 2 | GST mode time-out | Back within **10 minutes** → the app opens in the mode it was in (GST or GST + STP), also after the phone closed the app. Away longer, or **10 minutes with no activity** (was 3) → GST. The minutes come from the server's `.env`: `STP_IDLE_MINUTES` (default 10). Logout always starts in GST. |
| 3 | AI Thread final confirmation | **Inside the AI's own message in the thread** (no pop-up, no new screen): when the challan is ready, the AI's last message shows Party, Date, Bill type, every product with qty, sq.ft, rate and amount, and the totals; lines the AI was not sure about in a yellow box. Right below: **Save as shown** (or **Checked – Save**) saves the challan as shown; **Make Any Changes** turns the same message into a form (party, date, bill type, products, qty, rate, add / remove) with **Save** / **Cancel changes**. **Try Again** stays in the thread as before. |
| 4 | Edited approved challan shown as Delete | Cause: an edit that changed only the Claim / Discount (products the same) was taken as a "paid figure" change – the edit itself was dropped and only its sale entries went to Approvals (shown as "Delete sale"). Now it waits as **Challan · Edit** with the new total "(was ₹15,422)", the Admin's Edit works, and Approve updates the **same** challan (claim, amount, stock, sale entry). The sale entries follow as "Old sale entry … taken out" / "Sale entry …". The original challan stays as it was until approval. |
| 5 | Desktop mode switching | No GST / GST + STP label anywhere (AI Assistant colour shows it); Dashboard **Filter icon** → GST / GST + STP dropdown. This is in the code since round 95 – the desktop app in the screenshot is an older build; build the desktop app again from this zip. Same 10-minute rule as the phone. |
| 6 | Keyboard shortcuts | Ctrl shortcuts for entries and pages (list below), shown in the **Create** menu, with **F1**, **Ctrl + /** and the new **keyboard button** in the top bar. F5–F9 still work. |

## Shortcuts
Create: Ctrl+N Challan · Ctrl+P Purchase · Ctrl+R Receipt · Ctrl+M Payment · Ctrl+T Transfer · Ctrl+G General Entry · Ctrl+E Expense / Income · Ctrl+L Sale (without challan) · Ctrl+Q Quotation
Pages: Ctrl+1 Dashboard · Ctrl+2 Challans · Ctrl+3 Purchases · Ctrl+4 Customer Payments · Ctrl+5 Supplier Payments · Ctrl+6 Day Book · Ctrl+7 Ledger · Ctrl+8 Products & Stocks · Ctrl+9 Approvals · Ctrl+0 Debtors
Anywhere: Ctrl+I AI Assistant · Ctrl+F Search everything · Ctrl+K Go to page · Ctrl+\ Menu · F1 / Ctrl+/ Shortcut list
In a form: Ctrl+S Save · Enter next field · F4 open dropdown · Esc close

Tests: `flutter test` 241 of 242 pass (9 new round 100 tests); the one failure (`round66 desktop Day Book layout`) was already failing in rounds 89–99. `flutter build linux --release` and `flutter build apk --release` built with no errors here; Windows must be built on a Windows PC (no Windows-specific code changed).
Backend: `node scripts/round100_check.js .` passes (16 checks); rounds 91–99 checks pass.
