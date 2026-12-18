// Round 32: the party selection page (New Challan customer, New Purchase supplier, New Receipt customer). It lists
// both Debtors (customers) and Creditors (suppliers) with the type clearly shown on every card, a search box and
// All / Debtors / Creditors tabs. Tapping a party returns its id. The parties come from the book already in the app,
// so searching makes no API call.
import 'package:flutter/material.dart';

import '../app/ctl.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/search.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

/// Debtor (customer) or Creditor (supplier)
String partyKind(M? p) => p?['type'] == 'Supplier' ? 'Creditor' : 'Debtor';

Widget partyKindTag(M? p) {
  final cred = p?['type'] == 'Supplier';
  return Tag(
    cred ? 'Creditor' : 'Debtor',
    icon: cred ? 'Truck' : 'Users',
    fg: cred ? C.warn : C.ok,
    bg: cred ? C.warnBg : C.okBg,
    border: cred ? C.warnBd : C.okBd,
  );
}

/// [prefer] 'Customer' or 'Supplier': that type is listed first (both are always shown)
Future<String?> pickPartyPage({String title = 'Select party', String current = '', String prefer = 'Customer', void Function()? onNew, bool allowAll = false, Set<String> exclude = const {}}) =>
    openModal<String>(
      (ctx) => PartyPicker(current: current, prefer: prefer, onNew: onNew, allowAll: allowAll, exclude: exclude),
      title: title,
      page: true,
      maxWidth: 640,
    );

/// the CHOSEN party shown like a form field; tapping it opens the selection page
class PartyBox extends StatelessWidget {
  final String l, v, title, prefer;
  final void Function(String) c;
  final bool req;
  final String? e, hint;
  final void Function()? onNew;
  /// round 41: parties that may not be picked here (General Entry: the From party is never a Paid To party)
  final Set<String> exclude;
  /// round 141 (desktop entry form): the cursor starts on this party box when the form opens, and its list opens
  final bool first;
  const PartyBox({
    super.key,
    required this.l,
    required this.v,
    required this.c,
    this.title = 'Select party',
    this.prefer = 'Customer',
    this.req = false,
    this.e,
    this.hint,
    this.onNew,
    this.exclude = const {},
    this.first = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = v.isEmpty ? null : partyById(store.db!, v);
    // round 102: in a desktop entry form the party is a type-to-search dropdown (keyboard only, like Tally)
    if (EntryKeys.of(context) != null) return _keyBox(context);
    Future<void> open() async {
      final id = await pickPartyPage(title: title, current: v, prefer: prefer, onNew: onNew, exclude: exclude);
      if (id != null) c(id);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: l, style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2)),
                if (req) TextSpan(text: ' *', style: ts(size: Z.fsSm, color: C.bad)),
              ],
            ),
          ),
          const SizedBox(height: 5),
          Material(
            color: p == null ? C.acSoft : C.card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: e != null ? C.bad : (p == null ? C.ac.withValues(alpha: .5) : C.bdIn)),
            ),
            child: InkWell(mouseCursor: kClick, 
              borderRadius: BorderRadius.circular(8),
              onTap: open,
              child: Container(
                constraints: BoxConstraints(minHeight: Z.hIn),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                child: Row(
                  children: [
                    Ic(p == null ? 'Search' : (p['type'] == 'Supplier' ? 'Truck' : 'Users'), size: 15, color: p == null ? C.acIc : C.mu),
                    const SizedBox(width: 8),
                    Expanded(
                      child: p == null
                          ? Text('Tap to select ${l.toLowerCase()}', style: ts(color: C.acTx, w: FontWeight.w600))
                          : Text(str(p['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w600)),
                    ),
                    if (p != null) ...[const SizedBox(width: 6), partyKindTag(p)],
                    const SizedBox(width: 6),
                    Ic('ChevronRight', size: 15, color: C.mu),
                  ],
                ),
              ),
            ),
          ),
          if (e != null)
            Padding(padding: const EdgeInsets.only(top: 3), child: Text(e!, style: ts(size: Z.fsXs, color: C.bad)))
          else if (hint != null)
            Padding(padding: const EdgeInsets.only(top: 3), child: Text(hint!, style: ts(size: Z.fsXs, color: C.mu))),
        ],
      ),
    );
  }
}

extension on PartyBox {
  Widget _keyBox(BuildContext context) {
    final db = store.db!;
    final want = prefer == 'Supplier';
    final all = partiesOf(db).where((p) => (!truthy(p['inactive']) || str(p['id']) == v) && !exclude.contains(str(p['id']))).toList()
      ..sort((a, b) {
        final ta = (a['type'] == 'Supplier') == want ? 0 : 1, tb = (b['type'] == 'Supplier') == want ? 0 : 1;
        return ta != tb ? ta - tb : str(a['name']).toLowerCase().compareTo(str(b['name']).toLowerCase());
      });
    final o = [
      for (final p in all)
        [
          str(p['id']),
          str(p['name']),
          [partyKind(p), str(p['code']), str(p['mobile']), str(p['city'])].where((x) => x.isNotEmpty).join(' · '),
        ],
      if (onNew != null) ['__new', '+ New party', 'Add a party that is not in the list'],
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: l, style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2)),
                if (req) TextSpan(text: ' *', style: ts(size: Z.fsSm, color: C.bad)),
              ],
            ),
          ),
          const SizedBox(height: 5),
          Combo(v: v, c: c, o: o, ns: true, ph: 'Type to search ${l.toLowerCase()}', err: e != null, onNew: onNew, first: first),
          if (e != null)
            Padding(padding: const EdgeInsets.only(top: 3), child: Text(e!, style: ts(size: Z.fsXs, color: C.bad)))
          else if (hint != null)
            Padding(padding: const EdgeInsets.only(top: 3), child: Text(hint!, style: ts(size: Z.fsXs, color: C.mu))),
        ],
      ),
    );
  }
}

class PartyPicker extends StatefulWidget {
  final String current, prefer;
  final void Function()? onNew;
  /// round 34: filters – an "All parties" row on top that returns '' (no party filter)
  final bool allowAll;
  final Set<String> exclude;
  const PartyPicker({super.key, this.current = '', this.prefer = 'Customer', this.onNew, this.allowAll = false, this.exclude = const {}});
  @override
  State<PartyPicker> createState() => _PartyPickerState();
}

class _PartyPickerState extends State<PartyPicker> {
  String q = '', tab = '';
  int show = 40;

  @override
  Widget build(BuildContext context) {
    final db = store.db!;
    final all = partiesOf(db).where((p) => !truthy(p['inactive']) && !widget.exclude.contains(str(p['id']))).toList();
    final want = widget.prefer == 'Supplier';
    var list = all.where((p) => tab.isEmpty || (tab == 'Creditor') == (p['type'] == 'Supplier')).toList();
    if (q.trim().isNotEmpty) {
      list = smartFilter(list, q, (p) => '${p['name']} ${p['company']} ${p['code']} ${p['mobile']} ${p['altMobile'] ?? ''} ${p['altMobile2'] ?? ''} ${partyGroup(p)} ${p['city']}');
    } else {
      list.sort((a, b) {
        final ta = (a['type'] == 'Supplier') == want ? 0 : 1, tb = (b['type'] == 'Supplier') == want ? 0 : 1;
        return ta != tb ? ta - tb : str(a['name']).toLowerCase().compareTo(str(b['name']).toLowerCase());
      });
    }
    final nD = all.where((p) => p['type'] != 'Supplier').length, nC = all.length - nD;
    final shown = list.take(show).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: SearchIn(v: q, c: (v) => setState(() { q = v; show = 40; }), ph: 'Search name, code, mobile or area', maxWidth: 1000, ms: 150)),
            if (widget.onNew != null) ...[
              const SizedBox(width: 8),
              Btn.primary('New', icon: 'UserPlus', onTap: () {
                Navigator.of(context).pop();
                widget.onNew!();
              }),
            ],
          ],
        ),
        const SizedBox(height: 8),
        TabsBar(
          v: tab,
          c: (v) => setState(() { tab = v; show = 40; }),
          o: [
            ['', 'All · ${all.length}'],
            ['Debtor', 'Debtors · $nD'],
            ['Creditor', 'Creditors · $nC'],
          ],
        ),
        if (widget.allowAll && q.trim().isEmpty) _allCard(),
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 30),
            child: Text('No party found', textAlign: TextAlign.center, style: ts(color: C.mu)),
          ),
        for (final p in shown) _card(p),
        // round 34: no "Show more" button – the next 40 load by themselves when you scroll to the end
        if (list.length > 40)
          MoreOnScroll(page: (show / 40).ceil(), pages: (list.length / 40).ceil(), total: list.length, onPage: (p) => setState(() => show = p * 40)),
      ],
    );
  }

  Widget _allCard() {
    final sel = widget.current.isEmpty;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: sel ? C.acSoft : C.card,
        border: Border.all(color: sel ? C.ac : C.bdCard),
        borderRadius: BorderRadius.circular(12),
        boxShadow: C.sh,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(mouseCursor: kClick, 
          borderRadius: BorderRadius.circular(12),
          onTap: () => Navigator.of(context).pop(''),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(
              children: [
                CircleAvatar(radius: 18, backgroundColor: C.acSoft, child: Ic('Users', size: 16, color: C.acIc)),
                const SizedBox(width: 10),
                Expanded(child: Text('All parties', style: ts(w: FontWeight.w700))),
                if (sel) Text('Selected', style: ts(size: Z.fsXs, color: C.acTx, w: FontWeight.w700)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(M p) {
    final sel = str(p['id']) == widget.current;
    final sub = [str(p['code']), str(p['mobile']), partyGroup(p), str(p['loc']).ifEmpty('City')].where((x) => x.isNotEmpty).join(' · ');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: sel ? C.acSoft : C.card,
        border: Border.all(color: sel ? C.ac : C.bdCard),
        borderRadius: BorderRadius.circular(12),
        boxShadow: C.sh,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(mouseCursor: kClick, 
          borderRadius: BorderRadius.circular(12),
          onTap: () => Navigator.of(context).pop(str(p['id'])),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: p['type'] == 'Supplier' ? C.warnBg : C.okBg,
                  child: Text(
                    str(p['name']).isEmpty ? '?' : str(p['name']).substring(0, 1).toUpperCase(),
                    style: ts(w: FontWeight.w700, color: p['type'] == 'Supplier' ? C.warn : C.ok),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(str(p['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(w: FontWeight.w700)),
                      if (truthy(p['company']) && p['company'] != p['name'])
                        Text(str(p['company']), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: Z.fsSm, color: C.tx2)),
                      if (sub.isNotEmpty) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: Z.fsXs, color: C.mu)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    partyKindTag(p),
                    if (sel) Padding(padding: const EdgeInsets.only(top: 4), child: Text('Selected', style: ts(size: Z.fsXs, color: C.acTx, w: FontWeight.w700))),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// round 34: the party filter in filter bars (desktop bar and the phone filter sheet): the same selection page, one
/// line high like a search box, with an X to clear it
class PartyFilterBox extends StatelessWidget {
  final String v;
  final void Function(String) c;
  final double? width;
  const PartyFilterBox({super.key, required this.v, required this.c, this.width});
  @override
  Widget build(BuildContext context) {
    final p = v.isEmpty ? null : partyById(store.db!, v);
    Future<void> open() async {
      final id = await pickPartyPage(title: 'Filter by party', current: v, allowAll: true);
      if (id != null) c(id);
    }

    final box = Material(
      color: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: p == null ? C.bdIn : C.ac)),
      child: InkWell(mouseCursor: kClick, 
        borderRadius: BorderRadius.circular(8),
        onTap: open,
        child: Container(
          height: Z.hIn,
          padding: const EdgeInsets.only(left: 10, right: 4),
          child: Row(
            children: [
              Ic('Users', size: 15, color: p == null ? C.mu : C.acIc),
              const SizedBox(width: 8),
              Expanded(
                child: () {
                  final t = Text(
                    p == null ? 'All parties' : str(p['name']),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: ts(size: Z.fsSm, w: p == null ? FontWeight.w400 : FontWeight.w600, color: p == null ? C.mu : C.tx),
                  );
                  // round 65 (desktop app): the full party name on hover (a long name ends in …)
                  return p == null || !deskUi(context) ? t : Tooltip(message: str(p['name']), waitDuration: const Duration(milliseconds: 300), child: t);
                }(),
              ),
              if (p != null)
                IconButton(
                  tooltip: 'Clear party',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                  onPressed: () => c(''),
                  icon: Ic('X', size: 14, color: C.mu),
                )
              else
                Padding(padding: const EdgeInsets.only(right: 6), child: Ic('ChevronRight', size: 15, color: C.mu)),
            ],
          ),
        ),
      ),
    );
    return width == null ? box : SizedBox(width: width, child: box);
  }
}
