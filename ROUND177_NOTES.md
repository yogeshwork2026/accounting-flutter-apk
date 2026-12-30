# Round 177 – app 1.0.177 (build 182) + backend

Four follow-ups (30 Dec): Dashboard Last Entry date, Personal dealers in Incomplete Dealers, Incomplete Dealers list
order, and the Convert to Text message. Built on app round 175 (1.0.175) and backend round 176, so everything up to
those is included.

## Deploy
1. Backend: upload `account_backend_round177.zip`. Keep your `.env`, `uploads/` and `storage/hindi-names.json`, then
   run `npm install`, then `npx prisma migrate deploy`, then restart. **No migration and no `.env` change.**
2. App: install `Accounting_1.0.177.apk` / `SmartVyapari_1.0.177.apk`. They use the same key and package as the
   earlier APKs, so they install over 1.0.175 (or older).
3. Points 1 and 2 are fixed on the server, so they also work on phones that still have an older app.

## 1. Dashboard › Last Entry showed 30 Dec with no entry on 30 Dec
- **Cause.** Round 171 changed the rule so that approving a challan today would move the date. It counted the moment
  an entry was approved or **saved**, not only its own date:
  - a receipt, payment or general entry: when it was saved;
  - a purchase: when it was last changed;
  - a challan: when it was approved or made.
- So a receipt saved this morning with yesterday's date, an edited purchase, or an older challan approved today put
  **today** on the Dashboard. Meanwhile the Day Book for today, which lists entries by their own date, was empty.
- **Fix.** Last Entry is now the newest **own date** of an approved Challan, Purchase, Receipt, Payment or General
  Entry. That is exactly the newest day that has an approved entry in the Day Book. Pending entries never count.
  If there is no approved entry, Last Entry is not shown at all (no date and no "—").
- What this means in practice: approving a challan dated today moves Last Entry to today. Approving an older challan
  (for example one dated 19 Dec) does not, because the Day Book lists it under 19 Dec.

## 2. Incomplete Dealers › Personal-category dealers
- Round 170 already left out every party whose Area / Category is Personal (Debtors and Suppliers), but only when the
  category contained the whole word "Personal" ("Personal", "Personal A/c", "Staff Personal").
- **Gap closed.** A category written another way still showed up. It now also counts:
  - other spellings: "Personel", "Persnal", "Personnal";
  - "personal" joined to other letters: "PersonalAc", "Self-Personal";
  - Hindi: "पर्सनल", "परसनल", "निजी".
  - The same rule is used on the server and in the app, also for the Due / Locked Debtors and reminders, which
    already skipped Personal parties.
- If Personal dealers still show after this server is deployed, please send a screenshot of one, with its Area /
  Category, so its spelling can be added. A server still on round 169 only left out Personal **Debtors**, so
  Personal Suppliers kept showing there.

## 3. Incomplete Dealers keeps its order after a dealer is saved
- **Cause.** Every save changes the app's data, and the page reloaded its whole list when that happened. The list
  came back in the server's order (most missing first), with a spinner in place of the list, so it jumped and the
  scroll position was lost. The round 148 "keep the order" step ran, but this reload replaced its result.
- **Fix.** A list already on screen now keeps its order and its scroll position:
  - the dealer you saved gets its new details;
  - a dealer that is complete now leaves the list;
  - every other dealer stays where it was;
  - a dealer that became incomplete somewhere else is added at the end;
  - there is no spinner over the list.
- The server's order is used only when the page is opened, or a tab is shown for the first time. The same applies to
  Negative Stock and Incomplete Products.

## 4. Convert to Text
- The line under the photo now just says "Reading the text of the photo…". The "(usually 10–30 s)" part is gone.
  The spinner and Cancel stay, and the reading works as in round 172.

## Tests
- Backend: new `round177_entry_dates_check.js` (10 checks, including "a receipt saved on 30 Dec but dated 28 Dec does not
  show 30 Dec", "a challan dated 30 Dec approved → 30 Dec", and "no approved entry: no date"). It replaces
  `round171_entry_dates_check.js`, whose rule was reversed. Every round 169–176 check passes.
- App: `flutter analyze lib` shows no errors. New `test/round177_test.dart`:
  - after a save the list keeps its order, the completed dealer leaves, and there is no spinner;
  - the order-keeping rule on its own;
  - the Personal spellings.
  Also passing: `round170_photo_text_test`, `round113_test`, `round175_test`, `round134_test`. `round169_dashboard_test`
  now expects no Last Entry when there is no approved entry. Its other two tests stop on the known "foundation debug
  variable" test-setup issue, the same as on round 175.
- APKs: package, version 1.0.177 (182), label and signing certificate checked.
- Not tried on a real phone.
