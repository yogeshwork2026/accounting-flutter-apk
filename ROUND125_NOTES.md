# Round 125: WhatsApp templates in the Admin panel, daily birthday / anniversary wishes, Activity Log, Debtors & Creditors dates

Deploy:
1. Replace the backend code.
2. Run `npx prisma migrate deploy`. There is one new migration: `round125_whatsapp_templates_wishes`. It adds the
   `company_settings.wa_templates` column and the `wa_wishes` table. It only adds things and changes no data.
3. Change the `.env` (below) and restart the backend.
4. Install the APK (1.0.125+126).

Checks: `node scripts/round125_check.js . ../plywood_flutter` (40 checks). The migration was also applied to a fresh MySQL
(MariaDB) database, and Prisma found no difference from the schema. A wishes run against that database sent 2 wishes,
and a second run sent nothing.

## 1. `.env`: only three WhatsApp keys
```
MSG91_AUTH_KEY=
PUBLIC_API_URL=
MSG91_WEBHOOK_SECRET=
```
Remove these from your `.env`: `MSG91_WA_NUMBER`, `MSG91_WA_HEADER`, `MSG91_WA_TEMPLATE`, `MSG91_TIMEOUT_MS` and
`WA_PDF_DAYS`. If they are left in, the server ignores them. The WhatsApp number, the templates and the PDF setting are
now in the Admin panel. The MSG91 timeout (15 s) and how long the PDF is kept (2 days) are fixed in the code.
The other `.env` keys (database, GST API, API log hours …) are not WhatsApp settings and stay as they are.

## 2. Admin panel: Settings › Printing Setup › B. WhatsApp Message Settings
Only the Admin can change these settings. The server checks this.
- **MSG91 WhatsApp number**: default 919358500150.
- **One box per template**, each with **its own tick**, the **MSG91 template name**, the **namespace** and the **language**:

| Template | Default name | Namespace | Values sent |
| --- | --- | --- | --- |
| Challan approved | `pdf_attachment_gst_stp_update` | f9f5334b_1ff3_4698_b402_c4c52fe1bba2 | header_1 = the challan PDF, body_1 party name, body_2 GST amount, body_3 STP amount |
| Birthday wishes | `birthday_wishes` | none (null, as in its MSG91 code) | body_1 party name, body_2 your company name |
| Marriage anniversary wishes | `marriage_anniversary_wishes_template` | f9f5334b_1ff3_4698_b402_c4c52fe1bba2 | body_1 party name, body_2 your company name |

- A tick is saved at once. Name, namespace and language changes are saved with **Save templates**.
- **Challan approved** is ticked by default. Its tick is the same switch as "WhatsApp after approval" before.
  Unticked = no WhatsApp and no PDF.
- **Attach the challan PDF**: ticked by default, because the edited template now has a Document header. A **GST**
  challan sends the GST (tax) challan PDF, and a **Cash / STP** challan sends the Cash challan PDF. This is the same PDF
  the app prints for that challan.
- **Birthday** and **Anniversary** are **off until you tick them**.
- Below the templates there is a list of the **wishes of the last 7 days**: party, masked mobile, Sent / Delivered /
  Read / Failed, and the reason for a failure. The **Run today's check now** button runs the check at once. A party
  already wished today is not sent again.

## 3. The daily job: every day at 08:00 IST
- It starts with the server. There is no system cron to set up.
- For each shop it checks both ticks. If a tick is on, the parties whose date of birth (or marriage anniversary) falls
  today (day and month, India time) get that template. A 29 February date is wished on 28 February in other years.
- **Once only:** a row in `wa_wishes` with the unique key (shop, party, occasion, day) is written before the send. A second
  run that day sends nothing: a restart, Run now, or two servers. A message is tried again only when MSG91 itself did not
  take it (nothing reached the customer), at most 3 times.
- If the server starts after 08:00 IST (and before 21:00), it makes up today's run within a minute. Parties already
  wished are skipped.
- **Failures:** each party is sent on its own. A failed request (network, MSG91 error, a party with no valid mobile) is
  written on its row and the job goes on with the next party.
- **Delivery status:** MSG91's webhook updates each wish to delivered / read / failed, with the reason. Each run also
  writes one line to the Activity Log, for example "WhatsApp wishes 2026-12-12: 3 sent to MSG91, 1 failed (…)".
- The Super Admin's WhatsApp switch for the shop is respected.

## 4. Activity Log
The **App API log**, **GST API log** and **WhatsApp API log** tabs are gone. Only the Activity Log is left. The server
still writes its API log files (`storage/api-logs`) in case support needs them.

## 5. Debtors & Creditors dates
Till today · Till yesterday · Custom · From date – To date and the period text are now in **one row**. On a narrow phone
the row slides sideways instead of wrapping onto a second line.

## Tests
- App: the full suite passes (367), except the old `round66 desktop Day Book layout` test, which has failed since round 89.
  New: `test/round125_test.dart` (each template's tick saved separately, Save templates, wishes list, Run now, no API
  log tabs). The round 110 and 114 tests were changed for the new settings and the removed tabs.
- Backend: `scripts/round125_check.js` (40 checks). The round 111, 113, 114 and 124 checks were changed where they tested
  the old .env-based behaviour. Every other round 100–124 check gives the same result as before (round 115 has one check
  that already failed).
