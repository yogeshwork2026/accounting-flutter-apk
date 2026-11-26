# App – Round 77 checklist (includes round 76)

## DB migration: NO (backend)

## Changed files
- lib/pages/assistant.dart – the product / party search list under an AI question ignores spaces and case: "ved416",
  "VED 416", "ved 416" all list "VED 416".
- lib/pages/purchases.dart (round 76) – Pending tab text.

## Test on the phone
1. AI Assistant → purchase photo → when it asks "which product for line N", type VED 416, VED416 or ved 416 → the line
   becomes VED 416 with the bill's qty and rate (no "not found", no new product).
2. Type ved416 in the search box under the question → VED 416 is listed; tap it → used directly.

## Tests
`flutter test` – 190 passed.
