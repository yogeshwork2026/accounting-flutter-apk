# App – Round 78 checklist (includes rounds 76, 77)

## DB migration: NO new one (backend: run `npx prisma generate` once – see ROUND78_NOTES.md)

## Changed files
- lib/pages/challans.dart – Edit from the Pending (or any) tab: waits for a save still on its way before opening the
  form, and after the save the list is always loaded again from the server (before: it could keep the old amount / lines
  until the page was opened again).

## Test on the phone
1. Challans → New → Claim tab, ₹500 (or 5%) → Preview total = the total in the list after Save. Edit it → same again.
2. Pending tab → Edit a challan → change qty / rate → Save → the Pending row shows the new total at once; Edit again →
   the form has the new values.
3. AI: a bill photo / PDF without a rate → the form has the product's saved rate filled in.

## Tests
`flutter test` – 190 passed.
