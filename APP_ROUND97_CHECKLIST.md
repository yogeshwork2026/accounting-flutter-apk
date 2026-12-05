# App round 97 (needs backend round 97)

Files: `plywood_flutter_round97.zip` (app) and `account_backend_round97.zip` (backend).
**Backend first:** `npx prisma migrate deploy` (adds one empty column: shop address), `npx prisma generate`, then restart.
Then read `SECURITY.md` in the backend and set the `.env` values it lists. All old shops, users and entries stay as they are.

| # | Asked | Done |
|---|---|---|
| 1 | AI: Create New Product with the suggestions | In Pending Challan / SPH Orders (and the AI Assistant), a product that is not an exact match now shows 3 choices: tap a **similar product**, **➕ Create new product**, or **🗑️ Remove product**. Create new product asks the required details one by one (category, sq.ft, HSN, GST …), saves the product, then goes back to the challan with the new product on that line. It does not ask "is it one of these?" again. Remove product leaves that product out of the challan. Exact matches are still added by themselves. |
| 2 | Create New Product on Create / Edit Challan | A **Create new product** button is next to **Add product** (on top when the challan has no product, and under the list after that). It opens the New product page. After **Save & add to challan** you come back to the same Create Challan or Edit Challan page, with everything you typed still there, and the new product is added as a line (qty 1). It works after the challan type is picked, and only for users who may add products. If the product goes to the admin for approval, you are told to add it after it is approved. |
| 3 | GST / GST + STP dropdown a little higher | It now opens just 2 px under the Filters title (phone) or the filter icon (desktop), and opens to the right. On desktop it used to hang to the left, under the side menu, and only its tick showed. Nothing else in the filter changed. |
| 4 | Super Admin bottom bar | 4 buttons at the bottom: **Dashboard, Shops, Users, My Profile** (phone and desktop). |
| 5 | Dashboard | Search, Filter and **Add shop** on top. The 4 cards are clickable: Shops → all shops, Active → Shops with Active filter, Suspended → Shops with Suspended filter, Users → Users page. Below them, the latest shops. |
| 6 | Shops page | Clean cards with only Shop name, Owner name, Status and Created date. Tap a card → **Shop details**. ⋮ menu: View details, Edit, Change admin password, Cloud storage, Suspend (Activate for a suspended shop). Search and All / Active / Suspended filter. |
| 6 | Shop details | Shop name, Owner name, Status, Created date, Admin login, Email, Mobile, User count, Address, and the list of that shop's users. ⋮ menu with Edit, Change admin password, Cloud storage, Suspend. |
| 7 | Users page | Every user of every shop: name, login, role (Admin / Manager) and the shop name. Search and Admin / Manager filter. |
| 8 | My Profile | The Super Admin's name and Change password (current, new, confirm). After a change you sign in again with the new password. |
| 9 | Add shop | Shop name, Owner name, Mobile number, Address, Email, Admin username, Admin password. Edit shop has the address too. Old shops show the address from their company profile until one is saved. |
| + | Large lists | Shops and Users load 20 at a time and load more while you scroll (or tap Load more). |
| + | Multi-shop | Checked: every table with shop data has the shop id and every query is limited to the signed-in user's shop. Tested again with two shops: one shop cannot list, open or change another shop's product. |

## Security (whole project)
| Issue | Fixed |
|---|---|
| Login brute force | 8 wrong passwords for one username from one IP in 15 minutes → wait 15 minutes. 60 login tries per IP per 15 minutes. Same for the Super Admin login. |
| CORS too open | Before, any web site could call the API. Now only the addresses in `CORS_ORIGINS` (and localhost). The phone and desktop apps are not affected. |
| HTTP vs HTTPS | The server sends HSTS on HTTPS and can refuse plain HTTP (`REQUIRE_HTTPS=true`, off until you have HTTPS). The Sign in page and Server address box show "Not a secure connection (http://)" for a public http address. HTTP keeps working until you switch. Steps for nginx + free certificate are in `SECURITY.md`. |
| Hard-coded secrets | The token secret had a built-in default (anyone knowing it could make an Admin login). Now it must come from `.env`; if missing, a random one is made and kept in `.secrets/` (everyone signs in once again). No built-in `admin123` first password. The Gemini key is no longer put in web addresses. `.env.example` lists every setting. `.env` and `.secrets/` are in `.gitignore` (backend and app). |
| Tokens | The role is read fresh on every request (an Admin made Manager loses Admin rights at once; before, it lasted up to 30 days). A deleted user or a changed password ends old logins. Only signed tokens are accepted. |
| Other | Same message for wrong username and wrong password; the last Admin of a shop cannot be made a Manager; database errors are not sent to the app; safer response headers. SQL: every raw query uses parameters (no injection found). Passwords: bcrypt. |

## What you need to do on the server
1. `npx prisma migrate deploy`, `npx prisma generate`, restart.
2. In `.env`: keep your values, and check `JWT_SECRET` is a long random value (see `SECURITY.md`). `chmod 600 .env`.
3. Put HTTPS in front (nginx + certbot), set every device to the `https://` address, then `REQUIRE_HTTPS=true`.
4. If you ever host a web version: add its address to `CORS_ORIGINS`.

Tests: `flutter test` gives 222 of 223 passing (3 new round 97 tests pass). The one failure (`round66 desktop Day Book layout`) was already failing in rounds 89 to 96. Backend: `node scripts/round97_check.js .` passes (20 checks); the older check scripts give the same results as round 96 (`round95_check` and `round64_check` were updated for the new buttons).
Also tried for real: the round 96 backend was used to make 4 shops and their users, then round 97 was started on the same database. Every old shop, user and login token still worked, and the new pages showed them. The new Super Admin pages and Create new product (Create Challan → New product → back to the same challan with the product added and the vehicle number still filled) were used in the Linux app. The AI photo reading still needs your Gemini key and was not run here.
