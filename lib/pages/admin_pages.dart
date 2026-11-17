// Port of pages.jsx: Reports (P&L, Sales & GST, Expenses, Balance Sheet, Trial Balance, Debtors & Creditors from /api/reports/financials),
// Users & roles (add, reset password, delete, manager permissions, godown role permissions) and Vouchers (journal entry + day book).
import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../app/ctl.dart';
import 'common.dart';
import 'details.dart' show openTxn;
import 'statement.dart' show downloadTablePdf;

String _err(Object e, String d) => e is ApiError ? e.message : d;

// ───────────────────────── Reports ─────────────────────────
class ReportsPage extends StatefulWidget {
  final PageArgs a;
  const ReportsPage(this.a, {super.key});
  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> with Refetch {
  M get db => store.db!;
  M? get nav => widget.a.nav;
  bool get admin => ctl.me?['role'] == 'admin';
  late M fl = nav?['back'] != null ? {'from': str(nav?['from']), 'to': str(nav?['to']), 'party': str(nav?['party'])} : {'from': range('fy')[0], 'to': range('fy')[1]};
  late String tab = str(nav?['tab']).ifEmpty(admin ? 'pl' : 'sales');
  M? R;

  @override
  Widget build(BuildContext context) {
    final from = str(fl['from']), to = str(fl['to']);
    final key = jsonOf([from, to]);
    want('fin', key, () async {
      final x = await Api.report('financials', {'from': from, 'to': to});
      if (still('fin', key) && x is Map) setS(() => R = Map<String, dynamic>.from(x));
    });
    final tabs = [
      ['pl', 'Profit & Loss'],
      ['sales', 'Sales & GST'],
      ['exp', 'Expenses'],
      ['bs', 'Balance Sheet'],
      ['tb', 'Trial Balance'],
      ['dc', 'Debtors & Creditors']
    ].where((t) => t[0] != 'pl' || admin).toList();
    if (!tabs.any((t) => t[0] == tab)) tab = tabs.first[0];
    if (R == null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FilterBar(v: fl, c: (v) => setState(() => fl = v)),
        const AppCard(title: 'Reports', child: Loader()),
      ]);
    }
    final r = R!;
    final co = str(firstSettings(db)?['name']).ifEmpty('Plywood Accounts'), asOn = 'Position as on ${to.ifEmpty('today')}';
    final P = asMap(r['pnl']), F = asMap(r['fin']), S = asMap(r['sales']);
    String m(dynamic v) => money(v);
    List<String> col(String k, [String Function(dynamic)? fn]) {
      final f = fn ?? m;
      final g = asMap(S['GST'])[k], c = asMap(S['CASH'])[k];
      return [f(g), f(c), f(n0(g) + n0(c))];
    }

    double got(String b, String md) => n0(asMap(asMap(r['collections'])[b])[md == 'Cash' ? 'cash' : 'bank']);
    final by = asList(r['expByCat']).map(asList).toList(), tot = sum(by, (x) => n0(x.length > 1 ? x[1] : 0));
    final cash = n0(r['cash']), bank = n0(r['bank']), cap = n0(r['cap']), gstPay = n0(r['gstPay']), D = n0(r['D']), Cc = n0(r['C']);
    final tb = maps(r['tb']);
    final profit = n0(P['profit']);
    // each section: title, header, rows, foot, note
    final SEC = <String, List<M>>{
      'pl': [
        {
          't': 'Profit & Loss account',
          'h': ['Particulars', 'Amount'],
          'rows': [
            ['Sales – GST invoices (excl. tax)', m(P['salesGst'])],
            ['Sales – Cash bills', m(P['salesCash'])],
            ['Total sales', m(P['sales'])],
            ['Add: Closing stock (avg cost)', m(P['closing'])],
            ['Less: Opening stock', m(P['opening'])],
            ['Less: Purchases (without GST)', m(P['purchase'])],
            ['Less: Direct expenses', m(P['expD'])],
            ['Add: Direct incomes', m(P['incD'])],
            ['Gross profit', m(P['gross'])],
            ['Less: Indirect expenses', m(P['expI'])],
            ['Add: Indirect incomes', m(P['incI'])],
          ],
          'foot': [profit >= 0 ? 'Net profit' : 'Net loss', m(profit.abs())],
          'note': 'GST collected on invoices is a liability, not income, so it is excluded here.'
        }
      ],
      'sales': [
        {
          't': 'GST invoices vs Cash bills',
          'h': ['', 'GST invoices', 'Cash bills', 'Total'],
          'rows': [
            ['Number of bills', ...col('count', (x) => '${n0(x).toInt()}')],
            ['Taxable / bill value', ...col('taxable')],
            ['GST charged', ...col('tax')],
            ['Billed total', ...col('billed')],
            ['Received (against these bills)', ...col('paid')],
            ['Outstanding', ...col('due')],
            if (admin) ['Gross profit (at avg cost)', ...col('gross')],
          ]
        },
        {
          't': 'Collections by bill type',
          'h': ['Received against', 'In cash', 'In bank', 'Total'],
          'rows': [
            for (final b in ['GST', 'CASH']) ['${BILLS[b]}s', m(got(b, 'Cash')), m(got(b, 'Bank')), m(got(b, 'Cash') + got(b, 'Bank'))]
          ],
          'foot': ['Total', m(got('GST', 'Cash') + got('CASH', 'Cash')), m(got('GST', 'Bank') + got('CASH', 'Bank')), m(sum(['GST', 'CASH'], (b) => got(b, 'Cash') + got(b, 'Bank')))]
        },
        {
          't': 'GST liability (output tax)',
          'h': ['Tax', 'Collected'],
          'rows': [for (final x in maps(r['outputTax'])) [str(x['name']), m(x['amt'])]],
          'foot': ['Total payable', m(r['outputTaxTotal'])],
          'note': 'Output tax only. See the GST page for input tax credit and net GST payable.'
        }
      ],
      'exp': [
        {
          't': 'Expenses by category',
          'h': ['Category', 'Entries', 'Amount', 'Share'],
          'rows': [for (final x in by) [str(x[0]), '${x.length > 2 ? n0(x[2]).toInt() : ''}', m(x.length > 1 ? x[1] : 0), '${(tot > 0 ? n0(x[1]) / tot * 100 : 0).toStringAsFixed(1)}%']],
          'foot': ['Total', '${sum(by, (x) => n0(x.length > 2 ? x[2] : 0)).toInt()}', m(tot), tot != 0 ? '100%' : '–']
        }
      ],
      'bs': [
        {
          't': 'Assets',
          'h': ['Item', 'Amount'],
          'rows': [
            ['Cash in hand', m(cash)],
            ['Bank account', m(bank)],
            ['Stock', m(F['stock'])],
            ['Sundry debtors', m(D)]
          ],
          'foot': ['Total assets', m(cash + bank + n0(F['stock']) + D)],
          'note': asOn
        },
        {
          't': 'Liabilities',
          'h': ['Item', 'Amount'],
          'rows': [
            ['Capital', m(cap)],
            ['Sundry creditors', m(Cc)],
            ['GST payable', m(gstPay)],
            ['Profit (retained)', m(F['profit'])]
          ],
          'foot': ['Total liabilities', m(cap + Cc + gstPay + n0(F['profit']))]
        }
      ],
      'tb': [
        {
          't': 'Trial balance',
          'h': ['Account', 'Debit', 'Credit'],
          'rows': [for (final x in tb) [str(x['account']), n0(x['debit']) != 0 ? m(x['debit']) : '', n0(x['credit']) != 0 ? m(x['credit']) : '']],
          'foot': ['Total', m(sum(tb, (x) => n0(x['debit']))), m(sum(tb, (x) => n0(x['credit'])))],
          'note': asOn
        }
      ],
      'dc': [
        {
          't': 'Debtors & creditors',
          'h': ['Party', 'Type', 'Amount'],
          'rows': [
            for (final x in maps(r['debtors'])) [str(x['name']), 'Debtor', m(x['amt'])],
            for (final x in maps(r['creditors'])) [str(x['name']), 'Creditor', m(x['amt'])],
          ],
          'note': asOn
        }
      ],
    };
    final name = tabs.firstWhere((t) => t[0] == tab)[1];
    final period = from.isNotEmpty || to.isNotEmpty ? '${from.ifEmpty('beginning')} to ${to.ifEmpty('today')}' : 'All dates';
    final secs = SEC[tab]!;
    void exp() => csv('${name.toLowerCase().replaceAll(RegExp(r'\W+'), '-')}-${from.ifEmpty('all')}-${to.ifEmpty('all')}', ['$co - $name', 'Period: $period'], [
          for (final x in secs) ...[
            [],
            [x['t']],
            x['h'],
            ...asList(x['rows']),
            if (x['foot'] != null) x['foot']
          ]
        ]);
    void pdf() {
      // one table per section: the PDF stacks them with the section title as a row
      final head = asList(secs.first['h']).map(str).toList();
      final rows = <List<String>>[];
      for (final x in secs) {
        if (secs.length > 1) rows.add([str(x['t']).toUpperCase(), ...List.filled(head.length - 1, '')]);
        if (x != secs.first && asList(x['h']).length == head.length) rows.add(asList(x['h']).map(str).toList());
        for (final row in asList(x['rows'])) {
          final l = asList(row).map(str).toList();
          rows.add([...l, ...List.filled((head.length - l.length).clamp(0, 9), '')].take(head.length).toList());
        }
        if (x['foot'] != null) {
          final l = asList(x['foot']).map(str).toList();
          rows.add([...l, ...List.filled((head.length - l.length).clamp(0, 9), '')].take(head.length).toList());
        }
      }
      downloadTablePdf('${name.toLowerCase().replaceAll(RegExp(r'\W+'), '-')}-$period', [co, name, 'Period: $period'], head, rows, right: {for (var i = 1; i < head.length; i++) i});
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FilterBar(v: fl, c: (v) => setState(() => fl = v), children: [
        Btn('Export PDF', icon: 'Download', onTap: exp),
        Btn.primary('Print', icon: 'Printer', onTap: pdf),
      ]),
      SingleChildScrollView(scrollDirection: Axis.horizontal, child: TabsBar(v: tab, c: (v) => setState(() => tab = v), o: tabs)),
      const SizedBox(height: 10),
      Text('$co · $name · Period: $period', style: ts(size: 12, color: C.mu)),
      for (final x in secs)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: AppCard(
            title: str(x['t']),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Tbl(h: asList(x['h']), rows: asList(x['rows']).map(asList).toList(), foot: x['foot'] == null ? null : asList(x['foot']), empty: 'Nothing in this period'),
              if (x['note'] != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(str(x['note']), style: ts(size: Z.fsXs, color: C.mu))),
            ]),
          ),
        ),
    ]);
  }
}

// ───────────────────────── Users ─────────────────────────
const _HIDDEN_PAGES = ['Users', 'Settings', 'Activity Log', 'Reports'];
const _PAGE_LABELS = {'Customer Payments': 'Receipt', 'Supplier Payments': 'Payment', 'Suppliers': 'Creditors'};
const _PAGE_ORDER = [
  'Dashboard', 'Day Book', 'Categories', 'Suppliers', 'Purchases', 'Customer Payments', 'Supplier Payments', 'Opening Balance', 'Expenses', 'Incomes', 'Transfer', //
  'General Entry', 'Vouchers', 'Ledger', 'Receivables', 'Challan Report', 'GST Summary', 'Sales Register'
];

Widget _checks(List<List<String>> opts, List<String> on, void Function(String k, bool v) set) => Wrap(spacing: 8, runSpacing: 8, children: [
      for (final o in opts)
        FilterChip(
          label: Text(o[1], style: ts(size: 13)),
          selected: on.contains(o[0]),
          onSelected: (v) => set(o[0], v),
          showCheckmark: true,
          selectedColor: C.acSoft,
          checkmarkColor: C.acTx,
          side: BorderSide(color: on.contains(o[0]) ? C.ac : C.bd),
          backgroundColor: C.card,
        ),
    ]);

class UsersPage extends StatefulWidget {
  final PageArgs a;
  const UsersPage(this.a, {super.key});
  @override
  State<UsersPage> createState() => _UsersPageState();
}

/// development only (round 28): open Permissions of a user for screenshots
void Function(String username)? devPerms;

class _UsersPageState extends State<UsersPage> with Refetch {
  M get db => store.db!;
  late List<M> users = maps(db['users']);
  int reload = 0;

  List<String> get extraPages {
    final mgr = pagesOf({'role': 'manager'}, db);
    final l = pagesOf({'role': 'admin'}, db).where((t) => !_HIDDEN_PAGES.contains(t) && !mgr.contains(t)).toList();
    int o(String t) => _PAGE_ORDER.contains(t) ? _PAGE_ORDER.indexOf(t) : 99;
    l.sort((a, b) => o(a).compareTo(o(b)));
    return l;
  }

  void addUser() {
    final f = <String, String>{'name': '', 'username': '', 'email': '', 'role': 'manager', 'pw': '', 'gd': ''};
    openModal((ctx) => StatefulBuilder(builder: (ctx, ss) {
          final e = <String, String>{};
          final un = f['username']!;
          if (un.isNotEmpty && !RegExp(r'^[a-z0-9_]{3,20}$', caseSensitive: false).hasMatch(un)) {
            e['username'] = RegExp(r'[^a-z0-9_]', caseSensitive: false).hasMatch(un) ? 'Use only letters, numbers or _' : 'Username must be 3-20 characters';
          } else if (un.isNotEmpty && users.any((u) => str(u['username']).toLowerCase() == un.toLowerCase())) {
            e['username'] = 'This username is already taken';
          }
          final em = vEmail(f['email']);
          if (em.isNotEmpty) {
            e['email'] = em;
          } else if (f['email']!.isNotEmpty && users.any((u) => str(u['email']).toLowerCase() == f['email']!.trim().toLowerCase())) {
            e['email'] = 'This email is already used';
          }
          if (f['pw']!.isNotEmpty && f['pw']!.length < 6) e['pw'] = 'At least 6 characters (${f['pw']!.length}/6)';
          Future<void> save() async {
            if (f['name']!.trim().isEmpty) return notify('Name is missing');
            if (un.isEmpty) return notify('Username is missing');
            if (!RegExp(r'^[a-z0-9_]{3,20}$', caseSensitive: false).hasMatch(un)) return notify('Username must be 3-20 letters, numbers or _');
            if (f['pw']!.isEmpty) return notify('Password is missing');
            if (e['email'] != null) return notify(e['email']!);
            if (f['pw']!.length < 6) return notify('Password must be at least 6 characters');
            if (users.any((u) => u['username'] == un)) return notify('Username exists');
            try {
              final u = await Api.users.create({'name': f['name']!.trim(), 'username': un, 'email': f['email']!.trim(), 'role': f['role'], 'password': f['pw'], 'perms': f['role'] == 'manager' ? [MOD_OWN] : [], 'extra': f['role'] == 'manager' ? [for (final m in MODULES) if (!TABS['manager']!.contains(m[2])) m[2]] : [], if (f['gd']!.isNotEmpty) 'defaultGodown': f['gd']});
              store.up((d) => (d['users'] as List).add(u));
              if (ctx.mounted) Navigator.of(ctx).pop();
              setState(() => reload++);
              notify('Saved user ${f['name']!.trim()}');
            } catch (er) {
              notify(_err(er, 'Could not save user'));
            }
          }

          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Grid(cols: 2, children: [
              Fld(l: 'Full name', req: true, v: f['name'], c: (v) => ss(() => f['name'] = v), ph: 'e.g. Ramesh Patel'),
              Fld(l: 'Username', req: true, e: e['username'], okm: un.isNotEmpty && e['username'] == null ? 'Username available' : null, v: un, c: (v) => ss(() => f['username'] = v.trim()), ml: 20, ph: '3-20 letters, numbers or _', noCaps: true),
              Fld(l: 'Email', e: e['email'], v: f['email'], c: (v) => ss(() => f['email'] = v.trim()), ph: 'Optional · can also be used to sign in', noCaps: true),
              Fld(l: 'Role', req: true, ns: true, v: f['role'], c: (v) => ss(() => f['role'] = v), o: ROLES.entries.map((x) => [x.key, x.value]).toList()),
              Fld(l: 'Default godown', ns: true, v: f['gd'], c: (v) => ss(() => f['gd'] = v), o: _gdOpts, hint: 'Picked first on this user\'s challan lines'),
            ]),
            Fld(l: 'Password', req: true, t: 'password', e: e['pw'], okm: f['pw']!.isNotEmpty && e['pw'] == null ? 'Strong enough' : null, v: f['pw'], c: (v) => ss(() => f['pw'] = v), ph: 'At least 6 characters'),
            const SizedBox(height: 12),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              Btn('Cancel', onTap: () => Navigator.of(ctx).pop()),
              const SizedBox(width: 8),
              Btn.primary('Save user', icon: 'UserPlus', onTap: save),
            ]),
          ]);
        }), title: 'Add user');
  }

  /// round 10: each Godown Manager / Godown Worker gets their own permissions from the Users list (the role-wide
  /// "Godown roles" button is gone). A person who was never set keeps the role's permissions until saved here.
  void godownPerms(M u) {
    final role = str(u['role']);
    final cur = userGodownRights(db, u);
    final create = [...cur['create']!], view = [...cur['view']!];
    openModal((ctx) => StatefulBuilder(
        builder: (ctx, ss) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Text('What ${u['name']} (${ROLES[role] ?? role}) may add and see. Godown users can never edit or delete an existing entry, and everything they add that needs approval (challans, purchases) waits for the admin.',
                  style: ts(size: Z.fsXs, color: C.mu)),
              if (!hasOwnGodownRights(u)) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Now using the ${ROLES[role] ?? role} defaults. Saving makes these this person\'s own permissions.', style: ts(size: Z.fsXs, color: C.warn))),
              const SizedBox(height: 10),
              Row(children: [
                const Expanded(child: Sec('Can create')),
                LinkBtn('Reset to default', onTap: () => ss(() {
                      final d = asMap(GD_DEFAULTS[role]);
                      create..clear()..addAll(asList(d['create']).map(str));
                      view..clear()..addAll(asList(d['view']).map(str));
                    })),
              ]),
              _checks(GD_CREATE, create, (k, v) => ss(() {
                    create.remove(k);
                    if (v) create.add(k);
                  })),
              const Sec('Can view'),
              _checks(GD_VIEW, view, (k, v) => ss(() {
                    view.remove(k);
                    if (v) view.add(k);
                  })),
              const SizedBox(height: 16),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                Btn('Cancel', onTap: () => Navigator.of(ctx).pop()),
                const SizedBox(width: 8),
                Btn.primary('Save permissions', icon: 'Save', onTap: () async {
                  final extra = [GD_OWN, ...create.map((k) => 'c:$k'), ...view.map((k) => 'v:$k')];
                  try {
                    await Api.users.update(str(u['id']), {'extra': extra});
                    setState(() => u['extra'] = extra);
                    store.up((d) {
                      final x = maps(d['users']).where((y) => y['id'] == u['id']).firstOrNull;
                      if (x != null) x['extra'] = extra;
                    });
                    notify('Saved permissions for ${u['name']}', 'ok');
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    setState(() => reload++);
                  } catch (e) {
                    notify(_err(e, 'Could not save permissions'));
                  }
                }),
              ]),
            ])), title: 'Permissions · ${u['name']}', wide: true);
  }

  void devOpenPerms(String un) {
    final u = users.where((x) => x['username'] == un).firstOrNull;
    if (u != null) perms(u);
  }

  void perms(M u) {
    final extra = asList(u['extra']).map(str).toList(), all = asList(u['perms']).map(str).toList();
    final own = all.contains(MOD_OWN);
    // round 41: the View / Edit / Delete table. pm keeps the other actions (approve, stock, parties) as before.
    final pm = all.where((k) => k != MOD_OWN && !RegExp(r'^[ed]:').hasMatch(k)).toList();
    final always = TABS['manager']!;
    final modPages = MODULES.map((m) => m[2]).toSet();
    final ep = extraPages.where((t) => !modPages.contains(t)).toList();
    final view = <String>{for (final m in MODULES) if (always.contains(m[2]) || extra.contains(m[2])) m[0]};
    // a manager saved before round 41: having the page meant edit and delete too, so the table shows that
    final edit = <String>{for (final m in MODULES) if (own ? all.contains('e:${m[0]}') : view.contains(m[0]) && m[0] != 'sales' || m[0] == 'sales' && all.contains('approve')) m[0]};
    final del = <String>{for (final m in MODULES) if (own ? all.contains('d:${m[0]}') : view.contains(m[0]) && m[0] != 'sales' || m[0] == 'sales' && all.contains('approve')) m[0]};
    openModal((ctx) => StatefulBuilder(
        builder: (ctx, ss) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Text('A manager always has Challans, Sales (view), Quotations, Products & Stocks (view), Customers and Debtors & Creditors. Tick what else this manager may do.', style: ts(size: Z.fsXs, color: C.mu)),
              if (!own) Padding(padding: const EdgeInsets.only(top: 6), child: Text('This shows what ${u['name']} can do now. Saving switches to these View / Edit / Delete ticks.', style: ts(size: Z.fsXs, color: C.warn))),
              const SizedBox(height: 10),
              Row(children: [
                const Expanded(child: Sec('Modules')),
                LinkBtn('Select all', onTap: () => ss(() {
                      for (final m in MODULES) {
                        view.add(m[0]);
                        edit.add(m[0]);
                        del.add(m[0]);
                      }
                    })),
                Text(' · ', style: ts(color: C.mu)),
                LinkBtn('View only', onTap: () => ss(() {
                      view.addAll(MODULES.map((m) => m[0]));
                      edit.clear();
                      del.clear();
                    })),
              ]),
              PermTable(
                rows: [for (final m in MODULES) [m[0], m[1]]],
                view: view,
                edit: edit,
                del: del,
                locked: {for (final m in MODULES) if (always.contains(m[2])) m[0]},
                onChange: (k, col, v) => ss(() {
                  final set = col == 'view' ? view : col == 'edit' ? edit : del;
                  v ? set.add(k) : set.remove(k);
                  if (v && col != 'view') view.add(k); // edit / delete needs view
                  if (!v && col == 'view') {
                    edit.remove(k);
                    del.remove(k);
                  }
                }),
              ),
              if (ep.isNotEmpty) ...[
                const SizedBox(height: 12),
                Row(children: [
                  const Expanded(child: Sec('Other pages')),
                  LinkBtn('Select all', onTap: () => ss(() => extra.addAll(ep.where((t) => !extra.contains(t))))),
                  Text(' · ', style: ts(color: C.mu)),
                  LinkBtn('Clear', onTap: () => ss(() => extra.removeWhere(ep.contains))),
                ]),
                _checks(ep.map((t) => [t, _PAGE_LABELS[t] ?? t]).toList(), extra, (k, v) => ss(() => v ? extra.add(k) : extra.remove(k))),
              ],
              const SizedBox(height: 12),
              Row(children: [
                const Expanded(child: Sec('Extra actions')),
                LinkBtn('Select all', onTap: () => ss(() => pm
                  ..clear()
                  ..addAll(PERMS.map((p) => p[0]).where((k) => k != 'stock_add')))),
                Text(' · ', style: ts(color: C.mu)),
                LinkBtn('Clear', onTap: () => ss(pm.clear)),
              ]),
              for (final p in PERMS)
                CheckTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: pm.contains(p[0]),
                  // round 28: the two Products & Stock levels go one at a time (full, or add / view / adjust only)
                  onChanged: (v) => ss(() {
                    if (v == true) {
                      pm.add(p[0]);
                      if (p[0] == 'stock') pm.remove('stock_add');
                      if (p[0] == 'stock_add') pm.remove('stock');
                    } else {
                      pm.remove(p[0]);
                    }
                  }),
                  title: Text(p[1], style: ts()),
                ),
              const SizedBox(height: 14),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                Btn('Cancel', onTap: () => Navigator.of(ctx).pop()),
                const SizedBox(width: 8),
                Btn.primary('Save permissions', icon: 'Save', onTap: () async {
                  final ex = [
                    ...extra.where((t) => !modPages.contains(t)),
                    for (final m in MODULES)
                      if (view.contains(m[0]) && !always.contains(m[2])) m[2],
                  ];
                  final p = [...pm, MOD_OWN, for (final k in edit) 'e:$k', for (final k in del) 'd:$k'];
                  extra
                    ..clear()
                    ..addAll(ex);
                  pm
                    ..clear()
                    ..addAll(p);
                  try {
                    await Api.users.update(str(u['id']), {'perms': pm, 'extra': extra});
                    store.up((d) {
                      final x = maps(d['users']).where((y) => y['id'] == u['id']).firstOrNull;
                      if (x != null) {
                        x['extra'] = extra;
                        x['perms'] = pm;
                      }
                    });
                    notify('Saved permissions for ${u['name']}');
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    setState(() => reload++);
                  } catch (e) {
                    notify(_err(e, 'Could not save permissions'));
                  }
                }),
              ]),
            ])), title: 'Permissions · ${u['name']}', wide: true);
  }

  List<List<String>> get _gdOpts => [
        ['', 'Not set (first godown)'],
        ...godowns(db).map((g) => [str(g['id']), str(g['name'])])
      ];

  /// round 3: the admin picks each user's default godown (the user can change their own from the account menu)
  Future<void> setGd(M u, String v) async {
    try {
      await Api.users.update(str(u['id']), {'defaultGodown': v});
      setState(() => u['defaultGodown'] = v);
      store.up((d) {
        final x = maps(d['users']).where((y) => y['id'] == u['id']).firstOrNull;
        if (x != null) x['defaultGodown'] = v;
      });
      if (u['id'] == ctl.me?['id']) ctl.refreshMe(force: true);
      notify('Saved default godown for ${u['name']}');
    } catch (e) {
      notify(_err(e, 'Could not save default godown'));
    }
  }

  Future<void> resetPw(M u) async {
    final p = await askPrompt('New password for ${u['username']} (min 6 characters)', title: 'Reset Password', placeholder: 'Enter new password');
    if (p == null) return;
    if (p.length < 6) return notify('Password must be at least 6 characters');
    try {
      await Api.users.update(str(u['id']), {'password': p});
      notify('Saved new password for ${u['username']}');
    } catch (e) {
      notify(_err(e, 'Could not reset password'));
    }
  }

  Future<void> del(M u) async {
    if (u['username'] == 'admin') return notify('Cannot delete main admin');
    if (!await askConfirm('Delete user ${u['name']}?')) return;
    try {
      await Api.users.remove(str(u['id']));
      store.up((d) => d['users'] = maps(d['users']).where((x) => x['id'] != u['id']).toList());
      setState(() => reload++);
      notify('Deleted user ${u['name']}');
    } catch (e) {
      notify(_err(e, 'Could not delete user'));
    }
  }

  @override
  Widget build(BuildContext context) {
    want('users', '$reload', () async {
      final u = await Api.users.list();
      if (u is List) setS(() => users = maps(u));
    });
    devPerms = devOpenPerms;
    return AppCard(
      title: 'Users & roles (${users.length})',
      ic: 'Users',
      action: Wrap(spacing: 8, runSpacing: 6, children: [
        Btn.primary('Add user', icon: 'UserPlus', onTap: addUser),
      ]),
      child: Tbl(
        h: const ['Name', 'Username', 'Email', 'Role', 'Default godown', ''],
        rows: [
          for (final u in users)
            [
              Who(str(u['name'])),
              '@${u['username']}',
              str(u['email']).ifEmpty('–'),
              toneTag(ROLES[u['role']] ?? str(u['role']), 'vio', icon: 'KeyRound'),
              Select(ns: true, width: 190, v: str(u['defaultGodown']), c: (v) => setGd(u, v), o: _gdOpts),
              Wrap(spacing: 6, runSpacing: 6, children: [
                if (u['role'] == 'manager') Btn('Permissions', icon: 'Sliders', sm: true, onTap: () => perms(u)),
                if (isGodown(u)) Btn('Permissions', icon: 'Sliders', sm: true, onTap: () => godownPerms(u)),
                Btn('Reset password', icon: 'KeyRound', sm: true, onTap: () => resetPw(u)),
                Btn.bad('Delete', icon: 'Trash', sm: true, onTap: () => del(u)),
              ]),
            ]
        ],
      ),
    );
  }
}

// ───────────────────────── Vouchers (journal entry + day book) ─────────────────────────
const _BILL_FILTER = [
  ['ALL', 'All'],
  ['GST', 'GST'],
  ['CASH', 'Cash']
];

class VouchersPage extends StatefulWidget {
  final PageArgs a;
  const VouchersPage(this.a, {super.key});
  @override
  State<VouchersPage> createState() => _VouchersPageState();
}

class _VouchersPageState extends State<VouchersPage> with Refetch {
  M get db => store.db!;
  M f = {'dr': '', 'cr': '', 'amt': '', 'nar': ''};
  String from = '', to = '', bf = 'ALL', _fk = '';
  int page = 1, reload = 0;
  bool busy = true /* skeleton until the first load */;
  M data = {'rows': [], 'total': 0, 'page': 1, 'pages': 1};

  @override
  Widget build(BuildContext context) {
    final A = [...accounts(db), ...maps(db['parties']).map((p) => 'P:${p['id']}')].map((a) => [a, acc(db, a)]).toList();
    final fk = jsonOf([from, to, bf]);
    if (fk != _fk) {
      _fk = fk;
      page = 1;
    }
    page = keepPage(page);
    final key = jsonOf([fk, page, reload]);
    want('v', key, () async {
      setS(() => busy = true);
      try {
        final d = await Api.vouchers.list({'page': page, 'pageSize': 10, 'bill': bf == 'ALL' ? '' : bf, 'from': from, 'to': to});
        if (still('v', key)) setS(() => data = more(data, listOf(d)));
      } finally {
        if (still('v', key)) setS(() => busy = false);
      }
    });
    void post() {
      if (str(f['dr']).isEmpty) return notify('Select debit account');
      if (str(f['cr']).isEmpty) return notify('Select credit account');
      if (f['dr'] == f['cr']) return notify('Debit and credit accounts cannot be the same');
      if (!(n0(f['amt']) > 0)) return notify('Enter a valid amount');
      final v = V('Journal', f['dr'], f['cr'], n0(f['amt']), str(f['nar']));
      store.up((d) => (d['vouchers'] as List).add(v)).then((_) => setState(() => reload++));
      setState(() => f = {'dr': '', 'cr': '', 'amt': '', 'nar': ''});
      notify('Saved entry');
    }

    final rows = maps(data['rows']);
    final pg = n0(data['page']).toInt().clamp(1, 1 << 30);
    final phone = isPhone(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppCard(
        title: 'Journal / generate entry',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Grid(cols: 4, children: [
            Fld(l: 'Debit account', req: true, v: f['dr'], c: (v) => setState(() => f['dr'] = v), o: A),
            Fld(l: 'Credit account', req: true, v: f['cr'], c: (v) => setState(() => f['cr'] = v), o: A),
            Fld(l: 'Amount', t: 'number', req: true, v: f['amt'], c: (v) => setState(() => f['amt'] = v)),
            Fld(l: 'Narration', v: f['nar'], c: (v) => setState(() => f['nar'] = v)),
          ]),
          Align(alignment: Alignment.centerLeft, child: Btn.primary('Post entry', icon: 'Send', onTap: post)),
        ]),
      ),
      const SizedBox(height: 14),
      AppCard(
        title: 'Day book',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [
            SizedBox(width: phone ? 150 : 170, child: Fld(l: 'From', t: 'date', v: from, c: (v) => setState(() => from = v))),
            SizedBox(width: phone ? 150 : 170, child: Fld(l: 'To', t: 'date', v: to, c: (v) => setState(() => to = v))),
            Padding(padding: const EdgeInsets.only(bottom: 12), child: Seg(v: bf, c: (v) => setState(() => bf = v), o: _BILL_FILTER)),
          ]),
          Tbl(
            loading: busy,
            empty: 'No entries',
            // round 38: tap an entry to open its details
            onRow: (i) => openTxn(rows[i]),
            h: const ['S No', 'Date', 'Type', 'Bill', 'Debit', 'Credit', 'Amount', 'Narration'],
            rows: [
              for (var i = 0; i < rows.length; i++)
                [
                  sno(i, pg, 10),
                  str(rows[i]['date']),
                  str(rows[i]['type']),
                  truthy(rows[i]['bill']) ? billTag(str(rows[i]['bill'])) : '',
                  acc(db, rows[i]['dr']),
                  acc(db, rows[i]['cr']),
                  money(rows[i]['amt']),
                  cut('${str(rows[i]['nar'])} ${str(rows[i]['ref'])}'.trim(), 260),
                ]
            ],
          ),
          Pager(page: pg, pages: n0(data['pages']).toInt(), total: n0(data['total']).toInt(), onPage: (p) => setState(() => page = p), noLen: true),
        ]),
      ),
    ]);
  }
}

/// round 41: Module | View | Edit | Delete, a checkbox in each cell
class PermTable extends StatelessWidget {
  final List<List<String>> rows;
  final Set<String> view, edit, del, locked;
  final void Function(String key, String col, bool v) onChange;
  const PermTable({super.key, required this.rows, required this.view, required this.edit, required this.del, this.locked = const {}, required this.onChange});
  @override
  Widget build(BuildContext context) {
    Widget head(String t, {bool left = false}) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          child: Text(t, textAlign: left ? TextAlign.left : TextAlign.center, style: ts(size: 13, w: FontWeight.w700, color: C.tx2)),
        );
    Widget box(String k, String col, Set<String> set) {
      final lock = col == 'view' && locked.contains(k);
      return Center(
        child: Tooltip(
          message: lock ? 'A manager always sees this page' : '',
          child: Checkbox(
            value: lock || set.contains(k),
            onChanged: lock ? null : (v) => onChange(k, col, v == true),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(10)),
      clipBehavior: Clip.antiAlias,
      child: Table(
        columnWidths: const {0: FlexColumnWidth(2.2), 1: FlexColumnWidth(1), 2: FlexColumnWidth(1), 3: FlexColumnWidth(1)},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        border: TableBorder(horizontalInside: BorderSide(color: C.bd)),
        children: [
          TableRow(decoration: BoxDecoration(color: C.bg), children: [head('Module', left: true), head('View'), head('Edit'), head('Delete')]),
          for (final r in rows)
            TableRow(children: [
              Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), child: Text(r[1], style: ts(w: FontWeight.w600))),
              box(r[0], 'view', view),
              box(r[0], 'edit', edit),
              box(r[0], 'delete', del),
            ]),
        ],
      ),
    );
  }
}
