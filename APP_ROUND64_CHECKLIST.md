# Round 64: Note optional, General Entry income, the same product twice, AI improvements, AI for every module, Sq.ft → Pcs

Round 64 builds on round 63. It has **no new migration**: General Entry lines are already saved in the existing JSON `lines` column, and every Note / Narration column was already optional. Update the app **and** the backend, then restart the server.

Files:
- `plywood_flutter_round64.zip`: the app.
- `account_backend_round64.zip`: the backend.

## Manual and AI

| # | Point | Status | What changed |
|---|-------|--------|--------------|
| 1 | Note optional in all modules | ✅ | Every Note / Narration box now says "(optional)" and saves blank: Challan, Sales, Purchase, Quotation, Customer / Supplier Payments, Expenses, Incomes, Transfer, General Entry, Vouchers. The AI never asks for a note. |
| 2a | General Entry: From Parties | ✅ Unchanged | Works as before. |
| 2b | Three options only, no default party line | ✅ | The lower box ("To parties / Expenses / Income – where the amount goes") starts **empty** with three buttons: **Add Party**, **Add Expense**, **Add Income**. Each one opens its own row: a party picker, an expense category or an income category. |
| 2c | Party → Income | ✅ New | An income line posts **Dr From party / Cr Income (its category)**. Profit goes up by the amount. If the From party is someone **you owe** (a creditor), what you owe them goes **down** (e.g. a discount, commission or rate difference they give you). The form shows "Profit goes up by ₹X" and, for each income line, the change in the party's balance. |
| 2d | Add Income adds to profit | ✅ | Income lines are in the Income ledger and the P&L under their category, and on the party's statement as "Income". |
| 2e | Ledgers | ✅ Checked | Party line: Dr To party / Cr From party. Expense line: Dr Expense / Cr From party. Income line: Dr From party / Cr Income. Each line is one balanced journal with the entry's GE number, so it can be edited or deleted only on the General Entry page. Cash and Bank never change. |
| 2f | Mode: Adjustment, Cash | ✅ Explained on the form | See the accounting note below. Under the Mode box the form now says what the chosen mode means. |
| 3 | The same product more than once (Challan, Purchase) | ✅ | The "already added" refusal is gone. Each line has a new ➕ **Add this product again** button (a copy of the line, Qty left empty for you to type), and **Change product** may pick a product that is already on the form. The product selection page still ticks a product that is on one line; a product on two or more lines is changed on the form, and ticking it again adds one more line. |

## AI assistant

| # | Point | Status | What changed |
|---|-------|--------|--------------|
| 1 | Details on separate lines | ✅ | "✅ Samajh gaya:" then one line each: Bill Type - Tax Challan / Party - … / Product - then one line per product with **Found ✅** or **Not found ❓**. |
| 2 | Skip for an unmatched product | ✅ | Next to **➕ Create new product: CB** there is **⏭️ Skip karo: CB**. Typing "skip", "chhodo", "hatao", "nahi chahiye" skips that product; "only first wala product", "sirf pehla", "baaki sab chhodo", "skip all" skip every product that was not found. They are never taken as a product name any more (the bug in the screenshot). |
| 3 | GST Included / Excluded position | ✅ | On the AI final form the switch is now below all the products (after "Add More Product") and just above the Total. |
| 4 | Note optional | ✅ | See point 1 above. |
| 5 | The same product twice | ✅ | "Hinges 2 pcs rate 50 and Hinges 3 pcs rate 45" makes two lines. The dropdown is unchanged. |
| 6 | Chats mixing | ✅ Fixed | **Root causes:** opening an old chat kept the previous chat's attached document, the details it had read and its waiting files; two saves at the same time could make a duplicate chat; the History list showed an old copy of a chat; one server value from the last photo was never cleared. Now New Chat and opening a chat clear everything from the previous one, an old chat is always loaded fresh from the server, saves wait for each other, a chat id of another user is never overwritten, and the server value is cleared after every reply. |
| 7 | AI in every module | ✅ | **Sales** ("sale banao", "create sale", "new sale" → the Sales page form), **Purchase**, **Quotation**, **Receipt**, **Payment**, **Transfer** ("new transfer", "transfer 5000 from Cash to SBI"), **Expense**, **Income**, **General Entry**. Photos / PDFs can now also make a **quotation** or a **sale**, not only a challan or a purchase. Each AI flow uses the same fields, checks and saving code as its manual page (details below). |

### What was matched to the manual pages
- **General Entry (rewritten):** the AI asks From party, amount, then **Entry type: Party / Expense / Income**, then only the box for that type. It uses the page's rules: the From and To party can't be the same, and the category must be one of yours ("add it on the Expenses / Incomes page first"). Mode defaults to Cash and Account to GST or Cash, as on the page. It is saved by the same server code as the page, so the journals are the same. On the final form, changing Entry type shows the right box.
- **Transfer:** the AI now does the manual form's balance check ("Insufficient Cash in hand…", bank / OD limit) and saves with category "Transfer", as the form does.
- **Sales:** same as the Sales page: rate required on every line, approved at once, GST Inclusive by default, round off.
- **Receipt, Payment, Expense, Income, Purchase, Quotation:** already the same fields and checks (balance check for money going out, note optional). Duplicates are allowed in Purchase too.

## 9. Square feet → Pieces (AI, photos, PDFs)

| Point | Status | What changed |
|-------|--------|--------------|
| Qty in Sq.ft on a photo / PDF / chat | ✅ New | When the quantity is in square feet ("100 sqft", "100 sq ft", "SFT", "वर्ग फुट", or a Sq.ft unit column on the bill), the AI turns it into the product's own unit with the **Sq.ft per unit saved on the product** (Products › Sq.ft per unit). It never asks you to convert. Example: Abro 61X23 with 9.74 sq.ft per Pcs, 100 sq.ft → **10.2669 Pcs**. |
| Rate and total | ✅ | A rate per sq.ft (or the Rate column of a Sq.ft row) becomes the rate per piece, and the amount of the document is kept: 100 sq.ft × ₹45 = ₹4,500 → 10.2669 Pcs × ₹438.3017 = ₹4,500.00. A rate written per piece ("@ 1440/pc") is kept as it is. |
| Shown in the reply | ✅ | Under the product: "📐 100 sq.ft ÷ 9.74 sq.ft per Pcs = 10.2669 Pcs, amount 100 sq.ft × ₹45 = ₹4,500.00 → rate ₹438.3017 per Pcs". |
| Product with no Sq.ft saved | ✅ | The size in the name is used only when it is a sheet size in feet (8x4 → 32, as the product form fills it). A size like 61x23 (inches / cm) is never guessed. If nothing is saved, the reply says so and asks the qty in pieces. |
| Product kept in Sq.ft | ✅ Unchanged | Its stock is kept in sq.ft already, so the qty and rate stay; the reply shows the pieces (64 sq.ft = 2 Pcs). |
| Where | ✅ | Challan, Sales, Quotation and Purchase in the AI: typed in chat, challan / sale / quotation photos and PDFs, purchase bill PDFs and photos. The app has no other place where a photo or PDF adds products; the manual forms keep their own unit / per-sq.ft rate options and did not change. |
| Stock and accounts | ✅ Unchanged | The converted line is saved through the same code as before (qty in the product's unit), so stock, purchase cost, sales, GST and ledgers work exactly as for a line typed in pieces. |

Also fixed while testing: "challan for Bhagwati Traders Ladnu Abro 61X23 …" took "Ladnu Abro" as part of the party and matched the wrong product; a saved party name in the message now wins.

Checks: `node scripts/round64_check.js .` now has 34 checks (10 new for square feet), all pass; `round63_check` still passes.

## Accounting note: General Entry income / expense and Mode

A General Entry moves an amount **from** a party **to** somewhere, without any money passing through your Cash or Bank.

- **Add Party** (Dr To party / Cr From party): the From party gets credit and the To party is debited. Example: a customer pays your supplier directly for you.
- **Add Expense** (Dr Expense / Cr From party): the expense goes into your P&L (profit goes down) and the From party gets credit. Example: a supplier pays your shop rent for you, or charges you a freight. What you owe them goes up; a customer's due goes down (e.g. discount allowed or a bad debt written off).
- **Add Income** (Dr From party / Cr Income): the income goes into your P&L (profit goes up) and the From party is debited.
  - If you **owe** that party (a creditor), the amount you owe goes **down**. Example: Greenply gives ₹500 commission / rate difference: you owe ₹10,000 → ₹9,500, profit +₹500.
  - If the party **owes you** (a debtor), their due goes **up**. That is a charge to them (e.g. interest or late fee). The form warns about this. To **reduce** a customer's due as a discount, use **Add Expense** (Discount allowed), not Income.
- **Mode** is only a record of how the parties settled between themselves:
  - **Adjustment:** a book adjustment only, no money moved. Only the ledgers above change.
  - **Cash:** the parties settled in cash between themselves. **Your Cash balance does not change.**
  - UPI / Bank transfer / Cheque / NEFT / Other: the same, a record only.
- **Account (GST / Cash)** chooses which of each party's two accounts (GST bills or Cash bills) the journals go to.

## Checks
- Server (`node scripts/round64_check.js .`, no database needed): 24 checks pass. They cover the reply on separate lines with Found / Not found; the Skip button; "only first wala product", "skip" and "nahi chahiye" each skipping CB; the same product on two lines; AI General Entry Party / Expense / Income giving the same save data as the page; a missing type asking Party / Expense / Income; the same party on both sides being refused; the income journal Dr Greenply / Cr Income with Greenply ₹10,000 → ₹9,500, profit +₹500 and Cash unchanged; "sale banao" → Sales; "new transfer" → Transfer; "sale report" not opening a sale; the Transfer balance check. `node scripts/round63_check.js .` still passes.
- App: all 143 tests pass, including 6 new ones (round64_test). Two General Entry tests from round 60 were updated for the new button names. `flutter analyze` shows no errors.
- **Limit:** there is no MySQL or AI model here, so the server was not run end to end on your data, no real photo was read, and nothing was tried on a phone. Please test a General Entry income line and a photo challan with an unknown product after updating.
