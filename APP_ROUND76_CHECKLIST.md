# App – Round 76 checklist

## DB migration: NO (backend)

## Changed files
- lib/pages/purchases.dart – the Pending tab text says pending purchases are shown whatever their bill date (the server
  now lists every pending purchase in that tab, the period does not hide them).

Everything else of round 76 is in the backend (AI reading of Virgo bills, supplier branch, save check). Update both.

## Test on the phone
1. AI Assistant → attach the Kota Virgo bill (F21270000574) → the form shows Virgo Laminates Kota, and rows qty 6 @571.63,
   qty 4 @601.97, qty 2 @471.63 on their own products (by the hand-written code 438 / 2760 RMC / 491).
2. Attach the Jaipur bill (F21210001635, 31 Oct) → Virgo Laminates Jaipur, 440 × 2 @571.63 → Confirm → the reply says
   "bill date 31 Oct 2026 … it is in Purchases → Pending".
3. Purchases → Pending with "This month" → both AI purchases are listed (also the 31 Oct one).
4. If a product code is not in your products, the chat asks which product (the qty / rate of that row stay the same).

## Tests
`flutter test` – 190 passed.
