# Round 63: AI Assistant – rates, GST Inclusive, Round off, Remark optional

Round 63 builds on round 62. It has **no new migration** (every Remark / Note / Narration column was already optional in the database). Update the app **and** the backend, then restart the server. Both are needed: the server asks the new questions and saves the challan, the app shows the new final form.

Files:
- `plywood_flutter_round63.zip`: the app.
- `account_backend_round63.zip`: the backend.

| # | Point | Status | What changed |
|---|-------|--------|--------------|
| 1 | Rate confirmation asked for every product of a PDF / photo | ✅ Fixed | **Root cause:** the reader for challan photos / PDFs was told "rates are usually not written: give no rate", so every rate on the document was thrown away and each line then asked "saved rate ₹X, keep or change?". Now the rate written on each row (Rate / Bhav / Price column, "@ 1450", or Amount ÷ Qty) is kept and used as it is, with **no question**. Rates typed in the chat message were already used as they are. |
| 1b | Rate not on the document / message | ✅ New options | Only those lines ask, one by one, with the rate from the database: **Keep existing rate ₹X**, **Change rate**, **Add later**, and "Keep the saved rate for the rest (N)" when more lines are waiting. A product with no saved rate asks you to type it, with **Add later** too. |
| 1c | Add later | ✅ | Challan: the line is saved without a rate and the rate is added at approval (as before with "rate at approval", but now per line). Quotation: blank. Sale / Purchase (rate needed at once): you type it on the final form before Confirm. |
| 2 | GST Exclusive by default in the AI | ✅ Fixed | **Root cause:** the AI saved Tax challans / sales / quotations without the "Inclusive" flag, so GST was added on top of rates that already include GST, and the total came out about 18 % too high. Now a GST sale, challan and quotation made by the AI is **GST Inclusive by default**, the same as the manual form (rate kept before GST, total = qty × rate). |
| 2b | Confirmation message | ✅ | After the products and rates the AI says: *"Abhi GST Inclusive apply ho raha hai (rate me GST shamil hai). Total ₹X hoga (Exclusive karne par ₹Y). Kya aap ise change karna chahte hain?"* with **Nahi, GST Inclusive rakho** / **Haan, GST Exclusive karo**. "No / nahi / keep" keeps Inclusive; "yes / haan / exclusive" changes it. The final form also has the **Inclusive GST / Exclusive GST** switch of the manual form, and the rate column says "incl. GST" or "excl. GST". |
| 2c | Purchase | ℹ️ Unchanged | A purchase stays as its manual page (Exclusive by default): supplier bills and the saved purchase cost are before GST. |
| 3 | Round off in the AI | ✅ Fixed | **Root cause:** challans / sales saved by the AI were not marked for the automatic round off, and the AI form added Taxable + GST without it. Now they are saved with round off exactly like the manual challan, and the AI form works out its totals with the same calculation as the manual Challan form. Round off appears only when the total has paise (3,500.99 → 3,501, Round off + 0.01); a whole amount (3,500) shows no round off. |
| 4 | Remark required | ✅ Fixed | The Note was required in Expenses, Incomes (both pages) and Customer / Supplier Payments in the app, and in the AI for Receipt, Payment, Expense and Income. Now it is optional everywhere ("Note (optional)"); a blank note saves. The server and the database never required it. |

## Checks
- Server (`node scripts/round63_check.js .`, no database needed): 10 products with rates on the document → no rate question, straight to the GST question; Inclusive total = qty × typed rate (2,450), Exclusive = 2,891; a line without a rate offers Keep / Change / Add later, Add later is saved blank, a written rate (250) is kept; photo rows keep 1450 and 450 ÷ 10 = 45; rates typed in chat are not asked; round off only with paise; Expense without a note is not asked for one. On round 62 the same check shows the photo reader dropping the rate (the cause of point 1).
- App: all 137 tests pass, including 4 new ones (round63_test: Inclusive by default, round off only with paise, Exclusive switch adds 18 %, same maths as the manual challan). `flutter analyze` shows no errors.
- **Limit:** no MySQL or AI model here, so the server was not run end to end on your data and no real PDF was read by the AI. A text PDF (not a photo) of a **tax invoice** may print rates before GST; if so, pick "Haan, GST Exclusive karo" at the GST question.
