// Round 183 / 184: the final check of a Receipt, Payment, Bank Transfer or General Entry the AI read from a Receipt chat message (Receipt chat → Dispatch → AI thread).
//
// Shown INSIDE the AI's last message of the thread, like the challan's (round 100): Party, Account, Amount, Date,
// Received in, Cheque no and Note – the boxes of the manual Receipt form. Two buttons:
//   • Create – the receipt is saved as shown (the same voucher as the manual Receipt form)
//   • Make Any Changes – the same card becomes a form (party, account, amount, date, received in, cheque no, note),
//     then Create. The changes go to the server with the save and are checked like the AI Assistant's final form.
import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart' show money;
import '../ui/theme.dart';
import '../ui/widgets.dart';

class ReceiptReview extends StatefulWidget {
  final M form;
  final void Function(M? result) onDone;
  final bool enabled;
  const ReceiptReview({super.key, required this.form, required this.onDone, this.enabled = true});
  @override
  State<ReceiptReview> createState() => _ReceiptReviewState();
}

class _ReceiptReviewState extends State<ReceiptReview> {
  bool edit = false;
  late final List<M> fields = maps(widget.form['fields']);
  late final Map<String, String> v0 = {for (final f in fields) str(f['key']): str(f['value'])};
  late Map<String, String> v = {...v0};
  String get mod => str(widget.form['module']).ifEmpty('Receipt');

  M? _f(String k) => fields.where((f) => str(f['key']) == k).firstOrNull;
  List<List<String>> _opts(String k) => [for (final o in asList(_f(k)?['options'])) if (o is List && o.isNotEmpty) [str(o[0]), str(o.length > 1 ? o[1] : o[0])]];

  /// round 184: a field with [when] (General Entry: To party / Expense category …) only while its field has one of the values
  bool _on(M f) {
    final w = asMap(f['when']);
    if (w.isEmpty) return true;
    final cur = (v[str(w['key'])] ?? '').toLowerCase();
    return asList(w['values']).any((x) => str(x).toLowerCase() == cur);
  }

  List<M> get shown => [for (final f in fields) if (_on(f) && (str(f['key']) != 'chequeNo' || cheque || (v['chequeNo'] ?? '').isNotEmpty)) f];

  /// a dropdown value as the user reads it ("HDFC Bank · balance ₹…" → "HDFC Bank")
  String _shown(String k) {
    final val = v[k] ?? '';
    if (val.isEmpty) return '';
    final o = _opts(k).where((o) => o[0] == val).firstOrNull;
    if (o != null) return k == 'bill' || k == 'kind' ? o[1] : o[1].split(' · ').first;
    if (str(_f(k)?['type']) == 'date' || k == 'date') return fmtDay(val);
    if (str(_f(k)?['type']) == 'amount' || k == 'amount') return money(n0(val.replaceAll(',', '')));
    return val;
  }

  static String fmtDay(String d) => RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(d) ? '${d.substring(8, 10)}-${d.substring(5, 7)}-${d.substring(0, 4)}' : d;
  bool get cheque => (v['mode'] ?? '').toLowerCase() == 'cheque';
  static String _label(String l) => l.replaceAll(RegExp(r'\s*\(₹\)'), '');

  List<String> get problems => [
        for (final f in shown)
          if ((f['req'] == true || str(f['key']) == 'amount') && (v[str(f['key'])] ?? '').trim().isEmpty) 'Enter ${_label(str(f['label']))}',
        if (_f('amount') != null && (v['amount'] ?? '').trim().isNotEmpty && !(n0((v['amount'] ?? '').replaceAll(',', '')) > 0)) 'Enter the amount',
        if (cheque && _f('chequeNo') != null && (v['chequeNo'] ?? '').trim().isEmpty) 'Enter the cheque number',
      ];

  Widget _kv(String k, String val, {bool strong = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 110, child: Text(k, style: ts(size: 12.5, color: C.mu))),
          Expanded(child: Text(val.isEmpty ? '—' : val, style: ts(size: strong ? 15 : 13.5, w: strong ? FontWeight.w800 : FontWeight.w600))),
        ]),
      );

  Widget _view() {
    final warn = [for (final f in fields) if (str(f['error']).isNotEmpty) str(f['error'])];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Container(
        key: const ValueKey('rcpReviewBox'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final f in shown)
            if (str(f['key']) != 'note' || (v['note'] ?? '').isNotEmpty) _kv(_label(str(f['label'])), _shown(str(f['key'])), strong: str(f['key']) == 'amount'),
        ]),
      ),
      if (warn.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(warn.join(' · '), style: ts(size: 12.5, color: C.bad))),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        Btn.primary('Create', key: const ValueKey('rcpCreate'), icon: 'Save', onTap: widget.enabled ? () => widget.onDone({'action': 'save'}) : null),
        Btn('Make Any Changes', key: const ValueKey('rcpChange'), icon: 'Pencil', onTap: widget.enabled ? () => setState(() => edit = true) : null),
      ]),
    ]);
  }

  Widget _box(M f, double w, bool narrow) {
    final k = str(f['key']), label = _label(str(f['label'])), type = str(f['type']);
    final o = _opts(k);
    if (o.isNotEmpty || type == 'select') {
      final cur = v[k] ?? '';
      return SizedBox(
        width: k == 'customer' || k == 'supplier' || k == 'from' || k == 'to' ? (narrow ? double.infinity : 492) : w,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(label, style: ts(size: 12.5, w: FontWeight.w600, color: C.tx2)),
          const SizedBox(height: 4),
          Combo(key: ValueKey('rcp-$k'), v: cur, ns: true, c: (x) => setState(() => v[k] = x), o: [if (cur.isNotEmpty && !o.any((x) => x[0] == cur)) [cur, cur], ...o], ph: label),
        ]),
      );
    }
    if (type == 'date' || k == 'date') return SizedBox(width: w, child: Fld(key: ValueKey('rcp-$k'), l: label, v: v[k] ?? '', t: 'date', minDate: Api.entryMinDate, c: (x) => setState(() => v[k] = x)));
    final num = type == 'amount' || k == 'amount';
    return SizedBox(
      width: k == 'note' || type == 'note' ? (narrow ? double.infinity : 492) : w,
      child: Fld(key: ValueKey(k == 'amount' ? 'rcp-amount' : k == 'chequeNo' ? 'rcp-chq' : 'rcp-$k'), l: num ? '$label (₹)' : label, v: v[k] ?? '', t: num ? 'number' : 'text', c: (x) => setState(() => v[k] = x)),
    );
  }

  Widget _edit(bool narrow) {
    final probs = problems;
    final w = narrow ? double.infinity : 240.0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Wrap(spacing: 12, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.end, children: [for (final f in shown) _box(f, w, narrow)]),
      if (probs.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(probs.join(' · '), style: ts(size: 12.5, color: C.bad))),
      const SizedBox(height: 14),
      Wrap(spacing: 8, runSpacing: 8, children: [
        Btn.primary('Create', key: const ValueKey('rcpSaveEdits'), icon: 'Save', onTap: probs.isEmpty && widget.enabled
            ? () => widget.onDone({
                  'action': 'edits',
                  'edits': {'fields': {for (final f in fields) str(f['key']): (v[str(f['key'])] ?? '').trim()}},
                })
            : null),
        Btn('Cancel changes', icon: 'X', onTap: () => setState(() {
          edit = false;
          v = {...v0};
        })),
      ]),
    ]);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (_, c) {
        final narrow = (c.maxWidth.isFinite ? c.maxWidth : MediaQuery.sizeOf(context).width) < 560;
        return edit ? _edit(narrow) : _view();
      });
}
