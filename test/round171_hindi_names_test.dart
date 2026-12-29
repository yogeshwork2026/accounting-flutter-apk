// Round 171: a Hindi print writes the Bill To party name in Hindi letters (drawn as a picture, since the PDF library
// cannot shape free Hindi text); when the server has no sure Hindi name, or cannot be reached, it stays in English.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/core/api.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/paper.dart';
import 'package:plywood_accounts/core/print_hi.dart';
import 'package:plywood_accounts/pages/pdf_hi.dart' show HindiNames;
import 'package:plywood_accounts/pages/print.dart' show buildDocPdf;

int images(Uint8List pdf) => RegExp(r'/Subtype\s*/Image').allMatches(String.fromCharCodes(pdf)).length;
bool hasText(Uint8List pdf, String t) => String.fromCharCodes(pdf).contains(t);

M book() => {
      'parties': [{'id': 'C1', 'name': 'Yogesh Pandya', 'type': 'Customer', 'mobile': '9111274464', 'address': 'Ujjain'}],
      'products': [{'id': 'P1', 'name': '1394 SYT', 'unit': 'Pcs', 'gst': 18, 'hsn': '482390'}],
      'challans': [{'id': 'H1', 'no': 'GST-2026-27-0417', 'date': '2026-12-19', 'party': 'C1', 'bill': 'GST', 'status': 'Approved', 'items': [{'pid': 'P1', 'qty': 2, 'rate': 809.0, 'gst': 18}]}],
      'purchases': [], 'vouchers': [], 'godowns': [{'id': 'G1', 'name': 'Main'}],
      'settings': [{'name': 'SHREE TIMBERS AND PLYWOOD', 'gst': '08BBQPK1402G1ZU'}],
    };

void main() {
  late List<List<String>> asked;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    Api.prefs = await SharedPreferences.getInstance();
    HindiNames.clear();
    asked = [];
  });

  Future<Uint8List> pdf(WidgetTester t, String lang) async {
    final db = book();
    return (await t.runAsync(() => PrintLang.run(lang, () => buildDocPdf(db, maps(db['challans']).first, 'challan', asMap(maps(db['settings']).first), paper: Paper.a4))))!;
  }

  testWidgets('Hindi print: the Bill To name is the Hindi name, drawn as a picture; asked once', (t) async {
    HindiNames.fetchHook = (n) async {
      asked.add(n);
      return {'names': {'Yogesh Pandya': 'योगेश पंड्या'}};
    };
    // the app's own Hindi font (assets) – tests do not load app fonts by themselves
    await t.runAsync(() async {
      final f = FontLoader('NotoSansDevanagari')
        ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/NotoSansDevanagari-Regular.ttf').readAsBytesSync())))
        ..addFont(Future.value(ByteData.sublistView(File('assets/fonts/NotoSansDevanagari-Bold.ttf').readAsBytesSync())));
      await f.load();
    });
    final en = await pdf(t, 'en');
    final base = images(en);
    expect(asked, isEmpty, reason: 'an English print never asks');
    final hi = await pdf(t, 'hi');
    expect(asked.length, 1);
    expect(HindiNames.of('Yogesh Pandya'), 'योगेश पंड्या');
    expect(images(hi), greaterThan(base), reason: 'the Hindi name is a picture in the PDF');
    await pdf(t, 'hi');
    expect(asked.length, 1, reason: 'kept for this app run');
    final out = Platform.environment['PDF_OUT'];
    if (out != null) File('$out/round171_bill_to_hi.pdf').writeAsBytesSync(hi);
  });

  testWidgets('no sure Hindi name, or no server: the English name is printed', (t) async {
    HindiNames.fetchHook = (n) async => {'names': {'Yogesh Pandya': null}};
    final en = await pdf(t, 'en');
    final hi = await pdf(t, 'hi');
    expect(images(hi), images(en));
    HindiNames.clear();
    HindiNames.fetchHook = (n) async => throw Exception('offline');
    final hi2 = await pdf(t, 'hi');
    expect(images(hi2), images(en));
    expect(HindiNames.of('Yogesh Pandya'), isNull);
  });
}
