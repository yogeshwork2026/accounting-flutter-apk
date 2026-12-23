# Round 157 – AI Assistant: full product names from PDFs (backend only)

Problem: a Tally-style tax invoice PDF (rows like `1  Ved 260  30 pcs  420  pcs  12,600`) was read as **"Ved"** on
every row. The PDF row reader took the row apart from the right and counted the design number at the end of the
description ("260") as one more number column, so every product lost its code. The picture (vision) reading of the
AI Assistant could also shorten names, and dropped sizes in brackets such as "(84x39)" as if they were remarks.

## Changes (account_backend)
- `src/ai/pdfInvoice.js`
  - `parseLine`: uses the PDF's column gaps; the whole Description cell is the product name ("Ved 260", "VED 411",
    "Ved 467 (84x39)", "Ved 267 8x4"). Only the cells after it are read as Qty / Rate / Amount. Rows without column gaps
    are read as before. "Batch : Primary Batch" lines are still left out.
  - matching: 96x48 = 8x4 (and 84x36 = 7x3, 72x36 = 6x3); a row with a size is not matched to a product of the same
    number without that size ("VED 491 (8X4)" is not "VED 491") unless the shop's own code is written on the row.
- `src/ai/challanFlow.js` (AI Assistant challan from a PDF / photo)
  - `readDoc`: for a PDF with printed text, the printed item rows (when every row's qty × rate = amount) are used as the
    items; the picture reading still gives party, date and bill type. Photos are unchanged.
  - the reading prompt now says the product is the whole Description text with its number and size.
  - a size in brackets "(84x39)" / "(8X4)" is kept as part of the name; other bracket remarks are still dropped.
  - `matchProduct` / `rowProduct`: 8x4 = 96x48; a size on the row must be the product's size too.
- `src/ai/scan.js` (Gemini reading of a PDF purchase / auto): when the reading has the same rows as the PDF text but
  a shortened name, the printed name is used.
- `scripts/round157_check.js`: 17 checks, all pass. All other round checks give the same results as round 156.

Product Master matching: exact name, case and spaces ignored ("VED 411" = "Ved 411", "ved260" = "Ved 260"). A row
whose product is not in the Product Master is asked in the chat (closest products offered), never guessed.

The app (APK / desktop) is unchanged: Accounting / SmartVyapari 1.0.158 stay current. Restart the backend after updating.

## Round 157 (second part) – rows missed from a long PDF, product numbering (app 1.0.159+161)

Problem: an invoice with 163 rows was read as 161 – rows 116 "9510 NO" and 117 "9511 NO" were missing. The word "NO"
in the product name was taken as the unit "Nos", so the whole name was taken as numbers and the row was dropped.

Backend:
- `pdfInvoice.parseLine`: a unit word inside the product name ("9510 NO", "1234 PCS") stays in the name; the row is
  read (also without column gaps). A unit after the qty ("BWP 10 nos") is still a unit.
- AI reading prompts (challan and purchase): the whole Description cell is the product; "NO" / "NOS" / "PCS" inside it
  is part of the name and such rows are items.
- With the PDF's own rows read right, the AI's row count check now knows the bill has 163 rows; for the AI Assistant
  challan the printed rows of a text PDF are used.
- AI chat: the product question says "Product 5 of 44", and the product list before "add more products?" is numbered
  1, 2, 3 … with the count.
- `scripts/round157_check.js`: now 19 checks, all pass.

App (`plywood_flutter`, version 1.0.159+161):
- AI challan review (`challan_review.dart`): "Products (N)" count, and every product line is numbered 1, 2, 3 … also
  while making changes.
- AI Assistant "Items read" table (`assistant.dart`): first column "#" with 1, 2, 3 …
- New `test/round157_test.dart`.
