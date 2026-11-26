# Round 72 – App checklist

Changed / new files (lib/):
- pages/capital.dart (new) – Capital Details page: name, assets, liabilities, calculation, financial year
- pages/dashboard.dart – Capital card (admin), tap opens details
- pages/registry.dart, core/logic.dart, app/ctl.dart – Capital page registered
- pages/approvals.dart – admin Edit / Delete on pending requests
- pages/entry_tabs.dart – Pending tab Edit (incl. Purchase) / Delete for admin
- pages/purchases.dart – "Freight Amount" → "Other Expenses"; edit a pending purchase
- pages/admin_pages.dart – Balance sheet: earlier-year profit in Capital, this year's profit separate
- pages/assistant.dart – AI review form shows Other expenses

Test steps:
1. Dashboard (admin) → Capital card shows value; tap → details; Add/Edit name → shows on card.
2. Capital page → add an Other liability line → Capital goes down.
3. Pending tab (admin) → Edit / Delete on Purchase, Receipt, Payment, Transfer, General Entry.
4. New Purchase → "Other expenses" box.
5. AI: "Greenply se GST bill aaj, 10 pcs Hinges SS @ 45, freight 300" → form opens directly, rate 45, Other expenses 300.
6. AI: "cash se HDFC me 1000 jama karo" → Transfer form directly.
7. AI: photo / PDF of a bill → review form; unclear rates asked.

`flutter test` – all 183 tests pass.
