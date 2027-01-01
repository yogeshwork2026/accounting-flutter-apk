# Round 180 – app 1.0.180 (build 185) + backend

Follow-up to round 179 (Incoming WhatsApp → Pending Orders). Built on round 179, so everything up to it is included.

1. **Settings › WhatsApp has a list of names and numbers.** A WhatsApp message to the shop's MSG91 number from a listed
   number comes into the group under the name you gave, even if that person is not a user of the app (a customer, a
   salesman…). Numbers not in the list are ignored.
2. **The WhatsApp number on the Users page is gone** (the column, the button and the field on Add user). Numbers you
   already saved there in round 179 are shown in the new list, so you don't need to type them again (press **Save list**
   once to keep them).
3. **Several shops:** each shop has its own list, its own tick and its own MSG91 number. The **Super Admin** decides for
   each shop whether it may use this: Super Admin › Shops › ⋮ › Module access › **"Incoming WhatsApp → Pending
   Orders"** (WhatsApp & APIs group). It is on for every shop until the Super Admin turns it off (like every module added
   later). Turned off: the shop's Settings hide it and nothing comes in for that shop.

## Deploy
1. Backend: upload `account_backend_round180.zip`. Keep your `.env`, `uploads/` and `storage/hindi-names.json`, then run
   `npm install`, then `npx prisma migrate deploy`, then restart.
   **One new migration** (`20270118100000_round180_whatsapp_inbound_list`): adds `company_settings.wa_inbound_list`.
   If round 179 is not on the server yet, its migration runs first by itself. **No `.env` change.**
2. App: install `Accounting_1.0.180.apk` / `SmartVyapari_1.0.180.apk` (install over 1.0.179 or older).
3. MSG91: nothing new if you already added the round 179 webhook. The same address works for this.

## Setup – simple steps (Hinglish)
1. Server aur app update karein (upar).
2. **Settings › Printing Setup › B. WhatsApp Message Settings** kholiye. "Incoming WhatsApp → Pending Orders" tick
   rehne dijiye.
3. Neeche **Numbers** list hai. **Add number** dabaiye, **Name** (jaise "Yogesh Pandya") aur **WhatsApp number**
   (jaise `98765 43210`) daaliye, Save. Har add / edit / remove turant save ho jata hai.
   - Agar pehle Users page par number daale the, to wo yahan already dikhenge. Ek baar **Save list** daba dijiye.
4. Ab list wale kisi bhi number se 919358500150 par message aayega, to wo Pending Orders me usi naam se aa jayega.
5. Dhyan rahe: list wale number ka **har** message aayega, "ok" ya "hello" bhi. Galti se aaye message ko app me
   delete kar sakte hain.

## Several shops – what each shop needs (plain words)
- **One MSG91 account and one webhook for all shops.** The server has one `MSG91_AUTH_KEY`, so all shops use the same
  MSG91 account. The webhook address is the same for every shop; paste it once in that MSG91 account. A shop does not
  need its own MSG91 account or its own webhook.
- **Each shop needs its own WhatsApp number** connected in that MSG91 account, and that number typed in the shop's
  Settings › MSG91 WhatsApp Number. The server sends each incoming message only to the shop whose number it was sent to.
- A shop that leaves the number empty uses 919358500150 (as before), but only while **no** shop has saved
  919358500150 as its own number. So if a second shop is set up, give it its own number; it will never get your orders.
- Each shop's list is its own: a number in shop A's list does not post into shop B.

## How it works (changes from round 179)
- The sender is the list entry: the chat message is saved with the listed name and sender id `wa:<number>` (no user
  of the app). In the apps it shows on the left like anybody else's message, with the WhatsApp badge. Every member gets
  the push. Dispatch, edit, delete and the AI challan flow work on it as on any message (a WhatsApp sender's next
  messages are grouped with it in Dispatch, as for a user).
- No read mark is written for a WhatsApp sender.
- The list is cleaned on the server: numbers become 91XXXXXXXXXX, one entry per number (a repeat is dropped), a wrong
  number is dropped, an empty name becomes the number, at most 300 numbers.
- Until the Admin saves the list once (`wa_inbound_list` is empty), the WhatsApp numbers given on Users in round 179 are
  the list, and the Settings page shows them with a Save list button. `users.whatsapp` is kept in the database but no
  longer shown or used after the list is saved.
- The group's own module must be on too (Pending Orders or SPH Orders in Module access), otherwise nothing is posted.
- Super Admin turned it off: incoming messages for that shop are ignored ("off" in the API log) and its settings cannot
  be changed.

## Files changed (since round 179)
Backend:
- `prisma/schema.prisma`, new `prisma/migrations/20270118100000_round180_whatsapp_inbound_list/migration.sql`
- `src/services/waInbound.service.js` (the list, the sender, the shop matching, the Super Admin switch)
- `src/services/orderChat.service.js` (no read mark for a WhatsApp sender)
- `src/services/settings.service.js` (the list in the answer and on save; the Super Admin switch)
- `src/lib/modules.js` (new module `waInbound` – Super Admin › Module access)
- `scripts/round179_whatsapp_inbound_check.js` (updated for the list), new `scripts/round180_whatsapp_list_check.js`

App:
- `lib/pages/extra_pages.dart` (the Numbers list: Add / Edit / Remove / Save list; hidden when the Super Admin turned
  it off; `waNorm` / `waShow` / `waNumberError` moved here)
- `lib/pages/admin_pages.dart` (back as in round 178: no WhatsApp column / field on Users)
- `test/round179_test.dart` (the list rules), `pubspec.yaml` (1.0.180+185)

## Tests
- `node scripts/round180_whatsapp_list_check.js .` – 14 checks pass: the Users numbers shown until the list is saved,
  the list cleaned, a customer who is not a user posted under the listed name, the list's name used, a number not in
  the saved list ignored, no read mark for a WhatsApp sender, Super Admin off → nothing, the group's module off →
  nothing, a shop that saved 919358500150 as its own gets it and the shop without a number does not, each shop's own
  number → only that shop.
- `round179_whatsapp_inbound_check.js` (updated) and every earlier backend check pass: 100 scripts.
- Real MySQL (MariaDB): the round 180 migration applies on top of round 179 and matches the schema. On the running
  server: Settings showed the round 179 Users number in the list (not saved yet), the list was saved through the
  Settings API, and a webhook from a customer's number (not a user) appeared in Pending Orders as "Yogesh Pandya", with
  no read mark written.
- App: `flutter test test/round179_test.dart` passes. The app tests that touch Settings, Users and the chat (24 files)
  fail exactly as on round 178 (round 134: 1, round 142: 3, round 149_orders: 1) – nothing new.
- APKs: 1.0.180 build 185, same key (SHA-256 163de355…d674), package in.accountingproject.accounting for both.
- Not tried yet: the new Settings list on a real phone.
