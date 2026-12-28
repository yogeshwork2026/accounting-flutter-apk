// Round 72: Capital Details – Capital = Assets – Liabilities, with every figure behind it, the name shown next to the
// Capital value on the Dashboard card (the admin adds / edits it here), the other liabilities the admin types (a loan …)
// and how the financial year's profit goes into capital.
// Round 169: Fixed assets – Create fixed asset (here, and in the Create menu). Each asset is booked like Tally's
// fixed asset brought in by the owner: Dr Fixed asset, Cr Capital, so from its purchase date it adds to the assets and
// Capital goes up by its cost; editing changes Capital by the difference and deleting takes it off again.
import 'package:flutter/material.dart';
import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';

/// round 169: the groups a fixed asset goes under (the server sends the same list)
const FA_GROUPS = ['Land & Building', 'Plant & Machinery', 'Furniture & Fixtures', 'Vehicles', 'Computers & Electronics', 'Office Equipment', 'Other'];

List<M> _faList(dynamic l) => maps(l)
    .map((a) => <String, dynamic>{'id': str(a['id']), 'name': str(a['name']), 'group': str(a['group']).isEmpty ? 'Other' : str(a['group']), 'date': str(a['date']), 'amt': n0(a['amt']), 'note': str(a['note'])})
    .toList();

/// round 169: Create / Edit fixed asset. [all] = every fixed asset saved (read from the server when not given); the
/// whole list is saved, so the other assets stay as they are. [saved] gets the Capital Details the server sends back.
Future<void> openFixedAssetForm({M? cur, List<M>? all, void Function(M d)? saved}) async {
  if (!isAdmin(ctl.me)) return notify('Only the admin can create fixed assets');
  var list = all;
  if (list == null) {
    try {
      final x = await Api.report('capital', {});
      list = _faList(x is Map ? x['fixed'] : null);
    } catch (e) {
      return notify(e is ApiError ? e.message : 'Could not load the fixed assets');
    }
  }
  final f = <String, String>{
    'name': str(cur?['name']),
    'group': str(cur?['group']).isEmpty ? 'Furniture & Fixtures' : str(cur?['group']),
    'date': str(cur?['date']).isEmpty ? (cur == null ? today() : '') : str(cur?['date']),
    'amt': cur == null ? '' : numStr(n0(cur['amt'])),
    'note': str(cur?['note']),
  };
  var busy = false;
  final l0 = list;
  await openModal((ctx) => StatefulBuilder(builder: (ctx, ss) {
        final v = double.tryParse(f['amt']!.replaceAll(',', '').trim());
        final eAmt = f['amt']!.trim().isEmpty ? null : (v == null || v <= 0 ? 'Enter an amount above 0' : null);
        Future<void> save() async {
          if (f['name']!.trim().isEmpty) return notify('Asset name is missing');
          if (v == null || v <= 0) return notify('Enter the cost of the asset');
          final row = <String, dynamic>{if (cur != null) 'id': str(cur['id']), 'name': f['name']!.trim(), 'group': f['group'], 'date': f['date']!.trim(), 'amt': v, 'note': f['note']!.trim()};
          final l = [...l0];
          final i = cur == null ? -1 : l.indexWhere((a) => str(a['id']) == str(cur['id']));
          if (i < 0) {
            l.add(row);
          } else {
            l[i] = row;
          }
          ss(() => busy = true);
          try {
            final r = await Api.api('/reports/capital', method: 'PUT', body: {'fixed': l});
            if (ctx.mounted) Navigator.of(ctx).pop();
            notify(cur == null ? 'Fixed asset ${row['name']} created · Capital + ${money(v)}' : 'Fixed asset ${row['name']} saved', 'ok');
            if (r is Map) saved?.call(Map<String, dynamic>.from(r));
          } catch (e) {
            notify(e is ApiError ? e.message : 'Could not save the fixed asset');
            if (ctx.mounted) ss(() => busy = false);
          }
        }

        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Grid(cols: 2, children: [
            Fld(key: const ValueKey('faName'), l: 'Asset name', req: true, autoFocus: true, v: f['name'], c: (x) => ss(() => f['name'] = x), ph: 'e.g. Office furniture, Tempo, Cutting machine', ml: 80),
            Fld(l: 'Group', req: true, ns: true, v: f['group'], c: (x) => ss(() => f['group'] = x), o: [for (final g in FA_GROUPS) [g, g]]),
            Fld(l: 'Purchase date', t: 'date', v: f['date'], c: (x) => ss(() => f['date'] = x), clearable: true, hint: 'Counted in the assets from this date'),
            Fld(key: const ValueKey('faAmt'), l: 'Amount (cost)', req: true, t: 'number', e: eAmt, v: f['amt'], c: (x) => ss(() => f['amt'] = x), ph: '0'),
          ]),
          Fld(l: 'Note', v: f['note'], c: (x) => ss(() => f['note'] = x), ph: 'Optional · bill no., supplier, details', ml: 200),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: C.bg, borderRadius: BorderRadius.circular(8), border: Border.all(color: C.bd)),
            child: Tbl(phoneTable: true, h: const ['Account', 'Debit', 'Credit'], rows: [
              ['${f['name']!.trim().isEmpty ? 'Fixed asset' : f['name']!.trim()} (${f['group']})', money(v ?? 0), ''],
              ['Capital', '', money(v ?? 0)],
            ]),
          ),
          const SizedBox(height: 4),
          Text(cur == null ? 'Capital goes up by ${money(v ?? 0)}: the asset is added to the assets on the Capital page.' : 'Capital changes by the difference from the saved amount (${money(cur['amt'])}).', style: ts(size: 12, color: C.mu)),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            Btn('Cancel', onTap: () => Navigator.of(ctx).pop()),
            const SizedBox(width: 8),
            Btn.primary(cur == null ? 'Create' : 'Save', icon: 'Check', onTap: busy ? null : save),
          ]),
        ]);
      }), title: cur == null ? 'Create fixed asset' : 'Edit fixed asset', maxWidth: 620);
}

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

  List<M> get _fixed => _faList(d?['fixed']);

  void _editFixed([M? cur]) => openFixedAssetForm(cur: cur, all: _fixed, saved: (x) => setS(() => d = x));

  Future<void> _removeFixed(M a) async {
    if (!await askConfirm('Delete the fixed asset "${a['name']}"? Capital goes down by ${money(a['amt'])}.', title: 'Delete fixed asset', okText: 'Delete')) return;
    await _save({'fixed': _fixed.where((x) => str(x['id']) != str(a['id'])).toList()}, 'Fixed asset deleted');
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
    // round 169: every fixed asset created (one bought after the As-on date is listed, but not counted yet)
    final fx = _fixed;
    final asOnYmd = str(dd['asOn']);
    Widget faName(M a) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(str(a['name']), style: ts(w: FontWeight.w600)),
          if (str(a['note']).isNotEmpty) Text(str(a['note']), style: ts(size: 12, color: C.mu)),
          if (str(a['date']).isNotEmpty && str(a['date']).compareTo(asOnYmd) > 0) Text('Counted from ${fmtD(str(a['date']))}', style: ts(size: 12, color: C.warn)),
        ]);
    Widget faActs(M a) => admin
        ? Wrap(spacing: 4, children: [
            Btn('', icon: 'Pencil', sm: true, tip: 'Edit', onTap: busy ? null : () => _editFixed(a)),
            Btn.bad('', icon: 'Trash', sm: true, tip: 'Delete', onTap: busy ? null : () => _removeFixed(a)),
          ])
        : const SizedBox.shrink();
    final fixedCard = AppCard(
      title: 'Fixed assets',
      ic: 'Building',
      action: admin ? Btn.primary(deskUi(context) ? 'Create fixed asset' : 'Create', icon: 'Plus', sm: true, tip: 'Create fixed asset', onTap: busy ? null : () => _editFixed()) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (deskUi(context) || fx.isEmpty)
          Tbl(
            phoneTable: true,
            h: const ['Asset', 'Group', 'Purchase date', 'Amount', ''],
            empty: 'No fixed assets yet. Create one (furniture, machinery, vehicle, computer …) and it is added to the assets and to Capital.',
            rows: [
              for (final a in fx) [faName(a), str(a['group']), str(a['date']).isEmpty ? '–' : fmtD(str(a['date'])), money(a['amt']), faActs(a)],
            ],
            foot: fx.isEmpty ? null : ['Fixed assets as on $asOn', '', '', money(dd['fixedTotal']), ''],
          )
        else ...[
          // phone: one line per asset – name, group and date under it, the amount and the buttons on the right
          for (final a in fx)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 8),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.bd))),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    faName(a),
                    Text('${str(a['group'])}${str(a['date']).isEmpty ? '' : ' · ${fmtD(str(a['date']))}'}', style: ts(size: 12, color: C.mu)),
                  ]),
                ),
                const SizedBox(width: 8),
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(money(a['amt']), style: ts(w: FontWeight.w700)),
                  if (admin) Padding(padding: const EdgeInsets.only(top: 4), child: faActs(a)),
                ]),
              ]),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              Expanded(child: Text('Fixed assets as on $asOn', style: ts(w: FontWeight.w700))),
              Text(money(dd['fixedTotal']), style: ts(w: FontWeight.w800)),
            ]),
          ),
        ],
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('Each fixed asset is booked as Dr Fixed asset, Cr Capital: from its purchase date it is in the assets, so Capital goes up by its cost. '
              'Editing the amount changes Capital by the difference; deleting it takes it off again.', style: ts(size: 12, color: C.mu)),
        ),
      ]),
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
        [
          '${n0(dd['fixedTotal']) > 0.005 ? 'Fixed assets + ' : ''}${Api.gstOnly ? 'Stock + Bank + Debtors' : 'Stock + STP + Bank + Debtors'}', // round 92, round 169
          money(ta)
        ],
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
      fixedCard,
      const SizedBox(height: 12),
      calc,
      const SizedBox(height: 12),
      fy,
    ]);
  }
}
