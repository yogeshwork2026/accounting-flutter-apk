// Round 62: on Debtors & Creditors each party is shown once (debtor OR creditor, by its net Total balance – the server
// sends one row per party), and every tab count is the number of parties that tab shows.
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/pages/reports_more.dart' show dcFilter;

M row(String id, String name, String side, double t, {String group = 'A', String type = 'Customer', String loc = 'City', String code = ''}) {
  final p = {'id': id, 'name': name, 'type': type, 'group': group, 'area': group, 'loc': loc, 'code': code};
  return {...p, 'p': p, 'side': side, 't': t, 'total': t, 'g': 0.0, 'c': t};
}

void main() {
  // what the round 62 server sends: Shiv Ji (GST 6,59,736 Cr, Cash 3,91,913 Dr → Total 2,67,823 Cr) only as a creditor
  final everyone = [
    row('1', 'Shiv Ji Yamunanagar', 'pay', 267823, group: 'Creditors', code: 'DEB-117'),
    row('2', 'Ram Verma', 'recv', 1000),
    row('3', 'Shiv Traders', 'recv', 500, group: 'B', loc: 'Outer'),
    row('4', 'Mohan Supplier', 'pay', 700, group: 'Creditors', type: 'Supplier'),
  ];
  int recv(List<M> l) => l.where((r) => r['side'] != 'pay').length;
  int pay(List<M> l) => l.where((r) => r['side'] == 'pay').length;

  test('search "shiv ji": Debtors 0, Creditors 1, Both 1 – same as the list', () {
    final l = dcFilter(everyone, search: 'shiv ji');
    expect(l.map((r) => r['name']), ['Shiv Ji Yamunanagar']);
    expect([recv(l), pay(l), l.length], [0, 1, 1]);
  });

  test('words in any order, and code search', () {
    expect(dcFilter(everyone, search: 'verma ram').length, 1);
    expect(dcFilter(everyone, search: 'deb-117').single['id'], '1');
  });

  test('no filters: Debtors + Creditors = Both = All parties, each party once', () {
    final l = dcFilter(everyone);
    expect([recv(l), pay(l), l.length], [2, 2, 4]);
    expect(l.map((r) => r['id']).toSet().length, l.length);
  });

  test('category tab counts are parties in that category with the filters on', () {
    expect(dcFilter(everyone, group: 'Creditors').length, 2);
    expect(dcFilter(everyone, group: 'Creditors', type: 'Customer').length, 1);
    expect(dcFilter(everyone, group: 'B', loc: 'City').length, 0);
    expect(dcFilter(everyone, search: 'shiv', group: 'Creditors').length, 1);
  });
}
