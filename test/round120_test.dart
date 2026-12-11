// Round 120: purchases, expenses, transfers and general entries work on the rows they need – balances of Cash, banks
// and every party come from the server's totals, a single entry is loaded by its id.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';

const e1 = {'id': 'e1', 'date': '2026-11-02', 'type': 'Expense', 'dr': 'Expense', 'cr': 'Cash', 'amt': 200, 'nar': 'Tea', 'cat': 'Office'};
const pu1 = {'id': 'pu1', 'date': '2026-11-03', 'sup': 'S1', 'invNo': 'INV-9', 'pid': 'X', 'qty': 10, 'rate': 50, 'amt': 500, 'gst': 0, 'bill': 'GST', 'status': 'Approved'};

M masters() => {
  'part': 'masters',
  'parties': [
    {'id': 'P1', 'name': 'Party 1', 'type': 'Customer'},
    {'id': 'S1', 'name': 'Supplier 1', 'type': 'Supplier'},
  ],
  'cats': [], 'users': [], 'quotes': [], 'challans': [], 'vouchers': [], 'logs': [],
  'products': [
    {'id': 'X', 'name': 'Ply', 'unit': 'Pcs', 'gst': 18},
  ],
  'purchases': [],
  'settings': [
    {'id': 'co', 'name': 'Shop'},
  ],
  'stock': {'q': {'X': 10, 'X|G1': 10}, 'aq': {'X': [500, 10]}},
  'nos': {'EXP-': 4},
  // the whole shop's balances (the expense e1 is in Cash's 5000)
  'bals': {
    'cash': {'': 5000, 'GST': 5000},
    'p:p1': {'': 300},
  },
};

M sliceOf(Map<String, String> q) {
  final ps = str(q['parties']).split(',').where((x) => x.isNotEmpty).toList();
  final ids = str(q['ids']).split(',').where((x) => x.isNotEmpty).toList();
  return {
    'part': 'slice',
    'parties': ps,
    'ids': ids,
    'challans': [], 'quotes': [],
    'vouchers': [if (ids.contains('e1')) e1],
    'purchases': [if (ps.contains('S1') || ids.contains('pu1')) pu1],
    'stock': masters()['stock'], 'nos': masters()['nos'], 'bals': masters()['bals'],
  };
}

http.Response js(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

final asked = <http.Request>[];
MockClient server() => MockClient((req) async {
  asked.add(req);
  final q = req.url.queryParameters;
  if (req.url.path.endsWith('/api/data')) {
    if (q['part'] == 'masters') return js({'status': true, 'data': masters()});
    if (q['part'] == 'slice') return js({'status': true, 'data': sliceOf(q)});
    return js({'status': false, 'message': 'the whole book must not be asked for'}, 500);
  }
  if (req.method == 'POST') return js({'status': true, 'data': jsonDecode(req.body)});
  return js({'status': true, 'data': {}});
});

bool wholeBook(http.Request r) => r.url.path.endsWith('/api/data') && r.url.queryParameters['part'] == null;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
    Api.prefs = await SharedPreferences.getInstance();
    asked.clear();
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    store.clear();
  });

  test('Cash and party balances are the whole shop\'s with no entries on the phone', () async {
    await http.runWithClient(() => store.load(), server);
    final db = store.db!;
    expect(maps(db['vouchers']), isEmpty);
    expect(bal(db, 'Cash'), 5000);
    expect(bal(db, 'Cash', 'GST'), 5000);
    expect(bal(db, 'P:P1'), 300);
    expect(bal(db, 'P:S1'), 0);
  });

  test('an entry loaded by its id is not counted twice, and leaving it out gives its amount back (Edit form)', () async {
    await http.runWithClient(() async {
      await store.load();
      expect(await store.need(ids: ['e1']), isTrue);
      expect(await store.need(ids: ['e1']), isTrue);
    }, server);
    expect(asked.where((r) => r.url.queryParameters['part'] == 'slice'), hasLength(1), reason: 'asked once');
    final db = store.db!;
    expect(vouchersOf(db).map((v) => v['id']), ['e1']);
    expect(bal(db, 'Cash'), 5000, reason: 'the server total already has it');
    final dbx = {...db, 'vouchers': maps(db['vouchers']).where((v) => v['id'] != 'e1').toList()};
    expect(bal(dbx, 'Cash'), 5200, reason: 'what Cash has without the entry being edited');
    expect(asked.where(wholeBook), isEmpty);
  });

  test('a supplier\'s purchases come with the supplier; a new purchase is saved without the whole book', () async {
    await http.runWithClient(() async {
      await store.load();
      expect(await store.need(parties: ['S1']), isTrue);
      expect(maps(store.db!['purchases']).map((p) => p['id']), contains('pu1'));
      expect(stockQtyFast(store.db!, 'X'), 10, reason: 'the loaded purchase is not counted twice');
      asked.clear();
      final ok = await store.save((d) => (d['purchases'] as List).add({...pu1, 'id': 'pu2', 'invNo': 'INV-10'}), slice: true);
      expect(ok, isTrue);
    }, server);
    expect(asked.where(wholeBook), isEmpty);
    expect(asked.where((r) => r.method == 'POST' && r.url.path.endsWith('/api/purchases')), hasLength(1));
    expect(stockQtyFast(store.db!, 'X'), 20);
  });
}
