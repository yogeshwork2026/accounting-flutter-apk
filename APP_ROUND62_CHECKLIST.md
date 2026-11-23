# Round 62: Debtors & Creditors – each party once, and correct tab counts

Round 62 builds on round 61. It has **no new migration**. Update the app **and** the backend (the main fix is on the server), then restart the server.

Files:
- `plywood_flutter_round62.zip`: the app.
- `account_backend_round62.zip`: the backend.

| # | Point | Status | What changed |
|---|-------|--------|--------------|
| 1 | Same party on both Debtors and Creditors | ✅ Fixed | **Root cause:** for a *customer* the server put it under Debtors whenever its GST or Cash bill had a bill-wise due, and separately under Creditors when its Total balance was Cr. Shiv Ji Yamunanagar has GST ₹6,59,736 Cr and Cash ₹3,91,913 Dr, so it showed as a debtor of ₹3,91,913 (its Cash part only) **and** a creditor of ₹2,67,823. Now every party (customer or supplier) is placed by its **net Total balance** (GST + Cash), exactly the "Total balance" box on its ledger: Total Dr → Debtors only, Total Cr → Creditors only, Total 0 → not listed. Shiv Ji now shows only under Creditors, ₹2,67,823 to pay. |
| 1b | Amount shown | ✅ Fixed | The amount is the Total balance from the ledger (not the bill-wise due of one account). The GST / Cash columns are split as before. |
| 1c | Dashboard Receivable / Payable | ✅ Same rule | The dashboard totals use the same one-side-per-party rule, so they match Debtors & Creditors. |
| 2 | Debtors / Creditors / Both tab counts | ✅ Fixed | **Root cause:** the counts were the totals for the whole book, so with a search ("shiv ji") the tabs still said Debtors (269) / Creditors (32) while only 1 record was shown, and a party on both sides was counted twice. Now each count is the number of parties that tab actually shows, with the category, search, Type and City / Outer filters applied. Debtors + Creditors = Both. |
| 2b | Category tab counts ("All parties · N", "Creditors · 42"…) | ✅ Fixed | Counted on the same filtered list, one per party. Note: **"Creditors · 42" is a category** (Area / category named "Creditors"), not the Creditors tab: it counts the parties in that category, which can be debtors or creditors. |
| 2c | Search in counts vs list | ✅ Fixed | The list and the counts now use one filter (every word in any order, name / company / mobile / code / area). Before, the counts used a different search, so they could disagree with the list. |
| 3 | Summary cards | ✅ Consistent | "Debtors · to receive" and "Creditors · to pay" totals and party counts come from the same one-side-per-party list (whole book). The Categories card now says "N parties" (was "entries", which double-counted). |

## Checks
- Server: the Debtors & Creditors report was run against a test book with Shiv Ji's balances (GST 6,59,736 Cr, Cash 3,91,913 Dr), a plain debtor, a plain supplier, a supplier with mixed GST / Cash and a settled party. Shiv Ji appears once, as a creditor of ₹2,67,823; no party appears twice; Debtors + Creditors counts = Both; search "shiv ji" gives 0 debtors and 1 creditor; dashboard runs. The same test fails on round 61 (Shiv Ji on both sides), confirming the cause.
- App: all 133 tests pass, including 4 new ones (round62_test: counts for search "shiv ji" are 0 / 1 / 1, words in any order, Debtors + Creditors = Both with each party once, category counts with filters). `flutter analyze` shows no errors.
- **Limit:** no MySQL here, so the server was not run end to end on your data, and no built-app screenshots were taken.
