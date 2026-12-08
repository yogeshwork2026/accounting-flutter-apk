# Round 107 – app checklist (version 1.0.107+107)

1. **Debtor / Creditor**: GST Number and Company Name sit on one line at the top of the form. Company is still filled from the GSTIN and can be edited.
2. **Totals match the PDF**:
   - The AI form keeps the sq.ft per piece in full (12.0038, not 12), so a Sq.Ft line shows the bill's own amount.
   - Same on Challan review. Together with the backend fix, the entry, the PDF and the software total agree.
3. **Select and copy text**:
   - Text anywhere in the app (pages, forms, tables, details) can be selected by dragging with the mouse and copied with Ctrl+C or right-click → Copy.
   - Buttons and links still show the hand cursor.
4. **AI Assistant keyboard**:
   - Tab moves message box → microphone → Send. A blue ring shows which one has the focus, and Enter or Space on it presses it.
   - Enter in the message box still makes a new line.
5. **Purchase party list**: "create purchese" (and similar spellings) now starts the guided Purchase entry, which shows the supplier list to pick from.

Tests: `test/round107_test.dart` (plus the round 106 form test updated for the one-line layout).

Full suite: 289 pass. The old "round66 desktop Day Book layout" test still fails, as it did before this round.
