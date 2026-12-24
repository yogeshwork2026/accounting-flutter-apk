# Round 163 – Product Summary (1.0.164, build 167)

## Backend
- NEW `src/services/productSummary.service.js`; routes `GET /reports/product-summary?pid=&from=&to=` and
  `GET /reports/product-summary/items?pid=&side=customers|suppliers&level=parties|docs&party=&page=&pageSize=`.
- Summary: product details, stock on the To date, average cost, Total Net Sales (after sale returns, after the challan's
  discount / claim, before GST), Total Sale Qty, Last Sale Date, Last / Min / Max rate, No of Invoices, purchase totals;
  month-wise sales and purchases with qty, amount and rate (= amount ÷ qty) of each month.
- Customers / Suppliers: each party once with the total qty (net of returns), latest first; a party → its challans /
  purchase invoices of this product (lines of one document joined), newest first; 20 a page.
- Pending / cancelled challans, pending / rejected purchases and stock moves are left out.
- Check: `node scripts/round163_check.js` (18 checks).

## App
- NEW `lib/pages/product_summary.dart` – Summary (Overview / Sales / Purchase, collapsible, totals on the heading line),
  Customers, Suppliers; From / To dates; infinite scroll.
- Product Details: Recent sales / Recent purchases removed; "Product Summary" button; Selling price / Average cost cards
  open the Product Summary. Stock cards have a "Product Summary" action.
- Products carry no photo field, so the Overview shows the product icon in the photo's place.
- Tests: NEW `test/round163_test.dart`; `round135_test.dart` updated (the old product history tests).
