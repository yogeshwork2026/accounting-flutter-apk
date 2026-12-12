# Round 124: WhatsApp challan messages now reach the customer · Filters sheet closes after a GST / GST + STP switch

Deploy: no migration. Replace the backend code and restart it, then install the APK (1.0.124+125).
Checks: `node scripts/round124_check.js .` (9 checks) plus the earlier round 108 / 109 / 111 / 113 checks, all pass.

## 1. WhatsApp message not sending

### What the logs show
- `GET …/get-template-client/…?template_name=pdf_attachment_gst_stp_update` answered **200**, but the server could not
  read the template from the answer ("the answer did not show the template parts").
- With the template unknown, round 113–123 fell back to sending the challan PDF as **`header_1` (document)**.
  You can see this in the log: the only `GET /api/wa-pdf/….pdf` is the server's own link check, made just before the POST.
- MSG91 accepted the POST (200, queued). The MSG91 report then shows **Delivery Report: Failed**, Sent / Delivered / Read
  empty, and no retry.

### Root cause
The approved template `pdf_attachment_gst_stp_update` has **only `body_1`, `body_2` and `body_3`**. The code MSG91 gives for
it (the curl you sent) has no `header_1`, and the template text has no attachment part. WhatsApp (Meta) refuses a template
message that has a part the approved template does not have (error 132000 / 132012, "parameters do not match"). So every
message that went with `header_1` failed at Meta, after MSG91 had queued it.

The template check missed this because MSG91's own answer keeps the parts under `code` and the variables under
`variables`. The server only looked for Meta's field name `components`.

### Fix (backend, `src/services/whatsapp.service.js`)
- The template check reads MSG91's answer format (`code`, `variables`) as well as Meta's (`components`).
- When the template cannot be read, the message goes with **exactly MSG91's sample: `body_1`, `body_2`, `body_3`**. Before,
  it went with the PDF header.
- If the template is ever read with a Document header (or `header_1` in its variables), the PDF goes as `header_1`.
- When the answer still cannot be read, the start of MSG91's answer goes to the WhatsApp API log (no key in it).
- The request is now byte-for-byte the shape of your curl:
  `body_1` = party name, `body_2` = GST amount, `body_3` = STP amount, with the namespace and `en` / `deterministic`.

### The PDF attachment, honestly
**This template cannot carry the PDF.** WhatsApp only delivers a document with a template that was approved WITH a
Document header. To send the challan PDF:
1. In MSG91 → WhatsApp → Templates, create a template (or a new version) with **Header type: Media → Document**, and the
   same body with `{{1}}`, `{{2}}`, `{{3}}`.
2. Wait for Meta to approve it.
3. The server sees the Document header by itself on its next template check (within 1 hour, or restart the backend). To
   force it, put `MSG91_WA_HEADER=document` in the .env.
Until then, the customer gets the text message (name, GST amount, STP amount) without the PDF.

### Also check
- The MSG91 report shows the customer number as `919111274XXX4`, which is 13 characters. An Indian WhatsApp number is
  `91` + 10 digits (12). Open that party and check that the mobile is exactly 10 digits.
- After a failed message, the eye icon under **Content** in the MSG91 report shows Meta's error code. If it is not
  132000 / 132012, send it to me.
- The fix applies to challans approved after the new backend is running. The app has no resend button, so a challan that already failed is not sent again by itself.

### .env
| key | value |
| --- | --- |
| `MSG91_WA_HEADER` | leave empty (auto). `document` only once a template with a Document header is approved. `none` = never the PDF. |

## 2. GST / GST + STP: the Filters sheet closes by itself

Round 121 closed the sheet with `maybePop`, which pops a moment later. Switching GST → GST + STP first opens the password
step, so by then the sheet on top was the password step and nothing was closed. The Filters sheet stayed open behind it.
Now the Filters sheet (phone) or dialog (desktop) is closed **at once**, before the switch starts, in both directions.
Picking the mode that is already on keeps the sheet open.

## Tests
- App: `test/round124_filter_test.dart` (3 tests). The GST → GST + STP test **fails on the round 123 code** and passes now.
  Full suite: 363 pass. Only the old `round66 desktop Day Book layout` test fails, as it has since round 89.
- Backend: `scripts/round124_check.js` (9 checks). The round 108, 109, 111 and 113 checks were updated for the new default
  (they test the PDF header with `MSG91_WA_HEADER=document`). Every round 100–124 check gives the same result as round 123
  (round 115 has one check that already failed before).
