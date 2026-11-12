// Round 14: smarter search, GST bill amount at approval.
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/core/search.dart';

void main() {
  final names = ['Century BWP Marine 18mm 8x4', 'Greenply MR Grade 12mm 8x4', 'Century Glossy 1mm Teak 8x4', 'Flush Doors 30mm 7x3', 'Ply Wood Commercial 6mm'];
  List<String> f(String q) => smartFilter(names, q, (String x) => x);

  test('extra spaces and word order do not matter', () {
    expect(f('  bwp    18MM '), ['Century BWP Marine 18mm 8x4']);
    expect(f('18 mm bwp'), ['Century BWP Marine 18mm 8x4']);
  });
  test('written together or apart still matches', () {
    expect(f('plywood'), ['Ply Wood Commercial 6mm']);
    expect(f('door'), ['Flush Doors 30mm 7x3']);
  });
  test('typing mistakes give related results, best first', () {
    expect(f('centuri').take(2), ['Century BWP Marine 18mm 8x4', 'Century Glossy 1mm Teak 8x4']);
    expect(f('greenpli').first, 'Greenply MR Grade 12mm 8x4');
    expect(f('glosy teak').first, 'Century Glossy 1mm Teak 8x4');
    expect(f('zzzz'), isEmpty);
  });

  test('GST bill amount at approval: the rest goes to Cash, GST worked out on the GST bill', () {
    final c = {'bill': 'GST', 'inter': false, 'items': [{'qty': 10, 'rate': 100, 'gst': 18}]}; // 1000 + 180 = 1180
    expect(total(c), 1180);
    const gstBill = 590.0;
    final stp = 1180 - gstBill; // what the approval form stores
    final k = calc({...c, 'stp': stp});
    expect(k.total, 590);
    expect(k.stp, 590);
    expect(k.tax, 90); // GST on the GST bill only
    expect(k.taxable, 500);
    // a challan approved without a GST amount is unchanged (older bills keep their numbers)
    expect(calc(c).total, 1180);
  });
}
