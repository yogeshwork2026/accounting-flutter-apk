# Round 131: challan activity, WhatsApp Activity, day-wise due steps, credit limit, desktop dashboard, ledger, AI fixes

## Deploy
1. Backend: `account_backend_round131.zip` (copy it over the current folder: this zip carries no `.env`, no
   `.secrets/` and no `storage/` logs, so keep the server's own), then run `npx prisma migrate deploy` (one new, additive migration:
   `20270107100000_round131_challan_activity`), then `pm2 restart`. No .env change.
2. App: version **1.0.129+131** (`plywood_flutter_round131.zip`, APK `plywood_accounts_1.0.129.apk`). Build the Windows /
   Linux desktop app from the zip as before.
3. Checks: `node scripts/round131_check.js .` runs without a database (30 checks). App tests: `flutter test`.

## 1. Challan activity (Challan ⋮ → Activity)
- There is a new table `challan_activities`. Every change to a challan is written there with the user, the role and
  the date and time:
  - Created, and where it came from: manual form, AI Assistant, Pending Challan group, SPH Orders group, quotation,
    or sale.
  - Sent for approval, edited, approved, rejected, WhatsApp sent (with its status), deleted and restored.
- History lives in its own table, so it is kept after a challan is deleted, even after the deleted one is purged.
- Edits keep the challan before and after. The page compares them field by field: old value in red and struck
  through, new value in green. Products added, removed and changed (qty, rate, GST, godown) are listed, along with the
  old and new total. A payment-only change is not counted as an edit.
- AI challans keep the whole conversation (the user's prompt, the AI's answers, the confirmation), the details the AI
  extracted, and the challan as it was created.
- Pending Challan and SPH Orders challans also keep the group message that started them: who sent it, when, the text,
  and who dispatched it.
- Challans made before this round show what the challan itself still records (created by, approved by, deleted by)
  and say that no more detail was kept.
- App: the "Activity" button appears in the challan row actions (⋮ on the phone, an icon on desktop), on the Deleted
  tab, and on the challan details page.
  - The Activity page is a timeline grouped by day. Tap any entry to see its full details.
- API: `GET /api/challans/:id/activity`.

## 2. Administration → WhatsApp Activity (Admin)
- Lists every WhatsApp message sent, newest first: Challan Approved, Birthday Wishes and Marriage Anniversary Wishes.
- Each row shows the type, party, number, challan, date and time, status (Sent / Delivered / Read / Failed / Pending
  with the reason), and who sent it or what triggered it.
- Filters: type, status, a date range and search. Totals are shown for sent, failed and pending.
- Tap a challan message to open that challan's Activity.
- API: `GET /api/whatsapp/activity?type=&status=&from=&to=&search=&page=`.
- Challan WhatsApp rows now store the party's id and name. Older rows look the party up from the challan.

## 3. Day-wise due steps (Debtors and Creditors, every category except Personal)
- The age counts from the oldest unpaid entry:
  - Debtors: the oldest approved challan still due.
  - Creditors: the oldest bill or opening credit not covered by payments, first in, first out.
- The steps:
  - **30 days**: orange name.
  - **More than 40 days**: red name.
  - **More than 50 days**: the name blinks.
  - **60 days**: the account is locked (lock icon). No new challan for a debtor and no new purchase for a creditor.
- When an account is locked:
  - Managers are stopped, on the server too, so it cannot be bypassed.
  - The admin gets a warning and may go on.
  - The Approvals page replay of a challan is not stopped again.
- The colours show on the challan list, the party lists, Debtors & Creditors and the party details page.
- The old rules (red after 30 days, stop at 45, customers only) are replaced.

## 4. Party credit limit (Cash + GST)
- A party's `creditLimit` is compared with three things added together:
  - what the party owes on both accounts (GST + STP),
  - its challans waiting for approval,
  - the new challan.
- If the total would pass the limit, the challan is refused for **everyone**, the admin included. To allow it, take
  a payment or raise the limit on the party.
- This is checked on the server before saving, in every path:
  - the challan form (REST),
  - the AI Assistant,
  - Pending Orders and SPH Orders dispatch,
  - quotation → challan.
- An edit counts only what it adds. A party with no limit (blank or 0) is never stopped. Sale returns are never
  stopped.

## 5. Desktop app dashboard (Windows / Linux only; the phone APK keeps its layout)
- Row 1: Challans, Day Book, **Due Debtors (30 & 40 Days)**, **Locked Debtors (50 to 60 Days)**, Total Sale, Total
  Purchase.
- Row 2: Stock in Godown, Receipt, Payment, Outstanding Receivable, Outstanding Payable, Total Purchase.
- Row 3: STP, Bank Balance, GST, Profit, Capital.
- Total Purchase appears in Row 1 and Row 2 exactly as asked. STP shows only in GST + STP view, and Capital only
  for the admin, as before.
- The two new cards show how many debtors are in each step and the amount due. Tap a card to see the list, then tap
  a name to open its ledger. The data comes from the new dashboard field `dueDebtors`.

## 6–7. Party Ledger
- New period buttons: **All · Till Today · Till Yesterday · Custom** (From / To). They apply to the screen and to
  the PDF / Share. When a From date is set, the Opening b/f and Closing balances are shown.
- **Delete** sits next to Edit on every line except the opening balance (phone: a trash icon under the pencil).
  - Who can delete: the admin, or a user with that module's Delete tick.
  - A confirmation is asked first. The entry is deleted the same way as from its own page (it goes to the Deleted
    tab), and the ledger and balances load again.

## 8. Product "SQFT Per Unit"
- The box shows only when the Primary Unit is Sq.Ft, in both Add and Edit. It is hidden for PCS, Sheet and every
  other unit, and it is never required for them.
- Other units keep the value filled in silently from the size in the name (8x4 → 32).
- The AI Product form asks for sq.ft only for the Sq.Ft unit.
- Incomplete Products still checks sq.ft only for Sq.Ft products, so a PCS product is never flagged for it.

## 9. AI Assistant
1. **Area / Category when a party is created** (Pending Orders and everywhere else): the field is a dropdown of the
   existing areas, plus "➕ Create new …".
   - A misspelt area ("Pandari") becomes the existing one ("Pandri"). A new area is made only when picked or typed on
     purpose.
2. **Products read accurately**:
   - Numbered or bulleted lists on one line give one product per number.
   - A product without a qty is kept, and its qty is asked, so none is missed.
   - Words like "aaj", "claim 500" or "discount" are never products.
   - The AI extraction prompt now asks it to count the products and copy each name exactly. A partial match never
     shortens a name.
3. **Removing a product only on an explicit command**:
   - Only **R / r / Remove / remove** (or "Remove product") removes the product being asked about. Every
     product question shows this instruction.
   - "skip", "hatao", "chhodo", "no" and "nahi chahiye" no longer remove anything. The question is asked again with
     the hint.
   - The auto "Skip / Remove" buttons are gone.
4. **Party name suggestions**:
   - The AI's party pick list now shows exact matches first, then similar Debtors and Creditors: spelling
     differences and sound-alike spellings such as Shree/Shri, Agrawal/Aggarwal, Bhagwati/Bhagvati, Laxmi/Lakshmi.
   - A different party that only shares one word is not offered.
   - Duplicate-party checks now look at Debtors and Creditors together.
   - From the screenshot (Pending Challan: "RS 912- 1 pc / space block"): when the party is written short on a line
     of its own, with no "ko" or "customer" before it, it is now read as the party.
     - "space block" → **Space Block Bikaner** when only one party starts with or contains those words.
     - When several parties fit ("balaji" → Balaji Ply, Shree Balaji Traders), all of them are offered to pick from
       instead of an empty party question.

## Older check scripts whose expectations changed on purpose
- `round64`, `round65` and `round97` expected "skip" / "nahi chahiye" / Skip buttons to remove a product. Removal is
  now R / Remove only (item 9.3).
- `round64` (Sq.ft qty), `round66` (app: desktop Day Book layout) and `round75` (purchase photo rate) were already
  failing before this round.
