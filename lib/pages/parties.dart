// Port of Parties / PartyForm / saveParty / PartyLedger (pages.jsx): Debtors and Creditors lists from /reports/parties,
// add / edit with GST & Cash opening balances, delete, and the party ledger from /reports/ledger.
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'share_statement.dart'; // round 133
import 'party_areas.dart'; // round 153
import 'pending_summary.dart' show openPendingSummary; // round 168

import '../app/ctl.dart';
import '../core/insert_vch.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart';
import '../core/paper.dart';
import '../core/store.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import '../ui/desk_keys.dart' show backPages;
import 'details.dart';
import 'party_summary.dart' show openPartySummary;
import 'common.dart';
import 'print.dart';
import 'kanakku.dart';
import 'ledger_tail.dart';

M partyErr(M f, M? db, bool sh) {
  final e = <String, dynamic>{};
  final same = partiesOf(db ?? {}).where((p) => !eqId(p['id'], f['id'])).toList();
  final type = f['type'] == 'Supplier' ? 'Supplier' : 'Customer';
  String t(String k) => str(f[k]).trim();
  if (t('name').isEmpty) {
    if (sh || str(f['name']).isNotEmpty) e['name'] = '$type name is required';
  } else if (same.any(
    (p) => p['type'] == f['type'] && str(p['name']).trim().toLowerCase() == t('name').toLowerCase(),
  )) {
    e['name'] = 'A ${type.toLowerCase()} with this name already exists';
  }
  // round 34: Company name is optional
  if (t('mobile').isEmpty) {
    if (sh || str(f['mobile']).isNotEmpty) e['mobile'] = 'Mobile no is required';
  } else {
    final m = vMobile(str(f['mobile']));
    if (m.isNotEmpty) e['mobile'] = m;
  }
  // round 98: one or two optional alternative mobile numbers – checked only when typed
  for (final k in ['altMobile', 'altMobile2']) {
    final v = t(k);
    if (v.isEmpty) continue;
    final m = vMobile(v);
    if (m.isNotEmpty) {
      e[k] = m;
    } else if (v == t('mobile') || (k == 'altMobile2' && v == t('altMobile'))) {
      e[k] = 'This number is already entered above';
    }
  }
  // round 26: Email and GST no are optional for both Debtors and Creditors; when filled they must still be valid
  if (t('email').isNotEmpty) {
    final m = vEmail(str(f['email']));
    if (m.isNotEmpty) e['email'] = m;
  }
  if (t('gst').isNotEmpty) {
    final g = vGst(str(f['gst']));
    if (g.isNotEmpty) {
      e['gst'] = g;
    } else {
      // round 169: the same GSTIN may be saved on several parties (no "already used" check)
    }
  }
  if (t('address').isEmpty && (sh || str(f['address']).isNotEmpty)) e['address'] = 'Address is required';
  if (t('loc').isEmpty && (sh || str(f['loc']).isNotEmpty)) e['loc'] = 'City / Outer is required';
  if (t('group').isEmpty && (sh || str(f['group']).isNotEmpty)) {
    e['group'] = 'Area / category is required';
  } else if (t('group').isNotEmpty && !isAdmin(ctl.me)) {
    // round 153: a category waiting for the Admin (or new / rejected) cannot be used
    final w = AreaList.problem(t('group'));
    if (w.isNotEmpty) e['group'] = w;
  }
  // round 153: Account Name – GST or STP (optional); round 169: empty = not set – nothing is picked by itself and the
  // party is listed under Incomplete Dealers
  if (t('account').isNotEmpty && !const ['GST', 'STP'].contains(t('account'))) e['account'] = 'Pick GST or STP';
  for (final k in ['obG', 'obC']) {
    final v = str(f[k]);
    if (v.isNotEmpty && (double.tryParse(v) == null || double.parse(v) < 0)) e[k] = 'Opening balance must be 0 or more';
  }
  final cl = str(f['creditLimit']);
  if (cl.isNotEmpty && (double.tryParse(cl) == null || double.parse(cl) < 0))
    e['creditLimit'] = 'Credit limit must be 0 or more';
  final cd = str(f['creditDays']);
  if (cd.isNotEmpty && !RegExp(r'^\d+$').hasMatch(cd)) e['creditDays'] = 'Enter whole days, e.g. 30';
  return e;
}

const LOCS = [
  ['City', 'City (local)'],
  ['Outer', 'Outer (outstation)'],
];
List<String> groupsOf(M db) =>
    {for (final p in partiesOf(db)) str(p['group']).trim()}.where((g) => g.isNotEmpty).toList()..sort();
List<List<String>> obSides(String type) => type == 'Supplier'
    ? [
        ['Cr', 'Cr – we owe the supplier (payable)'],
        ['Dr', 'Dr – advance paid to the supplier'],
      ]
    : [
        ['Dr', 'Dr – customer owes us (receivable)'],
        ['Cr', 'Cr – advance received from the customer'],
      ];
/// round 61: always offered in the opening balance pickers; the party's opening goes to Capital, Cash / banks do not change
const CAP_BANK = ['Capital', 'Capital – no bank change', 'Old balance brought forward · bank not touched'];
const CAP_CASH = ['Capital', 'Capital – no cash change', 'Old balance brought forward · cash not touched'];
String obHint(M db, dynamic amt, String side, String via) {
  final a = r2(num0(amt).toDouble());
  if (via.isEmpty) return a > 0 ? 'Required: pick where the money moved' : 'Pick where the money moved';
  if (via == 'Capital') return 'Brought forward; STP and banks do not change';
  return '${a > 0 ? money(a) + (side == 'Cr' ? ' will be added to ' : ' will be paid out of ') : (side == 'Cr' ? 'Adds to ' : 'Paid out of ')}${acc(db, via)} · available ${money(availToPay(db, via))}';
}

/// stores the party (without the form-only opening fields) and posts / updates its GST and Cash opening balance vouchers
M saveParty(M d, M f) {
  final p = {...f}..removeWhere((k, _) => const ['obG', 'obGSide', 'obGBank', 'obC', 'obCSide', 'obCBank'].contains(k));
  final id = truthy(p['id']) ? p['id'] : uid('P');
  if (!truthy(p['code'])) {
    p['code'] =
        partiesOf(d).where((x) => eqId(x['id'], id)).firstOrNull?['code'] ??
        nextPartyCode(partiesOf(d), str(p['type']).ifEmpty('Customer'));
  } else {
    p['code'] = str(p['code']).trim().toUpperCase();
  }
  String bank(dynamic b) => truthy(b) && b != 'Capital' ? str(b) : '';
  final rec = {
    ...p,
    'id': id,
    'obG': str(f['obG']).isEmpty ? 0 : num0(f['obG']),
    'obGSide': str(f['obGSide']).ifEmpty('Dr'),
    'obGBank': bank(f['obGBank']),
    'obC': str(f['obC']).isEmpty ? 0 : num0(f['obC']),
    'obCSide': str(f['obCSide']).ifEmpty('Dr'),
    'obCBank': bank(f['obCBank']),
  };
  if (truthy(f['id'])) {
    d['parties'] = partiesOf(d).map((x) => eqId(x['id'], f['id']) ? {...x, ...rec} : x).toList();
  } else {
    (d['parties'] as List).add(rec);
  }
  setPartyOb(d, id, 'GST', f['obG'], str(f['obGSide']), null, str(f['obGBank']));
  if (!Api.gstOnly) setPartyOb(d, id, 'CASH', f['obC'], str(f['obCSide']), null, str(f['obCBank'])); // round 91: GST only keeps the STP opening as it is
  return {'id': id};
}

class PartyForm extends StatefulWidget {
  final M? init;
  final String kind;
  final void Function(M f) save;

  /// dev only: open with the errors already shown (as after pressing Save on an empty form)
  final bool showErr;
  const PartyForm({super.key, this.init, required this.kind, required this.save, this.showErr = false});
  @override
  State<PartyForm> createState() => _PartyFormState();
}

/// round 111: GST names come in CAPITALS ("SHREE TRADERS") – shown as "Shree Traders"; short words such as PVT, LTD,
/// LLP, HUF stay in capitals
String titleCaseGst(String v) {
  const keep = {'PVT', 'LTD', 'LLP', 'HUF', 'OPC', 'MS', 'M/S', 'II', 'III', 'GST'};
  return v.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).map((w) {
    final u = w.toUpperCase();
    if (keep.contains(u.replaceAll(RegExp(r'[.,]'), ''))) return u;
    if (w != u) return w; // already mixed case: as given
    return w[0] + w.substring(1).toLowerCase();
  }).join(' ');
}

class _PartyFormState extends State<PartyForm> {
  late final M db = store.db!;
  M? get init => widget.init;
  late final String defaultType = str(init?['type'])
      .ifEmpty(widget.kind == 'Creditor' || widget.kind == 'Supplier' ? 'Supplier' : 'Customer');
  late final M g = truthy(init?['id']) ? getPartyOb(db, init!['id'], 'GST') : {'amt': 0, 'side': '', 'bank': ''};
  late final M k = truthy(init?['id']) ? getPartyOb(db, init!['id'], 'CASH') : {'amt': 0, 'side': '', 'bank': ''};
  // round 3: every user may pick an existing bank / Cash here (adding or editing bank accounts stays with the admin)
  final bool canVia = true;
  late M f;
  late bool sh = widget.showErr;
  // round 106: the GST details fetched for the typed GSTIN – the Company name is filled from them (and can be changed)
  String _gstAsked = '', _gstMsg = '';
  bool _gstBusy = false, _gstBad = false;
  String _coAuto = ''; // the company name last filled in by the lookup (a name the user typed is never replaced)
  final M _gstAuto = {}; // round 108: the other boxes last filled in by the lookup

  Future<void> _fetchGst() async {
    final g = str(f['gst']);
    if (g.length != 15 || vGst(g).isNotEmpty || g == _gstAsked) return;
    // round 110: Settings › Printing Setup › GST Data API unticked → the API is never called
    if (!gstApiOn(store.db)) return;
    _gstAsked = g;
    setState(() {
      _gstBusy = true;
      _gstBad = false;
      _gstMsg = 'Fetching the registered company details…';
    });
    try {
      final r = asMap(await Api.gstLookup(g));
      if (!mounted || str(f['gst']) != g) return;
      // round 154: Party name = trade_name too (was legal_name); Company name = trade_name; each falls back to legal_name
      final co = str(r['tradeName']).ifEmpty(str(r['company'])).ifEmpty(str(r['legalName'])).trim();
      final legal = str(r['tradeName']).ifEmpty(str(r['partyName'])).ifEmpty(str(r['legalName'])).ifEmpty(co).trim();
      setState(() {
        final cur = str(f['company']).trim();
        if (co.isNotEmpty && (cur.isEmpty || cur == _coAuto)) {
          f['company'] = titleCaseGst(co);
          _coAuto = titleCaseGst(co);
        }
        // round 108: the rest of the registration goes into the boxes that are still empty (or hold the last lookup's
        // value) – the party name, address, e-mail and mobile; everything stays editable
        void fill(String k, String v) {
          v = v.trim();
          if (v.isEmpty) return;
          final now = str(f[k]).trim();
          if (now.isEmpty || now == str(_gstAuto[k])) {
            f[k] = v;
            _gstAuto[k] = v;
          }
        }

        fill('name', titleCaseGst(legal));
        fill('address', str(r['address']));
        fill('city', titleCaseGst(str(r['city'])));
        fill('state', titleCaseGst(str(r['state'])));
        fill('pincode', str(r['pincode']).replaceAll(RegExp(r'\D'), ''));
        if (vEmail(str(r['email'])).isEmpty) fill('email', str(r['email']).toLowerCase());
        final mob = str(r['mobile']).replaceAll(RegExp(r'\D'), '');
        if (mob.length >= 10) fill('mobile', mob.substring(mob.length - 10));
        _gstMsg = [
          if (str(r['legalName']).isNotEmpty) 'Registered: ${r['legalName']}',
          if (str(r['tradeName']).isNotEmpty && str(r['tradeName']) != str(r['legalName'])) 'Trade name: ${r['tradeName']}',
          if (str(r['status']).isNotEmpty) str(r['status']),
          if (str(r['state']).isNotEmpty) str(r['state']),
        ].join(' · ');
      });
    } catch (e) {
      if (!mounted || str(f['gst']) != g) return;
      setState(() {
        _gstBad = true;
        // round 108: the lookup never stops the form – a failed / slow GST service only shows this line
        // round 110: any failure (no answer, an error page, a broken reply) is only this line – never a crash
        _gstMsg = e is ApiError && e.message.isNotEmpty && !e.offline && e.message.length < 300 ? e.message : 'Could not fetch the GST details – type the company name yourself';
        _gstAsked = ''; // the same GSTIN may be tried again
      });
    } finally {
      if (mounted) setState(() => _gstBusy = false);
    }
  }
  // round 34: Opening balance and Credit limit start closed; an existing value opens them
  late bool obOpen = n0(f['obG']) != 0 || n0(f['obC']) != 0;
  late bool clOpen = str(f['creditLimit']).isNotEmpty || str(f['creditDays']).isNotEmpty;
  String _obSummary() {
    final g = n0(f['obG']), c = n0(f['obC']);
    if (g == 0 && c == 0) return 'None · tap to add';
    return [if (g != 0) 'GST ${money(g)} ${f['obGSide']}', if (c != 0) 'STP ${money(c)} ${f['obCSide']}'].join(' · ');
  }

  String _clSummary() {
    final l = str(f['creditLimit']), d = str(f['creditDays']);
    if (l.isEmpty && d.isEmpty) return 'No limit · tap to set';
    return [if (l.isNotEmpty) 'Limit ${money(n0(l))}', if (d.isNotEmpty) '$d days'].join(' · ');
  }

  // round 61: "Capital – no bank change" / "Capital – no cash change" is offered every time (Add and Edit, customer and
  // supplier). It posts the party's opening against Capital only, so Cash and the banks do not change. A party saved
  // earlier with no bank / Cash (the server sends '') shows Capital as its current choice.
  String viaOf(M o, dynamic saved) => truthy(o['bank']) && o['bank'] != 'Capital'
      ? str(o['bank'])
      : (truthy(saved) && saved != 'Capital'
            ? str(saved)
            : (truthy(init?['id']) && n0(o['amt']) != 0 ? 'Capital' : ''));

  @override
  void initState() {
    super.initState();
    final def = defaultType == 'Supplier' ? 'Cr' : 'Dr';
    f = {
      'name': '',
      'email': '',
      'mobile': '',
      'altMobile': '',
      'altMobile2': '',
      'address': '',
      'city': '', 'state': '', 'pincode': '', // round 111
      'company': '',
      'gst': '',
      'loc': 'City',
      'creditLimit': '',
      'creditDays': '',
      'dob': '',
      'anniversary': '',
      ...?init,
      'group': str(init?['group']).ifEmpty(str(init?['area'])),
      'account': str(init?['account']), // round 153
      'code': str(init?['code']).ifEmpty(nextPartyCode(partiesOf(db), defaultType)),
      'type': defaultType,
      'obG': n0(g['amt']) != 0 ? numStr(n0(g['amt'])) : (truthy(init?['obG']) ? str(init!['obG']) : ''),
      'obGSide': str(g['side']).ifEmpty(str(init?['obGSide']).ifEmpty(def)),
      'obGBank': viaOf(g, init?['obGBank']),
      'obC': n0(k['amt']) != 0 ? numStr(n0(k['amt'])) : (truthy(init?['obC']) ? str(init!['obC']) : ''),
      'obCSide': str(k['side']).ifEmpty(str(init?['obCSide']).ifEmpty(def)),
      'obCBank': viaOf(k, init?['obCBank']),
    };
    for (final x in ['creditLimit', 'creditDays', 'dob', 'anniversary', 'altMobile', 'altMobile2']) {
      f[x] = f[x] == null ? '' : str(f[x]);
    }
    // round 165: the URP (Unregistered Person) box; round 169: only ticked when the party was saved with URP ticked
    // (a party with no GST number is no longer URP by itself)
    f['urp'] = truthy(init?['urp']) && str(f['gst']).trim().isEmpty;
  }

  /// round 165: URP not ticked = a registered party: the GST number must be filled in
  M urpErr(bool show) => show && f['urp'] != true && str(f['gst']).trim().isEmpty ? {'gst': 'Enter the GST number, or tick URP (Unregistered Person)'} : {};

  void s(String key, String v) {
    setState(
      () => f[key] = key == 'gst'
          ? v.toUpperCase().replaceAll(RegExp(r'\s'), '')
          : key == 'mobile' || key == 'altMobile' || key == 'altMobile2'
          ? v.replaceAll(RegExp(r'\s'), '')
          : v,
    );
    // round 106: a full, valid GSTIN → fetch its registered company details; cleared → URP again
    if (key == 'gst') {
      // round 165: a GST number typed → registered (URP off); round 169: cleared → URP stays off (tick it by hand)
      if (str(f['gst']).trim().isNotEmpty) setState(() => f['urp'] = false);
      if (str(f['gst']).length == 15) {
        _fetchGst();
      } else if (_gstMsg.isNotEmpty || _gstBusy) {
        setState(() {
          _gstMsg = '';
          _gstBad = false;
          _gstAsked = '';
        });
      }
    }
  }

  M obErrs(bool show) {
    final o = <String, dynamic>{};
    final bankList = banks(db);
    for (final r in [
      ['obG', 'obGSide', 'obGBank', 'GST'],
      ['obC', 'obCSide', 'obCBank', 'CASH'],
    ]) {
      final a = r2(num0(f[r[0]]).toDouble()), side = str(f[r[1]]), via = str(f[r[2]]), book = r[3];
      if (!(a > 0)) continue;
      if (side != 'Dr' && side != 'Cr') {
        if (show) o[r[1]] = 'Select Dr or Cr';
        continue;
      }
      final okVia =
          via == 'Capital' || (book == 'GST' ? bankList.any((b) => b['id'] == via) : via == 'Cash');
      if (!okVia) {
        if (show) o[r[2]] = 'Select ${book == 'GST' ? 'a bank account' : 'Cash in hand'} or Capital';
        continue;
      }
      if (via == 'Capital' || side == 'Cr') continue;
      final old = truthy(init?['id']) ? (book == 'GST' ? g : k) : null;
      final back = old != null && old['side'] == 'Dr' && old['bank'] == via ? n0(old['amt']) : 0;
      final left = r2(availToPay(db, via) + back);
      if (a > left + 0.005) o[r[2]] = '${acc(db, via)} has only ${money(left)} available; ${money(a)} is needed';
    }
    return o;
  }

  bool _saved = false; // round 109: one save per form (a double click / Enter + click saved twice and closed twice)
  void onSave() {
    if (_saved) return;
    setState(() => sh = true);
    final errs = {...partyErr(f, db, true), ...urpErr(true), ...obErrs(true)};
    if (errs.isNotEmpty) {
      final ob = errs.keys.where((x) => x.startsWith('ob')).firstOrNull;
      return notify(
        ob != null && errs.length == 1 ? 'Opening balance: ${errs[ob]}' : 'Please fill all required fields correctly',
      );
    }
    final type = str(f['type']).ifEmpty(defaultType);
    final finalCode = str(f['code'])
        .trim()
        .toUpperCase()
        .ifEmpty(truthy(init?['code']) ? str(init!['code']).trim().toUpperCase() : nextPartyCode(partiesOf(db), type));
    final dup = partiesOf(db)
        .where((p) => !eqId(p['id'], init?['id']) && str(p['code']).toUpperCase() == finalCode)
        .firstOrNull;
    if (dup != null) return notify('Party code "$finalCode" already exists for ${dup['name']}. Code must be unique.');
    _saved = true;
    // the page stays open when the save refused it (e.g. the opening balance check) → it may be pressed again
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) _saved = false;
    });
    widget.save({
      ...f,
      'code': finalCode,
      'name': str(f['name']).trim(),
      'company': str(f['company']).trim(),
      'mobile': str(f['mobile']).trim(),
      'altMobile': str(f['altMobile']).trim(), // round 98
      'altMobile2': str(f['altMobile2']).trim(),
      'email': str(f['email']).trim(),
      'gst': str(f['gst']).trim().toUpperCase(),
      'urp': f['urp'] == true && str(f['gst']).trim().isEmpty, // round 165: URP ticked; round 169: only when ticked
      'address': str(f['address']).trim(),
      'city': str(f['city']).trim(), // round 111
      'state': str(f['state']).trim(),
      'pincode': str(f['pincode']).replaceAll(RegExp(r'\D'), ''),
      'loc': str(f['loc']).ifEmpty('City'),
      'group': str(f['group']).trim(),
      'account': str(f['account']).trim(), // round 153
      'creditLimit': str(f['creditLimit']).isEmpty ? '' : num0(f['creditLimit']),
      'creditDays': str(f['creditDays']).isEmpty ? '' : num0(f['creditDays']),
      'dob': str(f['dob']),
      'anniversary': str(f['anniversary']),
    });
  }

  @override
  Widget build(BuildContext context) {
    final type = str(f['type']).ifEmpty(defaultType);
    final e = {...partyErr(f, db, sh), ...urpErr(sh), ...obErrs(sh)};
    String? er(String k) => e[k] == null ? null : str(e[k]);
    final okG = truthy(f['gst']) && e['gst'] == null ? 'Valid GSTIN · state code ${stateOf(f['gst'])}' : '';
    final okM = truthy(f['mobile']) && e['mobile'] == null ? 'Valid 10-digit mobile number' : '';
    final okE = truthy(f['email']) && e['email'] == null ? 'Valid email' : '';
    final T = type == 'Supplier' ? 'Supplier' : 'Customer';
    final bankList = banks(db);
    final obDate = str(asMap(firstSettings(db))['obDate']);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyS, control: true): onSave},
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // round 106: the GST number first (optional), the Company name under it (optional, filled from the GSTIN and
          // can be changed); no GST number = URP (Unregistered Person)
          FormSec(
            ic: 'FileText',
            t: 'GST registration',
            d: 'A GSTIN fills the company name',
            cols: 2, // round 107: GST number and Company name on one line
            fullRow: const [0],
            // round 167: only the status beside the title; the URP box has its own row below (box on the left)
            action: KeyedSubtree(
              key: const ValueKey('partyUrpTag'),
              child: f['urp'] == true ? toneTag('URP', 'warn') : toneTag('GST registered', 'ok'),
            ),
            children: [
              // round 165: a URP box – ticked: the GST number is optional; not ticked: a registered party, GST number needed.
              // round 167: the box on the left, its label beside it and a short note under the label
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: InkWell(
                  key: const ValueKey('partyUrp'),
                  mouseCursor: kClick,
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => setState(() => f['urp'] = f['urp'] != true),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(
                      width: 32,
                      height: 28,
                      child: Checkbox(value: f['urp'] == true, onChanged: (v) => setState(() => f['urp'] = v == true), activeColor: C.ac, mouseCursor: kClick, visualDensity: VisualDensity.compact),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('URP (Unregistered Person)', style: ts(w: FontWeight.w600)),
                          Text(
                            'Tick when the party has no GST number. Not ticked: the GST number is required.',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: ts(size: 12, color: C.mu),
                          ),
                        ]),
                      ),
                    ),
                  ]),
                ),
              ),
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Fld(
                l: 'GST number',
                e: er('gst'),
                okm: _gstBusy || _gstMsg.isNotEmpty ? null : okG,
                v: f['gst'],
                c: (v) => s('gst', v),
                ml: 15,
                ph: 'e.g. 22ABCDE1234F1Z5',
                hint: _gstMsg.isNotEmpty && !_gstBad && !_gstBusy
                    ? _gstMsg
                    : f['urp'] == true
                    ? 'Optional for a URP party · 15 characters; the first 2 digits are the state code'
                    : 'Required for a registered party · 15 characters; the first 2 digits are the state code',
                autoFocus: true,
              ),
              if (_gstBusy || (_gstBad && _gstMsg.isNotEmpty))
                Padding(
                  key: const ValueKey('partyGstMsg'),
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(children: [
                    if (_gstBusy) const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)) else Ic('AlertTriangle', size: 13, color: C.warn),
                    const SizedBox(width: 6),
                    Expanded(child: Text(_gstMsg, style: ts(size: 12, color: _gstBusy ? C.mu : C.warn))),
                  ]),
                ),
              ]),
              Fld(
                l: 'Company name',
                v: f['company'],
                c: (v) => s('company', v),
                ph: truthy(f['gst']) ? 'Filled from the GST number · you can change it' : 'Optional · registered company / firm name',
                hint: _coAuto.isNotEmpty && str(f['company']) == _coAuto ? 'From the GST registration · you can change it' : 'Optional',
              ),
            ],
          ),
          FormSec(
            ic: 'User',
            t: '$T details',
            d: 'Name and how to reach them',
            cols: 2,
            action: Tag(str(f['code'])),
            children: [
              Fld(
                l: '$T name',
                req: true,
                e: er('name'),
                v: f['name'],
                c: (v) => s('name', v),
                ph: 'Enter ${T.toLowerCase()} name',
              ),
              // round 106: the Company name is back – in GST registration above, under the GST number
              Fld(
                l: 'Mobile no',
                req: true,
                e: er('mobile'),
                okm: okM,
                v: f['mobile'],
                c: (v) => s('mobile', v),
                ml: 10,
                ph: '10-digit mobile number',
              ),
              // round 98: one or two alternative mobile numbers, both optional (never make a dealer incomplete)
              Fld(
                l: 'Alternative mobile no 1',
                e: er('altMobile'),
                v: f['altMobile'],
                c: (v) => s('altMobile', v),
                ml: 10,
                ph: 'Optional · 10-digit mobile number',
              ),
              Fld(
                l: 'Alternative mobile no 2',
                e: er('altMobile2'),
                v: f['altMobile2'],
                c: (v) => s('altMobile2', v),
                ml: 10,
                ph: 'Optional · 10-digit mobile number',
              ),
              Fld(
                l: 'Email',
                e: er('email'),
                okm: okE,
                v: f['email'],
                c: (v) => s('email', v),
                ph: 'Optional · name@example.com',
              ),
              // round 82: optional dates (shown under Incomplete dealers while empty)
              Fld(
                l: 'Date of birth',
                t: 'date',
                v: f['dob'],
                c: (v) => s('dob', v),
                minDate: '1900-01-01',
                maxDate: today(),
                clearable: true,
                hint: 'Optional',
              ),
              Fld(
                l: 'Anniversary date',
                t: 'date',
                v: f['anniversary'],
                c: (v) => s('anniversary', v),
                minDate: '1900-01-01',
                maxDate: today(),
                clearable: true,
                hint: 'Optional',
              ),
            ],
          ),
          FormSec(
            ic: 'MapPin',
            t: 'Address',
            d: 'Where the party is',
            cols: 3,
            fullRow: const [2],
            children: [
              Fld(
                l: 'City / Outer',
                req: true,
                ns: true,
                e: er('loc'),
                v: f['loc'],
                c: (v) => s('loc', v),
                o: LOCS,
                hint: 'Outer = outside the city (outstation)',
              ),
              // round 153: a dropdown of the approved categories + Create New (a new one waits for the Admin)
              AreaPicker(v: str(f['group']), e: er('group'), c: (v) => s('group', v)),
              // round 153: Account Name – the default account of this party's Payments and Receipts (can still be
              // changed on each entry)
              Fld(
                key: const ValueKey('partyAccount'),
                l: 'Account Name',
                ns: true,
                e: er('account'),
                v: str(f['account']),
                c: (v) => s('account', v),
                o: [
                  const ['', 'Not set – select an account'], // round 169: no GST by default
                  const ['GST', 'GST'],
                  if (!Api.gstOnly || str(f['account']) == 'STP') const ['STP', 'STP'],
                ],
                hint: str(f['account']) == 'STP'
                    ? 'Payments and Receipts of this party start on the STP account'
                    : str(f['account']) == 'GST'
                    ? 'Payments and Receipts of this party start on the GST account'
                    : 'The default account of its Payments and Receipts · not set: none is picked and the party shows under Incomplete Dealers',
              ),
              Fld(
                l: 'Address',
                req: true,
                e: er('address'),
                v: f['address'],
                c: (v) => s('address', v),
                ph: 'Full street address, shop / office / warehouse location',
              ),
              // round 111: filled from the GST details when a GSTIN is typed (all optional)
              Fld(l: 'City', v: f['city'], c: (v) => s('city', v), ph: 'e.g. Raipur'),
              Fld(l: 'State', v: f['state'], c: (v) => s('state', v), ph: 'e.g. Chhattisgarh'),
              Fld(l: 'Pincode', t: 'number', v: f['pincode'], c: (v) => s('pincode', v), ml: 6, ph: '492001'),
            ],
          ),
          FormSec(
            ic: 'Scale',
            t: 'Opening balance${obDate.isNotEmpty ? ' · as on ${fmtD(obDate)}' : ''}',
            d: obOpen ? 'Pick the bank / STP the money moved through, or Capital if no money moved (required when there is an opening balance)' : _obSummary(),
            // round 34: closed until tapped (opens by itself when it has a value or an error)
            folded: !(obOpen || e.keys.any((k) => k.startsWith('ob'))),
            onToggle: () => setState(() => obOpen = !obOpen),
            cols: 3,
            children: [
              Fld(l: 'GST account (₹)', t: 'number', e: er('obG'), v: f['obG'], c: (v) => s('obG', v), ph: '0.00'),
              Fld(
                l: 'GST balance type',
                ns: true,
                v: f['obGSide'],
                c: (v) => s('obGSide', v),
                o: obSides(type),
                e: er('obGSide'),
              ),
              Fld(
                l: f['obGSide'] == 'Cr' ? 'Received in (bank)' : 'Paid from (bank)',
                req: true,
                ns: true,
                v: f['obGBank'],
                c: (v) => s('obGBank', v),
                dis: !canVia,
                e: er('obGBank'),
                o: [
                  CAP_BANK,
                  ...(f['obGSide'] == 'Cr' ? bankList : banksThatCanPay(db, f['obG'], f['obGBank'])).map(
                    (b) => [b['id'], acc(db, b['id']), 'available ${money(availToPay(db, str(b['id'])))}'],
                  ),
                ],
                hint: canVia
                    ? obHint(db, f['obG'], str(f['obGSide']), str(f['obGBank']))
                    : 'Only the admin can move bank money here',
              ),
              // round 91: the STP opening balance is shown and changed in GST + STP view only (the server keeps it as it is)
              if (!Api.gstOnly) ...[
              Fld(l: 'STP account (₹)', t: 'number', e: er('obC'), v: f['obC'], c: (v) => s('obC', v), ph: '0.00'),
              Fld(
                l: 'STP balance type',
                ns: true,
                v: f['obCSide'],
                c: (v) => s('obCSide', v),
                o: obSides(type),
                e: er('obCSide'),
              ),
              Fld(
                l: f['obCSide'] == 'Cr' ? 'Received in' : 'Paid from',
                req: true,
                ns: true,
                v: f['obCBank'],
                c: (v) => s('obCBank', v),
                dis: !canVia,
                e: er('obCBank'),
                o: [
                  CAP_CASH,
                  ['Cash', 'STP', 'available ${money(availToPay(db, 'Cash'))}'],
                ],
                hint: canVia
                    ? obHint(db, f['obC'], str(f['obCSide']), str(f['obCBank']))
                    : 'Only the admin can move cash here',
              ),
              ],
            ],
          ),
          if (type != 'Supplier')
            FormSec(
              ic: 'Wallet',
              t: 'Credit limit & payment terms',
              d: clOpen ? 'Optional · leave empty for no limit' : _clSummary(),
              folded: !(clOpen || e.containsKey('creditLimit') || e.containsKey('creditDays')),
              onToggle: () => setState(() => clOpen = !clOpen),
              cols: 2,
              children: [
                Fld(
                  l: 'Credit limit (₹)',
                  t: 'number',
                  e: er('creditLimit'),
                  v: f['creditLimit'],
                  c: (v) => s('creditLimit', v),
                  ph: 'No limit',
                  hint: 'Stop new challans once total outstanding (GST + STP) crosses this',
                ),
                Fld(
                  l: 'Credit days (payment terms)',
                  t: 'number',
                  e: er('creditDays'),
                  v: f['creditDays'],
                  c: (v) => s('creditDays', v),
                  ph: 'No limit',
                  hint: 'Stop new challans while an invoice older than this is unpaid',
                ),
              ],
            ),
          FormFoot(
            note: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: 'Fields marked ',
                    style: ts(size: Z.fsXs, color: C.mu),
                  ),
                  TextSpan(
                    text: '*',
                    style: ts(size: Z.fsXs, color: C.bad),
                  ),
                  TextSpan(
                    text: ' are required · Ctrl S saves',
                    style: ts(size: Z.fsXs, color: C.mu),
                  ),
                ],
              ),
            ),
            children: [
              Btn('Cancel', onTap: () => Navigator.of(context).pop()),
              Btn.primary(
                truthy(init?['id'])
                    ? 'Save changes'
                    : 'Save ${widget.kind == 'Debtor'
                          ? 'debtor'
                          : widget.kind == 'Creditor'
                          ? 'creditor'
                          : type.toLowerCase()}',
                icon: 'Save',
                onTap: onSave,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// round 109: closes the Debtor / Creditor form page from inside it. On the desktop the form opens in the shell's own
/// navigator (under the header and sidebar), so closing it through the app's root navigator removed the whole app –
/// the black screen after "Save debtor". The form's own context finds the navigator that really holds it; a second
/// press (double click, Enter + click) finds nothing left to close and does nothing.
void closeFormPage(BuildContext ctx) {
  if (!ctx.mounted) return;
  final route = ModalRoute.of(ctx);
  final nav = Navigator.maybeOf(ctx);
  if (route == null || nav == null || !route.isCurrent || !nav.canPop()) return;
  nav.pop();
}

/// round 54: the Edit party page on its own (from Pending Actions / the Dashboard's Incomplete dealers card) – saved
/// the same way as on the Debtors / Creditors page
void openPartyEdit(M p, {VoidCallback? done}) async {
  // round 120: the party's own rows (its opening balance and what was paid against it) – not the whole book
  if (truthy(p['id']) && !await store.need(parties: [p['id']])) return;
  void save(M f, BuildContext ctx) {
    final t = deepCopy(store.db) as M;
    final r = saveParty(t, f);
    if (truthy(f['id']) && BILL_KEYS.any((b) => obDue(t, r['id'], b) < -0.005))
      return notify('Opening balance cannot be less than what is already paid against it');
    store.upSlice((d) => saveParty(d, f));
    closeFormPage(ctx);
    () async {
      await DataLayer.whenSaved();
      ctl.fetchAlerts();
      done?.call();
    }();
    notify('Saved ${str(f['type']).toLowerCase()} ${f['name']}');
  }

  final sup = p['type'] == 'Supplier';
  openModal(
    (ctx) => PartyForm(init: p, kind: sup ? 'Creditor' : 'Debtor', save: (f) => save(f, ctx)),
    title: 'Edit ${sup ? 'Supplier' : 'Customer'}: ${p['name']}',
    page: true,
    wide: true,
  );
}

class PartiesPage extends StatefulWidget {
  final PageArgs a;
  final String kind;
  const PartiesPage(this.a, {super.key, required this.kind});
  @override
  State<PartiesPage> createState() => _PartiesPageState();
}

class _PartiesPageState extends State<PartiesPage> with Refetch {
  String q = '', gf = '', lf = '', vw = 'list';
  int page = 1, reload = 0;
  M data = {'rows': [], 'total': 0, 'page': 1, 'pages': 1};
  bool busy = true /* skeleton until the first load */;
  String _fk = '';

  String get kind => widget.kind;
  bool get isCred => kind == 'Creditor' || kind == 'Supplier';

  void _refetch() async {
    await DataLayer.whenSaved();
    setS(() => reload++);
    ctl.fetchAlerts();
  }

  void _save(M f, BuildContext ctx) {
    final t = deepCopy(store.db) as M;
    final r = saveParty(t, f);
    if (truthy(f['id']) && BILL_KEYS.any((b) => obDue(t, r['id'], b) < -0.005))
      return notify('Opening balance cannot be less than what is already paid against it');
    store.upSlice((d) => saveParty(d, f));
    closeFormPage(ctx);
    _refetch();
    notify('Saved ${str(f['type']).toLowerCase()} ${f['name']}');
  }

  Future<void> _edit(M? p) async {
    // round 120: the opening balance is checked against the party's own rows
    if (truthy(p?['id']) && !await store.need(parties: [p!['id']])) return;
    if (truthy(p?['id'])) p = partiesOf(store.db!).where((x) => eqId(x['id'], p!['id'])).firstOrNull ?? p;
    final title = truthy(p?['id'])
        ? 'Edit ${p!['type'] == 'Supplier' ? 'Supplier' : 'Customer'}: ${p['name']}'
        : 'New ${kind == 'Debtor'
              ? 'Debtor'
              : kind == 'Creditor'
              ? 'Creditor'
              : 'Customer'}';
    openModal(
      (ctx) => PartyForm(init: p, kind: kind, save: (f) => _save(f, ctx)),
      title: title,
      page: true,
      wide: true,
    );
  }

  Future<void> _del(M p) async {
    if (!await askConfirm('Delete ${p['name']}?')) return;
    // round 120: the server refuses a party that has transactions
    try {
      if (truthy(p['id'])) await Api.parties.remove(str(p['id']));
      store.upSlice((d) {
        d['parties'] = partiesOf(d).where((x) => !eqId(x['id'], p['id'])).toList();
        d['vouchers'] = vouchersOf(d).where((v) => !str(v['ob']).startsWith('P:${p['id']}#')).toList();
      });
      notify('Deleted ${p['name']}');
      _refetch();
    } catch (e) {
      notify(e is ApiError ? e.message : 'This party has transactions and cannot be deleted');
    }
  }


  @override
  Widget build(BuildContext context) {
    final db = store.db!;
    final me = ctl.me!;
    // round 45: Customer / Supplier ticks – Add, Edit and Delete each on its own
    final pm = isCred ? 'supplier' : 'customer';
    final pa = can(me, pm, 'a'), pe = can(me, pm, 'e'), pd = can(me, pm, 'd');
    final fk = jsonOf([q, gf, lf, kind]);
    if (fk != _fk) {
      _fk = fk;
      page = 1;
      // round 44: the old list's page count goes too – the phone's "load more" must not ask for page 2 of the new
      // tab before its page 1 has come (that answer was then dropped and the list stayed empty)
      data = {...data, 'page': 1, 'pages': 1};
    }
    page = keepPage(page);
    final key = jsonOf([fk, page, reload]);
    want('parties', key, () async {
      setS(() => busy = true);
      try {
        final r = await Api.report('parties', {
          'type': kind,
          'search': q,
          'group': gf,
          'loc': lf,
          'page': page,
          'pageSize': listSize(30), // round 36: 30 at a time (was 10); round 66: the desktop "Show N" limit
        });
        if (still('parties', key)) setS(() => data = more(data, listOf(r)));
      } finally {
        if (still('parties', key)) setS(() => busy = false);
      }
    });
    // round 20: the Area / category tabs at the top – the same categories the dropdown had (all parties), with the
    // number of this page's parties (debtors or creditors) in each
    String grp(M p) => str(p['group']).ifEmpty(str(p['area'])).trim();
    final mine = partiesOf(db).where((p) => isCred ? p['type'] == 'Supplier' : p['type'] != 'Supplier').toList();
    final gCount = <String, int>{};
    for (final p in mine) {
      final g = grp(p);
      if (g.isNotEmpty) gCount[g] = (gCount[g] ?? 0) + 1;
    }
    final groups = {for (final p in partiesOf(db)) grp(p)}.where((g) => g.isNotEmpty).toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    if (gf.isNotEmpty && !groups.contains(gf)) groups.insert(0, gf);
    final catTabs = TabsBar(
      v: gf,
      c: (v) => setState(() => gf = v),
      o: [
        ['', 'All · ${mine.length}'],
        for (final g in groups) [g, '$g · ${gCount[g] ?? 0}'],
      ],
    );
    final list = maps(data['rows']);
    Widget cell(dynamic v, double w) {
      final s = str(v);
      if (s.isEmpty || s == '–') return Text('–', style: ts());
      return Tooltip(
        message: s,
        waitDuration: const Duration(milliseconds: 500),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: w),
          child: Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts()),
        ),
      );
    }

    Widget table;
    if (vw == 'area' && !isPhone(context)) {
      final gs = {for (final p in list) str(p['group'])}.toList()..sort();
      table = Tbl(
        // round 38: tap an area to see its parties
        onRow: (i) => setState(() {
          gf = gs[i];
          vw = 'list';
        }),
        h: const ['Area / category', 'City / Outer', 'Parties', 'GST due', 'STP due', 'Balance', ''],
        rows: [
          for (final g in gs)
            () {
              final ps = list.where((p) => str(p['group']) == g).toList(),
                  b = sum(ps, (p) => n0(p['bal'])),
                  c = ps.where((p) => p['type'] == 'Customer');
              return [
                Text(g.ifEmpty('No area'), style: ts(w: FontWeight.w600)),
                {for (final p in ps) str(p['loc']).ifEmpty('City')}.join(' / '),
                '${ps.length}',
                money(sum(c, (p) => n0(p['gstDue']))),
                money(sum(c, (p) => n0(p['cashDue']))),
                NumCell(
                  Text(
                    '${money(b.abs())}${b > 0.005
                        ? ' Dr'
                        : b < -0.005
                        ? ' Cr'
                        : ''}',
                    style: ts(color: b > 0 ? C.bad : C.ok),
                  ),
                ),
                Btn(
                  'Show parties',
                  sm: true,
                  onTap: () => setState(() {
                    gf = g;
                    vw = 'list';
                  }),
                ),
              ];
            }(),
        ],
      );
    } else {
      // round 65 (desktop app): S No · Action · Code · Name · GST due · Cash due · Balance · the other columns
      // (the Action column itself is moved to the front by the table); the phone keeps its order
      final desk = deskUi(context);
      List<X> ord<X>(List<X> l) => desk && l.length >= 13 ? [l[0], l[1], l[2], l[9], l[10], l[11], l[3], l[4], l[5], l[6], l[7], l[8], ...l.sublist(12)] : l;
      table = Tbl(
        loading: busy,
        empty: 'No parties',
        cardKeys: const ['Mobile', 'Balance', 'GST due', 'STP due', 'Area / category', 'GST'],
        onRow: (i) => openPartySummary(list[i]['id'], name: str(list[i]['name'])), // round 160: tapping a debtor / creditor opens its Party Summary (Party Ledger is there and in ⋮)
        h: ord<dynamic>([
          'S No',
          'Code',
          'Name',
          'Type',
          'City / Outer',
          'Area / category',
          'Address',
          'Mobile',
          desk ? 'GST No' : 'GST',
          'GST due',
          'STP due',
          'Balance',
          if (!isCred) 'Credit',
          '',
        ]),
        numCols: desk ? const {3, 4, 5} : const {9, 10, 11},
        rows: [
          for (var i = 0; i < list.length; i++)
            () {
              final p = list[i],
                  b = n0(p['bal']),
                  cust = p['type'] == 'Customer',
                  ci = cust ? str(p['creditIssue']) : '';
              final lim = [
                if (n0(p['creditLimit']) > 0) money(p['creditLimit']),
                if (n0(p['creditDays']) > 0) '${numStr(n0(p['creditDays']))} days',
              ].join(' · ');
              String dueCell(dynamic x) => n0(x) > 0.005 ? money(x) : (b.abs() > 0.005 ? money(0) : '–');
              return ord<dynamic>([
                sno(i, n0(data['page'] ?? 1).toInt().clamp(1, 1 << 30), n0(data['pageSize'] ?? 10).toInt()),
                cell(str(p['code']).ifEmpty('–').toUpperCase(), 80),
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 130, maxWidth: 180),
                  child: partyWho(db, p['id'], str(p['name']), s: str(p['company']), row: p),
                ), // round 21: red when due 30+ days
                cell(str(p['type']).ifEmpty('–'), 80),
                cell(str(p['loc']).ifEmpty('City'), 90),
                cell(str(p['group']).ifEmpty('–'), 120),
                cell(str(p['address']).ifEmpty('–'), 160),
                cell(str(p['mobile']).ifEmpty('–'), 105),
                cell(str(p['gst']).ifEmpty('–'), 135),
                dueCell(p['gstDue']),
                dueCell(p['cashDue']),
                NumCell(
                  Text(
                    '${money(b.abs())} ${b > 0.005
                        ? 'Dr'
                        : b < -0.005
                        ? 'Cr'
                        : ''}',
                    style: ts(
                      color: b > 0
                          ? C.bad
                          : b < -0.005
                          ? C.ok
                          : C.tx,
                    ),
                  ),
                ),
                if (!isCred)
                  ci.isNotEmpty
                      ? Tooltip(
                          message: ci,
                          child: Tag('Stop', icon: 'AlertTriangle', fg: C.bad, bg: C.badBg, border: C.badBd),
                        )
                      : lim.isNotEmpty
                      ? cell(lim, 90)
                      : '–',
                // round 48: the ⋮ menu has Details, Ledger, Print / PDF, Share, Edit and Delete on the phone and the
                // computer; the computer also shows Ledger and Share next to it
                () {
                  final acts = <Widget>[
                    detailBtn(p['type'] == 'Supplier' ? 'creditor' : 'debtor', p), // round 14
                    Btn('Party Ledger', icon: 'BookMarked', sm: true, tip: 'View party ledger', onTap: () => openPartyLedger(p['id'])),
                    Btn('Party Summary', icon: 'PieChart', sm: true, tip: 'Sales, purchases and products of this party', onTap: () => openPartySummary(p['id'], name: str(p['name']))), // round 160
                    Btn('Print / PDF', icon: 'Printer', sm: true, tip: 'Print the party details and full ledger', onTap: () => partyLedgerPdf(p['id'])),
                    Btn('Share', icon: 'Share2', sm: true, tip: 'Share the party details and full ledger as a PDF', onTap: () => partyLedgerPdf(p['id'], share: true)),
                    partyStatementBtn(p, sm: true), // round 133 (update): this party's statement on WhatsApp
                    if (pe) Btn('Edit', icon: 'Pencil', sm: true, tip: 'Edit party', onTap: () => _edit(partiesOf(db).where((x) => eqId(x['id'], p['id'])).firstOrNull ?? p)),
                    if (pd) Btn.bad('Delete', icon: 'Trash', sm: true, tip: 'Delete party', onTap: () => _del(p)),
                  ];
                  if (isPhone(context)) return Wrap(spacing: 4, children: acts);
                  // round 65 (desktop app): every action as its own icon (name on hover), no ⋮ menu
                  if (desk) return Wrap(spacing: 4, runSpacing: 4, children: acts);
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      acts[1],
                      const SizedBox(width: 4),
                      acts[4],
                      moreBtn(str(p['name']), acts),
                    ],
                  );
                }(),
              ]);
            }(),
        ],
      );
    }

    // round 5 phone: no List / Area-wise switch; search + New on one line; round 17: Area / category and City / Outer filters
    if (isPhone(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          phoneSearchRow(
            search: SearchIn(
              v: q,
              c: (v) => setState(() => q = v),
              ph: 'Search name / code / city / area',
              maxWidth: 1000,
            ),
            buttons: [
              if (pa)
                sqBtn('UserPlus', 'New ${isCred ? 'supplier' : 'customer'}', () => _edit(null), primary: true),
              // round 133 (update): no page ⋮ Share Statement here – it is per party (the row actions) and on Debtors & Creditors › All categories
            ],
          ),
          // round 34: search on top → the 4 cards → tabs / filters → the list
          PartyKpis(db: db, kind: kind, group: gf, kpi: asMap(asMap(data['summary'])['kpi']).isEmpty ? null : asMap(asMap(data['summary'])['kpi'])),
          // round 20: the Area / category dropdown became tabs, right under the search (swipe left / right to change)
          if (groups.isNotEmpty) catTabs,
          // round 17: City / Outer filter on the phone too
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              children: [
                Seg(
                  v: lf,
                  c: (v) => setState(() => lf = v),
                  o: const [
                    ['', 'All'],
                    ['City', 'City'],
                    ['Outer', 'Outer'],
                  ],
                ),
                const Spacer(),
                if (gf.isNotEmpty || lf.isNotEmpty)
                  Btn(
                    'Clear',
                    icon: 'X',
                    sm: true,
                    onTap: () => setState(() {
                      gf = '';
                      lf = '';
                    }),
                  ),
              ],
            ),
          ),
          // round 31: no count text under the All / City / Outer filter
          table,
          if (n0(data['pages']) > 1 || deskLayout)
            Pager(
              page: n0(data['page']).toInt(),
              pages: n0(data['pages']).toInt(),
              total: n0(data['total']).toInt(),
              onPage: (p) => setState(() => page = p),
            ),
        ],
      );
    }

    // round 34: search + filters on top → the 4 cards in one row → the list
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SearchIn(
                    v: q,
                    c: (v) => setState(() => q = v),
                    ph: 'Search name / code / city / area / category',
                    maxWidth: 340,
                  ),
                  Seg(
                    v: lf,
                    c: (v) => setState(() => lf = v),
                    o: const [
                      ['', 'All'],
                      ['City', 'City'],
                      ['Outer', 'Outer'],
                    ],
                  ),
                  Seg(
                    v: vw,
                    c: (v) => setState(() => vw = v),
                    o: const [
                      ['list', 'List'],
                      ['area', 'Area-wise'],
                    ],
                  ),
                ],
              ),
              Row(mainAxisSize: MainAxisSize.min, children: [
                if (pa)
                  Btn.primary(
                    'New ${isCred ? 'supplier' : 'customer'}',
                    icon: 'UserPlus',
                    tip: 'Alt + N',
                    onTap: () => _edit(null),
                  ),
              ]),
            ],
          ),
        ),
        PartyKpis(db: db, kind: kind, group: gf, kpi: asMap(asMap(data['summary'])['kpi']).isEmpty ? null : asMap(asMap(data['summary'])['kpi'])),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (groups.isNotEmpty) catTabs, // round 20: Area / category tabs
              table,
              if (vw == 'list' && (n0(data['pages']) > 1 || deskLayout))
                Pager(
                  page: n0(data['page']).toInt(),
                  pages: n0(data['pages']).toInt(),
                  total: n0(data['total']).toInt(),
                  onPage: (p) => setState(() => page = p),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

// phone: a full screen that scrolls (and loads more) as one page
/// round 48: a party's complete ledger as a PDF – the party's details on top (name, code, type, mobile, GST no.,
/// address, category, balances), then every entry (GST and Cash) in date order. [share] sends it straight to the
/// share sheet; otherwise the print preview opens. The Share of Debtors, Creditors and Debtors & Creditors uses it.
Future<void> partyLedgerPdf(dynamic id, {bool share = false, String from = '', String to = ''}) async {
  final db = store.db!; // round 120: the rows come from the server's ledger; the party from the masters
  List<M> all;
  M r;
  try {
    final x = await Api.report('ledger', {'account': 'P:$id', 'bill': '', 'pageSize': 'all', 'order': 'asc', if (from.isNotEmpty) 'from': from, if (to.isNotEmpty) 'to': to}); // round 131: the period
    if (x is! Map || x['rows'] is! List) throw ApiError('Could not load the full ledger. Please try again.');
    r = asMap(x);
    all = maps(x['rows']);
  } catch (e) {
    return notify(e is ApiError ? e.message : 'Could not load the full ledger. Please try again.');
  }
  final p = partyById(db, id) ?? {'name': r['name']};
  final pb = asMap(r['partyBalances']);
  String crdr(dynamic v) {
    final n = n0(v);
    return '${inGroup(n.abs())}${n > 0.005 ? ' Dr' : n < -0.005 ? ' Cr' : ''}';
  }

  final gstB = n0(pb['gst']), cashB = n0(pb['cash']), totB = pb.containsKey('total') ? n0(pb['total']) : n0(r['closing']);
  final co = str(firstSettings(db)?['name']).ifEmpty('Accounting');
  final nG = all.where((x) => str(x['bill']) == 'GST').length, nC = all.length - nG;
  final addr = [p['address'], p['city'], p['state'], p['pincode']].map(str).map((x) => x.trim()).where((x) => x.isNotEmpty).toSet().join(', ');
  final cols = ledgerPdfCols(all);
  final type = str(p['type']);
  final name = 'ledger-${str(p['name']).ifEmpty('party')}';
  final lines = [
    co,
    'Party ledger: ${str(p['name'])}',
    Api.gstOnly ? 'GST account · $nG entries · made ${fmtD(today())}' : 'GST and STP accounts · $nG GST + $nC STP entries · made ${fmtD(today())}', // round 92
    if (from.isNotEmpty || to.isNotEmpty) // round 131: the period of the ledger
      'Period: ${from.isEmpty ? 'from the start' : fmtD(from)} to ${to.isEmpty ? 'today' : fmtD(to)}${from.isNotEmpty ? ' · Opening b/f ${crdr(r['opening'])}' : ''} · Closing ${crdr(r['closing'])}',
  ];
  final info = <(String, String)>[
    if (str(p['code']).isNotEmpty) ('Code', str(p['code']).toUpperCase()),
    if (type.isNotEmpty) ('Type', type == 'Supplier' ? 'Creditor (Supplier)' : type == 'Customer' ? 'Debtor (Customer)' : type),
    if (str(p['company']).isNotEmpty) ('Company', str(p['company'])),
    if (str(p['mobile']).isNotEmpty) ('Mobile', str(p['mobile'])),
    ('GST No.', str(p['gst']).isNotEmpty ? str(p['gst']).toUpperCase() : 'URP (Unregistered)'), // round 106
    if (str(p['group'] ?? p['area']).isNotEmpty) ('Area / category', str(p['group'] ?? p['area'])),
    if (str(p['account']).isNotEmpty) ('Account Name', str(p['account'])), // round 153
    if (addr.isNotEmpty) ('Address', addr),
    ('GST balance', crdr(gstB)),
    if (!Api.gstOnly) ('STP balance', crdr(cashB)), // round 92: not in GST mode
    ('Total balance', crdr(Api.gstOnly ? gstB : totB)), // round 93: GST mode – equal to the GST balance
  ];
  Future<Uint8List> bytes([Paper? pp]) => tablePdfBytes(
    name,
    lines,
    ledgerPdfHead,
    cols.rows,
    foot: ['', 'Total / closing', ...cols.totals, crdr(Api.gstOnly ? gstB : totB)],
    right: const {2, 3, 4, 5, 6},
    infoTitle: str(p['name']),
    info: info,
    paper: pp,
  );
  if (share) return sendPdf(name, bytes);
  await sharePdfBytes(name, (_, pp) => bytes(pp), share: false);
}

/// round 152: the future ends when the ledger is closed (Global Search comes back after it)
Future<void> openPartyLedger(dynamic id) async {
  if (await store.need(parties: [id])) await _openPartyLedger(id); // round 120: the party's own rows
}

Future<void> _openPartyLedger(dynamic id) => openModal(
  (ctx) => PartyLedger(id: id),
  title: 'Ledger: ${pname(store.db!, id)}',
  maxWidth: 1180,
  page: phoneLayout,
);

/// Party statement from /reports/ledger: GST / Cash account filter, running balance, pages (latest page first)
class PartyLedger extends StatefulWidget {
  final dynamic id;
  const PartyLedger({super.key, required this.id});
  @override
  State<PartyLedger> createState() => _PartyLedgerState();
}

class _PartyLedgerState extends State<PartyLedger> with Refetch {
  @override
  void initState() {
    super.initState();
    backPages.add(this); // round 150: Backspace closes the ledger
    _pk0 = ctl.pageKey;
    ctl.addListener(_onPage); // round 156: another page opened → the ledger goes back to its default state
    // round 150: the filter key (F2 / Alt + F12): Custom, the From calendar open; Enter → To's calendar; Enter applies
    pagePeriodHooks[this] = () => setState(() {
          per = 'custom';
          _openFrom++;
        });
  }

  @override
  void dispose() {
    backPages.remove(this);
    pagePeriodHooks.remove(this);
    ctl.removeListener(_onPage);
    super.dispose();
  }

  /// round 156: leaving for another page and coming back shows the ledger as it opens: All, every account (Total), no
  /// custom dates (a new ledger window always opens that way too)
  int _pk0 = 0;
  void _onPage() {
    if (ctl.pageKey == _pk0) return;
    _pk0 = ctl.pageKey;
    if (!mounted) return;
    setState(() {
      f = 'ALL';
      per = 'all';
      cFrom = cTo = '';
      lp = 1;
    });
  }

  int _openFrom = 0, _openTo = 0;

  String f = 'ALL';
  // round 45: the latest 10 entries first, scrolling up loads the 10 before them (phone and desktop)
  final t = TailRows();
  bool loading = true;
  String _pk = '';
  int lp = 1; // round 66: the desktop page shown
  M? get data => t.loaded ? t.meta : null;
  // round 131: the period – All or a Custom From / To range
  String per = 'all', cFrom = '', cTo = '';
  bool _perPicked = false; // round 146: Custom was just picked – the From date takes the keyboard
  (String, String) get _range => switch (per) {
        'custom' => (cFrom, cTo), // round 168: Till Today / Till Yesterday are gone – All or Custom
        _ => ('', ''),
      };
  M get _params => {'account': 'P:${widget.id}', 'bill': f == 'ALL' ? '' : f, 'order': 'asc', if (_range.$1.isNotEmpty) 'from': _range.$1, if (_range.$2.isNotEmpty) 'to': _range.$2};

  /// round 131: the period bar – All · Custom (From / To), with the balance brought
  /// forward and the closing balance of the period
  Widget _periodBar(String Function(double) crdr) {
    final (a, b) = _range;
    final phone = isPhone(context);
    // round 168: ⋮ on the right of the same row – Pending Summary
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        // round 146 (desktop app): Tab reaches each choice (Enter / Space picks it); picking Custom puts the keyboard
        // in the From date, where the date is typed (5, 5/3, 05/03/2026) or picked (Space / F4); Tab goes on to To
        FocusTraversalGroup(
          child: Seg(key: const ValueKey('plPer'), v: per, c: (v) => setState(() {
                _perPicked = v == 'custom' && per != 'custom';
                per = v;
              }), o: const [
            ['all', 'All'],
            ['custom', 'Custom'],
          ]),
        ),
        if (per == 'custom')
          Row(mainAxisSize: MainAxisSize.min, children: [
            DateBox(key: const ValueKey('plFrom'), width: phone ? 130 : 145, v: cFrom, clearable: true, autoFocus: _perPicked, max: cTo.isEmpty ? null : cTo, c: (v) => setState(() => cFrom = v), openNow: _openFrom, onEnter: () => setState(() => _openTo++)),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text('to', style: ts(color: C.mu))),
            // round 150: Enter on To applies the dates – the keyboard goes onto the entries
            DateBox(key: const ValueKey('plTo'), width: phone ? 130 : 145, v: cTo, clearable: true, min: cFrom.isEmpty ? null : cFrom, c: (v) => setState(() => cTo = v), openNow: _openTo, onEnter: () => WidgetsBinding.instance.addPostFrameCallback((_) => pageEntryList(null)?.requestFocus())),
          ]),
        if (data != null && (a.isNotEmpty || b.isNotEmpty))
          Text(
            [
              if (a.isNotEmpty) 'Opening b/f ${crdr(n0(data?['opening']))}',
              'Closing${b.isNotEmpty ? ' on ${fmtD(b)}' : ''} ${crdr(n0(data?['closing']))}',
            ].join(' · '),
            style: ts(size: 12.5, w: FontWeight.w600, color: C.tx2),
          ),
        ])),
        PopupMenuButton<String>(
          key: const ValueKey('plMenu'),
          tooltip: 'More',
          icon: Ic('MoreVertical', size: 20, color: C.tx2),
          onSelected: (v) {
            if (v == 'pending') openPendingSummary(widget.id, name: str((store.db == null ? null : partyById(store.db!, widget.id))?['name']));
          },
          itemBuilder: (_) => [
            PopupMenuItem(key: const ValueKey('plPending'), value: 'pending', child: Row(children: [Ic('FileText', size: 15, color: C.tx2), const SizedBox(width: 10), Text('Pending Summary', style: ts())])),
          ],
        ),
      ]),
    );
  }
  Future<void> _older() async {
    await t.older(_params, forKey: t.key);
    setS(() {});
  }

  bool _wasFront = true, _coverPopup = false;
  @override
  Widget build(BuildContext context) {
    // round 165: back on the ledger after another page was opened on top of it (an entry, a summary …) → the dates go
    // back to the default (All) and the ledger loads again, as when it opens
    final front = ModalRoute.of(context)?.isCurrent ?? true;
    // round 167: a pop-up over the ledger (the From / To calendar, a menu, a dialog) is not "another page" – the custom
    // dates stay (before, closing the calendar reset them to All, so a custom range could not be picked)
    if (!front && _wasFront) {
      Route<dynamic>? top;
      Navigator.maybeOf(context)?.popUntil((r) {
        top = r;
        return true;
      });
      _coverPopup = top is PopupRoute || (top is ModalRoute && !(top as ModalRoute).opaque);
    }
    if (front && !_wasFront && !_coverPopup && (per != 'all' || cFrom.isNotEmpty || cTo.isNotEmpty)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          per = 'all';
          cFrom = cTo = '';
          lp = 1;
        });
      });
    }
    _wasFront = front;
    return ListenableBuilder(listenable: store, builder: (_, __) => _build());
  }

  /// phone: only the GST / Cash account balances (tap one to see that account) and the entries table,
  /// which keeps loading as you scroll
  /// round 15: the only cards on a ledger – GST, Cash and Total balance (tap one to see only that account; Total = all)
  Widget _balCards(double gstB, double cashB, double totB, String Function(double) crdr) {
    final phone = isPhone(context);
    // round 156: a period with an end date – the cards are the balances as on that date (said under each amount)
    // round 165: with a From date the cards are the balance of the period – said under each amount
    final st = _range.$1, end = _range.$2;
    final asOn = st.isNotEmpty ? '${fmtD(st)} – ${end.isEmpty ? 'today' : fmtD(end)}' : end.isEmpty ? '' : 'as on ${fmtD(end)}';
    Widget card(String k, String label, String ic, double b) {
      final on = f == k;
      return Expanded(
        child: Material(
          elevation: 2, // round 30: a shadow like the other cards
          shadowColor: const Color(0x40101828),
          color: on ? C.acSoft : C.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(phone ? 14 : 12),
            side: BorderSide(color: on ? C.ac : C.bdCard, width: on ? 1.6 : 1),
          ),
          child: InkWell(mouseCursor: kClick, 
            borderRadius: BorderRadius.circular(phone ? 14 : 12),
            onTap: () => setState(() => f = k),
            child: Padding(
              padding: phone
                  ? const EdgeInsets.fromLTRB(10, 10, 10, 10)
                  : const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  if (!phone) ...[
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(color: on ? C.card : C.acSoft, borderRadius: BorderRadius.circular(9)),
                      alignment: Alignment.center,
                      child: Ic(ic, size: 18, color: C.acIc),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ts(size: phone ? 11.5 : 12.5, w: FontWeight.w600, color: on ? C.acTx : C.mu),
                        ),
                        const SizedBox(height: 3),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            crdr(b),
                            style: ts(
                              size: phone ? 15 : 18,
                              w: FontWeight.w700,
                              color: b > 0.005
                                  ? kDr
                                  : b < -0.005
                                  ? kCr
                                  : C.tx,
                            ),
                          ),
                        ),
                        if (asOn.isNotEmpty) Text(asOn, key: ValueKey('plAsOn-$k'), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: phone ? 10.5 : 11.5, color: C.mu)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final gap = SizedBox(width: phone ? 8 : 12);
    return Row(
      children: [
        card('GST', 'GST balance', 'FileText', gstB),
        // round 93: GST mode – GST balance and Total balance, the same figure (STP is not in GST mode at all)
        if (!Api.gstOnly) ...[gap, card('CASH', 'STP balance', 'Banknote', cashB)],
        gap,
        card('ALL', 'Total balance', 'Scale', Api.gstOnly ? gstB : totB),
      ],
    );
  }

  /// phone: the GST / Cash / Total balance cards and the entries, which keep loading as you scroll
  Widget _phone(List<M> rows, double gstB, double cashB, double totB, String Function(double) crdr) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _balCards(gstB, cashB, totB, crdr),
        _periodBar(crdr),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 10, 2, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  Api.gstOnly
                      ? 'GST account entries'
                      : f == 'ALL'
                      ? 'All transactions · tap GST or STP to see only that one'
                      : '${f == 'GST' ? 'GST' : 'STP'} account entries',
                  style: ts(size: 12, color: C.mu),
                ),
              ),
              // round 10: share the party's ledger as a PDF (WhatsApp, mail…), like an invoice
              Btn('Share', icon: 'Share2', sm: true, onTap: () => _pdf(rows, gstB, cashB, totB, crdr, share: true)),
            ],
          ),
        ),
        // round 5: accounting-style lines – Dr in blue, Cr in red, running balance under each amount
        // round 46: the latest entry at the top, older ones below (they load as you scroll down)
        KeepPlace(
          view: jsonOf(_params), // round 142: the list keeps its place when it loads again
          ids: [for (final row in rows.reversed) TailRows.rowKey(row)],
          child: ledgerBox(
          [
            for (final row in rows.reversed)
              RowMark(id: TailRows.rowKey(row), child: ledgerLine(
                date: row['date'],
                type: str(row['type']),
                details:
                    (truthy(row['ref'])
                            ? '${row['ref']}${truthy(row['nar']) && row['nar'] != 'n' ? ' · ${row['nar']}' : ''}'
                            : str(row['nar']).ifEmpty(str(row['details'])))
                        .trim(),
                debit: n0(row['debit']),
                credit: n0(row['credit']),
                // round 165: no running "Bal …" line under each entry's amount (the cards and Opening / Closing say it)
                balance: null,
                billTag: truthy(row['bill']) ? billTag(str(row['bill'])) : null,
                onTap: () => openTxn({...row, 'partyId': widget.id}), // round 21 (127: with this ledger's party)
                onEdit: _canEdit(row) ? () => editLedgerTxn({...row, 'partyId': widget.id}) : null, // round 87: Admin – the edit waits on Approvals
                onDelete: canDeleteLedger(row) ? () => deleteLedgerTxn({...row, 'partyId': widget.id}) : null, // round 131
              )),
          ],
          loading: loading && data == null,
          empty: 'No ledger entries',
        )),
        OlderLoader(t: t, onOlder: _older),
      ],
    );
  }

  /// the whole ledger (all pages) as a PDF to print or save; round 10: [share] sends it straight to the share sheet
  Future<void> _pdf(
    List<M> rows,
    double gstB,
    double cashB,
    double totB,
    String Function(double) crdr, {
    bool share = false,
  }) => partyLedgerPdf(widget.id, share: share, from: _range.$1, to: _range.$2);

  // round 87: Edit on every entry of the ledger for the Admin (not on the opening balance line)
  bool get _admin => isAdmin(ctl.me);
  bool _canEdit(M row) => _admin && str(row['type']) != 'Opening' && truthy(row['id'] ?? row['ref']);
  // round 131: the Action column is there when any line can be edited or deleted
  bool get _acts => _admin || t.rows.any(canDeleteLedger);

  Widget _build() {
    final db = store.db!;
    final a = 'P:${widget.id}';
    final key = jsonOf([a, f, _range.$1, _range.$2]);
    if (t.key != key) {
      t
        ..key = key
        ..rows = []
        ..loaded = false
        ..hasMore = false;
    }
    // round 66 (desktop app): page numbers (page 1 = the latest entries) with the "Show N" limit; the phone keeps
    // loading older entries as you scroll. The entries, the GST / Cash split and the balances are the same as before.
    final paged = deskUi(context);
    final size = Pager.globalSize();
    if (key != _pk) {
      _pk = key;
      lp = 1;
    }
    // after a change anywhere the same number of latest entries is loaded again (the view stays where it was)
    want('ledger', paged ? jsonOf([key, lp, size]) : key, () async {
      setS(() => loading = true);
      try {
        if (paged) {
          await t.gotoPage(_params, lp, size, forKey: key);
          if (t.page != lp) lp = t.page;
        } else {
          await t.latest(_params, n: math.max(LEDGER_STEP, t.rows.length), forKey: key);
        }
      } finally {
        setS(() => loading = false);
      }
    });
    String crdr(double n) =>
        money(n.abs()) +
        (n > 0.005
            ? ' Dr'
            : n < -0.005
            ? ' Cr'
            : '');
    // round 156: All → the complete outstanding balance; Till Today / Till Yesterday / Custom → the GST, STP and Total
    // balance as on the period's end date (worked out on the server: rangeBalances)
    final rb = asMap(data?['rangeBalances']);
    // round 165: a Custom range with a From date → the balance of that period only (the cards change with the dates)
    final pb = (_range.$1.isNotEmpty || _range.$2.isNotEmpty) && rb.isNotEmpty && str(rb['to']) == _range.$2 && str(rb['from']) == _range.$1 ? rb : asMap(data?['partyBalances']);
    final gstB = pb['gst'] != null ? n0(pb['gst']) : bal(db, a, 'GST');
    final totB = pb['total'] != null ? n0(pb['total']) : bal(db, a);
    final cashB = pb['cash'] != null ? n0(pb['cash']) : r2(totB - gstB);
    final rows = t.rows;
    if (isPhone(context)) return _phone(rows, gstB, cashB, totB, crdr);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // round 15: no party profile / KPI cards / recent list – only the three balances, then every transaction
        _balCards(gstB, cashB, totB, crdr),
        _periodBar(crdr),
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 10),
          child: Row(
            children: [
              Text(
                Api.gstOnly ? 'GST account transactions' : f == 'ALL' ? 'All transactions' : '${f == 'GST' ? 'GST' : 'STP'} account transactions',
                style: ts(size: 14, w: FontWeight.w700),
              ),
              const SizedBox(width: 8),
              if (data != null) Text('${n0(data?['total']).toInt()}', style: ts(size: 12, color: C.mu)),
              const Spacer(),
              Btn(
                'Share',
                icon: 'Share2',
                sm: true,
                tip: 'Share this ledger as a PDF',
                onTap: () => _pdf(rows, gstB, cashB, totB, crdr, share: true),
              ),
              const SizedBox(width: 6),
              Btn('Print / PDF', icon: 'Printer', sm: true, onTap: () => _pdf(rows, gstB, cashB, totB, crdr)),
            ],
          ),
        ),
        // round 46: the latest entry is the first row; older ones load under the table as you scroll down
        Tbl(
          loading: loading && data == null,
          empty: 'No ledger entries',
          // round 142: the list keeps its place (and the entry the keyboard is on) when it loads again
          ids: [for (final row in rows.reversed) TailRows.rowKey(row)],
          view: jsonOf(_params),
          h: [...const ['Date', 'Type', 'Account', 'Details', 'Debit', 'Credit', 'Balance'], if (_acts) ''],
          numCols: const {4, 5, 6},
          onRow: (i) => openTxn({...rows[rows.length - 1 - i], 'partyId': widget.id}), // round 21: tap an entry to open its challan / receipt / voucher
          // round 139: Alt + I – Insert Voucher on the picked entry's date (the latest entry when none is picked)
          onInsert: (i) {
            final list = rows.reversed.toList();
            final row = i >= 0 && i < list.length ? list[i] : null;
            InsertVch.insertAt(row, InsertVch.dateAt(list, i < 0 ? 0 : i), party: str(widget.id));
          },
          rows: [
            for (final row in rows.reversed)
              () {
                final d = n0(row['debit']), c = n0(row['credit']), r = n0(row['balance']);
                final isPay = row['type'] == 'Receipt' || row['type'] == 'Payment';
                final link =
                    truthy(row['linkRef']) && row['linkRef'] != 'Opening balance' && row['linkRef'] != row['ref']
                    ? ' · Against ${row['linkRef']}'
                    : '';
                final base = truthy(row['ref'])
                    ? '${row['ref']}${truthy(row['nar']) && row['nar'] != 'n' ? ' · ${row['nar']}' : ''}'
                    : str(row['nar']).ifEmpty(str(row['details']).ifEmpty('–'));
                final detail = isPay && link.isNotEmpty
                    ? base + link
                    : (truthy(row['ref'])
                          ? '${row['ref']}${truthy(row['nar']) ? ' · ${row['nar']}' : ''}'
                          : str(row['nar']).ifEmpty(str(row['details']).ifEmpty('–')));
                return [
                  str(row['date']),
                  str(row['type']),
                  truthy(row['bill']) ? billTag(str(row['bill'])) : '',
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 260, maxWidth: 440),
                    child: Text(detail, style: ts(height: 1.35)),
                  ),
                  d != 0 ? money(d) : '–',
                  c != 0 ? money(c) : '–',
                  NumCell(
                    Text(
                      '${money(r.abs())} ${r > 0.005
                          ? 'Dr'
                          : r < -0.005
                          ? 'Cr'
                          : ''}',
                      style: ts(
                        w: FontWeight.w600,
                        color: r > 0.005
                            ? C.bad
                            : r < -0.005
                            ? C.ok
                            : C.tx,
                      ),
                    ),
                  ),
                  // round 87: the Admin's Edit – the change is sent to Approvals and counts once it is approved there
                  // round 131: Delete next to Edit (the Admin, or a user with that module's Delete tick)
                  if (_acts)
                    Wrap(spacing: 6, runSpacing: 4, children: [
                      if (_canEdit(row)) Btn('Edit', icon: 'Pencil', sm: true, tip: 'Edit this entry – the change goes to Approvals', onTap: () => editLedgerTxn({...row, 'partyId': widget.id})),
                      if (canDeleteLedger(row)) Btn.bad('Delete', icon: 'Trash', sm: true, tip: 'Delete this entry', onTap: () => deleteLedgerTxn({...row, 'partyId': widget.id})),
                    ]),
                ];
              }(),
          ],
        ),
        if (paged) TailPager(t: t, onPage: (p) => setState(() => lp = p)) else OlderLoader(t: t, onOlder: _older),
      ],
    );
  }
}
