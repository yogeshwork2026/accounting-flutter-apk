# Round 164 – Product Summary follow-ups (1.0.165, build 168) – app only

Backend: unchanged since round 163 (account_backend_round163.zip has the Product Summary routes – it must be live).

- Products & Stock: a tap on a product (card / table row) opens the Product Summary. `openDetail('product', …)` now
  opens the Product Summary everywhere, so the old Product Details page is no longer shown (stock table: "Summary").
- Product Summary: the name alone at the top; Overview is one line-by-line list (code, category, unit, HSN, GST, stock,
  SP, CP, stock value, opening stock, sales and purchase figures) – each detail once, no cards.
- ⋮ beside the dates: Edit, Adjust Stock, Price, Share Stock, Delete (each follows the Product Edit / Delete tick;
  `productMenu`, `saveProductAdj`, `deleteProduct` in stock.dart).
- Back steps (`StepBack` mixin in common.dart): phone Back and desktop Esc undo the tab / dates / customer / supplier
  (Product Summary), the tab / dates / category / product (Party Summary), the tab / category / side (Debtors &
  Creditors, also Outstanding receivable / payable), with the scroll position, then go to the page before. The Back arrow
  in a page header leaves the page at once (`headerLeaving` in widgets.dart; shell `_back(header: true)`).
- Sideways scrolling: card strips, tab rows, tables and filter rows (`VFirst` in widgets.dart) take a finger's move
  only when it is clearly sideways, so scrolling up / down no longer moves them left / right.
- Challan Details: no Return button (Ctrl + F8 still makes the sale return there; the Challans list keeps its Return
  button); Party Ledger + Party Summary together on one row, first. Purchase Details: Party Ledger + Party Summary.
- Tests: round163_test (overview list, ⋮ menu, back steps, header Back), round153_test (D&C steps again).
