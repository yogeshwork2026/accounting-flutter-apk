// Round 47: the filters of the Pending / Deleted tabs and of PDF / Share (only what matches the filters on screen).
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/pages/entry_tabs.dart' show pendMatch, delMatch, pendPdfRow;
import 'package:plywood_accounts/pages/list_tools.dart' show ListFilter;

M req(String date, String party, String bill, {String cat = '', double amt = 100}) => {
      'batch': 'b$date$party',
      'summary': 'New receipt ₹$amt',
      'by': 'Mgr',
      'amount': amt,
      'action': 'add',
      'at': '${date}T10:00:00.000Z',
      'entry': {'type': 'Receipt', 'date': date, 'cr': 'P:$party', 'dr': 'Cash', 'bill': bill, 'amt': amt, 'ref': 'RCP-9', if (cat.isNotEmpty) 'cat': cat},
    };

void main() {
  test('no filter: every pending entry', () {
    const f = ListFilter();
    expect(pendMatch('receipt', req('2026-11-02', 'A', 'GST'), f), isTrue);
    expect(pendMatch('receipt', req('2025-01-02', 'B', 'CASH'), f), isTrue);
  });

  test('period, party, Tax / Cash and search all apply to pending entries', () {
    final f = ListFilter.of({'from': '2026-11-01', 'to': '2026-11-30', 'party': 'A'}, bill: 'GST', q: 'rcp-9');
    expect(pendMatch('receipt', req('2026-11-02', 'A', 'GST'), f), isTrue);
    expect(pendMatch('receipt', req('2026-10-31', 'A', 'GST'), f), isFalse, reason: 'before the period');
    expect(pendMatch('receipt', req('2026-11-02', 'B', 'GST'), f), isFalse, reason: 'another party');
    expect(pendMatch('receipt', req('2026-11-02', 'A', 'CASH'), f), isFalse, reason: 'Cash, not Tax');
    expect(pendMatch('receipt', req('2026-11-02', 'A', 'GST'), ListFilter.of({}, q: 'nothing like this')), isFalse);
    // "ALL" is no bill filter
    expect(pendMatch('receipt', req('2026-11-02', 'A', 'CASH'), ListFilter.of({}, bill: 'ALL')), isTrue);
  });

  test('category filter (Expense / Income)', () {
    expect(pendMatch('expense', req('2026-11-02', 'A', '', cat: 'Rent'), const ListFilter(cat: 'Rent')), isTrue);
    expect(pendMatch('expense', req('2026-11-02', 'A', '', cat: 'Salary'), const ListFilter(cat: 'Rent')), isFalse);
  });

  test('deleted entries follow the same filters', () {
    final r = {'id': 'x', 'no': 'RCP-5', 'date': '2026-11-03', 'party': 'P:A', 'amount': 50, 'partyName': 'Asha', 'view': {'bill': 'CASH', 'cr': 'P:A'}};
    expect(delMatch(r, ListFilter.of({'party': 'A'})), isTrue);
    expect(delMatch(r, ListFilter.of({'party': 'B'})), isFalse);
    expect(delMatch(r, ListFilter.of({}, bill: 'GST')), isFalse);
    expect(delMatch(r, ListFilter.of({}, q: 'asha')), isTrue);
  });

  test('a pending entry in the PDF: date, number, amount and status', () {
    final row = pendPdfRow('quote', {...req('2026-11-02', 'A', 'GST'), 'entry': {'date': '2026-11-02', 'no': 'QT-1'}});
    expect(row[0], '2026-11-02');
    expect(row[1], 'QT-1');
    expect(row[3], 100);
    expect(row[4], 'Pending (new)');
  });
}
