# Round 71: Challan Pending tab, oldest first, and the scroll position kept

Round 71 builds on round 70. **No database change.** Update the backend **and** the app, then restart the server.

## Changed files only (copy them over your round 70 folders)

`round71_changed_files.zip` holds only the files changed in this round, each at its place in the project. Unzip it over the project folders, or copy each file to the path below.

| Project | File (path inside the project) | What changed |
|---------|--------------------------------|--------------|
| Backend `account_backend_round70` | `src/services/challans.service.js` | The Pending list can be sorted oldest first. |
| Backend | `src/controllers/challans.controller.js` | Passes the `order` setting through. |
| Backend | `scripts/round71_check.js` | New check (optional). |
| Backend | `ROUND71_NOTES.md` | Notes (optional). |
| App `plywood_flutter_round70` | `lib/pages/challans.dart` | Pending tab order and scroll position. |
| App | `APP_ROUND71_CHECKLIST.md` | This checklist (optional). |

The full `account_backend_round71.zip` and `plywood_flutter_round71.zip` are there too if you want them.

## 1. Pending tab: data sorting

| Point | Status | What happens |
|-------|--------|--------------|
| Pending tab: oldest at the top, latest at the bottom | ✅ | By the time each challan was made, the same as the old order but reversed. Page 2 and later (or "load more" on the phone) continue in that order. |
| Other tabs unchanged | ✅ | Approved, All and Deleted, the Sales page and every other list stay newest first. The server sorts oldest first only when the list is Pending **and** the app asks for it. |

## 2. Scroll position after approval

| Point | Status | What happens |
|-------|--------|--------------|
| After Approve, the page stays where it was | ✅ | The approved challan leaves the list, and the rows below move up by one. The screen does not jump to the top. |
| Data refresh keeps the position | ✅ | Before, the phone (and the scrolling list on desktop) reloaded only the first page after any save, so the list got shorter and the screen jumped up. Now the Pending tab reloads every page already on screen in one go and puts the scroll back where it was. |
| Only the Pending tab | ✅ | Other tabs behave as before. |

## Tests

- Backend: `node scripts/round71_check.js .` passed 4 of 4 (Pending oldest first, older app still newest first, Approved unchanged, page 2 order). The round 63–70 checks all pass.
- App: `flutter test` passed all 183 (3 skipped). `flutter analyze` shows no errors. The scroll position needs a live server, so it was not covered by an automated test. Please check it once on your phone.
