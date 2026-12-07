// Round 101: shortcuts on every page (by the key's place, any keyboard layout), the entry start date, STP by default for
// three parties, and the per-book caches that make the Payment page fast on phones.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/shell.dart' show shortcutKeyOf;
import 'package:plywood_accounts/core/api.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';

KeyDownEvent key(PhysicalKeyboardKey p, LogicalKeyboardKey l) => KeyDownEvent(physicalKey: p, logicalKey: l, timeStamp: Duration.zero);

M book() => {
  'parties': [
    {'id': 's1', 'name': 'Greenply', 'type': 'Supplier'},
  ],
  'settings': [
    {'godowns': [{'id': 'G1', 'name': 'Main'}]},
  ],
  'vouchers': [
    {'id': 'v1', 'type': 'Payment', 'dr': 'P:s1', 'cr': 'Cash', 'amt': 100, 'bill': 'GST', 'date': '2026-11-10'},
    {'id': 'v2', 'type': 'Receipt', 'dr': 'Cash', 'cr': 'P:c1', 'amt': 40, 'bill': 'CASH', 'date': '2026-11-11'},
  ],
  'challans': [],
  'purchases': [],
  'products': [],
};

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
  });

  test('shortcut keys are read by their place on the keyboard (Windows, any layout) and by their label', () {
    expect(shortcutKeyOf(key(PhysicalKeyboardKey.keyN, LogicalKeyboardKey.keyN)), 'N');
    expect(shortcutKeyOf(key(PhysicalKeyboardKey.keyP, LogicalKeyboardKey.keyP)), 'P');
    // a Hindi / other layout gives another character – the key's place still says P
    expect(shortcutKeyOf(key(PhysicalKeyboardKey.keyP, const LogicalKeyboardKey(0x092a))), 'P');
    expect(shortcutKeyOf(key(PhysicalKeyboardKey.digit1, LogicalKeyboardKey.digit1)), '1');
    expect(shortcutKeyOf(key(PhysicalKeyboardKey.digit0, LogicalKeyboardKey.digit0)), '0');
    expect(shortcutKeyOf(key(PhysicalKeyboardKey.numpad3, LogicalKeyboardKey.numpad3)), '3');
    expect(shortcutKeyOf(key(PhysicalKeyboardKey.slash, LogicalKeyboardKey.slash)), '/');
    expect(shortcutKeyOf(key(PhysicalKeyboardKey.backslash, LogicalKeyboardKey.backslash)), '\\');
  });

  test('entry start date: 7 Nov 2026 by default, from the server when it sends one', () async {
    expect(Api.entryMinDate, '2026-11-07');
    await Api.prefs.setString('entryMinDate', '2026-12-01');
    expect(Api.entryMinDate, '2026-12-01');
    await Api.prefs.setString('entryMinDate', '');
    expect(Api.entryMinDate, '', reason: 'off on the server');
  });

  test('STP by default: SPH 31/10/2016, Sanjay Dhannani, Gautam Budh Baap', () {
    expect(Api.isCashParty({'name': 'SPH 31/10/2016'}), isTrue);
    expect(Api.isCashParty({'name': 'sanjay  dhannani'}), isTrue);
    expect(Api.isCashParty({'name': 'Gautam Budh Baap'}), isTrue);
    expect(Api.isCashParty({'name': 'Sharma Traders'}), isFalse);
    expect(Api.isCashParty(null), isFalse);
  });

  test('balances: the cached book gives the same figures, and a new book is worked out again', () {
    final db = book();
    final plain = [bal(db, 'Cash'), bal(db, 'P:s1', 'GST'), bal(db, 'P:c1', 'CASH'), bal(db, 'p:S1')];
    memoOk = (d) => identical(d, db);
    try {
      expect([bal(db, 'Cash'), bal(db, 'P:s1', 'GST'), bal(db, 'P:c1', 'CASH'), bal(db, 'p:S1')], plain);
      expect(bal(db, 'Cash'), -60);
      // a voucher added → the cache is made again
      (db['vouchers'] as List).add({'id': 'v3', 'type': 'Receipt', 'dr': 'Cash', 'cr': 'P:c1', 'amt': 10, 'date': '2026-11-12'});
      expect(bal(db, 'Cash'), -50);
      // a copy being changed by a save is never cached
      final c = deepCopy(db) as M;
      (c['vouchers'] as List).removeLast();
      expect(bal(c, 'Cash'), -60);
    } finally {
      memoOk = (_) => false;
    }
  });
}
