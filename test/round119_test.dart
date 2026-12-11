// Round 119: no whole book on the phone – an action loads only its party's rows; the stock and the numbers of every
// other row come from the server as totals; a save sends only what changed.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';

M masters() => {
  'part': 'masters',
  'parties': [
    {'id': 'P1', 'name': 'Party 1', 'type': 'Customer'},
    {'id': 'P2', 'name': 'Party 2', 'type': 'Customer'},
  ],
  'cats': [], 'users': [], 'quotes': [], 'challans': [], 'vouchers': [], 'logs': [],
  'products': [
    {'id': 'X', 'name': 'Ply', 'unit': 'Pcs', 'gst': 18},
  ],
  'purchases': [
    {'id': 'B0', 'pid': 'X', 'qty': 100, 'amt': 1000, 'ob': true, 'adj': true, 'date': '2026-04-01'},
  ],
  'settings': [
    {'id': 'co', 'name': 'Shop'},
  ],
  // the whole shop: 100 opening + 50 bought (₹600) − 30 sold to P1 − 20 sold to P2 = 100
  'stock': {
    'q': {'X': 100, 'X|G1': 100},
    'aq': {
      'X': [1600, 150],
    },
  },
  'nos': {'GST-26-27-': 41, 'RCP-': 17},
};

M slice(String p) => {
  'part': 'slice',
  'parties': [p],
  'challans': [
    if (p == 'P1') {'id': 'c1', 'no': 'GST-26-27-0007', 'date': '2026-11-01', 'party': 'P1', 'bill': 'GST', 'status': 'Approved', 'items': [{'pid': 'X', 'qty': 30, 'rate': 10, 'gst': 0}], 'paid': 0},
  ],
  'vouchers': [
    if (p == 'P1') {'id': 'v1', 'date': '2026-11-01', 'type': 'Sale', 'dr': 'P:P1', 'cr': 'Sales', 'amt': 300, 'ref': 'GST-26-27-0007', 'bill': 'GST'},
  ],
  'quotes': [], 'purchases': [],
  'stock': masters()['stock'], 'nos': masters()['nos'],
};

http.Response js(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

final asked = <http.Request>[];
MockClient server() => MockClient((req) async {
  asked.add(req);
  final q = req.url.queryParameters;
  if (req.url.path.endsWith('/api/data')) {
    if (q['part'] == 'masters') return js({'status': true, 'data': masters()});
    if (q['part'] == 'slice') return js({'status': true, 'data': slice(q['parties']!)});
    return js({'status': false, 'message': 'the whole book must not be asked for'}, 500);
  }
  if (req.method == 'POST' && req.url.path.endsWith('/api/vouchers')) {
    return js({'status': true, 'data': jsonDecode(req.body)});
  }
  return js({'status': true, 'data': {}});
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
    Api.prefs = await SharedPreferences.getInstance();
    asked.clear();
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    store.clear();
  });

  test('sign-in brings no challans or entries, and the whole book is never downloaded', () async {
    await http.runWithClient(() async {
      await store.load();
      await Future.delayed(const Duration(milliseconds: 50));
    }, server);
    expect(store.full, isFalse);
    expect(maps(store.db!['challans']), isEmpty);
    expect(asked.where((r) => r.url.path.endsWith('/api/data') && r.url.queryParameters['part'] == null), isEmpty);
  });

  test('stock and new numbers count every row of the shop, also the rows not on the phone', () async {
    await http.runWithClient(() => store.load(), server);
    final db = store.db!;
    expect(stockQtyFast(db, 'X'), 100);
    expect(stockQty(db, 'X'), 100);
    expect(avg(db, 'X'), closeTo(1600 / 150, 0.001));
    expect(nextNo(challansOf(db), 'GST-26-27-'), 'GST-26-27-0042', reason: 'goes on from the highest number on the server');
    expect(nextNo(vouchersOf(db).where((v) => v['type'] == 'Receipt').toList(), 'RCP-', 'ref'), 'RCP-0018');
  });

  test('a party\'s rows are loaded once; its balance is right and the stock still adds up', () async {
    await http.runWithClient(() async {
      await store.load();
      expect(await store.need(parties: ['P1']), isTrue);
      expect(await store.need(parties: ['p1']), isTrue);
    }, server);
    expect(asked.where((r) => r.url.queryParameters['part'] == 'slice'), hasLength(1), reason: 'asked once');
    final db = store.db!;
    expect(maps(db['challans']), hasLength(1));
    expect(bal(db, 'P:P1'), 300);
    expect(stockQtyFast(db, 'X'), 100, reason: 'the loaded challan is not counted twice');
    // the book without that challan (as the Edit form sees it): its 30 come back
    expect(stockQtyFast({...db, 'challans': <M>[]}, 'X'), 130);
  });

  test('a receipt saved on the party\'s rows sends that entry and the challan it paid – nothing else', () async {
    await http.runWithClient(() async {
      await store.load();
      await store.need(parties: ['P1']);
      asked.clear();
      await store.upSlice((d) => (d['vouchers'] as List).add({...V('Receipt', 'Cash', 'P:P1', 100, 'Received', 'RCP-0018', 'GST'), 'date': '2026-11-05'}));
    }, server);
    final writes = asked.where((r) => r.method != 'GET').toList();
    expect(writes.map((r) => '${r.method} ${r.url.path}'), unorderedEquals(['POST /api/vouchers', 'PUT /api/challans/c1']), reason: 'the receipt, and the paid amount of the challan it cleared (as on the whole book)');
    expect(asked.where((r) => r.url.path.endsWith('/api/data') && r.url.queryParameters['part'] == null), isEmpty);
    expect(bal(store.db!, 'P:P1'), 200);
    expect(n0(challansOf(store.db!).single['paid']), 100, reason: 'the receipt cleared the challan');
  });
}
