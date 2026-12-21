# Round 152 – Esc back to Global Search, lists start fresh (version 1.0.154, build 156)

Desktop app. Not yet tried on a real Windows PC.

## 1. Global Search → Esc goes back to it
- Open Global Search, find a party and open its Ledger (or any entry). **Esc** (or Backspace) closes the ledger and
  **Global Search comes back with the same search, the same results and the same result picked**. Esc again closes
  the search and you are back on the page you started from.
- Only when the ledger / entry was closed with Esc or Backspace. Going to another page from there (Ctrl + 1, the menu …)
  does not bring the search back.

## 2. Lists start fresh every time a page opens
- No entry is picked when a page opens (Challans, Purchases, Sales, Receipts, Payments, Ledgers, Day Book, Party
  ledger, reports …). The list has the keyboard, but no old entry stays picked.
- **↓** starts on the first entry and goes down; **↑** starts on the last entry and goes up. The page scrolls to the
  picked entry every time. Enter / ← / → on a fresh list pick the first entry.
- ↓ from the page's main button ("+ New …") or a button / filter above the list goes onto the first entry; ↑ from
  under the list goes onto the last.
- Ctrl + R with nothing picked opens New Receipt (as asked in round 151).

## Checks
- flutter analyze: no errors. New tests test/round152_test.dart (3); 6 older tests changed to press ↓ first (they
  expected the first entry already picked). Full suite: all pass except the old round66 "desktop Day Book layout".
- APKs: Accounting_1.0.154.apk, SmartVyapari_1.0.154.apk – versionCode 156, same signing certificate.
