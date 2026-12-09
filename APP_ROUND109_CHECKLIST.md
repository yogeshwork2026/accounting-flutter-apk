# Round 109 – app checklist (version 1.0.109+109)

Files: `plywood_flutter_round109.zip` (app) and `account_backend_round109.zip` (backend).
The backend has **one migration**: run `npx prisma migrate deploy`, then restart. New .env keys are listed in the backend's `ROUND109_NOTES.md`.

1. **Black screen after saving a Debtor / Creditor (fixed)**
   - Cause: on the desktop, the New/Edit Debtor and Creditor form opens inside the app's main area. Its Save closed the app's *root* page, so the whole window went black. The party itself was saved, which is why it shows in the list after a restart.
   - On the phone the same code could also close the page under the form on a double tap.
   - Now the form closes only its own page, and Save runs once (a double click or Enter + click does nothing more).
   - This is fixed for New Debtor, New Creditor, Edit, and Edit from Pending Actions / Incomplete dealers.
2. **GST number → company details**
   - Only a complete, valid 15-character GSTIN is looked up.
   - The same GSTIN within **5 minutes** fills the boxes from the kept answer, with no new request. This is kept on the device and also on the server, for other devices.
   - "No registration found" is kept 5 minutes too. A network error is not kept, so you can try again.
   - Errors only show a line under the box, and the form keeps working.
3. **WhatsApp after challan approval**
   - It is sent only after the approval is saved on the server.
   - No more "WhatsApp sent" toast when MSG91 has only *queued* it.
   - With the MSG91 delivery webhook set up, the app waits for MSG91's report and shows either "WhatsApp for CH-… delivered to the customer" or "not delivered: <MSG91's reason>". If no report comes in a minute, it shows one quiet line.
   - Without the webhook, it shows one info line: "MSG91 accepted …; delivery cannot be confirmed".
   - The template comes from `MSG91_WA_TEMPLATE` in the server .env. Use `birthday_wishes_template` for testing now, and `pdf_attachment_gst_stp_update` once Meta approves it. Settings › Company profile shows that template as fixed.
4. **API logs**: on the Activity page the Admin sees three tabs: Activity log, **GST API log** and **WhatsApp API log**.
   - Each entry shows the request (endpoint and details), the answer (status, time, provider message, MSG91 request id) and failures and timeouts, in red.
   - The WhatsApp log also shows MSG91's delivery reports.
   - "Details" opens the request and response JSON. Keys never appear, and mobile numbers show only their last 4 digits.

Tests: `test/round109_test.dart` has 6 tests.
- The desktop test fails on the round 108 code: the app header disappears, which is the black screen.
- Full suite: 303 pass, 3 skipped, and 1 fails: `round66 desktop Day Book layout`, which has been failing since round 89.
