# App round 96 (needs backend round 96)

Files: `plywood_flutter_round96.zip` (app) and `account_backend_round96.zip` (backend).
**Backend first:** `npx prisma migrate deploy` (adds one column for photos sent together), then restart.

| # | Asked | Done |
|---|---|---|
| 1 | Send several photos in one chat message | Done in Pending Orders and SPH Orders. Paperclip › pick several photos at once (or take photos one by one: a **+** tile adds more). Up to 10 photos go as **one** message and show as a photo grid. Tap a photo to see it big, or tap × on a small photo to take it out before sending. A PDF / document still goes on its own. |
| 1 | One challan from all the photos | Dispatch on that message reads **all** its photos together and makes **one** challan with every product. The same product on two photos is not repeated (round 95 rule). Saving the challan removes the whole message with all its photos from the chat. Delete also removes all of them. |
| 2 | Party name written below the image | The text typed with the photo(s) is read as the party, even with one photo and even when the spelling is a little different ("Sharma Plywood" → your saved "Sharma Plywood House"). A new name is kept as written and the AI shows the closest parties as buttons. A short text sent **right after** the photo (like WhatsApp: photo, then "Balaji Traders cash") is used too. It must have only words and no numbers, and it leaves the chat with the challan. "ok", "hello" and 👍 are not used. A name written alone at the bottom of a handwritten slip is also read as the party. |
| 3 | Don't ask the challan type again | Cash / STP / S.T.P / kachha / estimate / non GST / bina bill / GST nahi = **STP Challan**. Tax / GST / pakka = **Tax Challan**. Hindi words (कैश, नकद, जीएसटी) work too. Before this, "non GST" was read as GST and a line with only "STP" was taken as the party name. Both are fixed. |
| 4 | Ignore "Baki" products | A product written with Baki / Baaki / बाकी is left out of the challan, in the photo and in typed text. If one line has several products, only the Baki one is dropped. |
| 4 | Ignore text inside { } [ ] ( ) | Words in brackets are treated as remarks and ignored, in the photo and in typed text (never a product, never the party). **One exception:** a bracket with only a number, like "(2)", is still read as the qty, because that is how a circled qty is written. |
| 5 | Try Again in the AI thread | Every Pending AI thread now has a **Try Again** button next to the AI's choices. It reads the whole order again from the start (message, photos and everything typed in the thread). It also uses the mode you are in now. For example, after the "STP Challan only in GST + STP mode" message, switch to GST + STP and press Try Again. |
| 6 | Mic inside the AI thread's input box | The mic is now **inside** the box. Tap it and speak, and your words are written in the box. Check or change them, then press Send (it is no longer sent by itself). The Send button is always next to the box. The main chat's mic works as before. |

Tests: `flutter test` gives 219 of 220 passing. The one failure (`round66 desktop Day Book layout`) was already failing in rounds 89 to 95. Backend: `node scripts/round96_check.js .` passes (33 checks), and the older check scripts give the same results as round 95.
The live photo reading uses Gemini on your server and could not be run here, so please try it with real order photos.
