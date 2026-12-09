# Round 110 – app checklist (version 1.0.110+110)

Files: `plywood_flutter_round110.zip` (app), `account_backend_round110.zip` (backend) and `apps/plywood-accounts-round110.apk` (phone).
The backend has **one migration**: run `npx prisma migrate deploy`, then `npx prisma generate`, then restart. No new .env keys. See the backend's `ROUND110_NOTES.md`.

1. **Settings › Printing Setup** (the old "Printing setup" tab, renamed; Admin only)
   - **A. Printing Setup**: paper and printer for this device, the bank details and terms printed on GST invoices, and "Show company name & logo on STP challan". These moved here from Company profile. Logos and the Kachha challan company details stay on Company profile.
   - **B. WhatsApp Message Settings**: every event that sends a WhatsApp by itself, each with its own tick. Today there is one event, **Challan approved** (the MSG91 template with the challan PDF). Ticked: sent. Unticked: not sent, and MSG91 is not called. The MSG91 template, number and language boxes are here too.
   - **C. GST Data API Settings**: one tick. Ticked: a complete 15-character GSTIN on a Debtor / Creditor fills the company details. Unticked: the GST data API is never called.
   - A tick that the server does not save goes back, with the server's reason.
   - The old "offer WhatsApp after approving" tick was removed: it did nothing since the WhatsApp of round 108.
2. **GST data API or WhatsApp API failing**
   - GST: an error, an HTML page, no answer or a timeout only shows one line under the GSTIN box. The form keeps working.
   - WhatsApp: an error or no answer shows one red line ("WhatsApp not sent … the approval is saved"). The approval and the app carry on.
3. **Microphone: speech is only typed, never sent** (AI Assistant, Pending Challan, SPH Orders, AI Thread)
   - Tap the mic: the words appear in the box as you speak.
   - A pause sends nothing and does not stop it. What you say after the pause is added to the same box.
   - While it listens, the mic is red with a white square. Tap it to stop; the words stay in the box. The box can be edited.
   - Only **Send** sends the message (Send also stops the listening).
   - It stops by itself after about 30 seconds of silence, or when the app goes to the background.
   - Phone: it listens inside the app (no Google "Speak now" pop-up), so the first tap asks for the **microphone permission** once. A phone without Google speech recognition falls back to the pop-up; the words still only go into the box.
   - Windows / Linux: the desktop voice engine restarts after each pause. On Windows, a word said in the second while it restarts can be missed.
   - The mic buttons inside other form fields (amounts, names…) are unchanged.

Tests: `test/round110_test.dart` has 10 tests (dictation, the 4 chat screens, Printing Setup, the GST tick, broken GST and WhatsApp answers).
- `round107` had 2 tests that failed on this Flutter version (3.47.9) because of how they reset the platform; they now reset it inside the test.
- Full suite: 313 pass, 3 skipped, and 1 fails: `round66 desktop Day Book layout`, which has been failing since round 89.
- Not tried on a real phone or PC microphone here: please check the mic on one phone and one Windows PC.
