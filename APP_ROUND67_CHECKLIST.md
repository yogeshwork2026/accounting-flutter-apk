# Round 67: AI Assistant creates Receipts, Payments and Transfers step by step (like the AI Challan)

Round 67 builds on round 66. It has **no database change and no new migration**. Update the backend **and** the app, then restart the server. The new questions come from the backend, so they work on the desktop app, the phone APK and every chat. Only the "photo with words" detection (point D) is in the app.

Files:
- `plywood_flutter_round67.zip`: the app.
- `account_backend_round67.zip`: the backend.

**How it works now:** you can say or type the request ("receipt banana hai", "Greenply ko payment karna hai", "HDFC se SBI me 5000 transfer karo"), or send a photo / PDF of the slip. The AI reads what you gave, then asks **one question at a time** for everything that is missing, with buttons. At the end you get the editable form with **Confirm**. **Nothing is saved before Confirm**, and Confirm checks everything again with the same rules as the manual form.

## A. Receipt (money received)

| # | Point | Status | What happens in the chat |
|---|-------|--------|--------------------------|
| 1 | Ask every required field | ✅ | **Party → Account → Amount → Date → Received in** (→ Cheque no when it is a cheque). A value you already said is not asked again. Note stays optional, on the final form. |
| 2 | Party suggestions like Challan | ✅ | The same party search list, close-name buttons, "🔄 Check again" and "➕ Create new" as the Challan. |
| 3 | Debtors and Creditors | ✅ | Both are listed (each marked Debtor / Creditor), like the manual Receipt form's party page. |
| 4 | Same selection as Challan | ✅ | It is the same code path as the Challan party question. |
| 5 | Party's due amount | ✅ | After the party is picked: "due: GST (Tax) ₹X · Cash ₹Y". The Account buttons show the due of each account. The Amount question shows the due with a **"✅ Full due ₹X"** button, or you type another amount ("poora" / "full due" also takes the due). The final form shows the remaining due, or how much will stay as advance. |
| 6 | Cash / Bank with balances | ✅ | **Received in** buttons: Cash · balance, every bank · balance, and Cheque (kept in cheques in hand). The final form's dropdown shows the balances too. |

**"Account" vs "Received in":** on the manual Receipt form, *Account* is the party's GST (Tax) or Cash account, and *Received in* is the Cash / bank account the money comes into. The AI asks both, exactly like the form. The Cash and bank balances are on the Received in question.

## B. Payment (money paid)

| # | Point | Status | What happens in the chat |
|---|-------|--------|--------------------------|
| 1 | Ask every required field | ✅ | **Party → Against → Account (only for "On account", like the form) → Amount → Date → Paid from / Payment method** (→ Cheque no for a cheque). |
| 2 | Party suggestions like Challan | ✅ | Same as the Receipt, with Debtors and Creditors. After picking, it shows what is payable now. |
| 3 | Payment method | ✅ | Asked as "Payment method (paid from)": Cash · available ₹, each bank that has money · available ₹, and Cheque. Not enough money is refused with the same message as the manual form. |
| 4 | Cash / Bank with balances | ✅ | As above. Banks with nothing available are left out, like the manual form. |
| – | Against | ✅ | Buttons: On account (advance), Opening balance (with its due) and every unpaid purchase invoice (with its real due). Paying more than the due is refused. A "✅ Full due" button is offered. |

## C. Transfer (Contra)

| # | Point | Status | What happens in the chat |
|---|-------|--------|--------------------------|
| 1 | Ask every required field | ✅ | **Date → Amount → From account → To account** (Note optional). |
| 2 | Bank → Bank, Cash → Bank, Bank → Cash | ✅ | All three. One sentence also works: "HDFC se SBI me 5000", "cash se HDFC me 10000 jama karo", "HDFC se 3000 cash nikala", "transfer 4000 from cash to SBI". |
| 3 | Accounts with balances | ✅ | From: Cash and the banks that can pay this amount, with what is available. To: every other account with its balance. |

## D. Photos and PDFs

- A photo / screenshot / PDF of a receipt, UPI or bank slip, cheque, or a deposit / withdrawal slip goes into the **same questions**. Only what the slip did not show is asked.
- New: a **transfer** slip (cash deposit, withdrawal, bank to bank) is understood, with From and To accounts.
- A receipt or payment slip now keeps the party even when it is a Creditor (receipt) or a Debtor (payment).
- In the app, words sent with the file pick the entry: "iski receipt bana do" → Receipt, "payment entry karo" → Payment, "ye transfer hai" / "deposit slip" → Transfer. With no words, the AI works out what the slip is, as before.
- A **PDF** is read for these entries only when the server has `GEMINI_API_KEY` (as for other scanned PDFs). Photos and screenshots work with your current vision setup.

## E. Accounting (same as the manual forms)

- **Receipt:** the same voucher as the Receipt form: Dr Received-in account, Cr the party, its GST / Cash account, number RCP-…, narration "Received" / "Cheque received" or your note, cheque no kept.
- **Payment:** the same vouchers as the Payment form: Dr the party, Cr Paid-from account, number PAY-…, Against (on account / opening balance / invoice), and the form's narration ("Payment against PUR-… (bill …)", "Against opening balance (Cash account)", "Advance / on account", plus your note). A GST invoice with a cash-for-party part is paid GST part first, then the cash part, like the form.
- **Transfer:** the form's entry: Contra, Dr To account, Cr From account, narration "Transfer". Profit does not change.
- The cash reminders of the manual forms (sec 40A(3) and 269ST) are shown after saving when they apply.
- **Not in the AI:** paying or receiving from the party's **Advance**, and splitting one payment over several methods. These stay on the manual forms.

## Checks
- **Server:** `node scripts/round67_check.js .` runs 36 checks, all passing, with no database or AI model needed. They walk through each conversation above and compare the saved vouchers with the manual forms'. `round63_check` to `round66_check` still pass. In `round65_check` the Receipt, Payment and Transfer lines now also answer the new Account / Against / Date questions.
- **App:** 159 tests pass and 3 are skipped as before (1 new in `round67_test`). `flutter analyze` shows no errors.
- **Limit:** there is no MySQL, Windows / Linux desktop, phone or AI model here, so this was not run end to end on your data. After updating, please try one receipt, one payment and one transfer in the chat, and one slip photo.
