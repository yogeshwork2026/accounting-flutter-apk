# App round 93 (needs backend round 93)

| # | Asked | Done |
|---|---|---|
| 1 | Dashboard Receipts / Payments show "STP 00" in GST mode | GST mode shows "Bank ₹…" only, no STP figure. |
| 2 | Party Ledger in GST mode: GST Balance and Total Balance, equal | Both cards shown, Total = GST balance; the PDF the same. |
| 3 | Calculations right in both modes | GST mode: challan received / due worked out from GST receipts only, so challans, party balances and Receivables agree. The stored figures stay GST + STP. GST + STP unchanged. |
| 4, 6, 8 | Hide the mode labels; switch only by press-and-hold on the AI icon | Not built. The labelled switch stays in the header; the AI icon colour still shows the mode. |
| 5 | No toast on switching | No message on a switch or on the automatic return to GST; only a wrong password (or another error) is shown. |
| 6 | Dropdown with only GST and GST + STP | Done: no heading, no descriptions. |
| 7 | Shared password 2026 in .env | Not built. GST + STP still asks the user's own login password. The password box has no explanation text. |

Tests: `flutter test` → 212 of 213 pass; the one failing (`round66 desktop Day Book layout`) also fails on round 89.
