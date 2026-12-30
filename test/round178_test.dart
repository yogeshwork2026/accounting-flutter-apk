// Round 178: lists keep their place after an edit. A list loaded again (after an edit, a delete, a save elsewhere)
// keeps its length, its order, its filters and its scroll place: the rows already shown come again in one call and
// only the changed rows change. The Party Ledger keeps its custom dates when an entry opened over it is closed.
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store, ctl;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart' show stpHidden, PR_MOD, pagesOf;
import 'package:plywood_accounts/pages/party_rates.dart' show prCan;
import 'package:plywood_accounts/pages/common.dart' show pageKeeping, keepRowOrder, Kept, KEEP_MAX;
import 'package:plywood_accounts/pages/parties.dart' show PartyLedger;
import 'package:plywood_accounts/ui/theme.dart';

http.Response js(Object body, [int code = 200]) => http.Response(jsonEncode(body), code, headers: {'content-type': 'application/json'});

M row(int i, [String tag = '']) => {'id': 'r$i', 'name': 'Row $i$tag'};

/// a server list of [n] rows; [cap] is its own largest page
Future<dynamic> Function(int, int) listServer(List<M> all, List<String> asked, {int cap = KEEP_MAX}) => (p, s) async {
      asked.add('$p/$s');
      final size = s > cap ? cap : s;
      final from = (p - 1) * size;
      return {
        'rows': all.skip(from).take(size).toList(),
        'total': all.length,
        'page': p,
        'pageSize': size,
        'pages': (all.length / size).ceil(),
        'summary': {'n': all.length},
      };
    };

final navKey = GlobalKey<NavigatorState>();
int ledgerCalls = 0;
final ledgerAsked = <Map<String, String>>[];

MockClient ledgerServer() => MockClient((req) async {
      if (req.url.path.endsWith('/reports/ledger')) {
        ledgerCalls++;
        ledgerAsked.add(req.url.queryParameters);
        final to = req.url.queryParameters['to'] ?? '';
        return js({
          'status': true,
          'data': {
            'rows': [
              {'id': 'v1', 'date': '2026-12-01', 'type': 'Receipt', 'bill': 'GST', 'details': 'Entry 1', 'debit': 0, 'credit': 400, 'balance': 600},
            ],
            'opening': 0, 'closing': 600, 'total': 1, 'page': 1, 'pages': 1, 'hasMore': false,
            'partyBalances': {'gst': 600, 'cash': 0, 'total': 600},
            if (to.isNotEmpty) 'rangeBalances': {'gst': 600, 'cash': 0, 'total': 600, 'to': to, 'from': req.url.queryParameters['from'] ?? ''},
          },
        });
      }
      return js({'status': true, 'data': {}});
    });

void main() {
  group('pageKeeping', () {
    test('first load and the next page while scrolling: one page as before', () async {
      final all = [for (var i = 1; i <= 45; i++) row(i)];
      final asked = <String>[];
      final k1 = await pageKeeping(const {}, 1, 10, listServer(all, asked), grows: true);
      expect(asked, ['1/10']);
      expect(k1.all, isFalse);
      var data = k1.into(const {});
      final k2 = await pageKeeping(data, 2, 10, listServer(all, asked), grows: true);
      data = k2.into(data);
      expect(asked, ['1/10', '2/10'], reason: 'scrolling asks only for the next page');
      expect(maps(data['rows']).length, 20);
    });

    test('loaded again after an edit: every row shown in ONE call, same length, the edited row has its new details', () async {
      final all = [for (var i = 1; i <= 45; i++) row(i)];
      final asked = <String>[];
      var data = <String, dynamic>{};
      for (var p = 1; p <= 3; p++) {
        data = (await pageKeeping(data, p, 10, listServer(all, asked), grows: true)).into(data);
      }
      expect(maps(data['rows']).length, 30);
      asked.clear();
      all[24] = row(25, ' (edited)'); // a row on page 3 was edited
      final k = await pageKeeping(data, 3, 10, listServer(all, asked), grows: true);
      data = k.into(data);
      expect(asked, ['1/30'], reason: 'one call for the 30 rows shown – not back to page 1');
      expect(k.all, isTrue);
      expect(maps(data['rows']).length, 30, reason: 'the list keeps its length (the scroll place stays)');
      expect(maps(data['rows'])[24]['name'], 'Row 25 (edited)');
      expect(data['page'], 3, reason: 'the next scroll asks for page 4');
      expect(data['pageSize'], 10);
      expect(data['pages'], 5);
      expect(asMap(data['summary'])['n'], 45, reason: 'the totals come with it');
    });

    test('a long list: the rows come in calls of up to 200', () async {
      final all = [for (var i = 1; i <= 300; i++) row(i)];
      final asked = <String>[];
      final old = {'rows': all.take(250).toList(), 'page': 25, 'pageSize': 10};
      final k = await pageKeeping(old, 25, 10, listServer(all, asked), grows: true);
      expect(asked..sort(), ['1/200', '2/200']);
      expect(maps(k.d['rows']).length, 250);
      expect(maps(k.d['rows']).last['id'], 'r250');
    });

    test('a server with a smaller limit: every page shown, one call each', () async {
      final all = [for (var i = 1; i <= 60; i++) row(i)];
      final asked = <String>[];
      final old = {'rows': all.take(50).toList(), 'page': 5, 'pageSize': 10};
      final k = await pageKeeping(old, 5, 10, listServer(all, asked, cap: 20), grows: true);
      expect(asked.first, '1/50');
      expect(asked.skip(1).toList()..sort(), ['1/10', '2/10', '3/10', '4/10', '5/10']);
      expect(maps(k.d['rows']).map((r) => r['id']).toList(), [for (var i = 1; i <= 50; i++) 'r$i']);
    });

    test('a deleted row leaves; the list closes up, nothing else moves', () async {
      final all = [for (var i = 1; i <= 30; i++) row(i)];
      final asked = <String>[];
      final old = {'rows': all.take(20).toList(), 'page': 2, 'pageSize': 10};
      all.removeAt(4);
      final k = await pageKeeping(old, 2, 10, listServer(all, asked), grows: true);
      final ids = maps(k.d['rows']).map((r) => r['id']).toList();
      expect(ids.contains('r5'), isFalse);
      expect(ids.take(4).toList(), ['r1', 'r2', 'r3', 'r4']);
      expect(ids[4], 'r6');
    });

    test('desktop page numbers: only the page shown is asked again', () async {
      final all = [for (var i = 1; i <= 45; i++) row(i)];
      final asked = <String>[];
      final old = {'rows': all.skip(20).take(10).toList(), 'page': 3, 'pageSize': 10};
      final k = await pageKeeping(old, 3, 10, listServer(all, asked), grows: false);
      expect(asked, ['3/10']);
      expect(k.all, isFalse, reason: 'merged by more() as before (desktop: one page at a time)');
    });
  });

  group('keepRowOrder', () {
    test('an edited row stays where it was even if the server now sorts it elsewhere', () {
      final screen = [row(1), row(2), row(3), row(4)];
      final fresh = [row(3, ' new date'), row(1), row(2), row(4)]; // r3's date changed: the server puts it first
      final out = keepRowOrder(screen, fresh);
      expect(out.map((r) => r['id']).toList(), ['r1', 'r2', 'r3', 'r4']);
      expect(out[2]['name'], 'Row 3 new date');
    });

    test('a new row goes where the server puts it; a gone row leaves', () {
      final screen = [row(1), row(2), row(3)];
      final fresh = [row(9), row(1), row(3)];
      expect(keepRowOrder(screen, fresh).map((r) => r['id']).toList(), ['r9', 'r1', 'r3']);
    });

    test('rows without an id stay in the server order', () {
      final screen = [{'name': 'a'}, {'name': 'b'}];
      final fresh = [{'name': 'b'}, {'name': 'a'}];
      expect(keepRowOrder(screen, fresh), fresh);
    });

    test('Kept.into: a full answer replaces the rows shown', () {
      final cur = {'rows': [row(1), row(2), row(3)], 'page': 3, 'pageSize': 1};
      expect(maps(Kept({'rows': [row(1), row(3)], 'page': 3}, true).into(cur)['rows']).map((r) => r['id']).toList(), ['r1', 'r3']);
    });
  });

  test('Party-Wise Product Rates: a Manager adds / edits / deletes by the Admin\'s ticks', () {
    ctl.me = {'role': 'manager', 'perms': ['r45', 'v.$PR_MOD']};
    expect(pagesOf(ctl.me!).contains('Party-Wise Product Rates'), isTrue);
    expect([prCan('a'), prCan('e'), prCan('d')], [false, false, false], reason: 'View only');
    ctl.me = {'role': 'manager', 'perms': ['r45', 'v.$PR_MOD', 'a.$PR_MOD', 'd.$PR_MOD']};
    expect([prCan('a'), prCan('e'), prCan('d')], [true, false, true]);
    ctl.me = {'role': 'admin'};
    expect([prCan('a'), prCan('e'), prCan('d')], [true, true, true]);
  });

  group('Party Ledger', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in', 'token': 't0'});
      Api.prefs = await SharedPreferences.getInstance();
      Api.clearCache();
      ctl.me = {'role': 'admin', 'name': 'Admin', 'id': 'u1'};
      store.db = {
        'parties': [{'id': 'a', 'type': 'Customer', 'name': 'Sharma Traders'}],
        'cats': [], 'products': [], 'challans': [], 'purchases': [], 'vouchers': [], 'quotes': [], 'users': [], 'logs': [],
        'settings': [{'id': 'co', 'name': 'Shop', 'banks': [], 'godowns': []}],
      };
      store.full = true;
      stpHidden = () => false;
      ledgerCalls = 0;
      ledgerAsked.clear();
    });

    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 8; i++) {
        await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
        await t.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets('custom dates, an entry opened and edited over the ledger, Back → the same dates, loaded again in place', (t) async {
      Api.bookView.value = 'all';
      await http.runWithClient(() async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        t.view.physicalSize = const Size(380, 1400);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: const Scaffold(body: SingleChildScrollView(child: PartyLedger(id: 'a')))));
        await settle(t);
        await t.tap(find.descendant(of: find.byKey(const ValueKey('plPer')), matching: find.text('Custom')));
        await settle(t);
        expect(find.byKey(const ValueKey('plFrom')), findsOneWidget);
        // the entry opens over the ledger, it is edited and saved (the book changes), then Back
        navKey.currentState!.push(MaterialPageRoute(builder: (_) => const Scaffold(body: Text('edit entry'))));
        await settle(t);
        final before = ledgerCalls;
        store.emitDataChanged(true);
        await settle(t);
        navKey.currentState!.pop();
        await settle(t);
        expect(find.byKey(const ValueKey('plFrom')), findsOneWidget, reason: 'Custom and its dates stay after Back');
        expect(ledgerCalls - before, 1, reason: 'the entries are loaded again once, for the edit');
        expect(find.text('No ledger entries'), findsNothing);
        expect(t.takeException(), isNull);
        await t.pump(const Duration(seconds: 5));
        debugDefaultTargetPlatformOverride = null;
      }, ledgerServer);
    });
  });
}
