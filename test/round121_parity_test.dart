// Round 121 parity: a random shop (60 parties, 400+ challans, 800 entries, purchases, returns, transfers, opening
// balances) run through the real backend (test/fixtures_parity.json, made by the backend's /api/data controller).
// Every figure the app shows is worked out twice: on the whole book (as before) and on the masters + totals + the slices
// the app now loads. They must be the same.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/core/store.dart' show mapBook;

final fx = asMap(jsonDecode(File('test/fixtures_parity.json').readAsStringSync()));
http.Response js(Object body) => http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});
final asked = <http.Request>[];
MockClient server() => MockClient((req) async {
  asked.add(req);
  final q = req.url.queryParameters;
  if (req.url.path.endsWith('/api/data')) {
    if (q['part'] == 'masters') return js({'status': true, 'data': fx['masters']});
    if (q['part'] == 'product') return js({'status': true, 'data': asMap(fx['product'])[q['id']]});
    if (q['part'] == 'slice') {
      if (q['ob'] == '1') return js({'status': true, 'data': fx['ob']});
      if (str(q['ids']).isNotEmpty) return js({'status': true, 'data': asMap(fx['ids'])[q['ids']]});
      return js({'status': true, 'data': asMap(fx['slices'])[q['parties']]});
    }
    return js({'status': false, 'message': 'whole book asked for'});
  }
  return js({'status': true, 'data': {}});
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late M full;
  final parties = <String>[], products = <String>[];
  setUpAll(() {
    full = mapBook(asMap(fx['full']));
    parties.addAll(partiesOf(full).map((p) => str(p['id'])));
    products.addAll(productsOf(full).map((p) => str(p['id'])));
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
    Api.prefs = await SharedPreferences.getInstance();
    asked.clear();
    ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
    store.clear();
  });

  final accts = ['Cash', 'B1', 'B2', 'Capital', 'Sales-GST', 'Sales-Cash', 'Purchase', 'Expense', 'Income'];
  var checks = 0;
  void same(num a, num b, String what) {
    checks++;
    expect(a.toDouble(), closeTo(b.toDouble(), 0.005), reason: what);
  }

  void allTotals(M db, String when) {
    for (final a in [...accts, for (final p in parties) 'P:$p']) {
      for (final b in [null, 'GST', 'CASH']) {
        same(bal(db, a, b), bal(full, a, b), 'balance $a ${b ?? 'all'} ($when)');
      }
    }
    for (final p in products) {
      same(stockQty(db, p), stockQty(full, p), 'stock $p ($when)');
      for (final g in ['G1', 'G2']) {
        same(stockQty(db, p, g), stockQty(full, p, g), 'stock $p $g ($when)');
      }
      same(avg(db, p), avg(full, p), 'average cost $p ($when)');
      same(txnNet(db, p), txnNetRows(full, p), 'bought − sold after opening $p ($when)');
    }
    for (final pre in ['GST-26-27-', 'CASH-26-27-']) {
      expect(nextNo(challansOf(db), pre), nextNo(challansOf(full), pre), reason: 'next challan no $pre ($when)');
      checks++;
    }
    expect(nextNo(quotesOf(db), 'QT-'), nextNo(quotesOf(full), 'QT-'), reason: 'next quotation no ($when)');
    expect(nextNo(vouchersOf(db).where((v) => v['type'] == 'Receipt').toList(), 'RCP-', 'ref'), nextNo(vouchersOf(full).where((v) => v['type'] == 'Receipt').toList(), 'RCP-', 'ref'), reason: 'next receipt no ($when)');
    expect(nextNo(vouchersOf(db).where((v) => v['type'] == 'Payment').toList(), 'PAY-', 'vno'), nextNo(vouchersOf(full).where((v) => v['type'] == 'Payment').toList(), 'PAY-', 'vno'), reason: 'next payment no ($when)');
    checks += 3;
  }

  void partyFigures(M db, String p) {
    for (final b in ['GST', 'CASH']) {
      same(outstanding(db, p, b), outstanding(full, p, b), 'outstanding $p $b');
      same(advance(db, p, b), advance(full, p, b), 'advance $p $b');
      same(obDue(db, p, b), obDue(full, p, b), 'opening due $p $b');
    }
    same(partyBal(db, p), partyBal(full, p), 'party balance $p');
    same(partyAdvance(db, p), partyAdvance(full, p), 'party advance $p');
    expect(creditIssue(db, p), creditIssue(full, p), reason: 'credit limit / days message $p');
    // what each receipt of the party cleared (Receipt list, receipt PDF)
    final a0 = allocations(full), a1 = allocations(db);
    for (final v in vouchersOf(full).where((v) => v['type'] == 'Receipt' && v['cr'] == 'P:$p')) {
      expect(jsonEncode(a1[str(v['id'])] ?? []), jsonEncode(a0[str(v['id'])] ?? []), reason: 'receipt ${v['id']} cleared');
      checks++;
    }
    checks++;
  }

  test('right after sign-in (masters + totals only): every balance, stock, average cost and next number', () async {
    await http.runWithClient(() => store.load(), server);
    expect(store.full, isFalse);
    allTotals(store.db!, 'masters only');
  });

  test('one party at a time loaded: its dues, advance, opening due, credit check and receipts; all totals still right', () async {
    await http.runWithClient(() async {
      await store.load();
      for (final p in parties) {
        expect(await store.need(parties: [p]), isTrue);
        partyFigures(store.db!, p);
        if (parties.indexOf(p) % 10 == 0) allTotals(store.db!, 'after loading $p');
      }
    }, server);
    allTotals(store.db!, 'every party loaded');
  });

  test('single entries, every opening entry, a product\'s latest rows', () async {
    await http.runWithClient(() async {
      await store.load();
      for (final id in asMap(fx['ids']).keys) {
        expect(await store.need(ids: [id]), isTrue);
        final there = vouchersOf(full).any((v) => v['id'] == id) || purchasesOf(full).any((p) => p['id'] == id);
        expect(vouchersOf(store.db!).any((v) => v['id'] == id) || purchasesOf(store.db!).any((p) => p['id'] == id), there, reason: '$id loaded');
      }
      allTotals(store.db!, 'single entries loaded');
      expect(await store.need(ob: true), isTrue);
      allTotals(store.db!, 'opening entries loaded');
    }, server);
    final ob0 = vouchersOf(full).where((v) => truthy(v['ob'])).map((v) => v['id']).toSet();
    final ob1 = vouchersOf(store.db!).where((v) => truthy(v['ob'])).map((v) => v['id']).toSet();
    expect(ob1, ob0, reason: 'Opening Balance page: the same opening entries');
    for (final p in products) {
      final r = asMap(asMap(fx['product'])[p]);
      final want = <String>[];
      for (final c in challansOf(full).reversed) {
        if (c['status'] != 'Approved' || truthy(c['ret'])) continue;
        if (maps(c['items']).any((i) => eqId(i['pid'], p))) want.add(str(c['id']));
        if (want.length >= 8) break;
      }
      expect(maps(r['challans']).map((c) => str(c['id'])).toList(), want, reason: 'Product details: latest sales of $p');
      final buys = purchasesOf(full).where((x) => eqId(x['pid'], p) && !truthy(x['adj'])).toList().reversed.take(8).map((x) => x['id']).toList();
      expect(maps(r['purchases']).where((x) => eqId(x['pid'], p) && !truthy(x['adj'])).toList().reversed.take(8).map((x) => x['id']).toList(), buys, reason: 'Product details: latest purchases of $p');
    }
  });

  tearDownAll(() => print('parity: $checks figures compared'));
}
