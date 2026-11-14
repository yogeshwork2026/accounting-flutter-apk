// Round 25: AI Assistant – every role has the page; chat text with a markdown table and a structured table render
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/pages/assistant.dart';

void main() {
  test('AI Assistant is in every role\'s pages', () {
    final db = {'settings': [{}]};
    for (final r in ['admin', 'manager', 'godown_manager', 'godown_worker']) {
      expect(pagesOf({'role': r, 'extra': []}, db).contains('AI Assistant'), true, reason: r);
    }
    // a godown worker still gets only their own pages besides it
    expect(pagesOf({'role': 'godown_worker', 'extra': []}, db).contains('Expenses'), false);
  });

  testWidgets('bot text: bold, bullets and a markdown table', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: FormattedMsg('**Total** ₹500\n• one\n| A | B |\n|---|---|\n| x | y |'))));
    expect(find.text('Total', findRichText: true), findsNothing); // inside a rich span with the amount
    expect(find.textContaining('one', findRichText: true), findsOneWidget);
    expect(find.text('x', findRichText: true), findsOneWidget);
  });

  testWidgets('structured table: title, rows and footer', (t) async {
    t.view.physicalSize = const Size(1400, 900);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: ChatTable(t: {
          'title': 'Debtors',
          'columns': ['Customer', 'Balance'],
          'align': ['', 'r'],
          'rows': [
            ['Rahul', '₹100.00'],
            ['Sharma', '₹50.00'],
          ],
          'footer': ['Total', '₹150.00'],
        }),
      ),
    ));
    expect(find.text('Debtors'), findsOneWidget);
    expect(find.text('Sharma'), findsOneWidget);
    expect(find.text('₹150.00'), findsOneWidget);
  });
}
