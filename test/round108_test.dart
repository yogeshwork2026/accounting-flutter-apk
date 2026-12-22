// Round 108: category HSN code / unit / selling price as product defaults, no sq.ft box for PCS products, the GSTIN
// lookup fills the empty party boxes, the WhatsApp after a challan approval (sent once, a failure never breaks anything),
// and the GST view's stock line of STP entries counts as stock but not as opening stock.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart' show store;
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/pages/categories.dart' show catDefaultBody, catDefaultErr;
import 'package:plywood_accounts/pages/challans.dart' show sendApprovalWhatsapp;
import 'package:plywood_accounts/pages/parties.dart' show PartyForm;
import 'package:plywood_accounts/pages/stock.dart' show ProductForm, prodErr, isPcsUnit, catDefaultsOf;

M book() {
  final c = {
    'id': 'H1', 'no': 'CH-0001', 'date': '2026-11-14', 'party': 'C1', 'bill': 'GST', 'status': 'Approved',
    'items': [
      {'pid': 'P1', 'qty': 2, 'rate': 100, 'gst': 18},
    ],
  };
  return {
    'parties': [
      {'id': 'C1', 'name': 'Kanti Trading Co', 'type': 'Customer', 'mobile': '9827012345', 'gst': ''},
    ],
    'cats': [
      {'id': 'PLY', 'name': 'Plywood', 'hsn': '441299', 'unit': 'Pcs', 'sell': 1250},
      {'id': 'PLY18', 'name': '18 mm', 'parent': 'PLY', 'hsn': '44120000'},
      {'id': 'LAM', 'name': 'Laminate'},
    ],
    'products': [
      {'id': 'P1', 'name': 'Century Ply 18 mm 8x4', 'unit': 'Pcs', 'gst': 18, 'hsn': '4412', 'cid': 'PLY'},
    ],
    'challans': [c],
    'purchases': [],
    'vouchers': saleEntries(c),
    'quotes': [],
    'settings': [
      {'name': 'Shree Plywood', 'waAuto': true, 'waReady': true, 'godowns': [{'id': 'G1', 'name': 'Main'}]},
    ],
  };
}

Future<void> open(WidgetTester t, Widget w, {Size size = const Size(1300, 2600)}) async {
  store.db = book();
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: w))));
  await t.pump(const Duration(milliseconds: 300));
}

final calls = <String, List<dynamic>>{};
MockClient server({int waStatus = 200, M? waBody}) => MockClient((req) async {
  final p = req.url.path;
  (calls[p] ??= []).add(req.body.isEmpty ? null : jsonDecode(req.body));
  if (p.contains('/parties/gst-lookup/')) {
    return http.Response(
      jsonEncode({
        'status': true,
        'data': {'company': 'Shree Traders', 'legalName': 'KAMAL KUMAR', 'tradeName': 'Shree Traders', 'status': 'Active', 'state': 'Rajasthan', 'address': '12, MG Road, Jaipur', 'pincode': '302001', 'email': 'shree@traders.in', 'mobile': '9414012345'},
      }),
      200,
      headers: {'content-type': 'application/json'},
    );
  }
  if (p.endsWith('/whatsapp')) {
    return http.Response(jsonEncode(waBody ?? {'status': true, 'data': {'sent': true, 'message': 'WhatsApp sent to Kanti Trading Co'}}), waStatus, headers: {'content-type': 'application/json'});
  }
  return http.Response(jsonEncode({'status': true, 'data': {}}), 200, headers: {'content-type': 'application/json'});
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    Api.bookView.value = 'all';
    calls.clear();
  });

  test('category defaults: a sub-category\'s own value first, then its main category\'s; HSN checked', () {
    final db = book();
    expect(catDefaultsOf(db, 'PLY', 'PLY18'), {'hsn': '44120000', 'unit': 'Pcs', 'sell': '1250'});
    expect(catDefaultsOf(db, 'PLY', ''), {'hsn': '441299', 'unit': 'Pcs', 'sell': '1250'});
    expect(catDefaultsOf(db, 'LAM', ''), {'hsn': '', 'unit': '', 'sell': ''});
    expect(catDefaultBody({'hsn': ' 4412 ', 'unit': 'Sheet', 'sell': ''}), {'hsn': '4412', 'unit': 'Sheet', 'sell': ''});
    expect(catDefaultErr({'hsn': '12'}), isNotEmpty);
    expect(catDefaultErr({'hsn': '4412', 'sell': '10'}), isEmpty);
  });

  // round 131: only the Sq.Ft unit has a "SQFT Per Unit" box – no other unit asks for sq.ft any more
  test('PCS needs no sq.ft per unit; round 131: no other unit does either', () {
    final db = book();
    expect(isPcsUnit('Pcs'), isTrue);
    expect(isPcsUnit('PCS'), isTrue);
    expect(isPcsUnit('Sheet'), isFalse);
    final base = {'name': 'New Ply', 'cat': 'LAM', 'hsn': '4412', 'gst': '18', 'obQty': '0', 'obRate': '0', 'sqft': ''};
    expect(prodErr({...base, 'unit': 'Pcs'}, db, true)['sqft'], isNull);
    expect(prodErr({...base, 'unit': 'Sheet'}, db, true)['sqft'], isNull);
  });

  testWidgets('Product form: PCS and Sheet hide the sq.ft box; round 131: only Sq.Ft shows SQFT Per Unit', (t) async {
    await open(t, ProductForm(done: () {}));
    final st = t.state(find.byType(ProductForm)) as dynamic;
    st.s('unit', 'Sheet');
    await t.pump();
    expect(find.textContaining('Sq.ft per unit', findRichText: true), findsNothing);
    st.s('unit', 'Pcs');
    await t.pump();
    expect(find.textContaining('Sq.ft per unit', findRichText: true), findsNothing);
    expect(find.textContaining('Sq.ft per piece', findRichText: true), findsNothing);
    st.s('unit', 'Sq.Ft');
    await t.pump();
    expect(find.textContaining('SQFT Per Unit', findRichText: true), findsOneWidget);
  });

  testWidgets('Product form: picking a category fills its HSN code, unit and selling price; a typed value is kept', (t) async {
    await open(t, ProductForm(done: () {}));
    final st = t.state(find.byType(ProductForm)) as dynamic;
    final f = st.f as M;
    // pick the category the way the dropdown does
    st.setState(() {
      f['cat'] = 'PLY';
      f['sub'] = '';
      st.catFillForTest();
    });
    await t.pump();
    expect(f['hsn'], '441299');
    expect(f['unit'], 'Pcs');
    expect(f['sell'], '1250');
    // the sub-category's own HSN replaces the one the category filled in
    st.s('sub', 'PLY18');
    await t.pump();
    expect(f['hsn'], '44120000');
    // a price typed by hand is kept when the category changes
    st.s('sell', '999');
    st.setState(() {
      f['cat'] = 'LAM';
      f['sub'] = '';
      st.catFillForTest();
    });
    expect(f['sell'], '999');
  });

  testWidgets('a GST number fills the empty party boxes (name, address, e-mail, mobile); typed ones are kept', (t) async {
    await http.runWithClient(() async {
      await open(t, PartyForm(kind: 'Debtor', save: (_) {}));
      final st = t.state(find.byType(PartyForm)) as dynamic;
      st.s('mobile', '9000000000'); // typed first: never replaced
      await t.enterText(find.widgetWithText(TextField, 'e.g. 22ABCDE1234F1Z5'), '08BBQPK1402G1ZU');
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      await t.pump();
      final f = st.f as M;
      expect(f['company'], 'Shree Traders');
      expect(f['name'], 'Shree Traders'); // round 154: Party Name = the trade name (was the legal name in round 111)
      // round 111: the pincode has its own box now (and state / city), so it is no longer added to the address
      expect(f['address'], '12, MG Road, Jaipur');
      expect(f['pincode'], '302001');
      expect(f['state'], 'Rajasthan');
      expect(f['email'], 'shree@traders.in');
      expect(f['mobile'], '9000000000');
    }, server);
  });

  testWidgets('approval WhatsApp: the challan PDF goes to the server once; turned off → nothing sent', (t) async {
    await http.runWithClient(() async {
      store.db = book();
      await t.runAsync(() async {
        await Future.wait([sendApprovalWhatsapp('H1'), sendApprovalWhatsapp('H1')]); // pressed twice on this device
      });
      final sent = calls['/api/challans/H1/whatsapp'] ?? [];
      expect(sent.length, 1);
      final pdf = base64Decode(str((sent.first as Map)['pdf']));
      expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
      // turned off in Settings
      calls.clear();
      (store.db!['settings'] as List).first['waAuto'] = false;
      await t.runAsync(() => sendApprovalWhatsapp('H1'));
      expect(calls['/api/challans/H1/whatsapp'], isNull);
    }, server);
  });

  testWidgets('approval WhatsApp: MSG91 down / not set up never throws', (t) async {
    await http.runWithClient(() async {
      store.db = book();
      await t.runAsync(() => sendApprovalWhatsapp('H1'));
    }, () => server(waStatus: 503, waBody: {'status': false, 'code': 'wa_off', 'message': 'not set up'}));
    await http.runWithClient(() async {
      store.db = book();
      await t.runAsync(() => sendApprovalWhatsapp('H1'));
    }, () => server(waStatus: 502, waBody: {'status': false, 'message': 'MSG91 did not answer'}));
  });

  test('GST view: the stock line of STP entries counts in stock, never as opening stock', () {
    final db = book();
    (db['purchases'] as List).addAll([
      {'id': 'OB_P1', 'pid': 'P1', 'qty': 10, 'amt': 1000, 'adj': true, 'ob': true},
      {'id': 'STPSTK|P1|G1', 'pid': 'P1', 'gd': 'G1', 'qty': 5, 'amt': 500, 'adj': true, 'stpStk': true},
    ]);
    expect(stockQty(db, 'P1'), 10 + 5 - 2);
  });
}
