// Round 156: Product Inventory › Party-Wise Product Rates (Admin).
//
// The Admin picks a Party, filters the products by Product Category, picks a Product and saves a Rate for that party
// and product only. Picking a party and a product fills the Rate box with the product's default rate (its selling
// price) – or with the party's rate when one is saved already. Saving again for the same pair changes it.
// The list under the form shows every saved party rate, with Edit (loads it back into the form) and Delete.
//
// A challan for that party (manual form or AI Assistant) takes this rate for that product; other parties keep the
// product's selling price (core/party_rates.dart, server lib/partyRates.js).
import 'package:flutter/material.dart';
import '../app/ctl.dart' show ctl, store;
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/party_rates.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';

class PartyRatesPage extends StatefulWidget {
  final PageArgs a;
  const PartyRatesPage(this.a, {super.key});
  @override
  State<PartyRatesPage> createState() => PartyRatesPageState();
}

class PartyRatesPageState extends State<PartyRatesPage> {
  M get db => store.db ?? const <String, dynamic>{};
  String party = '', cat = '', product = '', rate = '', editId = '', q = '';
  bool busy = false, tried = false;

  /// the rate box was filled by the app (not typed): picking another party / product fills it again
  bool _autoRate = true;

  @override
  void initState() {
    super.initState();
    PartyRates.changed.addListener(_re);
    PartyRates.load(force: true);
  }

  @override
  void dispose() {
    PartyRates.changed.removeListener(_re);
    super.dispose();
  }

  void _re() {
    if (mounted) setState(() {});
  }

  bool get admin => isAdmin(ctl.me);

  /// the product's default rate (its selling price), or null when it has none
  double? defaultRate(String pid) {
    if (pid.isEmpty) return null;
    final p = prod(db, pid);
    return n0(p['sell']) > 0 ? n0(p['sell']).toDouble() : null;
  }

  M? savedRow(String pa, String pid) =>
      PartyRates.rows.where((r) => eqId(r['party'], pa) && eqId(r['pid'], pid)).firstOrNull;

  /// party + product picked → the Rate box shows the party's saved rate, else the product's default rate
  void _fillRate() {
    if (!_autoRate || product.isEmpty) return;
    final s = party.isEmpty ? null : savedRow(party, product);
    final r = s != null ? n0(s['rate']).toDouble() : defaultRate(product);
    rate = r == null ? '' : numRaw(r2(r));
    if (s != null && editId.isEmpty) editId = str(s['id']);
    if (s == null && editId.isNotEmpty && !PartyRates.rows.any((x) => eqId(x['id'], editId) && eqId(x['party'], party) && eqId(x['pid'], product))) editId = '';
  }

  void setParty(String v) => setState(() {
        party = v;
        editId = '';
        _autoRate = true;
        _fillRate();
      });

  void setCat(String v) => setState(() {
        cat = v;
        // a product outside the new category is cleared
        if (product.isNotEmpty && !_inCat(prod(db, product))) {
          product = '';
          rate = '';
          editId = '';
        }
      });

  void setProduct(String v) => setState(() {
        product = v;
        editId = '';
        _autoRate = true;
        _fillRate();
      });

  bool _inCat(M p) {
    if (cat.isEmpty) return true;
    final ids = catAll(db, cat).map(str).toSet();
    return ids.any((c) => eqId(c, p['cid']));
  }

  void clear() => setState(() {
        party = product = rate = editId = '';
        _autoRate = true;
        tried = false;
      });

  void edit(M r) => setState(() {
        party = str(r['party']);
        product = str(r['pid']);
        cat = '';
        rate = numRaw(n0(r['rate']));
        editId = str(r['id']);
        _autoRate = false;
        tried = false;
      });

  String? get rateErr {
    if (!tried) return null;
    if (rate.trim().isEmpty) return 'Enter the rate';
    if (!(num0(rate) > 0)) return 'The rate must be more than 0';
    return null;
  }

  Future<void> save() async {
    setState(() => tried = true);
    if (!admin) return notify('Only the Admin can set party-wise rates.', 'bad');
    if (party.isEmpty) return notify('Select the party', 'bad');
    if (product.isEmpty) return notify('Select the product', 'bad');
    if (rateErr != null) return notify(rateErr!, 'bad');
    setState(() => busy = true);
    try {
      final m = await PartyRates.save(party: party, product: product, rate: rate, id: editId.isEmpty ? null : editId);
      notify('$m: ${pname(db, party)} · ${str(prod(db, product)['name'])} · ${money(num0(rate))}', 'ok');
      if (mounted) {
        setState(() {
          product = rate = editId = '';
          _autoRate = true;
          tried = false;
        });
      }
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not save the party rate', 'bad');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> remove(M r) async {
    if (!await askConfirm('Remove the rate ${money(r['rate'])} of ${str(r['productName'])} for ${str(r['partyName'])}?\n\nThis party\'s challans go back to the product\'s default rate.', title: 'Remove party rate', okText: 'Remove')) return;
    try {
      await PartyRates.remove(str(r['id']));
      if (eqId(editId, r['id'])) clear();
      notify('Party rate removed', 'ok');
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not remove the party rate', 'bad');
    }
  }

  List<List<String>> get partyOpts => [
        for (final p in partiesOf(db).toList()..sort((a, b) => str(a['name']).toLowerCase().compareTo(str(b['name']).toLowerCase())))
          [str(p['id']), str(p['name']), [p['type'] == 'Supplier' ? 'Creditor' : 'Debtor', str(p['code']), str(p['group'])].where((x) => x.isNotEmpty).join(' · ')],
      ];

  List<List<String>> get catOpts => [
        ['', 'All categories'],
        for (final c in catsOf(db).toList()..sort((a, b) => catName(db, a['id']).toLowerCase().compareTo(catName(db, b['id']).toLowerCase()))) [str(c['id']), catName(db, c['id'])],
      ];

  List<List<String>> get productOpts => [
        for (final p in productsOf(db).where(_inCat).toList()..sort((a, b) => str(a['name']).toLowerCase().compareTo(str(b['name']).toLowerCase())))
          [str(p['id']), str(p['name']), [str(p['code']), n0(p['sell']) > 0 ? 'Default ${money(p['sell'])}' : 'No default rate'].where((x) => x.isNotEmpty).join(' · ')],
      ];

  List<M> get shown {
    final s = q.trim().toLowerCase();
    final l = PartyRates.rows.map((r) {
      final p = partyById(db, r['party']), pr = prod(db, r['pid']);
      return <String, dynamic>{
        ...r,
        'partyName': str(p?['name']).ifEmpty(str(r['partyName'])),
        'productName': str(pr['name']).ifEmpty(str(r['productName'])),
        'cat': catName(db, pr['cid'] ?? r['cid']),
        'sell': pr.isNotEmpty ? pr['sell'] : r['sell'],
      };
    }).toList();
    if (s.isEmpty) return l;
    return l.where((r) => '${r['partyName']} ${r['productName']} ${r['cat']} ${r['productCode']} ${r['partyCode']}'.toLowerCase().contains(s)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    final def = defaultRate(product);
    final saved = party.isNotEmpty && product.isNotEmpty ? savedRow(party, product) : null;
    final hint = product.isEmpty
        ? null
        : [
            'Default rate: ${def == null ? 'not set' : money(def)}',
            if (saved != null) 'Saved for this party: ${money(saved['rate'])}',
          ].join(' · ');
    final rows = shown;
    final form = AppCard(
      title: editId.isNotEmpty ? 'Edit party rate' : 'Set party rate',
      ic: 'Banknote',
      box: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Grid(
            cols: 4,
            children: [
              Fld(l: 'Party', req: true, v: party, c: setParty, o: partyOpts, ph: 'Type to search party', e: tried && party.isEmpty ? 'Select the party' : null),
              Fld(l: 'Product Category', v: cat, c: setCat, o: catOpts, ns: true, ph: 'All categories'),
              Fld(l: 'Product', req: true, v: product, c: setProduct, o: productOpts, ph: 'Type to search product', e: tried && product.isEmpty ? 'Select the product' : null),
              Fld(
                l: 'Rate (₹)',
                t: 'number',
                req: true,
                v: rate,
                c: (v) => setState(() {
                  rate = v;
                  _autoRate = false;
                }),
                ph: '0.00',
                hint: hint,
                e: rateErr,
                onEnter: save,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              Btn.primary(busy ? 'Saving…' : (editId.isNotEmpty ? 'Update rate' : 'Save rate'), icon: 'Save', onTap: busy ? null : save),
              if (party.isNotEmpty || product.isNotEmpty || editId.isNotEmpty) Btn(editId.isNotEmpty ? 'Cancel edit' : 'Clear', icon: 'X', onTap: clear),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'The rate is used only on this party\'s challans for this product (manual and AI Assistant). Other parties keep the product\'s default rate.',
            style: ts(size: Z.fsSm, color: C.mu),
          ),
        ],
      ),
    );
    final list = AppCard(
      title: 'Saved party rates · ${PartyRates.rows.length}',
      ic: 'List',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(alignment: Alignment.centerLeft, child: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search party / product / category', maxWidth: phone ? 900 : 380)),
          const SizedBox(height: 8),
          Tbl(
            loading: !PartyRates.loaded,
            empty: q.isNotEmpty ? 'No party rate matches the search' : 'No party rates yet – pick a party and a product above',
            ids: [for (final r in rows) str(r['id'])],
            cardKeys: const ['Party', 'Product', 'Party rate', 'Action'],
            numCols: const {4, 5},
            h: const ['S No', 'Party', 'Product', 'Category', 'Default rate', 'Party rate', 'Updated by', 'Action'],
            rows: [
              for (var i = 0; i < rows.length; i++)
                [
                  sno(i),
                  str(rows[i]['partyName']),
                  str(rows[i]['productName']),
                  str(rows[i]['cat']).ifEmpty('–'),
                  n0(rows[i]['sell']) > 0 ? money(rows[i]['sell']) : '–',
                  money(rows[i]['rate']),
                  str(rows[i]['by']).ifEmpty('–'),
                  if (admin)
                    Wrap(spacing: 6, children: [
                      Btn('Edit', icon: 'Pencil', sm: true, onTap: () => edit(rows[i])),
                      Btn('Delete', icon: 'Trash', sm: true, kind: BtnKind.bad, onTap: () => remove(rows[i])),
                    ])
                  else
                    '–',
                ],
            ],
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (admin) form else AppCard(child: Text('Only the Admin can set party-wise rates.', style: ts(color: C.mu))),
        const SizedBox(height: 14),
        list,
      ],
    );
  }
}
