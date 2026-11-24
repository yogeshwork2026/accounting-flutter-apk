# Round 65: desktop (Windows & Linux) layout, Gmail share, the Settings hang, Approvals View, AI re-check and several files

Round 65 builds on round 64. It has **no new migration**. Update the app **and** the backend, then restart the server.

Files:
- `plywood_flutter_round65.zip`: the app.
- `account_backend_round65.zip`: the backend.

**Desktop only:** every desktop change below applies only in the Windows and Linux app, at a window width of 700 px or more. The phone APK (and an Android tablet) looks and works exactly as in round 64. The one exception is the Approvals View (section C), which was asked for both. Windows and Linux use the same code, so they look the same. No calculation, validation, saving rule or approval rule was changed.

## A. Desktop application

| # | Point | Status | What changed |
|---|-------|--------|--------------|
| 1 | Number pagination | ✅ | Every list that loaded more on scroll now has page numbers at the bottom: **‹ Previous · 1 2 3 … · Next ›**. S No carries on across pages (page 2 starts at 11). The phone still loads more as you scroll. |
| 2 | Horizontal scrollbar | ✅ | A wide table, a toolbar row and a tab row show a visible sideways scrollbar while they are wider than the window. The scrollbar disappears when everything fits. |
| 3 | Dashboard: Party on the first row | ✅ | The Party box stays on the same row as the period and the dates. It shrinks to fit. A long name ends in **…** and the full name shows on hover. A click opens the party list, as before. |
| 4 | Day Book | ✅ | Row 1: period type, **Year** dropdown, search and **Export PDF**. Below it are the **12 months on one row** in equal boxes, and then the **dates of the chosen month on one row**, lined up evenly. A narrow window scrolls them sideways and never wraps them. |
| 5 | Debtors & Creditors | ✅ | Column order: **S No, Action, Code, Name, GST, Cash, Balance**, then the rest. Action holds icons only (Ledger, PDF, Share, Edit …), with the name on hover. There is no ⋮ menu. |
| 6 | Challan top in two rows | ✅ | Row 1: **All / Tax / Cash**, **Share** (icon only) and **PDF**. Row 2: **Search**, the period dropdown (with "Custom dates…"), Filter, and **New Challan**. Action is the first column, with icons and their names on hover. |
| 7 | Sales | ✅ | Same layout as Challan. |
| 8 | Purchases | ✅ | Same layout as Challan. |
| 9 | Receivables | ✅ | All / GST / Cash, City / Outstation, Search and PDF are on **one row**. |
| 10 | Quotation | ✅ | Same layout as Challan. |
| 11 | Receipt | ✅ | Same layout as Challan. |
| 12 | Payment | ✅ | Same layout as Challan. |
| 13 | Transfer | ✅ | Action is the first column, with Edit and Delete icons. |
| 14 | Expense, Income, General Entry | ✅ | Action is the first column, with icons. The **Add / Edit entry** form used to slide up from the bottom of the window, where its end was cut off. On desktop it now opens as a box near the **top**, as tall as the window allows, and it scrolls inside when it is long. |
| 15 | Challan Report | ✅ | Two clean rows. Row 1 is the period, the From / To dates and the Party box. Row 2 is **Daily / Weekly / Monthly**, **All / Tax / Cash**, status, Expand all, then **Export PDF** and **Print** on the right. |
| 16 | Action column the same everywhere | ✅ | This is done once, in the shared table, so every list follows it. Action comes first (right after S No), shows icons only, and gives each icon's name on hover. There are no ⋮ menus on desktop (Debtors & Creditors, Categories, Party lists), and every icon runs the same action as its old button. A button without its own icon gets one from its name, e.g. Approve ✓ and Reject ✗. |
| 17 | Share through Gmail | ✅ | **Share** on desktop now saves the PDF in **Downloads**. It then opens a **new Gmail message in your browser** with the subject and a short message already filled in, and opens the Downloads folder with the file selected. A message tells you to attach the file. This works for challans, sales, purchases, quotations, receipts, payments, lists, ledgers, statements and the bilty photo. Gmail in the browser cannot accept a file from another program, so dragging the file into the message is the one step left. If no browser opens, the message gives the path of the saved PDF. |
| 18 | Settings / Godowns hang | ✅ Fixed | See the root cause below. |
| 19 | Desktop speed | ✅ | The Godowns fix, the logo fix and a faster "which godown" lookup used by every stock figure. The Dashboard's old-server fallback now uses the quick stock index. Pages are shorter now that they use page numbers instead of an ever-growing list. |

### Root cause of the Settings / Godowns hang
- **Godowns tab:** the "Products in stock" column counted products with stock **by scanning every purchase and every challan line, once for every product, for every godown**. With about 1,700 products, 3 godowns and a full year of bills, that is billions of steps. They ran again on every key press in the "New godown name" box. Now the count comes from the stock index the product pickers already use, which goes over the book once and is kept until the book changes. The figures are the same; a test compares both ways.
- **Settings › Company profile:** every logo was turned from text back into a picture, at full size, on every rebuild (each key press). The logo is now decoded once, kept, and drawn at thumbnail size.
- **Every stock figure:** working out a line's godown used to copy the whole godown list for every line. Now it reads the first godown directly.

## B. AI assistant

| # | Point | Status | What changed |
|---|-------|--------|--------------|
| 1 | "I already added it" | ✅ Fixed | "product added please check again", "maine add kar diya", "I have already added it", "check again", "dobara search karo", "admin ne approve kar diya" and similar messages make the AI **search the updated database again**. They are never taken as a product name (the screenshot bug). If the product is found, the reply says "found ✅" and the form goes on. If it is still missing, the reply says it searched again and offers 🔄 **Check again**, Create new and Skip. A 🔄 Check again button now sits next to every "not found" question. |
| 1b | A product waiting for admin approval (9104 SMT) | ✅ | A product a Manager created that the admin has not approved yet **is not in the books**, so a challan line cannot use it. The AI now says "9104 SMT is waiting for admin approval" and offers 🔄 **Check again** and ⏭️ **Skip**. It never offers Create new again, which made the duplicate. Once the admin approves it, "check again" finds it. |
| 2 | Understand the message first | ✅ | Before searching, each message is read as a re-check, a question ("why not found?"), an instruction ("please wait", "keep inclusive", a bill or date change) or product details. Only product details are searched. A question gets an answer, then the open question again. Text sent with a photo or PDF is used: the party, bill type and bill no in the message take priority over what was read from the file. |
| 3 | Several PDFs / images in one chat | ✅ | You can say **one challan for all files**, **a separate challan for each file**, or **only files 1 and 3** ("pehli aur teesri file", "file 2 and 3"). With separate challans, the first file's form opens, and after you confirm it the next file's form opens by itself until all are done. If you say nothing and the files are for **different parties**, the AI asks which you want and does not guess. Pages of one bill (the same party) are merged without asking. Every product of every file is kept (the limit went from 60 to 200 lines). This works for Challan, Sales and Quotation, and for Purchase bills. |
| 4 | AI creation in every module | ✅ Checked | Sales, Purchases, Quotations, Receipt, Payment, Transfer, Expense, Income and General Entry each reach the same save as the manual page, with the same fields and checks (see checks below). Also fixed: "sale banao <party> <products> rate 50" opens Sales; "keep inclusive" at "more products?" is no longer taken as a product; a new product's summary shows the category name, not its code. |

## C. Approvals page: View (phone APK and desktop)

| Point | Status | What changed |
|-------|--------|--------------|
| View on every entry | ✅ | **Waiting, Approved, Rejected and All** each have a **View** button on every entry (on desktop, an eye icon in the Action column). |
| Tap the entry | ✅ | A tap or click anywhere on the entry (the phone card or the desktop row) opens the same details. |
| What View shows | ✅ | Module, New / Edit / Delete, amount, who sent it and when, who approved or rejected it and when, the reject note, any error, and what it means ("not in the books until the admin approves it" / "saved in the books" / "nothing was saved"). Then every part of the request with all its fields in plain words: date, party, account (Tax / Cash), number, amounts, narration, category, godown, and the products with qty, rate, GST % and godown. For an edit, the table shows **Now** next to **After approval**, with the changed values highlighted. |
| Approval logic | ✅ Unchanged | Approve, Reject and Cancel are the same buttons with the same messages. View only reads the request (the existing `GET /approvals/:batch`). |

## Checks
- **Server:** `node scripts/round65_check.js` has 38 checks, all passing, with no database needed. They cover:
  - the re-check messages and the pending-approval product;
  - "please wait" and questions not taken as product names;
  - several files: ask / one / separate / selected, the answer to the question, and text taking priority over the file;
  - all 9 AI modules reaching their save;
  - "keep inclusive".

  `round64_check` and `round63_check` still pass.
- **App:** all 151 tests pass, 3 are skipped as before, and 8 of them are new in round65_test. The new tests cover:
  - the desktop Action column, its icons and its hover names;
  - Android unchanged;
  - page numbers and S No across pages;
  - the sideways scrollbar;
  - the two-row list top;
  - the Gmail address;
  - the Godowns stock count matching the full scan;
  - the Approvals View contents.

  `flutter analyze` shows no errors.
- **Limit:** there is no MySQL, AI model, Windows / Linux desktop or phone here, so these were not run end to end on your data. The layouts were checked in widget tests at desktop and phone sizes. Gmail opening uses the computer's default browser (`rundll32` on Windows, `xdg-open` on Linux). Please try Share, Settings › Godowns, Day Book and Approvals › View after updating.
