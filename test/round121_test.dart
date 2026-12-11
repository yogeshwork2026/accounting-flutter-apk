// Round 121: the last pages off the whole book – Edit product / stock adjust (bought − sold after the opening comes as a
// server total), Opening Balance (every opening entry on its own), and a refresh keeps the single rows loaded.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';

const obCash = {'id': 'o1', 'date': '2026-04-01', 'type': 'Opening', 'dr': 'Cash', 'cr': 'Capital', 'amt': 1000, 'ob': 'Cash'};
const e1 = {'id': 'e1', 'date': '2026-11-02', 'type': 'Expense', 'dr': 'Expense', 'cr': 'Cash', 'amt': 200, 'nar': 'Tea'};
const c1 = {'id': 'c1', 'no': 'GST-26-27-0007', 'date': '2026-11-01', 'party': 'P1', 'bill': 'GST', 'status': 'Approved', 'items': [{'pid': 'X', 'qty': 30, 'rate': 10, 'gst': 0}], 'paid': 0};

final stock = {
  'q': {'X': 70, 'X|G1': 70},
  'aq': {'X': [1000, 100]},
  // after the opening: 50 bought − 30 sold to P1 − 10 sold to others
  'tn': {'X': 10},
};

M masters() => {
  'part': 'masters',
  'parties': [
    {'id': 'P1', 'name': 'Party 1', 'type': 'Customer'},
  ],
  'cats': [], 'users': [], 'quotes': [], 'challans': [], 'vouchers': [], 'logs': [],
  'products': [
    {'id': 'X', 'name': 'Ply', 'unit': 'Pcs', 'gst': 18, 'obQty': 60, 'obRate': 10},
  ],
  'purchases': [
    {'id': 'B0', 'pid': 'X', 'qty': 60, 'amt': 600, 'rate': 10, 'ob': true, 'adj': true, 'date': '2026-04-01'},
  ],
  'settings': [
    {'id': 'co', 'name': 'Shop', 'obDate': '2026-04-01'},
  ],
  'stock': stock,
  'nos': {},
  'bals': {'cash': {'': 800}, 'capital': {'': -1000}, 'expense': {'': 200}},
};

M sliceOf(Map<String, String> q) {
  final ps = str(q['parties']).split(',').where((x) => x.isNotEmpty).toList();
  final ids = str(q['ids']).split(',').where((x) => x.isNotEmpty).toList();
  final ob = q['ob'] == '1';
  return {
    'part': 'slice',
    'parties': ps,
    'ids': ids,
    'ob': ob,
    'challans': [if (ps.contains('P1')) c1],
    'quotes': [], 'purchases': [],
    'vouchers': [if (ob) obCash, if (ids.contains('e1')) e1],
    'stock': stock, 'nos': {}, 'bals': masters()['bals'],
  };
}

http.Response js(Object body, [int status = 200]) => http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

final asked = <http.Request>[];
var rev = 1;
MockClient server() => MockClient((req) async {
  asked.add(req);
  final q = req.url.queryParameters;
  if (req.url.path.endsWith('/api/data')) {
    if (q['part'] == 'masters') return js({'status': true, 'data': masters()});
    if (q['part'] == 'slice') return js({'status': true, 'data': sliceOf(q)});
    return js({'status': false, 'message': 'the whole book must not be asked for'}, 500);
  }
  if (req.url.path.endsWith('/rev')) return js({'status': true, 'data': {'rev': rev}});
  if (req.method == 'POST' || req.method == 'PUT') return js({'status': true, 'data': jsonDecode(req.body)});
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

  test('bought − sold after the opening is the whole shop\'s, also once a party\'s challans are loaded', () async {
    await http.runWithClient(() async {
      await store.load();
      expect(txnNet(store.db!, 'X'), 10);
      await store.need(parties: ['P1']);
    }, server);
    final db = store.db!;
    expect(challansOf(db), hasLength(1));
    expect(txnNet(db, 'X'), 10, reason: 'the loaded challan is not counted twice');
    expect(stockQty(db, 'X'), 70);
  });

  test('stock adjust saves the product on the masters – no whole book, the stock moves to the new quantity', () async {
    await http.runWithClient(() async {
      await store.load();
      asked.clear();
      // the user sets the stock to 100: opening = 100 − (bought − sold after the opening)
      final adjusted = r2(100 - txnNet(store.db!, 'X'));
      await store.upSlice((d) {
        final r = productsOf(d).firstWhere((x) => x['id'] == 'X');
        r['obQty'] = adjusted;
        r['obRate'] = 10;
        setObStock(d, 'X', adjusted, 10);
      });
    }, server);
    expect(asked.where(wholeBook), isEmpty);
    expect(asked.where((r) => r.method == 'PUT' && r.url.path.endsWith('/api/products/X')), hasLength(1));
    expect(asked.where((r) => r.method != 'GET' && r.url.path.contains('/api/vouchers')), isEmpty, reason: 'the opening-stock entry is the server\'s to make');
    expect(stockQty(store.db!, 'X'), 100);
  });

  test('Opening Balance: every opening entry once, Cash keeps its balance, a new opening sends one entry', () async {
    await http.runWithClient(() async {
      await store.load();
      expect(await store.need(ob: true), isTrue);
      expect(await store.need(ob: true), isTrue);
      expect(asked.where((r) => r.url.queryParameters['ob'] == '1'), hasLength(1));
      expect(vouchersOf(store.db!).map((v) => v['id']), ['o1']);
      expect(bal(store.db!, 'Cash'), 800);
      asked.clear();
      await store.upSlice((d) => addOb(d, 'HDFC', 500, 'Dr', '2026-04-01'));
    }, server);
    expect(asked.where(wholeBook), isEmpty);
    expect(asked.where((r) => r.method == 'POST' && r.url.path.endsWith('/api/vouchers')), hasLength(1));
  });

  test('a refresh after another device saved keeps the single entries loaded on the phone', () async {
    await http.runWithClient(() async {
      await store.load();
      await store.need(ids: ['e1']);
      expect(vouchersOf(store.db!).map((v) => v['id']), ['e1']);
      rev = 2;
      await store.up(); // another device saved: the masters again
      expect(vouchersOf(store.db!).map((v) => v['id']), ['e1'], reason: 'fetched again with the masters');
      expect(bal(store.db!, 'Cash'), 800);
    }, server);
    expect(asked.where(wholeBook), isEmpty);
  });
}
