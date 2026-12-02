# App round 94 (needs backend round 94)

| Asked | Done |
|---|---|
| One GST + STP password for Admin and users | Done. Every user types the same password to open GST + STP. Until the Admin sets one, each user's own login password works. |
| Admin changes it from Users › Administrator (3 dots) | "GST + STP" button on the Administrator's row (in the row's menu on a phone), Admin only: new password + confirm. Logged in the Activity Log. |
| Hide the header label; open the dropdown by pressing the AI icon | Not built: the labelled switch stays in the header. |

Tests: `flutter test` → 212 of 213 pass; the one failing (`round66 desktop Day Book layout`) also fails on round 89.
