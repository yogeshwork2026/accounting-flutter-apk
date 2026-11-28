# App round 84 checklist – Pending Orders / SPH Orders

Backend first: `npx prisma migrate deploy`, restart.

## 1. Dashboard cards
- [ ] One row: Pending Challan (left), SPH Orders (right) – also on the phone.
- [ ] Each shows only today's Dispatch Pending · Pending Challan · Created Challan (small labels).

## 2. Mic
- [ ] Empty box → Mic. Speak → the text is sent at once (no Send press).

## 3. Chat opens without a loader
- [ ] Open a group: the messages show at once (loaded in the background after login), then refresh quietly.

## 4. AI only on Dispatch
- [ ] Sending text / voice / photo / PDF only saves and shows it (no AI).

## 5. Dashboard loading
- [ ] Dashboard shows the last figures at once; a slow / failed server shows "Retry" (tries again by itself).

## 6. Dispatch
- [ ] Press Dispatch → "Working…" on every member's screen; the others cannot press it.
- [ ] Everything in the message (party, Tax/Cash, products) → the button becomes "✅ Challan GST-… · ID …".
- [ ] Something missing → orange "Pending". Tap → AI conversation: what is missing, choice buttons, type / speak the
      answer → continues → challan. "Try again" re-runs; "Save as shown" when the AI found a product not in the message.
- [ ] The message is never deleted while it is not done; no second challan when pressed twice.

## 7. Only the products of the message
- [ ] A challan line whose product is not in the message is not saved by itself (Pending with the product name).

## 8. Permissions (Users › Permissions › Dashboard Card Permissions)
- [ ] Untick "View SPH Orders" for a manager → his SPH card, page, bell and pushes are gone; the API refuses it (403).
- [ ] Each tick works on its own. Managers not saved since round 84 keep both.

## Not changed: the AI Assistant page.
