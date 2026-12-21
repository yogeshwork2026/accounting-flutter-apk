# Round 147 – the keyboard starts on the page's main button

App version 1.0.149 (build 151). **App only** – backend not changed (keep `account_backend_round146.zip`).
Round 147 includes round 146.

## Deploy
- Windows: build from `plywood_flutter_round147.zip` (`flutter build windows --release`).
- Phone: `Accounting_1.0.149.apk` / `SmartVyapari_1.0.149.apk` (same package id and saved signing key – installs over 1.0.148).
- Check: `flutter test test/round147_test.dart` (2 tests).

## What changed (desktop app)
- When any module / page opens, the keyboard is on its **main button** (the purple button with an icon, e.g.
  "+ New Challan", "+ New Receipt", "Add product"). **Enter presses it.**
- **↓** from the main button goes down into the page's list of entries (↑ / ↓ / Enter there as before); Tab / Shift + Tab
  and ← / → move to the other buttons as before.
- A page with no main button starts as before: its list of entries (first entry picked), or the Dashboard cards.
- Buttons inside a list row (Approve, Restore …) and page-number buttons are never taken as the main button. Entry
  forms and pop-ups are not changed (they start on their first field / OK button, as before).
- When the keyboard is lost (round 146), it also comes back to the main button first.

## Checks
- `flutter analyze`: no errors (same 3 old warnings). `flutter test`: 445 pass; only the old round 66 "desktop Day Book
  layout" test fails (as before).
- Not tested here: a real Windows build or phone.

## Tally shortcuts – compared with this app (for the next round)
Already in the app: F5 Payment, F6 Receipt, F7 General entry (Journal), F8 Sale, F9 Purchase, Alt + G Go To,
Alt + I Insert voucher, Enter / Backspace field to field, Esc back, F4 dropdown, Ctrl + S / Ctrl + Enter save.

Missing (Tally key → what it does):
- F4 Contra (our Transfer is Ctrl + T), Ctrl + F8 Credit note (sale return), Ctrl + F9 Debit note (purchase return),
  F10 other vouchers (Expense / Income / Quotation list)
- F2 change voucher date, Alt + F2 change period of a report
- Ctrl + A save (accept), Ctrl + Q quit without saving
- Alt + C create a party / product / ledger from inside a field
- Alt + A add a voucher after the picked one, Alt + 2 duplicate a voucher, Alt + D delete, Alt + X cancel
- Alt + P print, Alt + E export, Ctrl + M (Tally Alt + M) share / e-mail – our Alt + M is the left menu
- Ctrl + R repeat narration, Page Up / Page Down previous / next voucher while editing
- Ctrl + G switch to, Alt + F12 / Ctrl + F12 filter / range, Alt + F5 detailed / condensed, Alt + R / Alt + U hide /
  show a line, Shift + Enter open a line's details, F12 configure, F11 features, Alt + K / Alt + Y / Alt + Z menus.
