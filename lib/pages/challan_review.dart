// Round 100: the final confirmation of a challan the AI read (Pending Orders / SPH Orders → AI thread).
//
// Shown INSIDE the AI's last message of the thread (no pop-up, no new screen): party, date, bill type and every product line with
// its qty, rate and amount, and the totals – only the details, no long instructions. Two buttons:
//   • Create (or "Checked – Create" when the AI was not sure about some lines – those are listed in the window)
//   • round 133: Create + Print – the challan is created, then its print opens by itself with 2 copies
//   • Make Any Changes – the same card becomes a form: party, date, bill type and the product lines (product, qty,
//     rate, add / remove) can be changed, then Save. The changes go to the server with the save, through the same
//     checks as the AI Assistant's final form.
// "Try Again" stays in the thread itself (it reads the order again), not in this window.
import 'package:flutter/material.dart';
import '../app/ctl.dart' show store;
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/party_rates.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

/// what the window returns: {'action': 'save'} or {'action': 'edits', 'edits': {fields, lines, inc}}; null = closed
Future<M?> openChallanReview(M form, {List<String> checks = const [], String source = 'photo'}) => openModal<M>(
      (ctx) => ChallanReview(form: form, checks: checks, source: source, onDone: (r) => Navigator.of(ctx).pop(r)),
      title: 'Confirm challan',
      maxWidth: 760,
    );

class ChallanReview extends StatefulWidget {
  final M form;
  final List<String> checks;
  final String source;
  final void Function(M? result) onDone;
  final bool enabled;
  const ChallanReview({super.key, required this.form, required this.onDone, this.checks = const [], this.source = 'photo', this.enabled = true});
  @override
  State<ChallanReview> createState() => _ChallanReviewState();
}

class _ChallanReviewState extends State<ChallanReview> {
  @override
  void initState() {
    super.initState();
    PartyRates.load(); // round 156: the party-wise rates (for a product picked here)
  }

  bool edit = false;
  int _seq = 0;
  late List<M> fields = maps(widget.form['fields']);
  late final Map<String, String> v0 = {for (final f in fields) if (str(f['type']) != 'items') str(f['key']): str(f['value'])};
  late Map<String, String> v = {...v0};
  late final List<Map<String, String>> lines0 = () {
    final f = fields.where((f) => str(f['type']) == 'items' || str(f['key']) == 'items').firstOrNull;
    return [
      for (final x in maps(f?['lines']))
        if (str(x['product']).trim().isNotEmpty)
          {'id': '${_seq++}', 'product': str(x['product']), 'qty': str(x['qty']), 'rate': str(x['rate']), 'gst': str(x['gst']), 'unit': str(x['unit']), if (n0(x['sq']) > 0) 'sq': numRaw(n0(x['sq']))} // round 107: full sq.ft per piece,
    ];
  }();
  late List<Map<String, String>> lines = [for (final l in lines0) {...l}];
  late bool inc = widget.form['inc'] != false;

  List<String> get products => asList(widget.form['products']).map(str).toList();
  M? _field(String k) => fields.where((f) => str(f['key']) == k).firstOrNull;
  bool get gstBill {
    final b = (v['bill'] ?? '').toUpperCase();
    return b.isEmpty ? widget.form['gstBill'] == true : b.contains('GST') || b.contains('TAX');
  }

  bool get incOn => gstBill && widget.form['incSwitch'] != false && inc;
  double _sq(Map l) => n0(l['sq']) > 0 ? n0(l['sq']).toDouble() : 1;
  String get _discRaw => (v['disc'] ?? '').replaceAll(RegExp(r'[₹,\s]'), '');
  double get discPct => _discRaw.endsWith('%') ? n0(_discRaw.substring(0, _discRaw.length - 1)) : 0;
  double get discAmt => _discRaw.endsWith('%') ? 0 : n0(_discRaw);
  bool get claimOn => (v['discType'] ?? '').toLowerCase().startsWith('claim');
  double get otherExp => n0((v['otherExp'] ?? '').replaceAll(',', ''));
  List<Map<String, String>> get filled => lines.where((l) => str(l['product']).trim().isNotEmpty).toList();

  Calc get k => calc({
        'bill': gstBill ? 'GST' : 'CASH',
        if (otherExp > 0) 'dlv': otherExp,
        if (otherExp > 0 && gstBill) 'dlvGst': filled.fold(0.0, (a, l) => n0(l['gst']) > a ? n0(l['gst']) : a),
        if (incOn) 'inc': true,
        if (widget.form['ro'] == true) 'ro': true,
        if (discPct > 0) 'discPct': discPct else if (discAmt > 0) 'disc': discAmt,
        if ((discPct > 0 || discAmt > 0) && claimOn) 'claim': true,
        'items': [
          for (final l in filled) {'qty': n0(l['qty']) * _sq(l), 'rate': incOn ? n0(l['rate']) / (1 + n0(l['gst']) / 100) : n0(l['rate']), 'gst': gstBill ? n0(l['gst']) : 0},
        ],
      });

  String _billTx(String b) => b.toUpperCase() == 'GST' || b.toUpperCase().contains('TAX') ? 'Tax Challan (GST)' : (b.toUpperCase() == 'CASH' || b.toUpperCase().contains('STP') ? 'STP Challan' : b);

  List<String> get problems => [
        if ((_field('customer') ?? _field('party')) != null && (v['customer'] ?? v['party'] ?? '').trim().isEmpty) 'Pick the party',
        if (filled.isEmpty) 'Add at least one product',
        for (var i = 0; i < lines.length; i++)
          if (str(lines[i]['product']).trim().isNotEmpty && !(n0(lines[i]['qty']) > 0)) 'Line ${i + 1}: enter the qty',
      ];

  // round 133: Create, or Create + Print (the challan is made first, then its print opens with 2 copies)
  void _save({bool print = false}) {
    if (!widget.enabled) return;
    // round 140: the date was changed with "Change date" → saved with that date (as a change, like Make Any Changes)
    if ((v['date'] ?? '') != (v0['date'] ?? '') && _field('date') != null) return _saveEdits(print: print);
    widget.onDone({'action': 'save', if (print) 'print': true});
  }

  /// round 140: Pending Challan / SPH Orders – the challan date is the date of the chat message; another date can be
  /// picked here before Create (no need to open Make Any Changes)
  Future<void> _pickDate() async {
    final min = DateTime.tryParse(Api.entryMinDate) ?? DateTime(2000);
    final now = istNow();
    var init = DateTime.tryParse(v['date'] ?? '') ?? DateTime(now.year, now.month, now.day);
    final last = DateTime(now.year + 1, 12, 31);
    if (init.isBefore(min)) init = min;
    if (init.isAfter(last)) init = last;
    final d = await showDatePicker(context: context, initialDate: init, firstDate: min.isAfter(last) ? last : min, lastDate: last, helpText: 'Challan date');
    if (d == null || !mounted) return;
    setState(() => v['date'] = ymd(d));
  }

  String get _orderDate => str(widget.form['orderDate']);

  Widget _dateRow() {
    final d = v['date'] ?? '';
    final fromChat = _orderDate.isNotEmpty && d == _orderDate;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        SizedBox(width: 92, child: Text('Date', style: ts(size: 12.5, color: C.mu))),
        Flexible(child: Text(d.isEmpty ? '—' : fmtD(d), style: ts(size: 13.5, w: FontWeight.w600))),
        if (fromChat) ...[const SizedBox(width: 6), Flexible(child: Text('(date of the chat message)', overflow: TextOverflow.ellipsis, style: ts(size: 11.5, color: C.mu)))],
        if (d.isNotEmpty && _orderDate.isNotEmpty && !fromChat) ...[const SizedBox(width: 6), Flexible(child: Text('(changed)', style: ts(size: 11.5, color: C.warn)))],
        if (_field('date') != null && widget.enabled) ...[
          const SizedBox(width: 10),
          LinkBtn('Change date', key: const ValueKey('reviewChangeDate'), onTap: _pickDate),
        ],
      ]),
    );
  }

  void _saveEdits({bool print = false}) {
    if (problems.isNotEmpty || !widget.enabled) return;
    widget.onDone({
      'action': 'edits',
      if (print) 'print': true,
      'edits': {
        'fields': {for (final f in fields) if (str(f['type']) != 'items' && str(f['key']) != 'items') str(f['key']): (v[str(f['key'])] ?? '').trim()},
        'lines': [for (final l in filled) {'product': str(l['product']).trim(), 'qty': str(l['qty']).trim(), 'rate': str(l['rate']).trim(), 'gst': str(l['gst']).trim()}],
        if (widget.form['incSwitch'] == true) 'inc': inc,
      },
    });
  }

  void _pickProduct(Map<String, String> l, String name) {
    l['product'] = name;
    final db = store.db;
    final p = db == null ? null : productsOf(db).where((q) => str(q['name']) == name).firstOrNull;
    if (p == null) return;
    final per = aiSqPer(p);
    l['unit'] = per > 0 ? aiPieceUnit(p) : str(p['unit']);
    if (per > 0) {
      l['sq'] = numRaw(per); // round 107
    } else {
      l.remove('sq');
    }
    l['gst'] = str(p['gst']);
    // round 156: the party's own rate of the product (Party-Wise Product Rates), else the selling price
    final pr = PartyRates.rateOfNamed(partiesOf(db!), v['customer'] ?? v['party'] ?? '', p['id']);
    final sv = pr ?? (n0(p['sell']) > 0 ? n0(p['sell']).toDouble() : 0.0);
    if (str(l['rate']).trim().isEmpty && sv > 0) l['rate'] = numStr(sv);
  }

  // ── pieces ──
  Widget _kv(String k, String val, {bool strong = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 92, child: Text(k, style: ts(size: 12.5, color: C.mu))),
          Expanded(child: Text(val.isEmpty ? '—' : val, style: ts(size: 13.5, w: strong ? FontWeight.w700 : FontWeight.w600))),
        ]),
      );

  Widget _box(Widget child, {Color? bg, Color? bd}) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: bg ?? C.card, border: Border.all(color: bd ?? C.bd), borderRadius: BorderRadius.circular(10)),
        child: child,
      );

  String _qtyTx(Map<String, String> l) {
    final q = n0(l['qty']);
    if (!(q > 0)) return 'no qty';
    final u = str(l['unit']);
    return '${numStr(q)}${u.isNotEmpty ? ' $u' : ''}';
  }

  Widget _lineView(int i, Map<String, String> l, bool narrow) {
    final q = n0(l['qty']), r = n0(l['rate']), sq = n0(l['sq']);
    final amt = r2(q * _sq(l) * r);
    final sub = [
      if (sq > 0 && q > 0) '${numStr(r2(q * sq))} sq.ft${r > 0 ? ' × ₹${numStr(r)}/sq.ft' : ''}',
      if (gstBill && str(l['gst']).isNotEmpty) 'GST ${l['gst']}%',
    ].join(' · ');
    final name = Text('${i + 1}. ${l['product']}', style: ts(size: 13.5, w: FontWeight.w600));
    final qty = Text(_qtyTx(l), textAlign: narrow ? TextAlign.left : TextAlign.right, style: ts(size: 13, color: q > 0 ? C.tx : C.bad, w: q > 0 ? FontWeight.w400 : FontWeight.w700));
    final rate = Text(r > 0 ? '₹${numStr(r)}${sq > 0 ? '/sq.ft' : ''}' : 'at approval', textAlign: TextAlign.right, style: ts(size: 13, color: r > 0 ? C.tx : C.mu));
    final am = Text(r > 0 && q > 0 ? money(amt) : '—', textAlign: TextAlign.right, style: ts(size: 13.5, w: FontWeight.w700));
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.bd))),
      child: narrow
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [Expanded(child: name), am]),
              const SizedBox(height: 2),
              Row(children: [Expanded(child: qty), rate]),
              if (sub.isNotEmpty) Text(sub, style: ts(size: 11.5, color: C.mu)),
            ])
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [Expanded(child: name), SizedBox(width: 120, child: qty), SizedBox(width: 110, child: rate), SizedBox(width: 110, child: am)]),
              if (sub.isNotEmpty) Padding(padding: const EdgeInsets.only(left: 16, top: 1), child: Text(sub, style: ts(size: 11.5, color: C.mu))),
            ]),
    );
  }

  Widget _totals() {
    final kk = k;
    final totQ = filled.fold(0.0, (a, l) => a + n0(l['qty']));
    Widget row(String a, String b, {bool big = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(a, style: ts(size: big ? 14.5 : 13, w: big ? FontWeight.w700 : FontWeight.w400, color: big ? C.tx : C.tx2))),
            Text(b, style: ts(size: big ? 16 : 13, w: big ? FontWeight.w800 : FontWeight.w600)),
          ]),
        );
    return _box(Column(children: [
      row('Total qty', numStr(r2(totQ))),
      if (kk.disc.abs() > 0.004) row(kk.disc > 0 ? 'Discount' : 'Claim', '${kk.disc > 0 ? '− ' : '+ '}${money(kk.disc.abs())}'),
      if (otherExp > 0) row('Freight', money(otherExp)),
      row(gstBill ? 'Taxable value' : 'Sub total', money(kk.taxable)),
      if (gstBill && kk.tax > 0) row(incOn ? 'GST (incl.)' : 'GST', money(kk.tax)),
      if (kk.ro.abs() > 0.004) row('Round off', '${kk.ro > 0 ? '+ ' : '− '}${money(kk.ro.abs())}'),
      Divider(height: 14, color: C.bd),
      row('Total', money(kk.total), big: true),
    ]));
  }

  Widget _checks() => _box(
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Ic('AlertTriangle', size: 15, color: C.warn), const SizedBox(width: 6), Text('Please check these with the ${widget.source}', style: ts(size: 13, w: FontWeight.w700, color: C.warn))]),
          const SizedBox(height: 4),
          for (final c in widget.checks.take(12)) Padding(padding: const EdgeInsets.only(top: 2), child: Text('• $c', style: ts(size: 12.5))),
          if (widget.checks.length > 12) Text('… +${widget.checks.length - 12}', style: ts(size: 12.5, color: C.mu)),
        ]),
        bg: C.warnBg,
        bd: C.warnBd,
      );

  // ── view ──
  Widget _view(bool narrow) {
    final party = v['customer'] ?? v['party'] ?? '';
    final extras = <(String, String)>[
      if ((v['vehicle'] ?? '').isNotEmpty) ('Vehicle', v['vehicle']!),
      if ((v['driver'] ?? '').isNotEmpty) ('Driver', v['driver']!),
      if ((v['project'] ?? '').isNotEmpty) ('Project', v['project']!),
      if ((v['note'] ?? '').isNotEmpty) ('Note', v['note']!),
    ];
    final need = widget.checks.isNotEmpty;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      _box(Column(children: [
        _kv('Party', party, strong: true),
        _dateRow(), // round 140: the chat message date, with Change date
        _kv('Bill type', _billTx(v['bill'] ?? '') + (gstBill ? (incOn ? ' · rates incl. GST' : ' · GST added') : '')),
        for (final e in extras) _kv(e.$1, e.$2),
      ])),
      const SizedBox(height: 12),
      Text('Products (${filled.length})', style: ts(size: 13, w: FontWeight.w700, color: C.tx2)),
      if (!narrow)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(children: [
            Expanded(child: Text('Product', style: ts(size: 11.5, color: C.mu, w: FontWeight.w600))),
            SizedBox(width: 120, child: Text('Qty', textAlign: TextAlign.right, style: ts(size: 11.5, color: C.mu, w: FontWeight.w600))),
            SizedBox(width: 110, child: Text('Rate', textAlign: TextAlign.right, style: ts(size: 11.5, color: C.mu, w: FontWeight.w600))),
            SizedBox(width: 110, child: Text('Amount', textAlign: TextAlign.right, style: ts(size: 11.5, color: C.mu, w: FontWeight.w600))),
          ]),
        ),
      for (var i = 0; i < filled.length; i++) _lineView(i, filled[i], narrow),
      const SizedBox(height: 12),
      _totals(),
      if (need) ...[const SizedBox(height: 12), _checks()],
      const SizedBox(height: 16),
      Wrap(spacing: 8, runSpacing: 8, children: [
        Btn.primary(need ? 'Checked – Create' : 'Create', key: const ValueKey('reviewSave'), icon: need ? 'CheckCircle' : 'Save', onTap: widget.enabled ? _save : null),
        Btn.primary(need ? 'Checked – Create + Print' : 'Create + Print', key: const ValueKey('reviewSavePrint'), icon: 'Printer', tip: 'Create the challan, then print it (2 copies)', onTap: widget.enabled ? () => _save(print: true) : null),
        Btn('Make Any Changes', key: const ValueKey('reviewChange'), icon: 'Pencil', onTap: widget.enabled ? () => setState(() => edit = true) : null),
      ]),
    ]);
  }

  // ── edit ──
  Widget _num(String key, Map<String, String> l, String ph) => TextFormField(
        key: ValueKey('rv-$key-${l['id']}'),
        initialValue: str(l[key]),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: ts(size: 13.5),
        decoration: InputDecoration(
          isDense: true,
          hintText: ph,
          prefixText: key == 'rate' ? '₹ ' : null,
          suffixText: key == 'qty' && str(l['unit']).isNotEmpty ? str(l['unit']) : (key == 'rate' && n0(l['sq']) > 0 ? '/sq.ft' : null),
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: C.bdIn)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: C.bdIn)),
        ),
        onChanged: (x) => setState(() => l[key] = x),
      );

  Widget _lineEdit(int i, bool narrow) {
    final l = lines[i];
    final p = str(l['product']);
    final prod = Combo(
      key: ValueKey('rv-prod-${l['id']}'),
      v: p,
      ns: true,
      c: (x) => setState(() => _pickProduct(l, x)),
      o: [
        if (p.isNotEmpty && !products.contains(p)) [p, p],
        for (final n in products) [n, n],
      ],
      ph: 'Product name',
    );
    final del = IconButton(
      tooltip: 'Remove this product',
      visualDensity: VisualDensity.compact,
      icon: Ic('Trash', size: 16, color: C.mu),
      onPressed: () => setState(() => lines.removeAt(i)),
    );
    final q = n0(l['qty']), sq = n0(l['sq']), r = n0(l['rate']);
    final note = [
      if (sq > 0 && q > 0) '${numStr(r2(q * sq))} sq.ft',
      if (q > 0 && r > 0) money(r2(q * _sq(l) * r)),
    ].join(' · ');
    // round 157: each product line shows its number (1, 2, 3 …)
    final no = SizedBox(width: 30, child: Text('${i + 1}.', key: ValueKey('rv-no-$i'), style: ts(size: 13, w: FontWeight.w700, color: C.tx2)));
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(8, 8, 4, 6),
      decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (narrow) ...[
          Row(children: [no, Expanded(child: prod), del]),
          const SizedBox(height: 4),
          Row(children: [Expanded(child: _num('qty', l, 'Qty')), const SizedBox(width: 6), Expanded(child: _num('rate', l, 'Rate')), const SizedBox(width: 40)]),
        ] else
          Row(children: [no, Expanded(child: prod), const SizedBox(width: 6), SizedBox(width: 120, child: _num('qty', l, 'Qty')), const SizedBox(width: 6), SizedBox(width: 130, child: _num('rate', l, 'Rate')), del]),
        if (note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3, left: 2), child: Text(note, style: ts(size: 11.5, color: C.mu))),
      ]),
    );
  }

  Widget _edit(bool narrow) {
    final pf = _field('customer') ?? _field('party');
    final pk = pf == null ? '' : str(pf['key']);
    final pOpts = pf == null ? const <List<String>>[] : [for (final o in asList(pf['options'])) if (o is List && o.isNotEmpty) [str(o[0]), str(o.length > 1 ? o[1] : o[0])]];
    final probs = problems;
    final bf = _field('bill');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (pf != null) ...[
        Text('Party', style: ts(size: 12.5, w: FontWeight.w600, color: C.tx2)),
        const SizedBox(height: 4),
        Combo(
          key: const ValueKey('rv-party'),
          v: v[pk] ?? '',
          ns: true,
          c: (x) => setState(() => v[pk] = x),
          o: [
            if ((v[pk] ?? '').isNotEmpty && !pOpts.any((o) => o[0] == v[pk])) [v[pk]!, v[pk]!],
            ...pOpts,
          ],
          ph: 'Party name',
        ),
        const SizedBox(height: 10),
      ],
      Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.end, children: [
        if (_field('date') != null) SizedBox(width: narrow ? double.infinity : 220, child: Fld(l: 'Date', v: v['date'] ?? '', t: 'date', minDate: Api.entryMinDate, c: (x) => setState(() => v['date'] = x))),
        if (bf != null)
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text('Bill type', style: ts(size: 12.5, w: FontWeight.w600, color: C.tx2)),
            const SizedBox(height: 4),
            Seg(v: (v['bill'] ?? '').toUpperCase().contains('GST') || (v['bill'] ?? '').toUpperCase().contains('TAX') ? 'GST' : ((v['bill'] ?? '').isEmpty ? '' : 'CASH'), c: (x) => setState(() => v['bill'] = x), o: billOpts(const [['GST', 'Tax Challan'], ['CASH', 'STP Challan']], (v['bill'] ?? '').toUpperCase())),
          ]),
      ]),
      const SizedBox(height: 12),
      Text('Products (${lines.length})', key: const ValueKey('rv-count'), style: ts(size: 12.5, w: FontWeight.w600, color: C.tx2)),
      const SizedBox(height: 6),
      for (var i = 0; i < lines.length; i++) _lineEdit(i, narrow),
      Align(
        alignment: Alignment.centerLeft,
        child: Btn('Add product', key: const ValueKey('rv-add'), icon: 'Plus', sm: true, onTap: () => setState(() => lines.add({'id': '${_seq++}', 'product': '', 'qty': '', 'rate': '', 'gst': ''}))),
      ),
      const SizedBox(height: 12),
      _totals(),
      if (probs.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(probs.join(' · '), style: ts(size: 12.5, color: C.bad))),
      const SizedBox(height: 16),
      Wrap(spacing: 8, runSpacing: 8, children: [
        Btn.primary('Create', key: const ValueKey('reviewSaveEdits'), icon: 'Save', onTap: probs.isEmpty && widget.enabled ? _saveEdits : null),
        Btn.primary('Create + Print', key: const ValueKey('reviewSaveEditsPrint'), icon: 'Printer', tip: 'Create the challan, then print it (2 copies)', onTap: probs.isEmpty && widget.enabled ? () => _saveEdits(print: true) : null),
        Btn('Cancel changes', icon: 'X', onTap: () => setState(() {
          edit = false;
          v = {...v0};
          lines = [for (final l in lines0) {...l}];
        })),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, c) {
        final narrow = (c.maxWidth.isFinite ? c.maxWidth : MediaQuery.sizeOf(context).width) < 560;
        return edit ? _edit(narrow) : _view(narrow);
      });
}
