# App round 83 checklist

## 0. Firebase files never go to git
- `.gitignore` entries are now in: flutter root, `android/.gitignore`, `android/app/.gitignore`,
  backend root `.gitignore` and `account_backend/firebase/.gitignore`.
- [ ] Put real `firebase-service-account.json` / `google-services.json` → `git status` does not show them.
- [ ] If the dummy files were pushed earlier: `git rm --cached <path>` once, commit, push.
- [ ] Backend start without the file: log shows "🔕 Push notifications (FCM) off: file not found – …"; server keeps running.

## 1. Dashboard – Pending Orders / SPH Orders cards (today only, each group separately)
- Dispatch Pending = today's messages still waiting for Dispatch.
- Pending Challans = challans made by Dispatch today that are still Pending.
- Created Challans = challans made by Dispatch today.
- [ ] Send a message → Dispatch Pending +1 (live). Dispatch it → Dispatch Pending −1, Created +1, Pending Challans +1.
- [ ] Approve that challan → Pending Challans −1 (when the Dashboard refreshes).
- [ ] Next day all three start from 0.

## 2. Chat input – Mic / Send
- [ ] Empty box → Mic button; type → Send button; clear → Mic again. A file attached → Send.
- [ ] Tap Mic → speak → the words appear in the box to check / edit → Send.
- [ ] Text, photo, PDF still send and appear live; Dispatch works as before.
