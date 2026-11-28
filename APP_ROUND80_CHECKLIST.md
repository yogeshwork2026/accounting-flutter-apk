# App – Round 80 checklist (built on round 79 = round 78 + Antigravity)

## DB migration: NO new one (backend: ROUND80_NOTES.md)

## Changed files
- lib/pages/assistant.dart – the General Entry form in the chat: once it is saved, cancelled or no longer the open form,
  it shows only its Cr / Dr lines (no Save / Cancel buttons). Other chat forms already hide their buttons after
  Confirm / Cancel.

## Test on the phone (AI Assistant)
1. "40 rupees Ram se lekar Shyam ko de do" → General Entry form, Credit Ram ₹40, Debit Shyam ₹40.
2. "mujhe 50 rupe Admi rahul se le kr balaji ko dena he" → buttons for Aadmi Rahul Staff → then all Balaji parties as buttons → tap one → form.
3. "SBI se 40,000 lekar BOI mein daal do" → Transfer form SBI → BOI.
4. "Shree Balaji ko 500 ka payment karna hai" → Payment, Balaji names (Debtors + Creditors) as buttons.
5. "ek receipt bana do sph customer ke liye 500" → Receipt, SPH party as a button.
6. "Greenply se purchase 10 sheet bwp rate 900" → both BWP products as buttons.
7. Save or cancel a form → no Save / Cancel buttons left on it.

## Tests
`flutter test` – 190 passed (Flutter 3.47.9).
