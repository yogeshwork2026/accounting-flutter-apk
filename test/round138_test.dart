// Round 138 (desktop app): keyboard use of the Dashboard cards and of entry lists, Backspace back, the one-row bar.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/ui/desk_keys.dart';
import 'package:plywood_accounts/ui/key_nav.dart';
import 'package:plywood_accounts/ui/theme.dart';
import 'package:plywood_accounts/ui/widgets.dart';

Future<void> show(WidgetTester t, Widget w) async {
  t.view.physicalSize = const Size(1400, 900);
  t.view.devicePixelRatio = 1;
  await t.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: SingleChildScrollView(child: w))));
  await t.pump(const Duration(milliseconds: 100));
  await t.pump(const Duration(milliseconds: 100));
}

Widget card(String id, List<String> opened) => KeyCell(
      id: id,
      onEnter: () => opened.add(id),
      child: SizedBox(height: 80, child: Center(child: Text(id))),
    );

bool focused(WidgetTester t, String id) {
  final c = FocusManager.instance.primaryFocus?.context;
  if (c == null) return false;
  final cell = c.findAncestorWidgetOfExactType<KeyCell>() ?? (c.widget is KeyCell ? c.widget as KeyCell : null);
  return cell?.id == id;
}

void main() {
  testWidgets('Dashboard cards: Challans first, arrows / Tab move, Enter opens', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final opened = <String>[];
    Widget row(List<String> ids) => Row(children: [for (final i in ids) Expanded(child: card(i, opened))]);
    await show(
      t,
      KeyNavScope(
        initial: 'Challans',
        child: Column(children: [
          row(['Pending Challan', 'SPH Orders']),
          row(['Challans', 'Day Book', 'Stock']),
          row(['Receivable', 'Payable', 'Receipt']),
        ]),
      ),
    );
    expect(focused(t, 'Challans'), isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await t.pump();
    expect(focused(t, 'Day Book'), isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.pump();
    expect(focused(t, 'Payable'), isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.pump();
    expect(focused(t, 'Pending Challan') || focused(t, 'SPH Orders'), isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await t.pump();
    expect(focused(t, 'Challans'), isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    expect(focused(t, 'Stock'), isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(opened, ['Stock']);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('entry list: the first entry is picked, ↑ / ↓ move, Enter opens', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final opened = <int>[];
    await show(
      t,
      Tbl(
        h: const ['S No', 'Party', 'Amount'],
        rows: [for (var i = 0; i < 5; i++) ['${i + 1}', 'Party $i', '${(i + 1) * 100}']],
        onRow: opened.add,
      ),
    );
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); // round 152: nothing is picked on open – ↓ picks the first entry
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(opened, [0]);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown); // round 149: Tab switches the page's tabs, ↑ / ↓ move entries
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(opened, [0, 2]);
    await t.sendKeyEvent(LogicalKeyboardKey.end);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pump();
    expect(opened.last, 4);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('Backspace on a page goes back; not while typing', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    var back = 0;
    deskBackHook = () {
      back++;
      return true;
    };
    final root = GlobalKey<NavigatorState>(), shell = GlobalKey<NavigatorState>();
    final c = TextEditingController();
    await t.pumpWidget(MaterialApp(
      navigatorKey: root,
      theme: buildTheme(),
      home: DeskKeys(
        root: root,
        shell: () => shell,
        home: () => false,
        child: Scaffold(body: Column(children: [TextField(controller: c), const Focus(autofocus: true, child: Text('page'))])),
      ),
    ));
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await t.pump();
    expect(back, 1);
    await t.tap(find.byType(TextField));
    await t.enterText(find.byType(TextField), 'ab');
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await t.pump();
    expect(back, 1);
    deskBackHook = null;
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('one-row list bar: Search, Filter, All / Tax / STP, period, PDF and New on one line', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    await show(
      t,
      SizedBox(
        width: 1100,
        child: DeskBar(
          v: const {'from': '', 'to': '', 'party': ''},
          c: (_) {},
          tabs: const Text('All Tax STP'),
          actions: [Btn('PDF', icon: 'Download', onTap: () {})],
          search: const TextField(key: ValueKey('q')),
          onNew: () {},
          newLabel: 'New challan',
          oneRow: true,
        ),
      ),
    );
    final y = t.getCenter(find.byKey(const ValueKey('q'))).dy;
    for (final f in [find.text('All Tax STP'), find.text('PDF'), find.text('New challan')]) {
      expect((t.getCenter(f).dy - y).abs() < 4, isTrue);
    }
    debugDefaultTargetPlatformOverride = null;
  });
}
