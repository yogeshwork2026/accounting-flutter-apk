# App – Round 79 checklist (round 78 + the Antigravity changes merged)

## DB migration: NO new one

## Changed files (from Antigravity, built on round 78 – nothing from round 78 lost)
- lib/pages/approvals.dart, entry_tabs.dart – Approve a General Entry: a popup shows all Credit (Cr) and Debit (Dr) lines and the totals.
- lib/pages/assistant.dart – AI form: old forms lock after a new message; qty / rate boxes refresh; totals always shown on
  item forms; a select value not in the list still shows; no placeholder over a filled box.
- lib/pages/details.dart – Challan details: Other expenses, Claim discount, Cash for party. General Entry details show every Cr / Dr line.
- lib/pages/payments.dart – Payment: GST / Cash balance of the supplier (payable / receivable), first unpaid invoice picked by itself, invoice count + total.
- lib/pages/purchases.dart – Approve purchase: one popup with each product's rate (vs saved rate), fill missing rates, totals recalculated, plus Cash for party.
- lib/pages/transfers.dart – Journal form knows it came from AI (`_ai`); General Entry rows open with their Cr / Dr lines.

## Test on the phone
1. AI: "general entry" → add Credit lines, then Debit lines until totals match → Review & Save → Approvals popup shows all lines.
2. AI: purchase from a bill photo without rates → Approve → the popup asks the rates, total updates, Approve saves.
3. Payments → pick a supplier → GST / Cash balances shown, first unpaid invoice selected.
4. Challan with Other expenses / Claim → Details show them.
5. AI typed purchase without rate → it now asks the rate (round 78 filled the saved cost).

## Tests
Not run here (no Flutter SDK in this environment) – run `flutter test` once.
