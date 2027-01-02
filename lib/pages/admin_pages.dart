// Port of pages.jsx: Reports (P&L, Sales & GST, Expenses, Balance Sheet, Trial Balance, Debtors & Creditors from /api/reports/financials),
// Users & roles (add, reset password, delete, Admin / Manager role, the Add / View / Edit / Delete permission table) and Vouchers (journal entry + day book).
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
    final co = str(firstSettings(db)?['name']).ifEmpty('Accounting'), asOn = 'Position as on ${to.ifEmpty('today')}';
    final P = asMap(r['pnl']), F = asMap(r['fin']), S = asMap(r['sales']);
    String m(dynamic v) => money(v);
    List<String> col(String k, [String Function(dynamic)? fn]) {
      final f = fn ?? m;
      final g = asMap(S['GST'])[k], c = asMap(S['CASH'])[k];
      return [f(g), f(c), f(n0(g) + n0(c))];
    }

    double got(String b, String md) => n0(asMap(asMap(r['collections'])[b])[md == 'Cash' ? 'cash' : 'bank']);
    final by = asList(r['expByCat']).map(asList).toList(), tot = sum(by, (x) => n0(x.length > 1 ? x[1] : 0));
    // round 169: the fixed assets created on the Capital page (Dr Fixed assets, Cr Capital)
    final fa = n0(r['fixedAssets']);
    final cash = n0(r['cash']), bank = n0(r['bank']), cap = n0(r['cap']) + fa, gstPay = n0(r['gstPay']), D = n0(r['D']), Cc = n0(r['C']);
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
            ['Sales – STP bills', m(P['salesCash'])],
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
          't': 'GST invoices vs STP bills',
          'h': ['', 'GST invoices', 'STP bills', 'Total'],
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
            if (fa > 0.005) ['Fixed assets', m(fa)], // round 169
            ['STP', m(cash)],
            ['Bank account', m(bank)],
            ['Stock', m(F['stock'])],
            ['Sundry debtors', m(D)]
          ],
          'foot': ['Total assets', m(fa + cash + bank + n0(F['stock']) + D)],
          'note': asOn
        },
        {
          't': 'Liabilities',
          'h': ['Item', 'Amount'],
          'rows': [
            // round 72: the profit of the earlier financial years is carried to capital; only this year's profit is "Profit"
            if (r['profitPrev'] != null) ...[
              ['Capital (incl. profit of earlier years ${m(r['profitPrev'])}${fa > 0.005 ? ' and fixed assets ${m(fa)}' : ''})', m(cap + n0(r['profitPrev']))],
              ['Sundry creditors', m(Cc)],
              ['GST payable', m(gstPay)],
              ['Profit – this financial year', m(r['profitYear'])],
            ] else ...[
              [fa > 0.005 ? 'Capital (incl. fixed assets ${m(fa)})' : 'Capital', m(cap)],
              ['Sundry creditors', m(Cc)],
              ['GST payable', m(gstPay)],
              ['Profit (retained)', m(F['profit'])],
            ],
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
      TabsBar(v: tab, c: (v) => setState(() => tab = v), o: tabs), // round 170: the tab row scrolls itself (no second sideways scroll around it)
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
              final u = await Api.users.create({'name': f['name']!.trim(), 'username': un, 'email': f['email']!.trim(), 'role': f['role'], 'password': f['pw'], 'perms': f['role'] == 'manager' ? r45Default() : [], 'extra': [], if (f['gd']!.isNotEmpty) 'defaultGodown': f['gd']});
              store.upSlice((d) => (d['users'] as List).add(u));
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
              Fld(l: 'Role', req: true, ns: true, v: f['role'], c: (v) => ss(() => f['role'] = v), o: ROLES.entries.map((x) => [x.key, x.value]).toList(), hint: f['role'] == 'manager' ? 'Starts with the default Manager permissions – change them any time with Permissions' : 'Can do everything'),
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

  void devOpenPerms(String un) {
    final u = users.where((x) => x['username'] == un).firstOrNull;
    if (u != null) perms(u);
  }

  /// round 45: one table – Module | Add | View | Edit | Delete. Every tick is its own right: ticking one never ticks
  /// or clears another (round 44 tied Edit and Delete together for Challans and Customers / Suppliers – that is gone).
  /// The Admin can change a Manager's ticks at any time; a change applies on that person's next screen.
  void perms(M u) {
    final saved = asList(u['perms']).map(str).toList();
    // a list saved before round 45 is shown as the rights the server gave it when it moved the user
    final on = <String>{...(saved.contains(R45) ? saved : r45Default()).where((p) => p != R45 && p != R84)};
    // round 84: Dashboard cards – ticked until the Admin saves them once (as before)
    if (!saved.contains(R84)) on.addAll([for (final c in ORDER_CARDS_DEFAULT) 'v.$c']); // round 183: not the Receipt chat
    final keys = [for (final m in permModules) m[0] as String]; // round 167: + a module per uncovered page
    openModal((ctx) => StatefulBuilder(
        builder: (ctx, ss) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Text('Tick what ${u['name']} may do in each module. Add = make a new entry, View = see the page, Edit = change an entry, Delete = remove an entry. Each tick works on its own. '
                  'A Manager\'s add or edit in Challan, Payment, Purchase, Sales, Receipt, Expense, Income, Transfer, General Entry, Product and Quotations waits on the Approvals page until you approve it.',
                  style: ts(size: Z.fsXs, color: C.mu)),
              const SizedBox(height: 10),
              Row(children: [
                const Expanded(child: Sec('Modules')),
                LinkBtn('Default', onTap: () => ss(() => on
                  ..clear()
                  ..addAll(r45Default().where((p) => p != R45))
                  ..addAll([for (final c in ORDER_CARDS_DEFAULT) 'v.$c']))),
                Text(' · ', style: ts(color: C.mu)),
                LinkBtn('Select all', onTap: () => ss(() {
                      for (final k in keys) {
                        for (final a in R45_ACTS) {
                          if (!isPageMod(k) || a[0] == 'v' || k == PR_MOD) on.add('${a[0]}.$k');
                        }
                      }
                      for (final c in ORDER_CARDS) {
                        on.add('v.${c[0]}');
                      }
                    })),
                Text(' · ', style: ts(color: C.mu)),
                LinkBtn('Clear all', onTap: () => ss(on.clear)),
              ]),
              // round 92: STP is a row of the table, just below Bank Details, with View only (v.stp = STP_PERM)
              PermTable(
                // round 140: only the modules the Super Admin allows this shop
                // round 167: after them, a View row for each page that has no module of its own (added by itself)
                rows: [
                  for (final m in R45_MODULES) if (shopPermOn(ctl.me, m[0] as String)) [m[0] as String, m[1] as String],
                  if (shopPermOn(ctl.me, 'stp')) const ['stp', 'STP'],
                  for (final p in autoPages()) if (shopPermOn(ctl.me, pageModKey(p)) && shopPageOn(ctl.me, p)) [pageModKey(p), p],
                ],
                on: on,
                approval: APPROVAL_MODULES,
                // round 178: Party-Wise Product Rates has all four ticks (Add / View / Edit / Delete)
                only: {'stp': const {'v'}, for (final p in autoPages()) if (pageModKey(p) != PR_MOD) pageModKey(p): const {'v'}},
                notes: {'stp': 'View = may open GST + STP (asks the login password)', for (final p in autoPages()) pageModKey(p): pageModKey(p) == PR_MOD ? 'Add / Edit / Delete party rates – saved at once' : 'View = may open this page'},
                onChange: (k, act, v) => ss(() => v ? on.add('$act.$k') : on.remove('$act.$k')),
              ),
              const SizedBox(height: 14),
              const Sec('Dashboard Card Permissions'),
              for (final c in ORDER_CARDS.where((c) => shopPermOn(ctl.me, c[0])))
                InkWell(mouseCursor: kClick, 
                  onTap: () => ss(() => on.contains('v.${c[0]}') ? on.remove('v.${c[0]}') : on.add('v.${c[0]}')),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      Checkbox(value: on.contains('v.${c[0]}'), onChanged: (v) => ss(() => v == true ? on.add('v.${c[0]}') : on.remove('v.${c[0]}'))),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(c[2], style: ts(size: 13.5, w: FontWeight.w600)),
                          Text(c[3], style: ts(size: 12, color: C.mu)),
                        ]),
                      ),
                    ]),
                  ),
                ),
              const SizedBox(height: 14),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                Btn('Cancel', onTap: () => Navigator.of(ctx).pop()),
                const SizedBox(width: 8),
                Btn.primary('Save permissions', icon: 'Save', onTap: () async {
                  final p = [
                    R45,
                    R84,
                    for (final c in ORDER_CARDS)
                      if (on.contains('v.${c[0]}')) 'v.${c[0]}',
                    if (on.contains(STP_PERM)) STP_PERM, // round 91
                    for (final k in keys)
                      for (final a in R45_ACTS)
                        if (on.contains('${a[0]}.$k')) '${a[0]}.$k',
                  ];
                  try {
                    await Api.users.update(str(u['id']), {'perms': p, 'extra': <String>[]});
                    store.upSlice((d) {
                      final x = maps(d['users']).where((y) => y['id'] == u['id']).firstOrNull;
                      if (x != null) {
                        x['extra'] = <String>[];
                        x['perms'] = p;
                      }
                    });
                    u['extra'] = <String>[];
                    u['perms'] = p;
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

  /// round 45: the Admin can make a Manager an Admin and back (Godown roles are gone)
  Future<void> setRole(M u, String role) async {
    if (role == u['role']) return;
    if (u['username'] == 'admin') return notify('The main admin stays Admin');
    try {
      final body = {'role': role, if (role == 'manager') 'perms': r45Default()};
      await Api.users.update(str(u['id']), body);
      setState(() {
        u['role'] = role;
        if (role == 'manager') u['perms'] = r45Default();
        reload++;
      });
      notify('${u['name']} is now ${roleName(role)}');
    } catch (e) {
      notify(_err(e, 'Could not change the role'));
    }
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
      store.upSlice((d) {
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

  /// round 94: the one GST + STP password of the shop (every user types it to open GST + STP). Admin only.
  Future<void> stpPw() async {
    var a = '', b = '';
    final ok = await openModal<bool>(
      (ctx) => StatefulBuilder(
        builder: (ctx, ss) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Fld(l: 'New password', t: 'password', v: a, autoFocus: true, noCheck: true, c: (v) => a = v, ph: 'At least 4 characters'),
          Fld(l: 'Confirm password', t: 'password', v: b, noCheck: true, c: (v) => b = v),
          const SizedBox(height: 12),
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
            Btn('Cancel', onTap: () => Navigator.of(ctx).pop(false)),
            const SizedBox(width: 8),
            Btn.primary('Save', icon: 'Save', onTap: () {
              if (a.length < 4) return notify('The password must be at least 4 characters', 'bad');
              if (a != b) return notify('The two passwords are not the same', 'bad');
              Navigator.of(ctx).pop(true);
            }),
          ]),
        ]),
      ),
      title: 'GST + STP password',
      maxWidth: 420,
    );
    if (ok != true) return;
    try {
      await Api.api('/auth/stp-password', method: 'PUT', body: {'password': a});
      notify('Saved GST + STP password', 'ok');
    } catch (e) {
      notify(_err(e, 'Could not save the password'), 'bad');
    }
  }

  Future<void> del(M u) async {
    if (u['username'] == 'admin') return notify('Cannot delete main admin');
    if (!await askConfirm('Delete user ${u['name']}?')) return;
    try {
      await Api.users.remove(str(u['id']));
      store.upSlice((d) => d['users'] = maps(d['users']).where((x) => x['id'] != u['id']).toList());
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
        pageRows: true, // round 66: page numbers on the desktop app
        h: const ['Name', 'Username', 'Email', 'Role', 'Default godown', ''],
        rows: [
          for (final u in users)
            [
              Who(str(u['name'])),
              '@${u['username']}',
              str(u['email']).ifEmpty('–'),
              u['username'] == 'admin'
                  ? toneTag(roleName(u['role']), 'vio', icon: 'KeyRound')
                  : Select(ns: true, width: 130, v: u['role'] == 'admin' ? 'admin' : 'manager', c: (v) => setRole(u, v), o: ROLES.entries.map((x) => [x.key, x.value]).toList()),
              Select(ns: true, width: 190, v: str(u['defaultGodown']), c: (v) => setGd(u, v), o: _gdOpts),
              Wrap(spacing: 6, runSpacing: 6, children: [
                if (u['role'] != 'admin') Btn('Permissions', icon: 'Sliders', sm: true, onTap: () => perms(u)),
                Btn('Reset password', icon: 'KeyRound', sm: true, onTap: () => resetPw(u)),
                // round 94: on the Administrator's row, for the Admin only
                if (u['username'] == 'admin' && isAdmin(ctl.me)) Btn('GST + STP', icon: 'Lock', sm: true, tip: 'Change the GST + STP password', onTap: stpPw),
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
  ['CASH', 'STP']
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
    final A = [...accounts(db), ...maps(db['parties']).map((p) => 'P:${p['id']}')].map((a) => [a, accOpt(db, a)]).toList();
    final fk = jsonOf([from, to, bf]);
    if (fk != _fk) {
      _fk = fk;
      page = 1;
      // round 44: the old list's page count goes too – the phone's "load more" must not ask for page 2 of the new
      // tab before its page 1 has come (that answer was then dropped and the list stayed empty)
      data = {...data, 'page': 1, 'pages': 1};
    }
    page = keepPage(page);
    final key = jsonOf([fk, page, reload]);
    want('v', key, () async {
      setS(() => busy = true);
      try {
        final k = await pageKeeping(data, page, 10, (p, s) => Api.vouchers.list({'page': p, 'pageSize': s, 'bill': bf == 'ALL' ? '' : bf, 'from': from, 'to': to})); // round 178
        if (still('v', key)) setS(() => data = k.into(data));
      } finally {
        if (still('v', key)) setS(() => busy = false);
      }
    });
    Future<void> post() async {
      if (str(f['dr']).isEmpty) return notify('Select debit account');
      if (str(f['cr']).isEmpty) return notify('Select credit account');
      if (f['dr'] == f['cr']) return notify('Debit and credit accounts cannot be the same');
      if (!(n0(f['amt']) > 0)) return notify('Enter a valid amount');
      final v = V('Journal', f['dr'], f['cr'], n0(f['amt']), str(f['nar']));
      // round 120: the rows of a party on either side (what it owes moves) – not the whole book
      String pty(dynamic a) => str(a).startsWith('P:') ? str(a).substring(2) : '';
      if (!await store.need(parties: [pty(v['dr']), pty(v['cr'])].where((x) => x.isNotEmpty))) return;
      store.upSlice((d) => (d['vouchers'] as List).add(v)).then((_) => setState(() => reload++));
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
            Fld(l: 'Narration (optional)', v: f['nar'], c: (v) => setState(() => f['nar'] = v)),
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
            Padding(padding: const EdgeInsets.only(bottom: 12), child: Seg(v: bf, c: (v) => setState(() => bf = v), o: billOpts(_BILL_FILTER, bf))),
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
                  sno(i, pg, n0(data['pageSize'] ?? 10).toInt()),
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

/// round 45: Module | Add | View | Edit | Delete, a checkbox in each cell. [on] holds '<a|v|e|d>.<key>'.
/// A tick changes only its own cell.
class PermTable extends StatelessWidget {
  final List<List<String>> rows;
  final Set<String> on;
  /// modules where a Manager's add / edit waits for approval (marked under the name)
  final Set<String> approval;
  final void Function(String key, String act, bool v) onChange;
  /// round 92: rows that have only these ticks (STP: View only) – the other boxes are left empty
  final Map<String, Set<String>> only;
  /// round 92: a line under a row's name
  final Map<String, String> notes;
  const PermTable({super.key, required this.rows, required this.on, this.approval = const {}, required this.onChange, this.only = const {}, this.notes = const {}});
  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    Widget head(String t, {bool left = false}) => Padding(
          padding: EdgeInsets.symmetric(horizontal: phone ? 4 : 10, vertical: 9),
          child: Text(t, textAlign: left ? TextAlign.left : TextAlign.center, style: ts(size: phone ? 12 : 13, w: FontWeight.w700, color: C.tx2)),
        );
    Widget box(String k, String act) => Center(
          child: Checkbox(
            key: ValueKey('perm-$act.$k'),
            value: on.contains('$act.$k'),
            onChanged: (v) => onChange(k, act, v == true),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
          ),
        );

    return Container(
      decoration: BoxDecoration(border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(10)),
      clipBehavior: Clip.antiAlias,
      child: Table(
        columnWidths: const {0: FlexColumnWidth(2.2), 1: FlexColumnWidth(1), 2: FlexColumnWidth(1), 3: FlexColumnWidth(1), 4: FlexColumnWidth(1)},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        border: TableBorder(horizontalInside: BorderSide(color: C.bd)),
        children: [
          TableRow(decoration: BoxDecoration(color: C.bg), children: [head('Module', left: true), for (final a in R45_ACTS) head(a[1])]),
          for (final r in rows)
            TableRow(children: [
              Padding(
                padding: EdgeInsets.symmetric(horizontal: phone ? 6 : 10, vertical: 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(r[1], style: ts(w: FontWeight.w600, size: phone ? 12.5 : null)),
                  if (approval.contains(r[0])) Text('Add / Edit / Delete need approval', style: ts(size: Z.fsXs, color: C.mu)),
                  if (notes[r[0]] != null) Text(notes[r[0]]!, style: ts(size: Z.fsXs, color: C.mu)),
                ]),
              ),
              for (final a in R45_ACTS) (only[r[0]] == null || only[r[0]]!.contains(a[0])) ? box(r[0], a[0]) : const SizedBox(),
            ]),
        ],
      ),
    );
  }
}
