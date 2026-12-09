# Round 60 (app) – General Entry: From parties / To parties & Expenses

Needs the round 60 backend (run its migration).


- [x] Top: **From parties** – Add party, each with its own Amount; From total under the box.
- [x] Below: **To parties / Expenses** – Add party and Add expense, each with its own Amount; To total under the box.
- [x] The single Amount field is gone; Date, Mode, Reference, Narration and GST / Cash stay.
- [x] Bar with From total · To total · Difference, computed live. Red while they differ, green when they match.
- [x] Save is refused while the totals differ; a dialog shows both totals and offers a line for the difference.
- [x] A new line (or a party picked on an empty line) takes the difference by itself.
- [x] A party can be on one side only, and only once per side.
- [x] Edit of an old entry opens with its one From party; an entry with several opens with all of them.
- [x] Entry view: From parties table and To parties / Expenses table. Pending / Deleted / Print list every line.
- [x] Each party's ledger: one line with its own amount.
- Tests: `flutter test` (test/round60_test.dart, round50 / round46 updated) – all pass.
