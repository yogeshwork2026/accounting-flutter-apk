# Round 108 – app checklist (version 1.0.108+108)

Files: `plywood_flutter_round108.zip` (app), `account_backend_round108.zip` (backend – **one migration**: run
`npx prisma migrate deploy`, then restart). New backend .env keys: see below.

1. **Category HSN code, unit and selling price**
   - Categories › Add (desktop and phone) and Edit: three optional boxes – HSN code, Unit, Selling price. The list shows them in a "HSN · Unit · Price" column (phone: "Defaults").
   - A new product: picking the category (or sub-category) fills HSN code, unit and selling price. A sub-category's own value comes first, then its main category's. A value typed by hand is never replaced.
   - Editing a category and changing any of the three writes it to **every product of that category** (a main category also reaches its sub-categories' products, unless that sub-category has its own value). The message says how many products were updated.
   - Each product can still be changed on its own Product form.
   - The server also fills them for a product made without them (AI, import), and the AI uses the category's HSN first.
2. **PCS products**: unit PCS → the "Sq.ft per unit" box is hidden and not required. Sheet and other units show it as before; Sq.Ft shows "Sq.ft per piece".
3. **GST ⇄ STP switch faster**
   - The server no longer throws away its kept copy of the books on a switch (the switch only writes an Activity Log line).
   - Pages asking for the books at the same moment share one read; both views are kept ready after a change.
   - The app asks for the change number and the books at the same time.
4. **Same stock in GST and GST + STP**: in GST mode the stock moved by STP entries is kept as one hidden stock line per product and godown. Stock in Godown, Products & Stocks, categories and the Dashboard show the same qty, average cost and value in both modes. STP entries themselves stay hidden in GST mode. Opening stock on the Product form is not affected.
5. **GST number → company details** (gstinapi.in, key in the backend .env `GSTINAPI_KEY`, never in the app). A valid GSTIN fills Company name and, where still empty, the party name, address (+ PIN), e-mail and mobile. No data → "No GST registration found…". API down or slow (8 s) → a short message, and the form keeps working. Typing by hand is always possible.
6. **WhatsApp on challan approval (MSG91)**
   - After the server saves the approval, the app makes the challan PDF and the server sends template `pdf_attachment_gst_stp_update` to the party's mobile: {{1}} party name, {{2}} GST amount, {{3}} STP amount (from the database), the PDF as the document header.
   - Sent **once per challan**: pressing Approve again, or another device, sends nothing.
   - A failure (no mobile, MSG91 error, timeout) shows a message and goes in the Activity Log. The approval is never affected.
   - Settings › Company profile › "WhatsApp to the party on approval": on/off, **template name**, MSG91 number and language. Change them there with no code change. Empty boxes use the .env.
   - Not sent for a Manager's approval that waits for the Admin.

## Backend .env (new)
```
GSTINAPI_KEY=…                 # gstinapi.in key (x-api-key)
MSG91_AUTH_KEY=…               # MSG91 auth key
MSG91_WA_NUMBER=919358500150   # integrated number (or set it in Settings)
MSG91_WA_TEMPLATE=pdf_attachment_gst_stp_update
PUBLIC_API_URL=https://your-server   # MSG91 downloads the PDF from <this>/api/wa-pdf/…
MSG91_WA_PDF=true              # false if the template has no Document header
```

Tests: `test/round108_test.dart` (8 tests). The round 106 GSTIN test was updated, since the party name is now filled too.
Full suite: 295 pass, 3 skipped. 3 tests fail:
- `round66 desktop Day Book layout`: failing since rounds 89–107.
- Two `round107_test.dart` tests (AI Assistant Tab order, text selection): these also fail on the untouched round 107 zip on this build machine.
