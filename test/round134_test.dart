// Round 134: Dashboard cards in one order (desktop and phone, Due / Locked Debtors on the phone too; Net Profit and
// Capital in the left menu) and Settings › WhatsApp › Payment Due Reminder.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/api.dart' show Api;
import 'package:plywood_accounts/core/js.dart';
import 'package:plywood_accounts/core/logic.dart' show TABS;
import 'package:plywood_accounts/pages/common.dart' show PageArgs;
import 'package:plywood_accounts/pages/dashboard.dart' show DashboardPage;
import 'package:plywood_accounts/pages/extra_pages.dart' show PrintingSetupTab;
import 'package:plywood_accounts/pages/registry.dart' show pageView;
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

M settings() => {
  'id': 'co', 'name': 'Shree Timbers', 'waAuto': true, 'waReady': true, 'gstApi': true, 'waNumber': '',
  'waTemplates': {
    'challan': {'kind': 'challan', 'on': true, 'name': 'pdf_attachment_gst_stp_update'},
    'due': {'kind': 'due', 'on': true, 'name': 'payment_due_reminder', 'body2': ''},
  },
};

final calls = <String, List<dynamic>>{};
MockClient server() => MockClient((req) async {
  final p = req.url.path;
  (calls[p] ??= []).add(req.body.isEmpty ? null : jsonDecode(req.body));
  dynamic data = {};
  if (p.endsWith('/settings')) data = settings();
  if (p.endsWith('/whatsapp/due-reminders')) {
    data = {
      'on': true, 'template': 'payment_due_reminder', 'next': '2026-12-18',
      'parties': [
        {'id': 'C1', 'name': 'Shiv Shakti Jaipur', 'mobile': '919000000001', 'days': 45, 'since': '2026-11-02', 'lockOn': '2027-01-01', 'amount': 12500.5, 'last': {'day': '2026-12-16', 'status': 'Sent', 'error': ''}},
        {'id': 'C2', 'name': 'No Number Ply', 'mobile': '', 'days': 41, 'since': '2026-11-06', 'lockOn': '2027-01-05', 'amount': 800},
      ],
    };
  }
  if (p.endsWith('/reports/dashboard')) {
    data = {
      'receivable': {'gst': 1000, 'cash': 0, 'total': 1000}, 'payable': {'gst': 500, 'cash': 0, 'total': 500}, 'banks': [{'id': 'B1', 'name': 'SBI', 'bal': 2000}],
      'sale': 5000, 'saleCount': 3, 'purchase': 2000, 'purchaseCount': 1, 'receipts': 700, 'payments': 300, 'cash': 50, 'netProfit': 900, 'profit': 1000,
      'gstNet': 120, 'gstOutput': 200, 'gstInput': 80, 'stockValue': 9000, 'stockQtyPcs': 10, 'stockQtySqft': 0, 'products': 4,
      'capital': {'value': 15000, 'name': '', 'assets': 20000, 'liabilities': 5000},
      'dueDebtors': {'due': {'count': 2, 'amount': 3000, 'parties': []}, 'high': {'count': 1, 'amount': 500, 'parties': []}, 'locked': {'count': 1, 'amount': 900, 'parties': []}},
      'counts': {}, 'pendingActions': {},
    };
  }
  return http.Response(jsonEncode({'status': true, 'data': data}), 200, headers: {'content-type': 'application/json'});
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({'serverUrl': 'https://accounts.example.in'});
    Api.prefs = await SharedPreferences.getInstance();
    calls.clear();
    Toasts.list.value = [];
    ctl.me = {'role': 'admin', 'name': 'Admin'};
    store.db = {'parties': [], 'challans': [], 'products': [], 'vouchers': [], 'settings': [settings()]};
  });

  test('left menu: Net Profit and Capital in the Reports section (Admin); Capital is no longer hidden', () {
    final rep = (GROUPS.firstWhere((g) => g[0] == 'Reports')[1] as List).cast<String>();
    expect(rep, containsAll(['Net Profit', 'Capital']));
    expect((GROUPS.first[1] as List).contains('Net Profit'), isFalse);
    expect(HIDDEN.contains('Capital'), isFalse);
    expect(TABS['admin'], containsAll(['Net Profit', 'Capital']));
    expect(pageView('Net Profit'), isNotNull);
  });

  testWidgets('Settings › WhatsApp: Payment Due Reminder with its tick, Warm Regards, the parties and Send now', (t) async {
    await http.runWithClient(() async {
      t.view.physicalSize = const Size(1300, 3200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(navigatorKey: navKey, theme: buildTheme(), home: const Scaffold(body: SingleChildScrollView(child: PrintingSetupTab()))));
      await t.pump(const Duration(milliseconds: 300));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('Payment Due Reminder – Tue, Thu, Sat 10:30 AM'), findsOneWidget);
      expect(find.text('payment_due_reminder'), findsOneWidget);
      expect(find.byKey(const ValueKey('waOn-due')), findsOneWidget);
      // round 153: the updated template has no body_5 – no Warm Regards box; it sends the statement PDF
      expect(find.byKey(const ValueKey('waBody2-due')), findsNothing);
      expect(find.textContaining('account statement PDF'), findsOneWidget);
      expect(find.textContaining('2 parties due 30 days or more now'), findsOneWidget); // round 178: from 30 days
      expect(find.textContaining('Locked Debtors (60 days and more)'), findsOneWidget); // round 178: the three Dashboard cards
      await t.tap(find.text('View parties'));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('Shiv Shakti Jaipur'), findsOneWidget);
      expect(find.textContaining('45 days · locks on'), findsOneWidget); // round 178: the description also says 30–45 days
      expect(find.textContaining('no WhatsApp number'), findsOneWidget);
      await t.pump(const Duration(seconds: 5));
    }, server);
  });

  Future<List<String>> cardOrder(WidgetTester t, Size size) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: SingleChildScrollView(child: DashboardPage(PageArgs())))));
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    const names = ['Challans', 'Day Book', "Today's Sales", 'Stock in godown', 'Due Debtors (30–45 Days)', 'High Due Debtors (46–59 Days)', 'Locked Debtors (60+ Days)', 'Outstanding receivable', 'Outstanding payable', 'Receipt (received)', 'Payment (paid)', 'Total sale', 'Total purchase', 'Bank balance', 'STP', 'Net GST'];
    final at = <String, Offset>{};
    for (final n in names) {
      final f = find.text(n);
      if (f.evaluate().isNotEmpty) at[n] = t.getTopLeft(f.first);
    }
    final l = at.keys.toList()..sort((a, b) => (at[a]!.dy - at[b]!.dy).abs() > 30 ? at[a]!.dy.compareTo(at[b]!.dy) : at[a]!.dx.compareTo(at[b]!.dx));
    return l;
  }

  testWidgets('Dashboard (wide screen): rows 7 / 4 / 4 in the order asked (round 170: + Today\'s Sales; round 178: + High Due Debtors); no Net profit / Capital card', (t) async {
    await http.runWithClient(() async {
      Api.bookView.value = 'gst';
      final o = await cardOrder(t, const Size(1600, 2400));
      expect(o, ['Challans', 'Day Book', "Today's Sales", 'Stock in godown', 'Due Debtors (30–45 Days)', 'High Due Debtors (46–59 Days)', 'Locked Debtors (60+ Days)', 'Outstanding receivable', 'Outstanding payable', 'Receipt (received)', 'Payment (paid)', 'Total sale', 'Total purchase', 'Bank balance', 'Net GST']);
      expect(find.text('Net profit'), findsNothing);
      expect(find.textContaining('Capital'), findsNothing);
      await t.pump(const Duration(seconds: 5));
    }, server);
  });

  testWidgets('Dashboard (GST + STP): row 3 is Total sale, Total purchase, Bank balance, STP, GST', (t) async {
    await http.runWithClient(() async {
      Api.bookView.value = 'all';
      final o = await cardOrder(t, const Size(1600, 2400));
      expect(o.sublist(11), ['Total sale', // round 178: + High Due Debtors in row 1
        'Total purchase', 'Bank balance', 'STP', 'Net GST']);
      await t.pump(const Duration(seconds: 5));
    }, server);
  });

  testWidgets('Dashboard (phone): Due, High Due and Locked Debtors are shown, same order', (t) async {
    await http.runWithClient(() async {
      Api.bookView.value = 'gst';
      final o = await cardOrder(t, const Size(400, 3000));
      expect(o, ['Challans', 'Day Book', "Today's Sales", 'Stock in godown', 'Due Debtors (30–45 Days)', 'High Due Debtors (46–59 Days)', 'Locked Debtors (60+ Days)', 'Outstanding receivable', 'Outstanding payable', 'Receipt (received)', 'Payment (paid)', 'Total sale', 'Total purchase', 'Bank balance', 'Net GST']);
      // two to a row with no gap (round 178: Due and High Due Debtors share a row, Locked Debtors starts the next)
      expect((t.getTopLeft(find.text('High Due Debtors (46–59 Days)')).dy - t.getTopLeft(find.text('Due Debtors (30–45 Days)')).dy).abs() < 30, isTrue);
      await t.pump(const Duration(seconds: 5));
    }, server);
  });
}
