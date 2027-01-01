# Round 179 – app 1.0.179 (build 184) + backend

One request: a WhatsApp message sent (or forwarded) to the shop's MSG91 number **919358500150** goes into the app's
**Pending Orders** group by itself, as the sender's message, with no copy-paste. Built on round 178, so everything up to
it is included.

## Deploy
1. Backend: upload `account_backend_round179.zip`. Keep your `.env`, `uploads/` and `storage/hindi-names.json`, then
   run `npm install`, then `npx prisma migrate deploy`, then restart.
   **One new migration** (`20270117100000_round179_whatsapp_inbound`): adds `users.whatsapp`,
   `order_messages.source / wa_msg_id / wa_fwd`, and `company_settings.wa_inbound / wa_inbound_grp`. Nothing is
   deleted or changed in existing rows.
   **No new `.env` key.** It uses the existing `PUBLIC_API_URL` and `MSG91_WEBHOOK_SECRET`.
2. App: install `Accounting_1.0.179.apk` / `SmartVyapari_1.0.179.apk`. Same key and package as before, so they install
   over 1.0.178 (or older). Update the server first: the WhatsApp number field and the settings need it.
3. MSG91: add the inbound webhook once (steps below). No new template.

## Setup – simple steps (Hinglish)
1. **Server update karein** (upar wale Deploy steps). `npx prisma migrate deploy` zaroor chalayein.
2. **App update karein** (1.0.179) aur Admin se login karein.
3. **Users page** kholiye. Har insaan (Admin aur jo Managers order bhejenge) ki row me **WhatsApp** column ka button
   dabaiye (khali ho to "Add" likha hoga) aur unka apna WhatsApp number daaliye, jaise `98765 43210`. Naya user banate
   waqt bhi "WhatsApp number" ka box hai. Ek number sirf ek user ko diya ja sakta hai.
4. **Settings › Printing Setup › B. WhatsApp Message Settings** me **"Incoming WhatsApp → Pending Orders"** tick
   kariye. Neeche Group chun sakte hain (Pending Orders ya SPH Orders, default Pending Orders).
5. Tick karte hi wahan ek **webhook address** dikhega, jaise
   `https://<aapka-server>/api/msg91/wa-inbound/<secret>`. **Copy** dabaiye.
6. **MSG91 panel** kholiye: WhatsApp › **Webhook (New)** › naya webhook banaiye › event me
   **"On Inbound Request Received"** chuniye › URL me copy kiya hua address paste kariye › Save.
   (Agar aapka purana delivery-report webhook `.../api/msg91/wa-report/<secret>` hai, to wo waise hi rehne dijiye.
   Galti se inbound event us par bhi chala gaya to bhi server sambhal lega.)
7. **Test:** Admin ke phone se 919358500150 par WhatsApp me `test order` bhejiye. 2–3 second me ye app ke Pending
   Orders me Admin ke naam se aa jayega, chhote hare **WhatsApp** badge ke saath. Forward kiya hua message
   **WhatsApp · Forwarded** dikhata hai.
8. Kuch na aaye to **Admin › API Logs › WhatsApp** dekhiye. Har aane wala message wahan `inbound` naam se likha hota
   hai, aur saath me reason: posted, duplicate, "unknown number" (number Users me nahi hai), ya "off" (tick nahi hai).

## How it works
- MSG91 posts each incoming WhatsApp message to `POST /api/msg91/wa-inbound/<MSG91_WEBHOOK_SECRET>` (new route). A
  wrong secret gets 404. MSG91 always gets 200 at once; the posting runs in the background.
- The old address `POST /api/msg91/wa-report/<secret>` also accepts inbound items: `report()` now splits them off
  **before** any delivery-report matching and hands them to the inbound code, so an incoming message can never change a
  challan, wish or statement row. The round 176 statuses (Pending / Sent / Delivered / Failed) work exactly as before.
- Inbound or report? `direction` "0" = inbound, "1" = outbound. MSG91's inbound sample does not always carry
  `direction`, so an item with a message type (`contentType` / `messages`) and no CRQID of ours and no template name is
  treated as inbound.
- **Which shop:** shops with the tick on whose MSG91 number (`wa_number`, default 919358500150) is the
  `integratedNumber` of the message.
- **Which user:** the sender (`customerNumber`) must be the WhatsApp number of an Admin, or of a Manager who may open the
  target group (their Pending / SPH Orders card tick). Numbers match in any form: 9876543210, +91 98765 43210,
  09876543210, 919876543210. Anyone else: nothing is posted; the API log says "ignored – unknown number".
- **What is posted:** text as text (line breaks kept). A photo or PDF / document is downloaded from MSG91's link (up
  to 10 MB, as the chat allows) and posted as a photo (with its WhatsApp caption) or document (caption as the text).
  Voice, video, sticker, location and contacts become one short line, such as
  "[voice message from WhatsApp – open WhatsApp to listen]". A photo that cannot be downloaded or is over 10 MB becomes
  a line too, with its caption, so nothing is lost silently. Reactions (👍) are ignored.
- **Never twice:** the WhatsApp message id is saved on the chat message (`wa_msg_id`, unique per shop). A repeated
  webhook, or the same message on both addresses, is posted once.
- It goes through the normal chat code, so live updates, push notifications to the others, Wasabi upload of photos,
  Dispatch and the AI challan flow all work as for a typed message.
- **Nothing is sent back on WhatsApp** (a reply would cost money and is not needed).
- The webhook address (it contains the secret) is shown only to the Admin. Managers see only whether it is on.
- The API log keeps only the last 4 digits of the sender's number, as for every mobile there.

## Known limits (please read)
- Sir's phone must open the **WhatsApp Business app at least once every 14 days**. If the phone stays unused longer,
  Meta disconnects the number from MSG91 (this is Meta's coexistence rule, not this software's).
- Messages sent from **WhatsApp for Windows** do not reach the webhook (Meta does not mirror that app). Send from the
  phone or WhatsApp Web.
- Incoming messages are **free from Meta**. Please ask MSG91 once whether your plan charges anything for inbound
  messages or for the webhook.
- Group chats in WhatsApp are not mirrored by Meta, so a message posted in a WhatsApp group does not come in. Send or
  forward it one-to-one to 919358500150.
- The person who sent it on WhatsApp gets no push for their own message (as when they type it in the app).

## Files changed
Backend:
- `prisma/schema.prisma`, new `prisma/migrations/20270117100000_round179_whatsapp_inbound/migration.sql`
- new `src/services/waInbound.service.js` (the inbound webhook, matching, posting)
- `src/services/whatsapp.service.js` (`secretOk()`, inbound items split off in `report()`, exports `NUMBER`)
- `src/server.js` (route `/api/msg91/wa-inbound/:secret`)
- `src/services/orderChat.service.js` (`create(…, user, { wa })` marks source / WhatsApp id / forwarded; `pub()` gives
  `source` and `fwd`)
- `src/services/users.service.js` (WhatsApp number: checked, one per user in a shop), `src/services/data.service.js`
- `src/services/settings.service.js`, `src/controllers/settings.controller.js` (the tick, the group, the address)
- `src/lib/appLog.js`, `src/lib/perf.js` (the secret in `/wa-inbound/` is masked in logs too)
- new `scripts/round179_whatsapp_inbound_check.js`

App:
- `lib/pages/order_chat.dart` (the WhatsApp badge, `WaBadge`)
- `lib/pages/admin_pages.dart` (Users: WhatsApp column and field, `waNorm` / `waShow` / `waNumberError`)
- `lib/pages/extra_pages.dart` (Settings › WhatsApp: Incoming WhatsApp → Pending Orders, group, webhook address + Copy)
- `pubspec.yaml` (1.0.179+184), new `test/round179_test.dart`

## Tests
- `node scripts/round179_whatsapp_inbound_check.js .` – 36 checks pass: number formats, inbound vs report, wrong
  secret 404 (both addresses), Admin text posted with line breaks, duplicate posted once (also two at the same moment),
  Manager photo with caption and Forwarded, PDF, a photo that cannot be downloaded / over 10 MB, voice, location,
  reaction ignored, unknown number ignored, Manager without the group ignored, feature off posts nothing, SPH Orders as
  target, a delivery report and an inbound item in one call (report still moves the challan to Delivered, inbound
  posted, inbound never changes a challan row), webhook address only for the Admin, `source` / `fwd` to the app.
- Every earlier backend check (`scripts/round*_check.js`, 98 scripts) still passes.
- On a real MySQL (MariaDB) database: the migration applies on top of round 178 and matches the schema exactly; the
  server was started, a WhatsApp number saved through the Users API (a second user with the same number refused), the
  tick saved through Settings, and webhooks posted with curl: the message appeared in Pending Orders as the Admin's,
  marked WhatsApp and Forwarded; the same message on `/wa-report` was not posted again; an unknown number was ignored;
  a wrong secret got 404.
- App: `flutter test test/round179_test.dart` passes (3 tests). In the full app suite, the same older tests fail as on a
  fresh round 178 copy (checked file by file, for example round 150 and round 167b's Settings scroll test, which time
  out there too). No test that passed on round 178 fails now.
- APKs: 1.0.179 build 184, signed with the same key as before (SHA-256 163de355…d674), package
  in.accountingproject.accounting for both, labels Accounting and SmartVyapari.
- Not tried yet: a real message through MSG91 and Meta, and the new screens on a real phone. Please do step 7 above
  and tell me if the message does not appear (send a screenshot of Admin › API Logs › WhatsApp).
