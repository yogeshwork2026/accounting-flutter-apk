// Port of extra.jsx: Ledger, Receivables (unpaid party-wise), Sales Register, and Settings
// (Company profile with logo, Bank / OD / UPI accounts, Godowns).
import 'dart:convert';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../app/ctl.dart';
import 'common.dart';

const _BILL_FILTER = [
  ['ALL', 'All'],
  ['GST', 'GST'],
  ['CASH', 'Cash']
];
String crdr(num r) => money(r.abs()) + (r > 0.005 ? ' Dr' : r < -0.005 ? ' Cr' : '');
String _err(Object e, String d) => e is ApiError ? e.message : d;
Widget _lbl(String t, Widget w) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(t, style: ts(size: Z.fsXs, color: C.mu, w: FontWeight.w600))),
      w,
    ]);

// ───────────────────────── Ledger ─────────────────────────
class LedgerPage extends StatefulWidget {
  final PageArgs a;
  const LedgerPage(this.a, {super.key});
  @override
  State<LedgerPage> createState() => _LedgerPageState();
}

class _LedgerPageState extends State<LedgerPage> with Refetch {
  M get db => store.db!;
  M? get nav => widget.a.nav;
  late String a = str(nav?['acct']).ifEmpty('ALL'), from = str(nav?['from']), to = str(nav?['to']);
  String bf = 'ALL', _fk = '';
  dynamic page = 'last';
  int? lastN; // the page number 'last' turned out to be
  bool busy = false;
  M d = {'opening': 0, 'rows': [], 'closing': 0, 'debit': 0, 'credit': 0, 'total': 0, 'page': 1, 'pages': 1};

  M get _q => {'account': a, 'bill': bf == 'ALL' ? '' : bf, 'from': from, 'to': to};

  Future<void> exportCsv() async {
    var rows = maps(d['rows']);
    try {
      final res = await Api.report('ledger', {..._q, 'pageSize': 'all'});
      if (res is Map && res['rows'] is List) rows = maps(res['rows']);
    } catch (_) {}
    csv('ledger-${a == 'ALL' ? 'all' : acc(db, a)}', ['Date', 'Type', 'Bill', 'Details', 'Debit', 'Credit', 'Balance'],
        rows.map((x) => [x['date'], x['type'], x['bill'], x['details'], x['debit'], x['credit'], x['balance']]).toList());
  }

  @override
  Widget build(BuildContext context) {
    final A = [
      ['ALL', 'All accounts'],
      ...accounts(db).map((x) => [x, acc(db, x)]),
      ...maps(db['parties']).map((p) => ['P:${p['id']}', pname(db, p['id'])])
    ];
    final fk = jsonOf([a, from, to, bf]);
    if (fk != _fk) {
      _fk = fk;
      page = 'last';
      lastN = null;
    }
    final isAll = a == 'ALL', badRange = from.isNotEmpty && to.isNotEmpty && from.compareTo(to) > 0;
    final key = jsonOf([fk, page == lastN ? 'last' : page]);
    if (!badRange) {
      want('led', key, () async {
        setS(() => busy = true);
        try {
          final x = await Api.report('ledger', {..._q, 'page': page, 'pageSize': 20});
          if (still('led', key) && x is Map) {
            setS(() {
              d = Map<String, dynamic>.from(x);
              if (page == 'last') {
                page = lastN = n0(x['page'] ?? x['pages'] ?? 1).toInt();
              }
            });
          }
        } finally {
          if (mounted) setS(() => busy = false);
        }
      });
    }
    final rows = badRange ? <M>[] : maps(d['rows']);
    final pg = page is int ? page as int : n0(d['page'] ?? 1).toInt().clamp(1, 1 << 30);
    final opening = n0(d['opening']), debit = n0(d['debit']), credit = n0(d['credit']), closing = n0(d['closing']);
    final phone = isPhone(context);

    return AppCard(
      title: 'Account ledger',
      ic: 'BookMarked',
      action: Btn('Export CSV', icon: 'Download', onTap: exportCsv),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [
          SizedBox(width: phone ? double.infinity : 280, child: Fld(l: 'Account', ns: true, v: a, c: (v) => setState(() => a = v), o: A)),
          SizedBox(width: phone ? 150 : 170, child: Fld(l: 'From', t: 'date', v: from, c: (v) => setState(() => from = v))),
          SizedBox(width: phone ? 150 : 170, child: Fld(l: 'To', t: 'date', v: to, c: (v) => setState(() => to = v))),
          Padding(padding: const EdgeInsets.only(bottom: 12), child: _lbl('Bill type', Seg(v: bf, c: (v) => setState(() => bf = v), o: _BILL_FILTER))),
        ]),
        if (badRange) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('The From date is after the To date. Change one of them to see entries.', style: ts(color: C.bad, size: 13))),
        CardGrid(cols: isAll ? 3 : 4, children: [
          if (!isAll) Stat(k: 'Opening', v: crdr(opening)),
          Stat(k: 'Debit total', v: money(debit)),
          Stat(k: 'Credit total', v: money(credit)),
          if (isAll) Stat(k: 'Difference', v: money(r2(debit - credit)), tone: r2(debit - credit).abs() > 0.005 ? 'bad' : 'ok'),
          if (!isAll) Stat(k: 'Closing', v: crdr(closing), tone: 'ok'),
        ]),
        const SizedBox(height: 12),
        Tbl(
          loading: busy,
          empty: 'No entries',
          h: isAll ? const ['S No', 'Date', 'Type', 'Bill', 'Particulars', 'Debit', 'Credit'] : const ['S No', 'Date', 'Type', 'Bill', 'Details', 'Debit', 'Credit', 'Balance'],
          rows: isAll
              ? [
                  for (var i = 0; i < rows.length; i++)
                    truthy(rows[i]['cont'])
                        ? ['', '', '', '', Padding(padding: const EdgeInsets.only(left: 22), child: Text(str(rows[i]['details']), style: ts(color: C.mu))), '', money(rows[i]['credit'])]
                        : [
                            sno(i ~/ 2, pg, 10),
                            str(rows[i]['date']),
                            str(rows[i]['type']),
                            truthy(rows[i]['bill']) ? billTag(str(rows[i]['bill'])) : '',
                            cut(str(rows[i]['details']), 320),
                            money(rows[i]['debit']),
                            ''
                          ]
                ]
              : [
                  if ((opening != 0 || from.isNotEmpty) && n0(d['page'] ?? 1) == 1)
                    [
                      '',
                      from,
                      Text('Opening', style: ts(color: C.mu).copyWith(fontStyle: FontStyle.italic)),
                      '',
                      Text('Opening balance', style: ts(color: C.mu).copyWith(fontStyle: FontStyle.italic)),
                      opening > 0 ? money(opening) : '',
                      opening < 0 ? money(-opening) : '',
                      crdr(opening)
                    ],
                  for (var i = 0; i < rows.length; i++)
                    [
                      sno(i, pg, 20),
                      str(rows[i]['date']),
                      str(rows[i]['type']),
                      truthy(rows[i]['bill']) ? billTag(str(rows[i]['bill'])) : '',
                      cut(str(rows[i]['details']), 320),
                      n0(rows[i]['debit']) != 0 ? money(rows[i]['debit']) : '',
                      n0(rows[i]['credit']) != 0 ? money(rows[i]['credit']) : '',
                      crdr(n0(rows[i]['balance'])),
                    ]
                ],
          foot: isAll ? null : ['', '', '', '', 'Total (this period)', money(debit), money(credit), crdr(closing)],
        ),
        Pager(page: pg, pages: n0(d['pages'] ?? 1).toInt(), total: n0(d['total'] ?? rows.length).toInt(), onPage: (p) => setState(() => page = p), noLen: true),
      ]),
    );
  }
}

// ───────────────────────── Receivables (unpaid, party-wise) ─────────────────────────
class ReceivablesPage extends StatefulWidget {
  final PageArgs a;
  const ReceivablesPage(this.a, {super.key});
  @override
  State<ReceivablesPage> createState() => _ReceivablesPageState();
}

class _ReceivablesPageState extends State<ReceivablesPage> with Refetch {
  String bf = 'ALL', lf = '';
  bool busy = false;
  List<M> data = [];
  int age(dynamic d) {
    final t = DateTime.tryParse(str(d));
    return t == null ? 0 : DateTime.parse(today()).difference(t).inDays;
  }

  @override
  Widget build(BuildContext context) {
    want('rc', bf, () async {
      setS(() => busy = true);
      try {
        final x = await Api.report('receivables', {'bill': bf == 'ALL' ? '' : bf});
        if (still('rc', bf)) setS(() => data = maps(x is Map ? x['rows'] : x));
      } finally {
        if (still('rc', bf)) setS(() => busy = false);
      }
    });
    final rows = data.map((r) => {...r, 'p': asMap(r['party']), 'a': asList(r['aging']).map(n0).toList()}).where((r) => lf.isEmpty || str(asMap(r['p'])['loc']).ifEmpty('City') == lf).toList();
    List<double> ag(M r) {
      final l = (r['a'] as List).cast<double>();
      return [for (var i = 0; i < 3; i++) i < l.length ? l[i] : 0.0];
    }

    void bills(M r) {
      final p = asMap(r['p']);
      openModal(
          (ctx) => Tbl(
                h: const ['Date', 'Bill', 'Account', 'Days', 'Due'],
                rows: maps(r['items']).map((x) => [str(x['date']), str(x['no']), truthy(x['bill']) ? billTag(str(x['bill'])) : 'Opening', '${age(x['date'])}', money(x['amt'])]).toList(),
                foot: ['', '', '', 'Total', money(r['t'])],
              ),
          title: 'Unpaid bills · ${p['name']}');
    }

    return AppCard(
      title: 'Unpaid – party-wise',
      ic: 'Clock',
      action: Btn('Export CSV',
          icon: 'Download',
          onTap: () => csv('unpaid-party-wise-$bf', ['Party', 'City / Outer', 'Area', 'Mobile', 'Bills due', 'GST', 'Cash', '0-30 days', '31-60 days', '60+ days', 'Total'], [
                for (final r in rows)
                  () {
                    final p = asMap(r['p']);
                    return [p['name'], str(p['loc']).ifEmpty('City'), p['group'], p['mobile'], asList(r['items']).length, r['g'], r['c'], ...ag(r), r['t']];
                  }()
              ])),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 10, runSpacing: 8, children: [
          Seg(v: bf, c: (v) => setState(() => bf = v), o: _BILL_FILTER),
          Seg(v: lf, c: (v) => setState(() => lf = v), o: const [
            ['', 'City + Outer'],
            ['City', 'City'],
            ['Outer', 'Outer']
          ]),
        ]),
        const SizedBox(height: 10),
        Tbl(
          loading: busy,
          empty: 'Nothing unpaid',
          h: const ['S No', 'Party', 'City / Outer', 'Bills due', 'GST', 'Cash', '0–30 days', '31–60 days', '60+ days', 'Total due', ''],
          rows: [
            for (var i = 0; i < rows.length; i++)
              () {
                final r = rows[i], p = asMap(r['p']), a = ag(r);
                return [
                  sno(i),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(str(p['name']), style: ts(w: FontWeight.w700)),
                    if ([p['mobile'], p['group']].any(truthy)) Text([p['mobile'], p['group']].where(truthy).map(str).join(' · '), style: ts(size: 11, color: C.mu)),
                  ]),
                  str(p['loc']).ifEmpty('City'),
                  '${asList(r['items']).length}',
                  money(r['g']),
                  money(r['c']),
                  money(a[0]),
                  money(a[1]),
                  Text(money(a[2]), style: ts(color: a[2] != 0 ? C.bad : C.tx)),
                  Text(money(r['t']), style: ts(w: FontWeight.w700)),
                  Btn('Bills', sm: true, onTap: () => bills(r)),
                ];
              }()
          ],
          foot: [
            '',
            '${rows.length} parties',
            '',
            '${sum(rows, (r) => asList(r['items']).length.toDouble()).toInt()}',
            money(sum(rows, (r) => n0(r['g']))),
            money(sum(rows, (r) => n0(r['c']))),
            for (var i = 0; i < 3; i++) money(sum(rows, (r) => ag(r)[i])),
            money(sum(rows, (r) => n0(r['t']))),
            ''
          ],
        ),
        const SizedBox(height: 6),
        Text("Receipts clear the opening balance first, then the oldest challans, so what is left here is always the newest part of each party's dues.", style: ts(size: Z.fsXs, color: C.mu)),
      ]),
    );
  }
}

// ───────────────────────── Sales register ─────────────────────────
class SalesRegisterPage extends StatefulWidget {
  final PageArgs a;
  const SalesRegisterPage(this.a, {super.key});
  @override
  State<SalesRegisterPage> createState() => _SalesRegisterPageState();
}

class _SalesRegisterPageState extends State<SalesRegisterPage> with Refetch {
  M? get nav => widget.a.nav;
  late String bf = str(nav?['bf']).ifEmpty('ALL'), from = str(nav?['from']), to = str(nav?['to']);
  String q = '';
  bool busy = false;
  List<M> data = [];

  @override
  Widget build(BuildContext context) {
    final admin = ctl.me?['role'] == 'admin';
    final key = jsonOf([bf, from, to, q]);
    want('sr', key, () async {
      setS(() => busy = true);
      try {
        final x = await Api.report('sales-register', {'bill': bf == 'ALL' ? '' : bf, 'from': from, 'to': to, 'search': q});
        if (still('sr', key)) setS(() => data = maps(x is Map ? x['rows'] : x));
      } finally {
        if (still('sr', key)) setS(() => busy = false);
      }
    });
    final rows = data.map((c) => [c['date'], c['no'], c['party'], c['gstin'], c['bill'], c['taxable'], c['cgst'], c['sgst'], c['igst'], c['total'], c['paid'], c['due'], c['profit']]).toList();
    double t(int i) => sum(rows, (r) => n0(r[i]));
    final cols = [5, 6, 7, 8, 9, 10, 11, if (admin) 12];
    final phone = isPhone(context);
    return AppCard(
      title: 'Sales register',
      ic: 'Receipt',
      action: Btn('Export CSV',
          icon: 'Download',
          onTap: () => csv('sales-register', ['Date', 'No', 'Party', 'GSTIN', 'Bill', 'Taxable', 'CGST', 'SGST', 'IGST', 'Total', 'Paid', 'Due', if (admin) 'Profit'],
              rows.map((r) => admin ? r : r.sublist(0, 12)).toList())),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [
          Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _lbl(
                  'Bill type',
                  Seg(v: bf, c: (v) => setState(() => bf = v), o: const [
                    ['ALL', 'All'],
                    ['GST', 'Tax challan'],
                    ['CASH', 'Cash challan']
                  ]))),
          SizedBox(width: phone ? 150 : 170, child: Fld(l: 'From', t: 'date', v: from, c: (v) => setState(() => from = v))),
          SizedBox(width: phone ? 150 : 170, child: Fld(l: 'To', t: 'date', v: to, c: (v) => setState(() => to = v))),
          Padding(padding: const EdgeInsets.only(bottom: 12), child: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Number / party', maxWidth: 240)),
        ]),
        CardGrid(cols: 3, children: [
          Stat(k: 'Bills', v: '${rows.length}'),
          Stat(k: 'Taxable / bill value', v: money(t(5))),
          Stat(k: 'GST', v: money(t(6) + t(7) + t(8))),
          Stat(k: 'Total billed', v: money(t(9))),
          if (admin) Stat(k: 'Profit (at avg cost)', v: money(t(12)), tone: t(12) < 0 ? 'bad' : 'ok'),
          Stat(k: 'Outstanding', v: money(t(11)), tone: t(11) > 0 ? 'bad' : null),
        ]),
        const SizedBox(height: 12),
        Tbl(
          loading: busy,
          empty: 'No bills',
          h: ['S No', 'Date', 'No', 'Party', 'GSTIN', 'Bill', 'Taxable', 'CGST', 'SGST', 'IGST', 'Total', 'Paid', 'Due', if (admin) 'Profit'],
          rows: [
            for (var i = 0; i < rows.length; i++)
              [
                sno(i),
                str(rows[i][0]),
                str(rows[i][1]),
                str(rows[i][2]),
                str(rows[i][3]).ifEmpty('–'),
                billTag(str(rows[i][4])),
                for (final k in cols) n0(rows[i][k]) != 0 ? money(rows[i][k]) : '–',
              ]
          ],
          foot: ['', '', '', 'Total', '', '', for (final k in cols) money(t(k))],
        ),
      ]),
    );
  }
}

// ───────────────────────── Settings ─────────────────────────
const STATES = [
  'Andhra Pradesh', 'Arunachal Pradesh', 'Assam', 'Bihar', 'Chhattisgarh', 'Goa', 'Gujarat', 'Haryana', 'Himachal Pradesh', 'Jharkhand', 'Karnataka', 'Kerala', //
  'Madhya Pradesh', 'Maharashtra', 'Manipur', 'Meghalaya', 'Mizoram', 'Nagaland', 'Odisha', 'Punjab', 'Rajasthan', 'Sikkim', 'Tamil Nadu', 'Telangana', 'Tripura',
  'Uttar Pradesh', 'Uttarakhand', 'West Bengal', 'Andaman & Nicobar', 'Chandigarh', 'Dadra & Nagar Haveli and Daman & Diu', 'Delhi', 'Jammu & Kashmir', 'Ladakh',
  'Lakshadweep', 'Puducherry'
];
const _CO_FIELDS = ['name', 'phone', 'phone2', 'email', 'website', 'gst', 'pan', 'address', 'city', 'state', 'pincode', 'bank', 'terms'];

class SettingsPage extends StatefulWidget {
  final PageArgs a;
  const SettingsPage(this.a, {super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late String tab = str(widget.a.nav?['tab']).ifEmpty('profile');
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: TabsBar(v: tab, c: (v) => setState(() => tab = v), o: const [
              ['profile', 'Company profile', 'Building'],
              ['banks', 'Bank, OD & UPI accounts', 'Landmark'],
              ['godowns', 'Godowns', 'Package']
            ])),
        const SizedBox(height: 12),
        if (tab == 'profile') const CompanyProfile(),
        if (tab == 'banks') const BankAccounts(),
        if (tab == 'godowns') const Godowns(),
      ]);
}

class CompanyProfile extends StatefulWidget {
  const CompanyProfile({super.key});
  @override
  State<CompanyProfile> createState() => _CompanyProfileState();
}

class _CompanyProfileState extends State<CompanyProfile> {
  late M f = {...?firstSettings(store.db)};
  bool loaded = false, saving = false, dirty = false;

  @override
  void initState() {
    super.initState();
    Api.settingsGet().then((res) {
      if (mounted && res is Map) {
        setState(() {
          f = {...f, ...Map<String, dynamic>.from(res)};
          loaded = true;
        });
      }
    }).catchError((_) {
      if (mounted) setState(() => loaded = true);
    });
  }

  void s(String k, String v) => setState(() {
        dirty = true;
        f[k] = k == 'gst' || k == 'pan' ? v.toUpperCase().replaceAll(RegExp(r'\s'), '') : v;
      });

  Future<void> saveProfile() async {
    final pe = vPhone(str(f['phone'])), ge = vGst(str(f['gst'])), pe2 = vPhone(str(f['phone2']));
    if (str(f['name']).trim().isEmpty) return notify('Company name is required');
    if (pe.isNotEmpty) return notify(pe);
    if (pe2.isNotEmpty) return notify('Second phone: $pe2');
    if (ge.isNotEmpty) return notify(ge);
    setState(() => saving = true);
    try {
      final body = {for (final k in _CO_FIELDS) k: str(f[k]).trim()};
      final saved = await Api.settingsUpdate(body);
      setState(() {
        if (saved is Map) f = {...f, ...Map<String, dynamic>.from(saved)};
        dirty = false;
      });
      await store.up();
      notify('Saved company profile');
    } catch (e) {
      notify(_err(e, 'Could not save company profile'));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _patch(M body, String ok) async {
    try {
      await Api.settingsUpdate(body);
      setState(() => f = {...f, ...body});
      await store.up();
      if (ok.isNotEmpty) notify(ok, 'ok');
    } catch (e) {
      notify(_err(e, 'Could not update setting'));
    }
  }

  Future<void> loadLogo() async {
    final files = await FilePicker.pickFiles(type: FileType.image, dialogTitle: 'Pick the company logo');
    if (files.isEmpty) return;
    try {
      final bytes = await files.first.readAsBytes();
      // resize so the longer side is at most 360 px, then store as a PNG data URL (same as the web app)
      final probe = await ui.instantiateImageCodec(bytes);
      final img0 = (await probe.getNextFrame()).image;
      final k = (360 / (img0.width > img0.height ? img0.width : img0.height)).clamp(0, 1).toDouble();
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: (img0.width * k).round().clamp(1, 4000), targetHeight: (img0.height * k).round().clamp(1, 4000));
      final img = (await codec.getNextFrame()).image;
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) return notify('Could not read this image');
      final url = 'data:image/png;base64,${base64Encode(png.buffer.asUint8List())}';
      await _patch({'logo': url}, '');
      notify('Saved company logo');
    } catch (_) {
      notify('Could not read this image');
    }
  }

  @override
  Widget build(BuildContext context) {
    final pe = vPhone(str(f['phone'])), ge = vGst(str(f['gst'])), pe2 = vPhone(str(f['phone2']));
    final logo = str(f['logo']);
    Widget? logoImg;
    if (logo.startsWith('data:')) {
      try {
        logoImg = Image.memory(base64Decode(logo.substring(logo.indexOf(',') + 1)), height: 64, fit: BoxFit.contain);
      } catch (_) {}
    }
    Widget sec(String t) => Padding(padding: const EdgeInsets.only(top: 12, bottom: 6), child: Sec(t));
    Widget fld(String l, String k, {String? ph, String? e, String? okm, int? ml, String? hint, bool req = false, List<dynamic>? o}) =>
        Fld(l: l, v: str(f[k]), c: (v) => s(k, v), ph: ph, e: e, okm: okm, ml: ml, hint: hint, req: req, o: o);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyS, control: true): saveProfile},
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AppCard(
          title: 'Company logo',
          ic: 'Image',
          child: Wrap(spacing: 14, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Container(
              width: 96,
              height: 72,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: C.hd, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(10)),
              child: logoImg ?? const Tile('Building', box: 48, icon: 26),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(str(f['name']).ifEmpty('Your company'), style: ts(w: FontWeight.w700)),
                Text('Printed on Tax challans, and on Kachha challans when ticked below. PNG / JPG, resized to 360 px.', style: ts(size: Z.fsXs, color: C.mu)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, children: [
                  Btn(logo.isNotEmpty ? 'Change logo' : 'Upload logo', icon: 'Upload', onTap: loadLogo),
                  if (logo.isNotEmpty) Btn.bad('Remove', icon: 'Trash', onTap: () => _patch({'logo': ''}, 'Removed logo')),
                ]),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        AppCard(
          title: 'Company Profile',
          ic: 'Building',
          action: dirty ? toneTag('Unsaved changes', 'warn') : (loaded ? toneTag('Saved', 'ok') : null),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            sec('Business details'),
            Grid(cols: 2, children: [
              fld('Company name', 'name', req: true, ph: 'e.g. Shree Ply & Laminates'),
              fld('Phone', 'phone', e: pe, okm: str(f['phone']).isNotEmpty && pe.isEmpty ? 'Valid phone number' : null, ml: 15, ph: '98765 43210'),
              fld('Second phone (optional)', 'phone2', e: pe2, okm: str(f['phone2']).isNotEmpty && pe2.isEmpty ? 'Valid phone number' : null, ml: 15, ph: '98765 43211', hint: 'Printed next to the first phone'),
              fld('Email', 'email', ph: 'accounts@company.com'),
              fld('Website', 'website', ph: 'www.company.com'),
            ]),
            sec('Tax registration'),
            Grid(cols: 2, children: [
              fld('GSTIN', 'gst', e: ge, okm: str(f['gst']).isNotEmpty && ge.isEmpty ? 'Valid GSTIN · state code ${stateOf(f['gst'])}' : null, ml: 15, hint: 'Required to issue GST invoices', ph: '22ABCDE1234F1Z5'),
              fld('PAN', 'pan', ml: 10, ph: 'ABCDE1234F'),
            ]),
            sec('Address'),
            Grid(cols: 2, children: [
              fld('Address', 'address', ph: 'Shop / plot, street, area'),
              fld('City', 'city', ph: 'e.g. Raipur'),
              fld('State', 'state', ph: 'Select state', o: STATES.map((x) => [x, x]).toList()),
              fld('Pincode', 'pincode', ml: 6, ph: '492001'),
            ]),
            sec('Printing'),
            Grid(cols: 2, children: [
              fld('Bank details (shown on GST invoices)', 'bank', ph: 'Bank, A/c no, IFSC'),
              fld('Terms & conditions', 'terms', ph: 'Goods once sold will not be taken back.'),
            ]),
            const SizedBox(height: 8),
            CheckTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: truthy(f['cashShowCo']),
              onChanged: (v) => _patch({'cashShowCo': v == true}, v == true ? 'Saved: company name & logo will show on Cash challans' : 'Saved: company name & logo hidden on Cash challans'),
              title: Text('Show company name & logo on Cash (Kachha) challan', style: ts(w: FontWeight.w700)),
              subtitle: Text('Ticked: the logo, company name, address and phone numbers print on Cash (Kachha) challans. Unticked: Cash challans print without them. Tax challans always show them, quotations never do.',
                  style: ts(size: Z.fsXs, color: C.mu)),
            ),
            CheckTile(
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: f['waAfterOk'] != false,
              onChanged: (v) => _patch({'waAfterOk': v == true}, ''),
              title: Text("After approving a challan, offer WhatsApp with the challan details and the party's updated balance", style: ts()),
            ),
            const SizedBox(height: 10),
            Wrap(spacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Btn.primary(saving ? 'Saving…' : 'Save profile', icon: 'Save', onTap: saving ? null : saveProfile),
              if (!isPhone(context)) Text('Ctrl + S to save', style: ts(size: Z.fsXs, color: C.mu)),
            ]),
          ]),
        ),
      ]),
    );
  }
}

// Bank, OD and UPI accounts
class _AccountForm extends StatefulWidget {
  final M? init;
  final List<M> list;
  final VoidCallback done;
  const _AccountForm({this.init, required this.list, required this.done});
  @override
  State<_AccountForm> createState() => _AccountFormState();
}

class _AccountFormState extends State<_AccountForm> {
  late M f = {'name': '', 'kind': 'Bank', 'accountNo': '', 'ifsc': '', 'branch': '', 'holder': '', 'upiId': '', ...?widget.init, 'odLimit': str(widget.init?['odLimit'])};
  bool busy = false;
  void set(String k, String v) => setState(() => f[k] = k == 'ifsc' ? v.toUpperCase() : v);
  @override
  Widget build(BuildContext context) {
    final init = widget.init;
    final name = fmtBankName(str(f['name']));
    final dup = name.isNotEmpty && widget.list.any((b) => b['id'] != init?['id'] && fmtBankName(b['name']).toLowerCase() == name.toLowerCase());
    final nameE = dup ? 'An account with this name already exists' : '';
    final kind = str(f['kind']);
    Future<void> save() async {
      if (name.isEmpty) return notify('Enter the account name, e.g. SBI, BOI, HDFC');
      if (dup) return notify(nameE);
      for (final p in const [
        ['IFSC', 'ifsc'],
        ['Account no', 'accountNo'],
        ['UPI id', 'upiId']
      ]) {
        final er = autoCheck(p[0], null, f[p[1]], false);
        if (er.isNotEmpty) return notify(er);
      }
      setState(() => busy = true);
      try {
        final body = {'name': name, 'kind': kind, 'accountNo': f['accountNo'], 'ifsc': f['ifsc'], 'branch': f['branch'], 'holder': f['holder'], 'upiId': f['upiId'], 'odLimit': kind == 'OD' ? f['odLimit'] : ''};
        if (init?['id'] != null) {
          await Api.banks.update(str(init!['id']), body);
        } else {
          await Api.banks.create(body);
        }
        notify('Saved account $name');
        if (context.mounted) Navigator.of(context).pop();
        widget.done();
      } catch (e) {
        notify(_err(e, 'Could not save account'));
      } finally {
        if (mounted) setState(() => busy = false);
      }
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Grid(cols: 2, children: [
        Fld(l: 'Account name', req: true, e: nameE, v: f['name'], c: (v) => set('name', v), autoFocus: true, ph: 'e.g. SBI, BOI, Kotak, PhonePe', hint: 'Saved as typed — the type is shown separately'),
        Fld(l: 'Type', ns: true, v: kind, c: (v) => set('kind', v), o: BANK_KINDS),
        if (kind != 'UPI') Fld(l: 'Account no', v: f['accountNo'], c: (v) => set('accountNo', v), ml: 20, ph: 'Optional'),
        if (kind != 'UPI') Fld(l: 'IFSC', v: f['ifsc'], c: (v) => set('ifsc', v), ml: 11, ph: 'Optional, e.g. BKID0001234'),
        if (kind != 'UPI') Fld(l: 'Branch', v: f['branch'], c: (v) => set('branch', v), ph: 'Optional'),
        Fld(l: 'Account holder', v: f['holder'], c: (v) => set('holder', v), ph: 'Optional'),
        if (kind == 'UPI') Fld(l: 'UPI id', v: f['upiId'], c: (v) => set('upiId', v), ph: 'shop@ybl', noCaps: true),
        if (kind == 'OD') Fld(l: 'OD limit (₹)', t: 'number', v: f['odLimit'], c: (v) => set('odLimit', v), ph: 'Optional'),
      ]),
      Text('Opening balances are entered in Payments › Opening Balance.', style: ts(size: Z.fsXs, color: C.mu)),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        Btn('Cancel', onTap: () => Navigator.of(context).pop()),
        const SizedBox(width: 8),
        Btn.primary(init?['id'] != null ? 'Save changes' : 'Add account', icon: 'Save', onTap: busy ? null : save),
      ]),
    ]);
  }
}

class BankAccounts extends StatefulWidget {
  const BankAccounts({super.key});
  @override
  State<BankAccounts> createState() => _BankAccountsState();
}

class _BankAccountsState extends State<BankAccounts> with Refetch {
  late List<M> list = banks(store.db);
  int reload = 0;
  Future<void> done() async {
    setState(() => reload++);
    await store.up();
  }

  void edit([M? b]) => openModal((ctx) => _AccountForm(init: b, list: list, done: done), title: b != null ? 'Edit account · ${fmtBankName(b['name'])}' : 'New bank / OD / UPI account');

  Future<void> del(M b) async {
    if (!await askConfirm('Remove account ${fmtBankName(b['name'])}?')) return;
    try {
      await Api.banks.remove(str(b['id']));
      await done();
      notify('Removed account ${fmtBankName(b['name'])}');
    } catch (e) {
      notify(_err(e, 'Account has entries and cannot be deleted'));
    }
  }

  @override
  Widget build(BuildContext context) {
    want('banks', '$reload', () async {
      final b = await Api.banks.list();
      if (b is List) setS(() => list = maps(b));
    });
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyN, alt: true): () => edit()},
      child: AppCard(
        title: 'Bank, OD & UPI accounts (${list.length})',
        ic: 'Landmark',
        action: Btn.primary('Add account', icon: 'Plus', tip: 'Alt + N', onTap: () => edit()),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (list.isEmpty)
            const Empty(t: 'No bank accounts yet', s: 'Add SBI, BOI, an OD account or PhonePe — they appear wherever money is received or paid.')
          else
            CardGrid(cols: 3, minW: 260, equal: true, children: [
              for (final b in list)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(12)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Tile(b['kind'] == 'UPI' ? 'Smartphone' : 'Landmark', c: b['kind'] == 'OD' ? 'amber' : b['kind'] == 'UPI' ? 'green' : 'blue', icon: 15, box: 34),
                      const SizedBox(width: 10),
                      Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(fmtBankName(b['name']), style: ts(w: FontWeight.w700)),
                        const SizedBox(height: 2),
                        toneTag(str(BANK_KINDS.firstWhere((k) => k[0] == b['kind'], orElse: () => [b['kind'], str(b['kind'])])[1]), b['kind'] == 'OD' ? 'warn' : b['kind'] == 'UPI' ? 'ok' : 'info'),
                      ])),
                    ]),
                    const SizedBox(height: 8),
                    Text(
                        [
                          if (truthy(b['accountNo'])) 'A/c ${b['accountNo']}',
                          if (truthy(b['ifsc'])) 'IFSC ${b['ifsc']}',
                          if (truthy(b['branch'])) str(b['branch']),
                          if (truthy(b['holder'])) str(b['holder']),
                          if (truthy(b['upiId'])) str(b['upiId']),
                          if (b['kind'] == 'OD' && n0(b['odLimit']) > 0) 'Limit ${money(n0(b['odLimit']))}',
                        ].join(' · ').ifEmpty('No account details added'),
                        style: ts(size: 12, color: C.mu)),
                    const SizedBox(height: 10),
                    Wrap(spacing: 8, children: [
                      Btn('Edit', icon: 'Pencil', sm: true, onTap: () => edit(b)),
                      Btn.bad('Remove', icon: 'Trash', sm: true, onTap: () => del(b)),
                    ]),
                  ]),
                ),
            ]),
          const SizedBox(height: 8),
          Text('An OD account shows a minus balance when the overdraft is used. Opening balances go in Payments › Opening Balance.', style: ts(size: Z.fsXs, color: C.mu)),
        ]),
      ),
    );
  }
}

class Godowns extends StatefulWidget {
  const Godowns({super.key});
  @override
  State<Godowns> createState() => _GodownsState();
}

class _GodownsState extends State<Godowns> with Refetch {
  M get db => store.db!;
  late List<M> list = godowns(db);
  String n = '';
  int reload = 0;
  String dupE(String name, [dynamic id]) => name.trim().isNotEmpty && list.any((g) => g['id'] != id && str(g['name']).toLowerCase() == name.trim().toLowerCase()) ? 'This godown already exists' : '';

  Future<void> _done(String msg) async {
    setState(() => reload++);
    await store.up();
    notify(msg);
  }

  Future<void> add() async {
    final name = n.trim();
    if (name.isEmpty) return notify('Enter the godown name');
    if (dupE(name).isNotEmpty) return notify(dupE(name));
    try {
      await Api.godowns.create({'name': name});
      setState(() => n = '');
      await _done('Saved godown $name');
    } catch (e) {
      notify(_err(e, 'Could not add godown'));
    }
  }

  Future<void> rename(M g) async {
    final v = await askPrompt('Godown name', title: 'Rename godown · ${g['name']}', defaultValue: str(g['name']), okText: 'Save');
    if (v == null) return;
    final name = v.trim();
    if (name.isEmpty) return notify('Enter the godown name');
    if (dupE(name, g['id']).isNotEmpty) return notify(dupE(name, g['id']));
    try {
      await Api.godowns.update(str(g['id']), {'name': name});
      await _done('Saved godown $name');
    } catch (e) {
      notify(_err(e, 'Could not update godown'));
    }
  }

  Future<void> del(M g) async {
    if (!await askConfirm('Remove godown ${g['name']}?')) return;
    try {
      await Api.godowns.remove(str(g['id']));
      await _done('Removed godown ${g['name']}');
    } catch (e) {
      notify(_err(e, 'Godown has stock entries and cannot be deleted'));
    }
  }

  @override
  Widget build(BuildContext context) {
    want('gd', '$reload', () async {
      final g = await Api.godowns.list();
      if (g is List) setS(() => list = maps(g));
    });
    final phone = isPhone(context);
    return AppCard(
      title: 'Godowns (${list.length})',
      ic: 'Package',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Wrap(spacing: 10, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.end, children: [
          SizedBox(width: phone ? double.infinity : 320, child: Fld(l: 'New godown name', e: dupE(n), v: n, c: (v) => setState(() => n = v), ph: 'e.g. Urla godown')),
          Padding(padding: const EdgeInsets.only(bottom: 12), child: Btn.primary('Add godown', icon: 'Plus', onTap: add)),
        ]),
        Tbl(
          h: const ['S No', 'Godown', 'Products in stock', ''],
          rows: [
            for (var i = 0; i < list.length; i++)
              [
                sno(i),
                Text(str(list[i]['name']), style: ts(w: FontWeight.w700)),
                '${maps(db['products']).where((p) => stockQty(db, p['id'], str(list[i]['id'])) > 0).length}',
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Btn('Rename', icon: 'Pencil', sm: true, onTap: () => rename(list[i])),
                  const SizedBox(width: 6),
                  i > 0 ? Btn.bad('Remove', icon: 'Trash', sm: true, onTap: () => del(list[i])) : const Tag('Default'),
                ]),
              ]
          ],
        ),
        const SizedBox(height: 6),
        Text('Purchases choose the godown goods arrive in; challan lines choose the godown goods leave from. Move stock with Transfer on Products & Stocks.',
            style: ts(size: Z.fsXs, color: C.mu)),
      ]),
    );
  }
}
