# Round 126: WhatsApp Message Settings, simple

Deploy: install the APK (1.0.126+127). The backend is the round 125 backend, unchanged. If round 125 is already
deployed (migration run, .env trimmed to the 3 keys), there is nothing to do on the server.

## Settings › Printing Setup › B. WhatsApp Message Settings now shows only
- **MSG91 WhatsApp Number** (with Save)
- **Challan Approved**: `pdf_attachment_gst_stp_update`
- **Birthday Wishes**: `birthday_wishes`
- **Marriage Anniversary Wishes**: `marriage_anniversary_wishes_template`

Each line has one checkbox and shows the setting name with its template name under it. There is no template editing,
no language box, no "last 7 days" list and no help text.

## What each checkbox does (already in the round 125 backend, no code change needed)
- A tick is saved at once. The app sends only the three on/off values, and the server keeps the template names,
  namespaces and the PDF setting as they are.
- **Challan Approved** ticked: after a challan is approved, the template goes to the party with the PDF of that challan
  (a GST challan sends the GST PDF, a Cash/STP challan the Cash challan PDF). Unticked: nothing is sent.
- **Birthday Wishes** ticked: every day at 8:00 AM IST, parties whose date of birth is today get `birthday_wishes`.
  Unticked: no birthday wishes.
- **Marriage Anniversary Wishes** ticked: the same at 8:00 AM IST for anniversaries. Unticked: none.
- The three are independent. Each wish goes once per party per day. A failed send does not stop the others.

## Tests
- App: the full suite passes, except the old `round66 desktop Day Book layout` test (failing since round 89). The round 125
  test checks that the screen has only the number and the three ticks, and that each tick saves only its own value.
- Backend: `scripts/round125_check.js` passes (41 checks), including a new one: a save of only the three ticks keeps the names,
  namespaces and PDF setting.
