# Round 142 – lists keep their place · Approvals › Edit keeps the entry's details

App version 1.0.144 (build 146). **App only** – the backend is not changed (round 140's backend stays).
Round 142 includes rounds 136 to 141.

## Deploy
1. Backend: nothing to do (keep `account_backend_round140.zip`).
2. Windows / Linux: build from `plywood_flutter_round142.zip` as before (`flutter build windows --release`).
   APK from the same zip (`flutter build apk --release`) – items 1 and 2 are for the phone app too.
3. Checks: `flutter test test/round142_test.dart` (6 tests).

## 1. Ledger – the list stays where you are
- The Ledger page (and a party's ledger) no longer goes back to the top by itself.
  - Desktop app: the cause was the keyboard list of round 138 / 141. Each time the list got the keyboard back by itself
    (the app came back to the front, a pop-up or form closed, a refresh), it scrolled to the entry the keyboard was
    on – the first entry, when the list had been scrolled with the mouse. Now getting the keyboard back never moves the
    page; the keyboard goes onto an entry that is on the screen, so ↑ / ↓ go on from where you are.
  - Every list that loads again (a change anywhere, the 30-second check, the live connection, pull down to refresh)
    keeps the entry you are looking at in the same place on the screen. A new entry added at the top does not push
    the rows down; while the list shows its loader for a moment, the place comes back with the rows.
- The entry the keyboard is on stays the same entry after the list loads again (not the same row number).

## 2. Challans › Pending approval – approve without losing your place
- Approve a challan far down the list: the list stays where it was. The approved challan leaves the list and the next
  one takes its place on the screen; the refresh after the approval (and new / changed challans coming in) no longer
  moves the list. The same on Sales › Pending approval.

## 3. Approvals › Edit – changing the Party keeps everything else
- Payment (a new payment waiting for approval): picking another Supplier changed the supplier AND emptied Payment
  method, Select bank and Amount. Now only the supplier changes; payment method / bank, amount, account, date, cheque
  no and note stay as they were, and are saved with the request.
  - "Against" stays too (On account, or the opening balance / a bill of the new supplier). Only a bill of the OLD
    supplier cannot stay – it moves to the new supplier's first unpaid bill (shown, can be changed).
  - Changing "Against" while editing also keeps the payment rows.
  - A bank already on the payment stays in the Payment method list even when it shows no balance (it was left out,
    so the box looked empty).
- Checked the other entries the Approvals page edits: Receipt (new and edit), General Entry, Purchase, Challan / Sale
  and Quotation already keep every other field when the party changes (General Entry only takes a party off the other
  side when the same party is picked on both sides, as before). New entries (not editing) work as before: a new
  Payment still starts the payment rows again for the new supplier.

## Checks
- `flutter analyze`: no errors.
- `flutter test`: 428 pass. The only failure is the old round 66 "desktop Day Book layout" test, which also fails on
  round 141.
- New `test/round142_test.dart` (6 tests): ledger refresh keeps the place; a new ledger entry at the top keeps the same
  entry in place; the keyboard coming back does not scroll (it went from 1400 px to 282 px before); a list's loader
  in between; Pending approval on the phone – an approved challan above the screen, the same challan stays at the
  top; Approvals › Edit payment – a new supplier keeps the bank, amount and note (fails on round 141).
- Not tested here: a real Windows build or phone (built and tested on Linux with Flutter 3.50.3).
