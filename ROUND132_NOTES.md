# Round 132: challan PDFs, WhatsApp party totals, original files in Challan Activity, camera crop, AI matching

## Deploy
1. Backend: `account_backend_round132.zip` (copy it over the current folder; it carries no `.env`, `.secrets/` or
   `storage/`, so the server keeps its own). Then:
   - `npx prisma migrate deploy` (one new, additive migration: `20270108100000_round132_order_files`, adds
     `order_messages.file_key`)
   - `npx prisma generate` (the new column must be in the Prisma client; until it is, chat files simply stay in the
     database as before)
   - `pm2 restart`. No .env change.
2. App: version **1.0.130+132** (`plywood_flutter_round132.zip`, APK `plywood_accounts_1.0.130.apk`). Signed with the
   same key as 1.0.129, so it installs over 1.0.129 without uninstalling. Build the Windows / Linux desktop app from
   the zip as before.
3. Checks: `node scripts/round132_check.js .` runs without a database (31 checks). App: `flutter test test/round132_test.dart`.

## 1. WhatsApp after approval: the party's total GST and STP outstanding
- body_2 (GST) and body_3 (STP) of the `pdf_attachment_gst_stp_update` message are now the PARTY's balances, each book
  on its own: every approved challan, the opening balance, receipts, returns and general entries, read after the
  approval (so this challan is included). They are no longer this challan's own amounts.
- An advance (Cr balance) on a book is sent as ₹0.00.
- The challan's Activity (WhatsApp entry) keeps the two amounts that were sent.

## 2. Pending Challan and SPH Orders photos / PDFs in Wasabi
- Same bucket and set-up as the AI Assistant (Super Admin › storage), folder `orders/<yyyy-mm>/<message id>.<ext>`.
- The message is saved and shown at once; the upload runs right after in the background, then the file is taken out
  of the database (`file_key` keeps where it is). The chat, Dispatch and the challan's Activity read it back from
  Wasabi. Nothing is slower for the user.
- When a challan is dispatched, any file not yet in Wasabi is uploaded first, so it is never lost.
- A shop without Wasabi keeps the files in the database, exactly as before.
- Super Admin › Storage shows the `orders/` folder too.

## 3. Challan Activity: the original photo or PDF
- A challan made by the AI Assistant from a photo / PDF, or from a Pending Challan / SPH Orders message, shows
  **View photo** / **Open PDF** buttons on its "Created" entry, both on the timeline and in the entry's details.
- A photo opens in the zoomable viewer, a PDF in the PDF viewer (print / share from there).
- The files come from Wasabi through `GET /api/challans/:id/activity/file?ref=…`. Only a file that this challan's own
  history names is served.
- Needs Wasabi for the shop, with "AI scan photos" kept (Super Admin). AI challans made before this round have no
  link to their photo (the photo was kept, but nothing recorded which challan it made). Pending / SPH challans made
  before this round show their photos only when the file was still in the database.

## 4. Camera crop (AI Assistant, Pending Challan, SPH Orders)
- After a photo is taken with the Camera button, the crop screen opens: drag the corners, then **Crop**. **Use full
  photo** sends it as taken; **Cancel** sends nothing. The cropped photo is what the AI reads.
- Photos picked from the gallery / files are not cropped (as asked: the camera only).

## 5–6. WhatsApp Activity and Activity Log pages
- WhatsApp Activity: the second "WhatsApp Activity" heading and its description are gone (the page header keeps the
  title). **Messages Sent · Failed · Pending** are in one row; tap one to show only those messages, tap it again (or
  "Show all") for everything.
- Activity Log: the "Activity log" heading inside the page is gone; the page header keeps it. Search and the
  Everyone / Administrator / Manager buttons are on one line.

## 7. GST Challan paper (print and share)
- Smaller text and less empty space: a challan with 7–8 products is one A4 page (checked with 1 and 8 products,
  long product names included). The bottom no longer pushes a one-product challan onto a second page.
- Removed: Place of supply, Intra-state (CGST + SGST), "GST on rates: Inclusive", the "Rates are inclusive of GST…"
  note, and the second HSN / tax table under the products.
- Product table: # · Product · HSN · Unit · Qty · Rate (with **Incl. GST** under it) · Taxable · **CGST** · **SGST** ·
  Amount. CGST and SGST each show their % (9%) and the amount. An inter-state (IGST) challan shows one IGST column.
  Product names wrap instead of being cut.
- Received / Balance due are replaced by **Before Balance** and **After Balance**: the party's balance on the GST
  book up to the challan date without this challan, and with it.

## 8. Cash Challan paper → "Estimated Challan"
- Heading **ESTIMATED CHALLAN**; the number shows its last four digits (`-0485`); Challan No · Date · Made by on one
  line; smaller text.
- Sub total, Received and Balance due are gone; **Before Balance** / **After Balance** (STP book) are shown.
- 7–8 products on one page; no forced second page.

## 9. Mixed challan (GST + STP)
- Print: the GST challan layout of point 7, with GST bill total, STP part and the combined Total. Before / After
  Balance count both books here, because the paper shows both amounts.
- Share (the WhatsApp PDF sent on approval, the Share button / menu, and Share in the print preview): the Cash
  challan style. Product · Unit · Qty · Rate · Amount at the rate typed before the approval (with GST when the
  challan's rates include GST; not the lower GST-bill rate), then GST Bill Total, STP Amount and Grand Total, plus
  Before / After Balance. Checked: 8 lines + freight add up to the grand total (GST bill + STP).

## AI Assistant (also Pending Challan and SPH Orders: they use the same matching)
1. **Party names**
   - Short forms are the same name: Jn = Junction, Bros = Brothers, Ent = Enterprises, Ply = Plywood, Rd = Road.
     "Pvt Ltd", "& Co", "M/s" and "and / &" are ignored. So "Deepak Plywood Hanumangarh Jn." finds "Deepak Plywood
     Hanumangarh Junction".
   - A spelling slip in a long word ("Hanumangargh") finds the party when exactly one party fits every word.
     Short-name changes are never guessed ("Rakesh" is not "Rajesh"; it is only offered as a suggestion), and two
     close parties are always asked.
   - The party's firm / company name is matched too.
   - Creating a new party that is an existing party written short is stopped with the existing one offered, so no
     duplicate party is made.
2. **Products**: sizes written differently are the same ("18 mm" = "18mm", "8 x 4" = "8*4" = "8x4"). A "Freight amount"
   / cartage / bhada row on a photo is no longer read as a product: it goes into the challan's Freight box (taken as
   including GST, like the photo's rates).
3. **HSN for a new product**: the category's HSN is filled in, also when it was typed on the category with spaces or
   dots ("4412 99 90"). Changing the category on the final form brings the new category's HSN. A category with no
   HSN: the AI asks for it.
4. **Master data**: the AI reads the live Party and Product masters (the same book the app uses, refreshed after every
   save). I could not reproduce the exact screenshot case without your data. The most likely cause is a short form
   (Jn / Junction) or a spelling slip, which are both handled above. If a name is still missed, send me the party's
   name exactly as it is saved in the master and the photo, and I will check that case.

## Older checks whose expectations changed on purpose
- `round108_check` expected the WhatsApp amounts to be the challan's own GST / STP. They are now the party's totals
  (item 1), so that one line fails.
- App test `round66_test` (desktop Day Book layout) was already failing before this round.
