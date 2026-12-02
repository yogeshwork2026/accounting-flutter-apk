# App round 92: GST and GST + STP modes (needs backend round 92)

| # | Asked | Done |
|---|---|---|
| 1 | Receipts / Payments show STP amounts in GST mode | Hidden: no STP account, no Advance (STP), no STP balance in hints, Tax challan "GST + STP part" shows the GST bill only. Receipts / payments made through the STP account are left out in GST mode. |
| 2 | Party Ledger shows STP balance | GST mode shows the GST balance card only; the ledger PDF has no STP columns or STP balance. |
| 3 | Capital shows STP | No STP row in GST mode (server); totals line says "Stock + Bank + Debtors". |
| 4 | Ledger shows STP entries and STP accounts | STP account and "Sales (STP challans)" are not in the dropdown; STP entries are left out by the server. |
| 5 | STP permission as a row under the modules | "STP" row just below Bank Details, View only (the separate section is gone). |
| 6 | Settings: Kachha / STP settings | Hidden in GST mode: Kachha company details, "show company on STP challan", the STP invoice tick on logos. |
| 7, 8, 13 | AI by mode (Assistant, Pending Challan, SPH Orders), checked in the backend | The server refuses and never offers STP in GST mode; GST and GST + STP chats are kept apart; a mode change starts a new chat. |
| 9 | Label "GST"; phone dropdown cut off | Pill says "GST" / "GST + STP"; dropdowns now always stay on the screen. |
| 10 | Back to GST after 3 minutes idle, on close or minimise; password again | Done. GST + STP asks the user's own login password each time. Open pop-ups close when it goes back to GST. |
| 11 | Mode by AI icon colour | AI Assistant button is green in GST, orange in GST + STP (header pill kept). |
| 12 | Hidden taps on the Dashboard, no visible switch | Not built: the labelled switch stays in the header. Staff without the STP row's View tick cannot open GST + STP, and GST + STP now needs the password. |

Tests: `flutter test` → 212 of 213 pass. The one failing (`round66 desktop Day Book layout`) also fails on round 89.
New: `test/round92_test.dart`.
