// Round 9 checks: GST inclusive maths and spoken numbers
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/core/voice.dart';

void main() {
  test('inclusive rates give back exactly qty x typed rate', () {
    final p = {'id': 'P1', 'unit': 'Pcs'};
    for (final g in [0, 5, 12, 18, 28]) {
      for (final rate in [1.0, 99.99, 100.0, 245.5, 1234.56, 3333.33]) {
        for (final q in [1, 3, 7, 37, 333, 7777]) {
          final l = {'pid': 'P1', 'uq': '$q', 'rv': '$rate', 'rm': 'u', 'uu': 'Pcs', 'gst': '$g'};
          final v = lineVals(p, l, inc: true);
          final c = {'bill': 'GST', 'inc': true, 'inter': false, 'items': [{...v, 'gst': g}]};
          final k = calc(c);
          expect(k.total, r2(q * rate), reason: 'g=$g rate=$rate q=$q');
          expect(r2(k.taxable + k.cgst + k.sgst), k.total);
          final ki = calc({...c, 'inter': true});
          expect(r2(ki.taxable + ki.igst), ki.total);
        }
      }
    }
  });

  test('sq.ft rate per piece, inclusive', () {
    final p = {'id': 'P2', 'unit': 'Sq.Ft', 'sqft': 0, 'alt': 'Pcs', 'af': 20.312, 'units': [['Pcs', 20.312]]};
    final l = {'pid': 'P2', 'uq': '38', 'rv': '95', 'rm': 'u', 'uu': 'Sq.Ft', 'gst': '18'};
    final v = lineVals(p, l, inc: true);
    final k = calc({'bill': 'GST', 'inc': true, 'items': [{...v, 'gst': 18}]});
    expect(k.total, r2(38 * 95));
  });

  test('exclusive and old challans unchanged', () {
    final k = calc({'bill': 'GST', 'items': [{'qty': 10, 'rate': 100, 'gst': 18}]});
    expect([k.taxable, k.cgst, k.sgst, k.total], [1000, 90, 90, 1180]);
    final c = calc({'bill': 'CASH', 'inc': true, 'items': [{'qty': 10, 'rate': 100, 'gst': 18}]});
    expect(c.total, 1000);
  });

  test('STP on an inclusive challan', () {
    final p = {'id': 'P1', 'unit': 'Pcs'};
    final v = lineVals(p, {'uq': '10', 'rv': '100', 'rm': 'u', 'gst': '18'}, inc: true);
    final k = calc({'bill': 'GST', 'inc': true, 'stp': 300, 'items': [{...v, 'gst': 18}]});
    expect(k.total, 700);
    expect(k.stp, 300);
  });

  test('spoken numbers', () {
    expect(voiceNumber('5,200'), '5200');
    expect(voiceNumber('₹ 1.5 lakh'), '150000');
    expect(voiceNumber('twelve point five'), '12.5');
    expect(voiceNumber('two thousand five hundred'), '2500');
    expect(voiceNumber('18 percent'), '18');
    expect(voiceNumber('5 pieces'), '5');
    expect(voiceNumber('hello'), '');
    expect(voiceText('ramesh at gmail dot com', label: 'Email'), 'ramesh@gmail.com');
    expect(voiceText('98765 43210', label: 'Mobile'), '9876543210');
    expect(voiceText('cg 04 ab 1234', label: 'Vehicle no'), 'CG04AB1234');
  });
}
