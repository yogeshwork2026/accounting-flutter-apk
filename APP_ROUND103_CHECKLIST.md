# App round 103 – desktop keyboard entry and GST (desktop app only)

Files: `plywood_flutter_round103.zip` (app). Backend: no change – keep round 102. Phone app: no change – keep
`apps/plywood-accounts-round102.apk`. Windows: build on Windows / CI from the app zip as before; the new setup
(`plywood-accounts-windows-setup.exe`) now installs over the old version.

Everything below checks that it is the desktop app (Windows / Linux); the phone screens and keys are as in round 102.

| # | Asked | Done |
|---|---|---|
| 1 | Bill type | **One bill type** (GST mode): *Tax Challan* is picked by itself on a new Challan / Sale / Quotation (also after "Discard draft"). **Two bill types** (GST + STP): the cursor starts on *Bill type*; **↑ / ↓** (or ← / →, G / S) switch Tax ⇄ STP; Enter with nothing picked takes Tax Challan and goes on. Purchase: *Bill type* moved to the top of the form on the desktop and the cursor starts there. |
| 2 | Product field / Select Product page | The **Product box** of a line is now reached by Enter / Tab (it was skipped). Enter on an empty box opens the product list; on a filled box Enter goes on to Qty (**F2 / Space** change the product). **Add product** is reached by Enter too; Esc in the list (nothing added) goes on to the next input. In the list: the first product is highlighted, **↑ / ↓** (Page Up / Down = 5) choose, **Enter adds it and closes**, **Shift + Enter / Insert** tick several, **Ctrl + Enter** add the ticked ones, **Esc** back. **Bug fixed:** after products were added the cursor was meant to go to the new line's Qty but never did (the form looked for its keyboard layer in the wrong place) – now it lands on Qty on Challan, Sale, Quotation and Purchase. Enter on an empty Customer no longer opens "+ New customer" by itself. |
| 3 | Save only once | Save, Ctrl + S, Ctrl + Enter and Enter on Save run **one save at a time**; clicks / key repeats while it is saving (and for 0.6 s after) are ignored. Challan / Sale / Quotation, quotation → challan, Purchase, Receipt, Payment, General Entry. |
| 4 | Arrow keys scroll | **↑ / ↓** scroll the page (or the pop-up / list that has the cursor) when no dropdown, date box, choice or list uses them; **Page Up / Page Down** a screen; **Ctrl + Home / End** top / bottom. Works on every page, also with the cursor in a one-line box. |
| 5 | Tally keys | **Enter** next field (as round 102). **Backspace** on an empty field (or one just entered with its text selected, or the cursor at its start) goes to the previous field; with text it deletes as usual. **Esc** closes the open dropdown / pop-up / product list / entry (one at a time); **Esc again** on a page with nothing open → **Dashboard**. |
| 6 | Save / Cancel focus | Enter (or Tab) after the last field puts the keyboard on **Save** (dark ring). **← / → / Tab / ↑ / ↓** switch Save ⇄ Cancel, **Enter / Space** presses it, **Backspace / Shift + Enter** go back to the last field. |
| 7 | No Accept button | The "Accept? Yes / No" box is gone – only **Save** and **Cancel**. Receipt and Payment got a **Cancel** button on the desktop (closes the form, or clears it when it is on a page). |
| 8 | General Entry layout | Two columns: **Credit (Cr.) – To on the left, Debit (Dr.) – By on the right**, each with its search, (+), lines and total. Enter goes down the Credit column first, then the Debit column, then Narration → Save. A narrow window keeps the one-under-the-other layout. |
| 9 | Whole entry by keyboard | 1–8 together: Bill type → Date → … → Customer → Narration → Product → Qty / Rate → Add product → … → Save, without the mouse. F1 list updated. |
| 10 | GST | The desktop app works out **CGST + SGST only** (intra-state) on Challan / Sale / Quotation / quotation → challan and Purchase – the *Supply type* box and IGST rows are not shown, and editing an old IGST bill on the desktop saves it as CGST + SGST. Sales register and GST summary hide the IGST column / part (shown only if an older bill really has IGST, so totals still add up). The phone app and the AI Assistant (server) are unchanged. |
| – | Windows setup does not update | `windows/installer/installer.iss`: the setup now **closes the running app**, **uninstalls the old version quietly** (the same thing you were doing by hand – login and settings are kept, they are not in the app folder), clears the old `data` folder and installs into the same folder. Version shown in Windows *Apps* = 1.0.103 (`pubspec.yaml` 1.0.103+103). `plywood_accounts.iss` is the same file. |

Also: the challan line highlight after adding a product logged a paint error ("borderRadius … uniform colors") while
animating – the line now highlights without the animation.

## Tests

* `flutter test` – 264 pass, 3 skipped; the one failure (`round66 desktop Day Book layout`) was already failing in
  rounds 89–102. New: `test/round103_keys_test.dart` (10 tests: one save only, GST mode bill type picked, GST + STP bill
  type ↑ / ↓ + Backspace back, Challan Product box → list → Enter adds → cursor on Qty, Esc closes the Purchase product
  list, General Entry two columns + Enter to Save + Save ⇄ Cancel + Backspace, ↑ / ↓ / Page Down scroll, Esc closes a
  pop-up then goes to the Dashboard, ↓ scrolls from a text box while Backspace still deletes text, phone unchanged).
  `round102_keys_test` updated (Enter on the last input → Save, no Accept?).
* `flutter build linux --release` built with no errors (Flutter 3.50.2). The Windows setup script could not be run here
  (no Windows) – build it on CI / Windows as before.
