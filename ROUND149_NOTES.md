# Round 149 – keyboard follow-ups (version 1.0.151+153)

1. **Typing goes to Search**: a letter or number typed while a list / entry / button has the keyboard goes into the
   Search box of the page (or pop-up) in front and the box keeps the keyboard. Not while typing in a box, a dropdown,
   a date or an entry form. (`widgets.dart` typeToSearch, from FocusGuard's key handler.)
2. **Lists**: Tab / Shift + Tab switch the page's tabs (Pending → Approved → All → Deleted → Pending); ↑ / ↓ move the
   entries (the list scrolls with the picked one; past the last / first the page scrolls on); ← / → move through the
   columns of the picked entry with a purple frame, and the list scrolls sideways to show it. Enter on the Action
   column goes to its buttons (← / → there, Enter presses, Esc back); Enter elsewhere opens the entry. Shift + ← / →
   still scroll sideways. Pages without tabs: Tab goes on to the next control.
3. **Filter by keyboard**: a new keyboard calendar (← → ↑ ↓ day / week, Page Up / Down month, T today, Enter takes the
   date, Tab goes on, Esc closes). F2 / the Filters box opens with the From calendar open; Enter → the To calendar;
   Enter there applies the filter (Filters box) or goes to Reset (filter row); Tab in either goes straight to Reset;
   Enter on Reset resets. The ring stays visible all the way.
4. **More Tally keys**: Ctrl + F8 credit note (Sale return of the open challan – the Return button is on the challan's
   details page now, with Share), Alt + 2 duplicate the open receipt / payment, F10 the Create list (other vouchers),
   F11 Settings, F12 Print setup. The Keyboard Shortcuts list (F1 and Settings) is updated.
5. **Pending / SPH Orders**: the page opens with the keyboard on the order list (newest order picked); Enter opens the
   order with the keyboard on its Dispatch / Create button; closing it comes back to the list on that order. The
   message buttons in the list are no longer Tab stops (the list keys do it), so the keyboard cannot wander off.
6. **Dashboard**: a date box outside an entry form no longer keeps ↑ / ↓ (it changed the day and trapped the
   keyboard); ↑ / ↓ go on to the next card / item.
7. **Lost keyboard**: an arrow key brings it back also when it was on something that cannot be seen (a closed
   pop-up, a page not in front) – onto the page's list (entry picked) or main button, scrolled into view.
8. **Convert Receipt ⇄ Payment (F5 / F6)** and the new Duplicate open the form filled in with the keyboard on Save –
   Enter saves.

Not changed: the tab a page opens on (Challans already opens on Pending; other pages keep Approved).

Tests: `round149_test.dart` (7), `round149_orders_test.dart` (1); round138 / round141 / round148 tests updated for the
new Tab and ← / → keys. Full suite 458 pass; only the old round66 "desktop Day Book layout" fails, as before.
Not tried on a real Windows PC.
