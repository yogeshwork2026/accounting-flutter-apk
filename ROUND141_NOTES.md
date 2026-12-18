# Round 141 – keyboard everywhere on the desktop app (Tally style) · Challan starts on the Party ledger

App version 1.0.143 (build 145). **App only** – the backend is not changed (round 140's backend stays).
Round 141 includes rounds 136 to 140.

## Deploy
1. Backend: nothing to do (keep `account_backend_round140.zip`).
2. Windows / Linux: build from `plywood_flutter_round141.zip` as before (`flutter build windows --release`).
   The APK can be built from the same zip (`flutter build apk --release`); the phone app does not change
   (everything below is for the desktop app only).
3. Checks: `flutter test test/round141_test.dart` (8 tests).

## 1. Challan (and Purchase) – the cursor starts on the Party ledger
- New Challan, Sale and Quotation: the **Customer** (Party ledger) box has the cursor when the form opens, and the party
  list opens by itself. Type part of the name, ↑ / ↓ to choose, **Enter** picks the party and goes on to the next field.
- New Purchase: the same on the **Supplier**.
- Tab / Enter go forward through the fields, Shift + Tab / Shift + Enter go back (Shift + Tab reaches Date, Vehicle and
  the Tax / STP choice above the party). Esc closes the list, then the form.
- After the party the bill type follows the party's default as before (it can still be changed with Shift + Tab).

## 2. Every button can be used with the keyboard (whole desktop app)
- Every button, icon button, link, tab (All / Tax / STP …), menu item and card can now get the keyboard. What has the
  keyboard always shows a **purple ring** (list tiles, check boxes and icon buttons get a purple tint).
- **Enter** or **Space** presses / opens it.
- **Tab / Shift + Tab**: next / previous field, button or option of the page (or of the pop-up that is open). Tab never
  runs into the left menu or the top bar.
- **← / →**: the button, card or option beside it. Example on a challan's page: Print → Party ledger → Edit →
  Activity → Add Bilty.
- **↑ / ↓**: the button above / below when it is on the screen; when there is none on the screen the page scrolls
  (so a long page can still be read). In lists, dropdowns, the Dashboard and the date box the arrows work as before.
- Buttons inside something that has its own keys (a Dashboard card, an entry form, a dropdown, a pop-up's OK / Cancel)
  are not extra stops: that thing keeps its keys as before.

## 3. Lists – the buttons of an entry
- On every list whose entries open (Challans, Sales, Purchases, Receipts, Payments, Day Book, Debtors …), ↑ / ↓ / Enter
  work as in round 138. New: **→** on an entry goes to its buttons (Approve, PDF, Print, Share, Edit, Delete …),
  **← / →** move between them, **Enter** presses one, **Esc** (or ↑ / ↓ / Tab) goes back to the entries.
- Fixed on the way: moving through a list with the arrows could break the table (a Flutter "GlobalKey used multiple
  times" error, seen with buttons in the rows).

## 4. Left menu and top bar (like the Gateway of Tally)
- **Alt + M** – the left menu, on the page that is open now. ↑ / ↓ (or Tab) choose a page, **Enter** opens it and the
  keyboard goes onto the new page. **→** or **Esc** go back to the page without opening another one.
- **Alt + T** – the top bar (AI Assistant, Create, the date, alerts, the user menu). ← / → choose, Enter opens, **↓** or
  **Esc** go back to the page.
- Dropdown menus (Create, the user menu, Filters …) opened with the keyboard: the first item has the keyboard,
  ↑ / ↓ move, Enter picks, **Esc** closes and the keyboard is back on the button.
- Alt + M / Alt + T do nothing while an entry form or pop-up is open (close it with Esc first), so no typed work is lost.

## 5. The keyboard is never lost
- When nothing has the keyboard (a page just opened, a pop-up or form closed, an entry was saved, Esc went to the
  Dashboard), the page gets it back by itself within a moment: the list of entries when the page has one (its first
  entry is picked, as in round 138), the Dashboard's Challans card, else the first button / field from the top left.
  A Search box is chosen only when the page has nothing else, so a typed letter never hides the list by mistake.
- After a pop-up closes the keyboard goes back to where it was before it opened (Flutter keeps it); after a dropdown
  closes it goes back to its button.

## Keys that stay as they were
Esc closes the dropdown / pop-up / form, then goes to the Dashboard · Backspace (not in a text box) goes back to the
page before · Ctrl + N / P / R / M … new entries · Ctrl + 1 … 0 pages · Ctrl + K / Alt + G go to · Ctrl + F search ·
Ctrl + S / Ctrl + Enter save · Alt + N add a line · Alt + I insert voucher · F1 the list of keys (now with a
"Moving around (like Tally)" group).

## Checks
- `flutter analyze`: no errors.
- `flutter test`: 421 pass. The only failure is the old round 66 "desktop Day Book layout" test, which also fails on
  round 140.
- New `test/round141_test.dart` (8 tests): Tab / ring / ← → / ↑ ↓ / Enter / Space on buttons; a button in a card is not a
  stop of its own; → to a list entry's buttons and Esc back; the keyboard given back to the first control (not the
  Search box); Alt + M menu (↓, Enter, → back to the page, Tab never in the menu); a dropdown menu by keyboard; Challan
  and Purchase start on the party with the list open.
- `test/round103_keys_test.dart`: the Bill type test now reaches the Bill type with Shift + Tab (the cursor starts on
  the party since this round).
- Not tested here: a real Windows build (built and tested on Linux with Flutter 3.50.3); please try Alt + M, Alt + T and
  a New Challan on the Windows build.
