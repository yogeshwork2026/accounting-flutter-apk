# App round 89 checklist – AI order reading, Pending newest first, keyboard space, Dashboard Search, Dashboard All time

Backend first: replace the code and restart (no migration). Install the new app on every phone / PC.

## 1. Pending Orders – AI reads qty, rate and party
- [ ] Send in Pending Orders, each on its own line, then press Dispatch:
      `1409 SHN 07 pc` + `Maa Aashapura Hardware` → 1409 SHN qty **7**, party Maa Aashapura Hardware.
- [ ] `6621 cpl=2` / `6622 cpl=1` / `7102mt7.2=7` + party line → qty 2, 1, 7.
- [ ] `ved 411-2` / `9350 MHG -2` → qty 2 and 2. `9790 SMT.   03` → qty 3. `20 kg hiper satar=1` → qty **1** (not 20).
- [ ] `Ved 265.  03 pc` / `1999 SMT 01 PC` / `7230 HG .72 Liner 02 pc` with the party on the FIRST line → all read.
- [ ] Rate on the line (`1409 SMT 3 pc @ 450`, `rate 450`, `₹450`, `450/-`) → that rate on the challan.
- [ ] Same messages typed in the AI Assistant ("challan banao" + the lines) are read the same way.

## 2. Challans › Pending approval – newest first
- [ ] The challan made last is at the TOP, older ones below (phone and desktop; also before the app is updated).

## 3. Phone – keyboard space
- [ ] Open Pending Orders, tap the message box (keyboard opens), close the app (home / recent apps), open it again
      → no empty space at the bottom; the screen fills the phone. Tap the box again → the keyboard opens normally.

## 4. Search (Dashboard, desktop and phone)
- [ ] Desktop: Dashboard filter row – a **Search** icon at the right end, after Party.
- [ ] Phone: Dashboard – a **Search** icon right of the Filter button (same row).
- [ ] Click it → a search bar opens. Type a party / bank name, a number (GST-0012, RCP-0005, PAY-0003, PUR-0010,
      account no.) or an amount (44000) → results from **Challan · Receipt · Payment · Purchase · Bank**, each with its
      module name; the chips on top filter one module.
- [ ] Click a result → its page opens with that entry: Challan (or Sale) details, Receipt, Payment, Purchase bill,
      a bank account's statement / a bank entry. Enter opens the first result.

## 5. Dashboard – All time
- [ ] Opening the Dashboard shows **All time** selected (no dates). Reset of the filter goes back to All time.
