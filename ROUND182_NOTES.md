# Round 182 – app 1.0.182 (build 187) + backend

Built on round 181 (app) and round 180 (backend), so everything up to them is included. Four points of 1 Jan.

## Deploy
1. **Backend**: upload `account_backend_round182.zip`. Keep your `.env`, `uploads/` and `storage/hindi-names.json`,
   then `npm install` → `npx prisma migrate deploy` → restart.
   **One new migration** (`20270119100000_round182_gst_details`): adds the table `gst_details` and three columns on
   `order_messages` (`edited_at`, `edited_by`, `edited_name`). **No `.env` change.**
2. **App**: install `Accounting_1.0.182.apk` / `SmartVyapari_1.0.182.apk` over 1.0.181 (same key, same package).
3. Points 2 and 3 need the new server. Points 1 and 4 are in the app only.

## Simple words (Hinglish)
1. **Pending Actions › Incomplete Dealers**: party update karke wapas aane par list ka order, scroll aur jagah same
   rahegi. Sirf us party ki line badlegi. Agar party ab complete ho gayi hai, to wo usi jagah hari line
   "Complete – nothing missing now" ke saath dikhegi (list hilegi nahi). Page dobara kholne par complete parties hat jayengi.
2. **Debtors / Creditors – GST number**: ek GST number pehli baar daalne par GST API se details aati hain aur
   database me save ho jati hain. Wahi number dobara (kisi bhi party, kisi bhi din) daalne par details database se
   aayengi, API call nahi hoga, credit nahi lagega. Jo GST number pehle se kisi party me saved hai, uski details bhi
   us party se aa jayengi. Message ke end me "from saved details" likha aayega.
   Dhyan rahe: bilkul naya GST number (jo database me nahi hai) abhi bhi GST API se hi aayega, aur gstinapi.in par
   credit khatam hai to wo fail hoga jab tak credit add nahi karte.
3. **Pending Orders / SPH Orders**: koi chat edit karega to wo chat light orange rang me dikhegi. Baaki members ko
   wahi notification jayega jo nayi chat par jata hai: "Pending Orders · Rahul (edited)", "Edited: …" (phone push,
   app ke andar message, aur bell me bhi).
4. **Party-wise rate in Challan**: party ka fixed rate ab har baar lagega – naya challan, doosra/teesra challan,
   aur purana challan edit karte waqt bhi. Haath se type kiya hua rate nahi badlega (neeche dekhiye).

## 1. Incomplete Dealers keeps its place
- Cause: the list shows 30 rows and adds more while scrolling. When a party became complete it left the list, the
  row count went down by one, and the list went back to its first 30 rows. The page got shorter, so the scroll
  place jumped and the names seemed to change places.
- Fix: the rows already shown stay shown (the list no longer falls back to 30). A party that is complete now keeps its
  place with a green "Complete – nothing missing now" line instead of leaving, so no row moves. Its new details come
  from the server; nothing else is reloaded from the top. Reopening the page gives the fresh list.
  Export leaves out rows completed since the page was opened.

## 2. GST lookup: database first
Order of lookup for a valid GSTIN:
1. `gst_details` – the provider's answer saved on an earlier lookup (shared by every shop; GST registrations are public).
2. A party of this shop saved with this GSTIN (not URP): its company / name, address, city, state, pincode, mobile, e-mail.
3. Only then the GST API (gstinapi.in). A found answer is saved in `gst_details` for next time.
- A database problem never stops a lookup (the API is asked as before). The 5-minute memory is unchanged.
- The GST API log (Admin › API Logs › GST) shows "answered from the database … no request made" for 1 and 2.
- Settings "GST data API off" and the Super Admin's switch still stop the lookup as before.

## 3. Edited chats
- Saved with each edit: when, and who (`edited_at`, `edited_by`, `edited_name`).
- The open apps get the edit (live) and show the same toast / desktop notice as a new message, with "(edited)".
- A push goes to the same members as for a new message: title "Pending Orders · <editor> (edited)", body "Edited: <text>".
  The editor gets nothing.
- The bell lists an edit by another member made since that member last opened the chat.
- In the chat, an edited message has a light orange background and border (the "· edited" label is kept).

## 4. Party-wise fixed rate, every time
Causes found:
- **Editing an existing challan**: its lines came in as "typed by hand", so the party rate was never applied
  (the challan GST-2026-27-1696 screenshot: Party rate ₹888.84 shown, box still ₹1219).
- **The unit changed** on a line (e.g. Sheet ↔ another unit): the rate then looked typed by hand, so a party rate that
  came a moment later was skipped.
- **Slow network**: the party rates load when the form opens. If they had not arrived when the product was picked and
  Save was pressed quickly, the default rate was saved. If they failed to load, they were never asked again.

Fixes:
- Opening a challan to edit: a line whose rate is still the product's default (its selling price) gets the party's
  fixed rate. **A rate typed by hand stays as it is** (any rate other than the default) – so an old challan's special
  rate is never changed silently. Tell me if you want the fixed rate to replace even typed rates.
- A unit change keeps an automatic rate automatic, in the new unit.
- Tax ↔ STP switch also refreshes the party rate.
- Save waits for the party rates if they are still loading. If they change a rate at that moment, the form shows the
  new rate and says "Party rates applied … press Save again" instead of saving the old one.
- The party rates are asked again when a party is picked, if they failed to load.
- Not changed: the AI Assistant challan form (it already takes the party rate when a product is picked there).

## Files
- App: `lib/pages/doc.dart` (party rates: `autoLineRv`, `relLine`, `_autoOnEdit`, `_syncPartyRates`, save),
  `lib/pages/pending_actions.dart` (`keepOrder(keepDone)`, complete rows), `lib/ui/widgets.dart` (`GrowList.keep`),
  `lib/pages/order_chat.dart` (light orange edited message), `lib/app/ctl.dart` (edit notice),
  `lib/pages/parties.dart` ("from saved details"), `pubspec.yaml` 1.0.182+187, new `test/round182_test.dart`.
- Backend: `src/lib/gstLookup.js` (database first, save answers), `src/services/orderChat.service.js` (edit: who/when,
  live, push, bell), `prisma/schema.prisma` (`GstDetail`, 3 columns), migration `20270119100000_round182_gst_details`,
  new `scripts/round182_gst_db_check.js`, `scripts/round182_chat_edit_check.js`; `scripts/round106_check.js` clears its
  stand-in parties before the provider checks (a GSTIN on a party is now answered from the database).

## Tests
- App: `flutter analyze lib` – no errors. `test/round182_test.dart` – 6 tests pass (second challan gets the fixed rate;
  edited challan: default → fixed rate, typed rate stays; rates arriving late; unit change; Incomplete Dealers order;
  list keeps its rows). Full suite: 616 pass, 7 fail – the same 7 fail on round 181 without these changes
  (round112 ×2, round134, round136 and 3 more; not related).
- Backend: `round182_gst_db_check.js` (9 checks) and `round182_chat_edit_check.js` (6 checks) pass. Order-chat checks
  96, 132, 139, 140, 144, 153, 154, 179, 180 pass. `round170_gst_check` passes. 106, 108, 109, 110 and 111 fail with
  the same counts as round 180 (old failures, not from this round). `prisma validate` OK.
- Not tried on a real phone yet.
