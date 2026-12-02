// Round 72: Capital Details – Capital = Assets – Liabilities, with every figure behind it, the name shown next to the
// Capital value on the Dashboard card (the admin adds / edits it here), the other liabilities the admin types (a loan …)
// and how the financial year's profit goes into capital.
import 'package:flutter/material.dart';
import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';

class CapitalPage extends StatefulWidget {
  final PageArgs a;
  const CapitalPage(this.a, {super.key});
  @override
  State<CapitalPage> createState() => _CapitalPageState();
}

class _CapitalPageState extends State<CapitalPage> with Refetch {
  M? d;
  bool busy = false;
  int reload = 0;
  String get to => str(widget.a.nav?['to']);
  bool get admin => isAdmin(ctl.me);

  Future<void> _save(M body, String ok) async {
    setState(() => busy = true);
    try {
      final r = await Api.api('/reports/capital', method: 'PUT', body: body);
      if (r is Map) setState(() => d = Map<String, dynamic>.from(r));
      notify(ok, 'ok');
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not save');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _editName() async {
    final n = await askPrompt('The name shown next to the Capital value on the Dashboard (e.g. the owner\'s or the firm\'s name). Leave it empty to show no name.',
        title: str(d?['name']).isEmpty ? 'Add capital name' : 'Edit capital name', placeholder: 'Name', defaultValue: str(d?['name']));
    if (n == null) return;
    await _save({'name': n.trim()}, n.trim().isEmpty ? 'Name removed' : 'Name saved');
  }

  List<M> get _other => maps(d?['other']).map((o) => <String, dynamic>{'name': str(o['name']), 'amt': n0(o['amt'])}).toList();

  Future<void> _editOther([int? i]) async {
    final cur = i == null ? null : _other[i];
    final name = await askPrompt('What is this liability? (e.g. Loan from HDFC, Advance from a customer)', title: i == null ? 'Add other liability' : 'Edit other liability', placeholder: 'Name', defaultValue: str(cur?['name']));
    if (name == null || name.trim().isEmpty) return;
    final amt = await askPrompt('Amount of "${name.trim()}" (₹)', title: 'Amount', placeholder: '0', defaultValue: cur == null ? '' : numStr(n0(cur['amt'])));
    if (amt == null) return;
    final v = double.tryParse(amt.replaceAll(',', '').trim());
    if (v == null || v < 0) return notify('Enter a valid amount');
    final l = _other;
    final row = <String, dynamic>{'name': name.trim(), 'amt': v};
    if (i == null) {
      l.add(row);
    } else {
      l[i] = row;
    }
    await _save({'other': l}, 'Saved');
  }

  Future<void> _removeOther(int i) async {
    final l = _other;
    if (!await askConfirm('Remove "${l[i]['name']}" from the other liabilities?', title: 'Remove', okText: 'Remove')) return;
    l.removeAt(i);
    await _save({'other': l}, 'Removed');
  }

  @override
  Widget build(BuildContext context) {
    final key = jsonOf([to, reload]);
    want('cap', key, () async {
      try {
        final x = await Api.report('capital', {if (to.isNotEmpty) 'to': to});
        if (still('cap', key) && x is Map) setS(() => d = Map<String, dynamic>.from(x));
      } catch (e) {
        notify(e is ApiError ? e.message : 'Could not load the capital');
      }
    });
    final dd = d;
    if (dd == null) return const AppCard(title: 'Capital', ic: 'Scale', child: Loader());
    final cap = n0(dd['capital']), ta = n0(dd['totalAssets']), tl = n0(dd['totalLiabilities']);
    final y = asMap(dd['year']);
    final name = str(dd['name']);
    final asOn = fmtD(str(dd['asOn']));

    Widget head = AppCard(
      title: 'Capital',
      ic: 'Scale',
      action: admin ? Btn(name.isEmpty ? 'Add name' : 'Edit name', icon: 'Pencil', sm: true, onTap: busy ? null : _editName) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 10, runSpacing: 4, children: [
          Text(money(cap), style: ts(size: 28, w: FontWeight.w800, color: cap < -0.005 ? C.bad : C.tx)),
          if (name.isNotEmpty) Text(name, style: ts(size: 16, w: FontWeight.w600, color: C.mu)),
        ]),
        const SizedBox(height: 6),
        Text('Assets ${money(ta)} − Liabilities ${money(tl)} = Capital ${money(cap)} · as on $asOn', style: ts(size: 12.5, color: C.mu)),
      ]),
    );

    List<List<dynamic>> rowsOf(List<M> l, {bool liab = false}) => [
          for (final a in l) ...[
            [Text(str(a['label']), style: ts(w: FontWeight.w700)), Text(money(a['amt']), style: ts(w: FontWeight.w700)), ''],
            if (str(a['note']).isNotEmpty) [Text('   ${str(a['note'])}', style: ts(size: 12, color: C.mu)), '', ''],
            for (final (i, r) in maps(a['rows']).indexed)
              [
                Text('   • ${str(r['name'])}', style: ts(size: 12.5)),
                Text(money(r['amt']), style: ts(size: 12.5)),
                liab && str(a['key']) == 'other' && !truthy(r['auto']) && admin
                    ? Wrap(spacing: 4, children: [
                        Btn('', icon: 'Pencil', sm: true, tip: 'Edit', onTap: busy ? null : () => _editOther(i - 1)),
                        Btn.bad('', icon: 'Trash', sm: true, tip: 'Remove', onTap: busy ? null : () => _removeOther(i - 1)),
                      ])
                    : '',
              ],
          ],
        ];

    final assets = AppCard(
      title: 'Assets',
      ic: 'TrendingUp',
      child: Tbl(phoneTable: true, h: const ['Item', 'Amount', ''], rows: rowsOf(maps(dd['assets'])), foot: ['Total assets', money(ta), '']),
    );
    final liab = AppCard(
      title: 'Liabilities',
      ic: 'TrendingDown',
      action: admin ? Btn('Add other liability', icon: 'Plus', sm: true, onTap: busy ? null : () => _editOther()) : null,
      child: Tbl(phoneTable: true, h: const ['Item', 'Amount', ''], rows: rowsOf(maps(dd['liabilities']), liab: true), foot: ['Total liabilities', money(tl), '']),
    );
    final calc = AppCard(
      title: 'Calculation',
      ic: 'Percent',
      child: Tbl(phoneTable: true, h: const ['', 'Amount'], rows: [
        [Api.gstOnly ? 'Stock + Bank + Debtors' : 'Stock + STP + Bank + Debtors', money(ta)], // round 92
        ['Less: Bank OD + Other liabilities', '− ${money(tl)}'],
      ], foot: ['Capital = Assets − Liabilities', money(cap)]),
    );
    final prevP = n0(y['prevProfit']), yearP = n0(y['profit']);
    final fy = AppCard(
      title: 'Financial year ${str(y['fy'])}',
      ic: 'Calendar',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Tbl(phoneTable: true, h: const ['', 'Amount'], rows: [
          ['Capital at the start of this year (${fmtD(str(y['from']))})', money(y['opening'])],
          if (truthy(y['hasPrev']))
            [Text('   includes the ${prevP < 0 ? 'loss' : 'profit'} of FY ${str(y['prevFy'])}, carried to capital', style: ts(size: 12.5, color: C.mu)), Text(money(prevP), style: ts(size: 12.5, color: C.mu))],
          ['${yearP < 0 ? 'Loss' : 'Profit'} of this year (${fmtD(str(y['from']))} to $asOn)', money(yearP)],
        ], foot: ['Capital now', money(cap)]),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'When the financial year changes (1 April), the year\'s profit is added to capital and the new year\'s Profit & Loss starts from zero. '
            'The profit is worked out again from the books every time, so it is counted once only, even if an entry of the old year is made later.'
            '${truthy(y['closedAt']) ? ' FY ${str(y['prevFy'])} was closed on ${fmtD(istYmd(y['closedAt']))}.' : ''}',
            style: ts(size: 12, color: C.mu),
          ),
        ),
      ]),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      head,
      const SizedBox(height: 12),
      if (deskUi(context))
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: assets), const SizedBox(width: 12), Expanded(child: liab)])
      else ...[assets, const SizedBox(height: 12), liab],
      const SizedBox(height: 12),
      calc,
      const SizedBox(height: 12),
      fy,
    ]);
  }
}
