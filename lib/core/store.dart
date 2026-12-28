// Port of src/db.js (the sync strategy) + the useStore hook from App.jsx.
//   • reads  — loadAll() pulls the whole book via GET /api/data, because the accounting rules in logic.dart need it in memory.
//   • writes — saveTables() diffs the new book against the last saved snapshot and sends each change through its own
//              module route (parties / products / challans / vouchers …), in order, exactly like the web app.
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'api.dart';
import 'js.dart';
import 'logic.dart';

final _uuidRe = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}(#.*)?$');
final _pUuidRe = RegExp(r'^P:[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}(#.*)?$');
String _fixCase(String x) {
  final i = x.indexOf('#');
  return i < 0 ? x.toLowerCase() : x.substring(0, i).toLowerCase() + x.substring(i).toUpperCase();
}

dynamic normKey(dynamic val) {
  if (val is! String || val.isEmpty) return val;
  final t = val.trim();
  if (_uuidRe.hasMatch(t)) return _fixCase(t);
  if (_pUuidRe.hasMatch(t)) return 'P:${_fixCase(t.substring(2))}';
  return t;
}

/// the /api/data answer → the book in the app's shape (opening stock of each product from its opening purchase)
M mapBook(M full) {
  final obMap = <String, M>{};
  for (final p in maps(full['purchases'])) {
    if (truthy(p['ob'])) {
      obMap[str(p['pid'])] = {'qty': p['qty'], 'rate': p['rate'] ?? (n0(p['qty']) != 0 ? r2(n0(p['amt']) / n0(p['qty'])) : 0), 'amt': p['amt']};
    }
  }
  final products = maps(full['products']).map((p) {
    final ob = obMap[str(p['id'])];
    return <String, dynamic>{...p, 'obQty': ob != null ? ob['qty'] : (p['obQty'] ?? 0), 'obRate': ob != null ? ob['rate'] : (p['obRate'] ?? 0), 'obAmt': ob != null ? ob['amt'] : (p['obAmt'] ?? 0)};
  }).toList();
  return <String, dynamic>{
    'parties': maps(full['parties']),
    'cats': maps(full['cats']),
    'products': products,
    'purchases': maps(full['purchases']),
    'quotes': maps(full['quotes']),
    'challans': maps(full['challans']),
    'vouchers': maps(full['vouchers']),
    'users': maps(full['users']),
    'settings': maps(full['settings']),
    'logs': maps(full['logs']),
    // round 119: the server's totals of the rows that are not sent (stock, numbers) – read once by the store
    // round 169: the whole book carries 'nos' too (the GST-only view leaves the STP entries out, numbers are shared)
    if (full['stock'] != null || full['nos'] != null) '_tot': {'stock': full['stock'], 'nos': full['nos'], 'bals': full['bals']},
  };
}

/// round 115 (speed): runs on the background thread that decoded a big /api/data answer: the book in the app's shape
/// and its two copies (the saved state and the screen's copy) are made there and handed over without copying, so the
/// app's screen thread does no whole-book work when the book is loaded (it used to copy it twice, ~1 s on a phone).
dynamic prepareBook(dynamic d) {
  if (d is! Map || d['data'] is! Map || (d['data'] as Map)['products'] == null) return d;
  final book = mapBook(asMap(d['data']));
  final part = (d['data'] as Map)['part'];
  return <String, dynamic>{...d.cast<String, dynamic>(), 'data': <String, dynamic>{'__pre': true, 'book': book, 'snap': deepCopy(book), 'copy': deepCopy(book), if (part != null) 'part': part}};
}

class DataLayer {
  static M? _snapshot;
  static Future<void> _queue = Future.value();
  static void Function(Object e)? onError;
  static void Function(String msg)? onNote; // round 36

  /// round 115: a ready second copy of the last loaded book (made on the background thread) – see takeCopy
  static M? _copy;

  /// the second copy of [book] made with it in the background, or a new copy
  static M copyOf(M book) {
    final c = _copy;
    _copy = null;
    return c ?? (deepCopy(book) as M);
  }

  /// the /settings answer's extra fields go into the book's settings row (what /data leaves out)
  static void _mergeCo(M data, M co) {
    var settings = maps(data['settings']);
    if (settings.isEmpty) settings = [{'id': 'co', 'ver': 7, 'name': 'Accounting', 'banks': [], 'godowns': []}];
    for (final k in ['cashShowCo', 'rolePerms', 'phone2', 'logo', 'email', 'website', 'pan', 'city', 'state', 'pincode', 'logos', 'cashCo', 'waAuto', 'waTemplate', 'waNumber', 'waLang', 'waReady', 'waDefaults', 'gstApi', 'waEvents', 'waAllowed', 'gstAllowed']) { // round 110: gstApi, waEvents; round 111: waAllowed, gstAllowed (Super Admin)
      if (co.containsKey(k) && co[k] != null && (co[k] != '' || settings[0][k] == null)) settings[0][k] = co[k];
    }
    if (!truthy(settings[0]['name'])) settings[0]['name'] = 'Accounting';
    data['settings'] = settings;
  }

  /// round 116 (loading only what is needed): the small part of the book every screen needs – settings, categories,
  /// parties, products, users (no challans, vouchers or purchases). The Dashboard opens with it at once; the rest of
  /// the book comes in the background (AppStore.ensureFull). Returns (book, true) when the server sent the whole book
  /// anyway (a server before round 116 does not know ?part=masters) – then it is used as the full book.
  static Future<(M, bool)> loadMasters() async {
    _copy = null;
    try {
      final got = await Future.wait([Api.api('/data', params: {'part': 'masters'}), Api.settingsGet().catchError((_) => null)]);
      final raw = got[0];
      final co = got[1] is Map ? asMap(got[1]) : <String, dynamic>{};
      if (raw is Map && raw['__pre'] == true) {
        final data = asMap(raw['book']), snap = asMap(raw['snap']), copy = asMap(raw['copy']);
        for (final b in [data, snap, copy]) {
          _mergeCo(b, co);
        }
        _snapshot = snap; // round 119: the masters are saved by difference too (no whole book)
        if (raw['part'] == 'masters') return (data, false);
        _copy = copy;
        return (data, true);
      }
      if (raw is Map && raw['products'] != null) {
        final data = mapBook(asMap(raw));
        _mergeCo(data, co);
        _snapshot = deepCopy(data) as M;
        if (raw['part'] == 'masters') return (data, false);
        return (data, true);
      }
    } on ApiError catch (e) {
      if (e.auth) throw ApiError('Session expired — please log in again', auth: true);
      rethrow;
    }
    return (await loadAll(), true);
  }

  static Future<M> loadAll() async {
    _copy = null;
    try {
      trace('loadAll start');
      // /data has the book; /settings adds what /data leaves out (Godown role permissions, Cash challan
      // company option, second phone) — the same two sources the React app reads.
      final got = await Future.wait([Api.api('/data'), Api.settingsGet().catchError((_) => null)]);
      final full = got[0];
      final co = got[1] is Map ? asMap(got[1]) : <String, dynamic>{};
      trace('loadAll got ${full.runtimeType}');
      // round 115 (speed): a big book comes already turned into the app's shape, with its two copies, from the
      // background thread that decoded it (prepareBook) – the screen does not stop for the copies any more
      if (full is Map && full['__pre'] == true) {
        final data = asMap(full['book']), snap = asMap(full['snap']), copy = asMap(full['copy']);
        for (final b in [data, snap, copy]) {
          _mergeCo(b, co);
        }
        trace('loadAll prepared in the background');
        _snapshot = snap;
        _copy = copy;
        return data;
      }
      if (full is Map && full['products'] != null) {
        final data = mapBook(asMap(full));
        _mergeCo(data, co);
        trace('loadAll mapped');
        _snapshot = deepCopy(data) as M;
        trace('loadAll copied');
        return data;
      }
    } on ApiError catch (e) {
      if (e.auth) {
        // round 116: the token is dropped by the call itself (only when it is still the current login); a late answer of
        // an old login must not sign out the new one
        throw ApiError('Session expired — please log in again', auth: true);
      }
      debugPrint('Falling back from /api/data to individual endpoints: ${e.message}');
    }
    // fallback: master routes one by one
    late List<dynamic> res;
    try {
      res = await Future.wait([
        Api.parties.list(),
        Api.products.list(),
        Api.categories.list(),
        Api.banks.list(),
        Api.godowns.list(),
        Api.settingsGet(),
        Api.headsGet(),
        Api.vouchers.list({'type': 'Opening', 'pageSize': 500}),
      ]);
    } on ApiError catch (e) {
      if (e.auth) {
        // round 116: the token is dropped by the call itself (only when it is still the current login); a late answer of
        // an old login must not sign out the new one
        throw ApiError('Session expired — please log in again', auth: true);
      }
      throw ApiError('Could not load data from the server: ${e.message}', status: e.status, offline: e.offline); // round 99: keep why
    }
    final cats = maps(res[2])
        .map((c) => <String, dynamic>{
              'id': c['id'],
              'code': str(c['code']),
              'name': c['name'],
              if (truthy(c['parentId'])) 'parent': c['parentId'],
              // round 108: the defaults of the category's products
              if (truthy(c['hsn'])) 'hsn': str(c['hsn']),
              if (truthy(c['unit'])) 'unit': str(c['unit']),
              if (c['sell'] != null && c['sell'] != '') 'sell': n0(c['sell']),
            })
        .toList();
    final parties = maps(res[0])
        .map((p) => <String, dynamic>{
              'id': p['id'],
              'type': p['type'],
              'name': p['name'],
              'company': str(p['company']),
              'email': str(p['email']),
              'mobile': str(p['mobile']),
              'altMobile': str(p['altMobile']), // round 98
              'altMobile2': str(p['altMobile2']),
              'address': str(p['address']),
              'gst': str(p['gst']),
              'urp': truthy(p['urp']) && str(p['gst']).trim().isEmpty, // round 106; round 169: only when ticked (from the server)
              'group': str(p['area'] ?? p['group']),
              'loc': truthy(p['loc']) ? p['loc'] : 'City',
              if (p['account'] != null) 'account': str(p['account']), // round 169: Account Name kept (empty = not set)
              'code': str(p['code']),
              'creditLimit': p['creditLimit'] == null ? '' : n0(p['creditLimit']),
              'creditDays': p['creditDays'] ?? '',
              'dob': str(p['dob']),
              'anniversary': str(p['anniversary']),
              'obG': n0(p['obG']),
              'obGSide': p['obGSide'] ?? (p['type'] == 'Supplier' ? 'Cr' : 'Dr'),
              'obGBank': str(p['obGBank']),
              'obC': n0(p['obC']),
              'obCSide': p['obCSide'] ?? (p['type'] == 'Supplier' ? 'Cr' : 'Dr'),
              'obCBank': str(p['obCBank']),
            })
        .toList();
    final products = maps(res[1])
        .map((p) => <String, dynamic>{
              'id': p['id'],
              'code': str(p['code']),
              'cid': str(p['categoryId'] ?? p['cid']),
              'name': p['name'],
              'unit': p['unit'],
              'hsn': str(p['hsn']),
              'gst': p['gst'] == null ? 18 : n0(p['gst']),
              'sell': p['sell'] == null ? '' : n0(p['sell']),
              'sqft': p['sqft'] == null ? '' : n0(p['sqft']),
              'alt': str(p['altUnit'] ?? p['alt']),
              'af': p['altFactor'] == null ? (p['af'] == null ? '' : n0(p['af'])) : n0(p['altFactor']),
              'obQty': n0(p['obQty']),
              'obRate': n0(p['obRate']),
              'obAmt': n0(p['obAmt']),
            })
        .toList();
    final company = asMap(res[5]), heads = asMap(res[6]);
    final expC = asList(heads['expCats']).map((h) => h is String ? h : str((h as Map)['name'])).toList();
    final incC = asList(heads['incCats']).map((h) => h is String ? h : str((h as Map)['name'])).toList();
    final s0 = <String, dynamic>{
      'id': 'co',
      'ver': 7,
      'name': truthy(company['name']) ? company['name'] : 'Accounting',
      'address': str(company['address']),
      'phone': str(company['phone']),
      'phone2': str(company['phone2']),
      'gst': str(company['gst']),
      'bank': str(company['bank']),
      'terms': str(company['terms']),
      'waAfterOk': company['waAfterOk'] ?? true,
      'cashShowCo': truthy(company['cashShowCo']),
      'rolePerms': company['rolePerms'],
      'banks': maps(res[3]).map((b) => {'id': b['id'], 'name': b['name'], 'kind': b['kind']}).toList(),
      'godowns': maps(res[4]).map((g) => {'id': g['id'], 'name': g['name']}).toList(),
      if (truthy(company['logo'])) 'logo': company['logo'],
      if (truthy(company['obDate'])) 'obDate': str(company['obDate']).substring(0, 10),
      if (expC.isNotEmpty) 'expCats': expC,
      if (expC.isNotEmpty) 'expDirect': heads['expDirect'] ?? [],
      if (incC.isNotEmpty) 'incCats': incC,
      if (incC.isNotEmpty) 'incDirect': heads['incDirect'] ?? [],
    };
    final purchases = <M>[];
    for (final p in products) {
      if (n0(p['obQty']) > 0) {
        purchases.add({'id': 'OB_${p['id']}', 'date': s0['obDate'] ?? today(), 'pid': p['id'], 'qty': n0(p['obQty']), 'rate': n0(p['obRate']), 'amt': n0(p['obQty']) * n0(p['obRate']), 'adj': true, 'ob': true});
      }
    }
    final ov = res[7] is List ? res[7] : asList(asMap(res[7])['rows']);
    final vouchers = maps(ov).map((v) => <String, dynamic>{...v, 'dr': normKey(v['dr']), 'cr': normKey(v['cr']), 'ob': normKey(v['ob'])}).toList();
    final data = <String, dynamic>{'parties': parties, 'cats': cats, 'products': products, 'purchases': purchases, 'quotes': <M>[], 'challans': <M>[], 'vouchers': vouchers, 'users': <M>[], 'settings': [s0], 'logs': <M>[]};
    _snapshot = deepCopy(data) as M;
    return data;
  }

  // ── frontend record shape → module API body ──
  static M _partyBody(M p) => {
        'id': p['id'],
        'type': p['type'],
        'code': p['code'],
        'name': p['name'],
        'company': p['company'],
        'email': p['email'],
        'mobile': p['mobile'],
        if (p['altMobile'] != null) 'altMobile': str(p['altMobile']), // round 98: left out = kept on the server
        if (p['altMobile2'] != null) 'altMobile2': str(p['altMobile2']),
        'address': p['address'],
        'gst': p['gst'],
        'urp': p['urp'] == true && str(p['gst']).trim().isEmpty, // round 106; round 169: only when ticked
        'area': truthy(p['group']) ? p['group'] : p['area'],
        'loc': p['loc'],
        if (p['account'] != null) 'account': str(p['account']), // round 153: Account Name (GST | STP | '')
        'creditLimit': p['creditLimit'],
        'creditDays': p['creditDays'],
        if (p['dob'] != null) 'dob': str(p['dob']),
        if (p['anniversary'] != null) 'anniversary': str(p['anniversary']),
        'obG': p['obG'] != null && p['obG'] != '' ? n0(p['obG']) : 0,
        'obGSide': p['obGSide'] ?? (p['type'] == 'Supplier' ? 'Cr' : 'Dr'),
        'obGBank': str(p['obGBank']),
        'obC': p['obC'] != null && p['obC'] != '' ? n0(p['obC']) : 0,
        'obCSide': p['obCSide'] ?? (p['type'] == 'Supplier' ? 'Cr' : 'Dr'),
        'obCBank': str(p['obCBank']),
      };
  static M _productBody(M p) => {
        'id': p['id'],
        if (truthy(p['code'])) 'code': p['code'],
        'categoryId': p['cid'],
        'name': p['name'],
        'unit': p['unit'],
        'hsn': p['hsn'],
        'gst': p['gst'],
        'sell': p['sell'],
        'sqft': p['sqft'],
        'altUnit': p['alt'],
        'altFactor': p['af'],
        'obQty': p['obQty'] != null && p['obQty'] != '' ? n0(p['obQty']) : 0,
        'obRate': p['obRate'] != null && p['obRate'] != '' ? n0(p['obRate']) : 0,
      };
  static M _catBody(M c) => {
        'id': c['id'],
        if (truthy(c['code'])) 'code': c['code'],
        'name': c['name'],
        'parentId': truthy(c['parent']) ? c['parent'] : null,
        // round 108: sent only when the book has them (left out = kept on the server)
        for (final k in const ['hsn', 'unit', 'sell'])
          if (c.containsKey(k)) k: c[k],
      };
  static M _bankBody(M b) => {'id': b['id'], 'name': b['name'], 'kind': b['kind']};
  static M _godownBody(M g) => {'id': g['id'], 'name': g['name']};
  static List<M> _banksOf(M? d) => maps(firstSettings(d)?['banks']);
  static List<M> _godownsOf(M? d) => maps(firstSettings(d)?['godowns']);
  static List<M> _catsSorted(dynamic cats) => [...maps(cats).where((c) => !truthy(c['parent'])), ...maps(cats).where((c) => truthy(c['parent']))];

  /// round 169: what an entry sends to the server (a test checks that the Collect Payment link goes with it)
  static M voucherBody(M v) => _voucherBody(v);
  static M _voucherBody(M v) => {
        'id': v['id'],
        'date': v['date'],
        'type': v['type'],
        'dr': normKey(v['dr']),
        'cr': normKey(v['cr']),
        'amt': v['amt'],
        'nar': v['nar'],
        'ref': v['ref'],
        'bill': v['bill'],
        'cat': v['cat'],
        'chq': v['chq'],
        'vno': v['vno'],
        'against': v['against'],
        'ch': v['ch'],
        if (v['forCh'] != null) 'forCh': v['forCh'], // round 169: Collect Payment – the challan this receipt is for
        'depBank': normKey(v['depBank']),
        'depOn': v['depOn'],
        'dep': v['dep'],
        'ob': normKey(v['ob']),
      };
  /// round 75: what a challan sends to the server (a test checks that a Claim goes with it)
  static M challanBody(M c) => _challanBody(c);
  static M _challanBody(M c) => {
        for (final k in ['id', 'no', 'date', 'at', 'party', 'bill', 'inter', 'status', 'paid', 'by', 'byId', 'okBy', 'okOn', 'okAt', 'from', 'driver', 'vehicle', 'project', 'direct', 'paperNo', 'ret', 'stp', 'inc', 'dlv', 'dlvGst', 'disc', 'discPct', 'claim', 'nar', 'ro', 'items']) k: c[k], // round 75: + claim (a Claim was saved as a Discount)
      };
  static M _quoteBody(M q) => {
        // round 154: + the challan's Freight, Claim / Discount, Narration and round off
        for (final k in ['id', 'no', 'date', 'party', 'bill', 'inter', 'status', 'validTill', 'terms', 'notes', 'by', 'inc', 'dlv', 'dlvGst', 'disc', 'discPct', 'claim', 'nar', 'ro', 'items']) k: q[k],
      };
  /// round 154: what a quotation sends to the server (a test checks the new fields go with it)
  static M quoteBody(M q) => _quoteBody(q);

  static List<M> _extractInvoices(dynamic list) {
    final inv = <String, M>{};
    for (final p in maps(list)) {
      if (truthy(p['adj'])) continue;
      final key = truthy(p['inv']) ? str(p['inv']) : 'L_${p['id']}';
      inv.putIfAbsent(
          key,
          () => {
                'id': key,
                'no': truthy(p['invNo']) ? p['invNo'] : null,
                'date': p['date'],
                'supplierId': truthy(p['sup']) ? p['sup'] : null,
                'sup': truthy(p['sup']) ? p['sup'] : null,
                'billNo': truthy(p['billNo']) ? p['billNo'] : null,
                'mode': truthy(p['mode']) ? p['mode'] : null,
                'bill': truthy(p['bill']) ? p['bill'] : 'CASH',
                'inter': truthy(p['inter']),
                'inc': truthy(p['inc']), // round 50: rates typed incl. GST
                'stp': n0(p['stp']), // round 55: cash for party (not part of the bill)
                'dlv': n0(p['dlv']), // round 53: freight amount (before GST)
                'dlvGst': n0(p['dlvGst']),
                'disc': n0(p['disc']), // round 55: claim discount (lines are saved after it)
                'discPct': n0(p['discPct']),
                'frt': n0(p['frt']), // round 159: the Freight amount (its part of dlv)
                'claim': truthy(p['claim']), // round 159
                'roundOff': n0(p['round']),
                'partPaid': n0(p['part']),
                'partMode': truthy(p['partMode']) ? p['partMode'] : null,
                'advAmt': n0(p['advAmt']),
                'advAmt2': n0(p['advAmt2']),
                'part2': n0(p['part2']),
                'partMode2': truthy(p['partMode2']) ? p['partMode2'] : null,
                'pays': p['pays'] is List && (p['pays'] as List).isNotEmpty ? p['pays'] : null,
                'paidNow': p['paidNow'] == null ? null : n0(p['paidNow']),
                'clientPosted': true,
                'pending': truthy(p['pend']) || truthy(p['rej']),
                'rejected': truthy(p['rej']),
                'okBy': truthy(p['okBy']) ? p['okBy'] : null,
                'nar': str(p['nar']), // round 16
                'source': truthy(p['src']) ? p['src'] : null,
                'madeBy': truthy(p['by']) ? p['by'] : null,
                'items': <M>[],
              });
      (inv[key]!['items'] as List).add({
        'pid': p['pid'],
        'productId': p['pid'],
        'gd': truthy(p['gd']) ? p['gd'] : null,
        'godownId': truthy(p['gd']) ? p['gd'] : null,
        'qty': n0(p['qty']),
        'amt': n0(p['amt']),
        'amount': n0(p['amt']),
        'gst': n0(p['gst']),
        'gstRate': n0(p['gst']),
        'tax': n0(p['tax']),
      });
    }
    return inv.values.toList();
  }

  static Future<void> _syncUpserts(Crud route, List<M> cur, List<M> prev, M Function(M) body, {void Function(String oldId, String newId)? onIdChange, bool Function(M b, M was)? skipUpdate, void Function(M row, String oldNo, String newNo)? onNoChange, List<String> noKeys = const ['no']}) async {
    // round 115 (speed): a row that is the same as in the saved copy is skipped at once. Every row of the table used
    // to be turned into its request body and written out as text, on every save, for every table.
    final prevById = {for (final r in prev) str(r['id']): r};
    for (final r in cur) {
      final p = prevById[str(r['id'])];
      if (p != null && deepEq(r, p)) continue;
      final b = body(r), was = p == null ? null : jsonOf(body(p));
      if (was == null) {
        // Products / categories: the server picks the next free code itself. Sending a code on create hits a server check
        // that fails, so a hand-typed code is set with an update right after (the update path checks codes correctly).
        final codeRoute = route == Api.products || route == Api.categories;
        final code = str(b['code']).trim();
        final custom = codeRoute && code.isNotEmpty && !RegExp(r'^(PROD|CAT|SUBCAT)-\d+$', caseSensitive: false).hasMatch(code);
        final created = await route.create(codeRoute ? ({...b}..remove('code')) : b);
        // round 36: the server gives the challan number – one taken meanwhile on another phone moves to the next free one
        // round 38: the same for quotations, purchase invoices, receipts (ref) and payments (vno)
        for (final k in noKeys) {
          if (onNoChange != null && created is Map && truthy(created[k]) && truthy(r[k]) && str(created[k]) != str(r[k])) {
            final was = str(r[k]);
            r[k] = created[k];
            onNoChange(r, was, str(created[k]));
          }
        }
        if (created is Map && created['id'] != null && str(r['id']) != str(created['id'])) {
          final oldId = str(r['id']);
          r['id'] = created['id'];
          onIdChange?.call(oldId, str(created['id']));
        }
        if (custom && created is Map && created['id'] != null) {
          await route.update(str(created['id']), b);
        } else if (codeRoute && created is Map && truthy(created['code'])) {
          r['code'] = created['code'];
        }
      } else if (jsonOf(b) != was) {
        if (skipUpdate != null && skipUpdate(b, asMap(_decode(was)))) continue;
        final saved = await route.update(str(r['id']), b);
        for (final k in noKeys) {
          if (onNoChange != null && saved is Map && truthy(saved[k]) && truthy(r[k]) && str(saved[k]) != str(r[k])) {
            final old = str(r[k]);
            r[k] = saved[k];
            onNoChange(r, old, str(saved[k]));
          }
        }
      }
    }
  }

  static dynamic _decode(String s) {
    try {
      return jsonDecode(s);
    } catch (_) {
      return {};
    }
  }

  static Future<void> _syncDeletes(Crud route, List<M> cur, List<M> prev) async {
    final ids = cur.map((r) => str(r['id'])).toSet();
    for (final r in prev) {
      if (ids.contains(str(r['id']))) continue;
      try {
        await route.remove(str(r['id']));
      } on ApiError catch (e) {
        if (e.status != 404) rethrow;
      }
    }
  }

  static const _companyFields = ['name', 'address', 'phone', 'gst', 'bank', 'terms', 'logo', 'obDate', 'waAfterOk'];
  static const _headFields = ['expCats', 'incCats', 'expDirect', 'incDirect'];

  static Future<void> _persist(M data, M? prev0) async {
    final prev = prev0 ?? <String, dynamic>{};
    final c = asMap(firstSettings(data)), pc = asMap(firstSettings(prev));
    // round 115: a table that did not change at all is not looked at row by row
    if (!same(data['cats'], prev['cats'])) await _syncUpserts(Api.categories, _catsSorted(data['cats']), _catsSorted(prev['cats']), _catBody);
    if (!same(data['products'], prev['products'])) await _syncUpserts(Api.products, maps(data['products']), maps(prev['products']), _productBody);
    if (!same(data['parties'], prev['parties'])) await _syncUpserts(Api.parties, maps(data['parties']), maps(prev['parties']), _partyBody, onIdChange: (oldId, newId) {
      for (final v in maps(data['vouchers'])) {
        if (truthy(v['ob']) && str(v['ob']).startsWith('P:$oldId#')) v['ob'] = str(v['ob']).replaceFirst('P:$oldId#', 'P:$newId#');
        if (v['dr'] == 'P:$oldId') v['dr'] = 'P:$newId';
        if (v['cr'] == 'P:$oldId') v['cr'] = 'P:$newId';
      }
    });
    await _syncUpserts(Api.banks, _banksOf(data), _banksOf(prev), _bankBody);
    await _syncUpserts(Api.godowns, _godownsOf(data), _godownsOf(prev), _godownBody);
    final coChanged = _companyFields.where((k) => !same(c[k], pc[k])).toList();
    if (coChanged.isNotEmpty) await Api.settingsUpdate({for (final k in coChanged) k: c[k] ?? (k == 'logo' ? '' : null)});
    if (_headFields.any((k) => !same(c[k], pc[k]))) await Api.headsReplace({for (final k in _headFields) k: c[k] ?? []});

    if (!same(data['challans'], prev['challans'])) {
      await _syncUpserts(Api.challans, maps(data['challans']), maps(prev['challans']), _challanBody,
          // only "paid" differs and this change did not move it: the server already has the right figure, skip the write
          skipUpdate: (b, w) => jsonOf({...b, 'paid': 0}) == jsonOf({...w, 'paid': 0}) && paidBase[str(b['id'])] == jsonOf(b['paid']),
          // round 36: the challan got another number from the server – its own sale entries (saved next) follow it
          onNoChange: (c, oldNo, newNo) {
            final p = 'P:${str(c['party']).toLowerCase()}';
            for (final v in maps(data['vouchers'])) {
              if (v['ref'] != oldNo || (str(v['dr']).toLowerCase() != p && str(v['cr']).toLowerCase() != p)) continue;
              v['ref'] = newNo;
              if (v['nar'] is String) v['nar'] = str(v['nar']).replaceAll(oldNo, newNo);
            }
            onNote?.call('Challan number $oldNo was just used on another device – this challan is saved as $newNo');
          });
      await _syncDeletes(Api.challans, maps(data['challans']), maps(prev['challans']));
    }
    // round 38: purchase invoices are saved before the entries, so an invoice that gets another number from the server
    // (its number was just used on another device) takes its own new entries with it
    if (!same(data['purchases'], prev['purchases'])) {
      final ci = _extractInvoices(data['purchases']), pi = _extractInvoices(prev['purchases']);
      final oldV = {for (final v in maps(prev['vouchers'])) str(v['id'])};
      await _syncUpserts(Api.purchases, ci, pi, (i) => i, onNoChange: (inv, oldNo, newNo) {
        for (final p in maps(data['purchases'])) {
          if (str(p['inv']) == str(inv['id']) || (!truthy(p['inv']) && 'L_${p['id']}' == str(inv['id']))) p['invNo'] = newNo;
        }
        for (final v in maps(data['vouchers'])) {
          if (oldV.contains(str(v['id'])) || v['ref'] != oldNo) continue;
          v['ref'] = newNo;
          if (v['nar'] is String) v['nar'] = str(v['nar']).replaceAll(oldNo, newNo);
        }
        onNote?.call('Purchase invoice number $oldNo was just used on another device – this invoice is saved as $newNo');
      });
      await _syncDeletes(Api.purchases, ci, pi);
    }
    if (!same(data['vouchers'], prev['vouchers'])) {
      bool managedOb(M v) => str(v['ob']).startsWith('P:') || str(v['ob']).startsWith('S:');
      final cv = maps(data['vouchers']).where((v) => !managedOb(v)).toList();
      final pv = maps(prev['vouchers']).where((v) => !managedOb(v)).toList();
      // round 36: removed entries go first – an edited challan's old sale entries are gone before its new ones are
      // posted (the server keeps one set of sale entries per challan)
      await _syncDeletes(Api.vouchers, cv, pv);
      // round 38: a receipt / payment number just used on another device: the server gives the next free one
      await _syncUpserts(Api.vouchers, cv, pv, _voucherBody, noKeys: const ['ref', 'vno'], onNoChange: (v, oldNo, newNo) {
        if (v['type'] == 'Receipt' || v['type'] == 'Payment') onNote?.call('${v['type']} number $oldNo was just used on another device – this entry is saved as $newNo');
        // round 169: the next number goes on from the one the server gave, so the same note does not come again
        final m = RegExp(r'^(.*?)(\d+)$').firstMatch(newNo);
        if (m != null) {
          final n = int.parse(m.group(2)!);
          if ((noFloor[m.group(1)!] ?? 0) < n) noFloor[m.group(1)!] = n;
        }
      });
    }
    if (!same(data['quotes'], prev['quotes'])) {
      await _syncUpserts(Api.quotations, maps(data['quotes']), maps(prev['quotes']), _quoteBody, onNoChange: (q, oldNo, newNo) {
        onNote?.call('Quotation number $oldNo was just used on another device – this quotation is saved as $newNo');
      });
      await _syncDeletes(Api.quotations, maps(data['quotes']), maps(prev['quotes']));
    }
    await _syncDeletes(Api.parties, maps(data['parties']), maps(prev['parties']));
    await _syncDeletes(Api.products, maps(data['products']), maps(prev['products']));
    await _syncDeletes(Api.categories, _catsSorted(data['cats']), _catsSorted(prev['cats']).reversed.toList());
    await _syncDeletes(Api.banks, _banksOf(data), _banksOf(prev));
    await _syncDeletes(Api.godowns, _godownsOf(data), _godownsOf(prev));
  }

  /// Diff-based save. Writes are queued so they apply in order; the baseline only advances after a save fully succeeds.
  static Future<void> saveTables(M data, {void Function(M revert)? onOfflineRevert}) {
    _queue = _queue.then((_) async {
      lastFailed = false;
      lastQueued = false;
      final q0 = Api.queued;
      Api.saveBatch = uid();
      try {
        await _persist(data, _snapshot);
      } finally {
        Api.saveBatch = null;
        lastQueued = Api.queued > q0;
      }
      _snapshot = deepCopy(data) as M;
    }).catchError((e) {
      lastFailed = true;
      if (e is ApiError && e.offline && _snapshot != null) onOfflineRevert?.call(deepCopy(_snapshot) as M);
      onError?.call(e);
    });
    return _queue;
  }

  static Future<void> whenSaved() => _queue;

  /// round 119: rows of a part of the book that came later (a party's challans and entries) go into the saved state
  /// too, so the next save sends only what really changed
  static void putSnapshot(M Function(M book) f) {
    final s = _snapshot;
    if (s != null) _snapshot = f(s);
  }
  static Map<String, String> paidBase = {};
  static bool lastFailed = false;
  /// round 45: the last save (or part of it) went to the Approvals page instead of the books
  static bool lastQueued = false;
}

const APPROVAL_SENT = 'Sent to the admin for approval ⏳ It will count once the admin approves it.';
/// round 87: the Admin's own edit from the Party Ledger
const APPROVAL_SENT_ADMIN = 'Sent to Approvals ⏳ The ledger changes once you approve it on the Approvals page.';

/// The live book for the logged-in user (React's useStore): db, up(fn), replace, error.
class AppStore extends ChangeNotifier {
  M? db;
  M? _raw; // the book as the server last sent it (to tell whether a refresh changed anything)
  bool _settled = false; // db has been through settle() (true after the first save)
  String err = '';
  /// round 99: why the data could not be loaded – 'net' (no internet on this phone / PC) or 'server' (the internet
  /// works but the server did not answer, or answered with an error). The error screen shows a plain message for it.
  String errKind = 'server';
  int dataVersion = 0; // bumps after every save anywhere (React's useDataVersion)
  StreamSubscription? _sub;
  Timer? _dcT;
  void Function(String msg)? toast;

  AppStore() {
    memoOk = (d) => identical(d, db); // round 101: the caches of logic.dart work on the book on screen only
    // round 37: a write made by up() / action() below is reported ONCE when it ends, not once per API call
    _sub = Api.changes.stream.listen((_) {
      if (_quiet == 0) emitDataChanged();
    });
    // round 39: the server says the shop's data changed (another phone or PC saved something): load the book again
    // a moment later, and the open page refreshes with it
    Api.onWrite = _applyWrite;
    Api.dataPost = prepareBook; // round 115: the book is made ready on the background thread
    _revSub = Api.revChanges.stream.listen((r) {
      if (db == null || r == _loadedRev) return;
      // round 115 (speed): in a busy shop another phone or PC saves every few seconds, and each save made every open
      // app load the whole book again. A change from elsewhere now reloads at most once every [bgGap] (the open page's
      // lists and reports still refresh at once – they ask the server again); the first change after a quiet spell
      // still reloads after 1.2 s.
      final since = DateTime.now().difference(_lastBg);
      final wait = since >= bgGap ? const Duration(milliseconds: 1200) : bgGap - since;
      // the open page asks the server for its list / report again right away (small, the server has it ready)
      if (since < bgGap) emitDataChanged();
      if (_revT?.isActive == true) return; // one reload is already waiting: it picks this change up too
      _revT = Timer(wait, () {
        _lastBg = DateTime.now();
        up();
      });
    });
  }

  StreamSubscription? _revSub;
  Timer? _revT;
  DateTime _lastBg = DateTime(2000);

  /// round 115: the shortest time between two reloads of the book caused by changes made on other devices
  static Duration bgGap = const Duration(seconds: 15);

  /// round 40 (optimistic update): a receipt, payment, expense, income, transfer or a new pending challan that the
  /// server saved – and that was the only change since the book was loaded – goes straight into the book from the
  /// server's answer. The screen shows it at once and the whole book is not loaded again. Anything else (an approval,
  /// a purchase, a change made on another phone…) still reloads the book, so balances stay exact.
  bool _applyWrite(WriteInfo w) {
    // round 119: only part of the book is on the phone. A save made through up() is already in it; any other write
    // (a delete, a restore …) brings the loaded parties' rows and the totals again a moment later. Either way it is
    // this phone's own change, not "another device changed something".
    if (db != null && !full) {
      if (w.after != null) _loadedRev = w.after;
      if (_quiet == 0) _resyncSoon();
      return true;
    }
    if (db == null || !full || !w.clean || w.before == null || w.after == null || w.before != _loadedRev) return false;
    if (w.method == 'PUT' && w.path.split('?').first == '/settings') return _applySettings(w);
    final m = RegExp(r'^/(vouchers|challans)(?:/([^/?]+))?$').firstMatch(w.path.split('?').first);
    if (m == null) return false;
    final table = m.group(1)!, id = m.group(2);
    final data = w.data is Map ? Map<String, dynamic>.from(w.data as Map) : null;
    M? row;
    if (data != null) {
      row = {for (final e in data.entries) if (e.value != null) e.key: e.value};
      if (table == 'challans') {
        for (final k in const ['partyName', 'taxable', 'tax', 'total', 'due', 'profit']) {
          row.remove(k);
        }
      }
    }
    if (table == 'vouchers') {
      if (w.writes != 1) return false;
      if (w.method == 'DELETE') {
        if (id == null) return false;
      } else if (row == null || row['id'] == null || row['type'] == null) {
        return false;
      }
    } else {
      // challans: only a new challan waiting for approval (no stock, no ledger entries yet)
      if (w.method != 'POST' || id != null || row == null || row['id'] == null || str(row['status']) != 'Pending' || w.writes < 1 || w.writes > 2) return false;
    }
    void patch(M book) {
      final list = maps(book[table]).toList();
      final key = w.method == 'DELETE' ? id : str(row!['id']);
      final i = list.indexWhere((x) => str(x['id']) == key);
      if (w.method == 'DELETE') {
        if (i >= 0) list.removeAt(i);
      } else if (i >= 0) {
        list[i] = deepCopy(row) as M;
      } else {
        list.add(deepCopy(row) as M);
      }
      book[table] = list;
    }

    final next = deepCopy(db) as M;
    patch(next);
    if (_raw != null) {
      final r = deepCopy(_raw) as M;
      patch(r);
      _raw = r;
    }
    db = next;
    _settled = false;
    _loadedRev = w.after;
    trace('write applied to the book: ${w.method} ${w.path}');
    notifyListeners();
    return true;
  }
  /// round 113 (speed): a saved switch of Settings (WhatsApp after approval, GST data API, MSG91 number) goes straight
  /// into the book's settings – the whole book is not loaded again for one tick. Anything else still reloads.
  static const _flagKeys = {'waAuto', 'gstApi', 'waNumber', 'waEvents', 'waReady', 'waAllowed', 'gstAllowed'};
  bool _applySettings(WriteInfo w) {
    if (w.writes != 1 || w.data is! Map) return false;
    final data = Map<String, dynamic>.from(w.data as Map);
    final sent = w.sent;
    if (sent == null || sent.isEmpty || !sent.keys.every(_flagKeys.contains)) return false;
    M patch(M? book) {
      final b = book ?? <String, dynamic>{};
      final list = maps(b['settings']).toList();
      if (list.isEmpty) return b;
      list[0] = {...list[0], for (final k in _flagKeys) if (data.containsKey(k) && data[k] != null) k: data[k]};
      return {...b, 'settings': list};
    }

    db = patch(db);
    if (_raw != null) _raw = patch(_raw);
    _loadedRev = w.after;
    trace('settings switch applied to the book: ${sent.keys.join(',')}');
    notifyListeners();
    return true;
  }

  /// round 39: the server's change number when the book was last loaded (null: unknown / older server)
  String? _loadedRev;

  int _quiet = 0; // > 0 while up(fn) / action() is writing: the per-call "something changed" pings are ignored

  /// round 37: run one server action (delete, restore…) and then bring the book up to date with ONE reload and ONE
  /// "data changed" for every page (before: a ping for the call, one for the reload and one from the page itself,
  /// each refetching the lists and showing loaders)
  Future<T> action<T>(Future<T> Function() f) async {
    _quiet++;
    Api.hold(); // round 42: one loader for the call and the reload after it
    try {
      final r = await f();
      _quiet--;
      final v = dataVersion;
      await (full ? up() : _resync()); // round 119: the loaded parties again (not the whole book)
      if (dataVersion == v) emitDataChanged(true); // the server list changed even if /data looks the same
      return r;
    } catch (e) {
      _quiet--;
      rethrow;
    } finally {
      Api.release();
    }
  }

  void emitDataChanged([bool now = false]) {
    Api.clearCache(); // round 31: lists load fresh after any change
    _dcT?.cancel();
    if (now) {
      dataVersion++;
      notifyListeners();
    } else {
      _dcT = Timer(const Duration(milliseconds: 200), () {
        dataVersion++;
        notifyListeners();
      });
    }
  }

  /// round 116: the load running now (a second call while it runs waits for it instead of loading the book twice);
  /// [retry] starts a new one and the older answer is dropped
  Future<void>? _loading;
  int _loadGen = 0;
  bool get loading => _loading != null;

  /// round 116: true once the WHOLE book (challans, vouchers, purchases…) is in. After sign-in, start and a GST / GST +
  /// STP switch only the masters come first (the Dashboard opens at once); pages that still work on the whole book wait
  /// for it on their own (NeedsBook), and a save always waits for it (it compares the whole book).
  bool full = false;
  Future<void>? _fullRun;
  String fullErr = '';

  /// the whole book: now if it is in, else the load running (or a new one)
  Future<void> ensureFull() {
    if (full || db == null) return Future.value();
    return _fullRun ??= _loadFull(_loadGen);
  }

  Future<void> _loadFull(int my) async {
    try {
      fullErr = '';
      final rev = Api.checkRev(force: true).then<String?>((v) => v, onError: (_) => null);
      final d = await DataLayer.loadAll().timeout(const Duration(minutes: 5));
      final rv = await rev;
      if (my != _loadGen) return;
      _loadedRev = rv;
      _raw = d;
      db = DataLayer.copyOf(d);
      _settled = false;
      full = true;
      _sliced.clear();
      _slicedIds.clear();
      _slicedOb = false;
      trace('load: the whole book is in');
      // round 117: nothing changed on the server, so the lists are not loaded again (and a phone list scrolled down
      // is not sent back to page 1) – pages only redraw with the figures of the whole book (Refetch watches [full])
      notifyListeners();
    } on ApiError catch (e) {
      if (my != _loadGen) return;
      fullErr = e.message.isNotEmpty ? e.message : 'Could not load the entries';
      notifyListeners();
    } catch (e) {
      if (my != _loadGen) return;
      fullErr = 'Could not load the entries. Please check the internet connection.';
      notifyListeners();
    } finally {
      if (my == _loadGen) _fullRun = null;
    }
  }

  Future<void> load({void Function()? onAuthFail, bool retry = false}) {
    if (!retry && _loading != null) return _loading!;
    final my = ++_loadGen;
    final f = _load(my, onAuthFail);
    _loading = f;
    f.whenComplete(() {
      if (identical(_loading, f)) _loading = null;
    });
    return f;
  }

  Future<void> _load(int my, void Function()? onAuthFail) async {
    DataLayer.onNote = (m) => toast?.call(m);
    Api.onQueued = () => toast?.call(Api.viaApproval ? APPROVAL_SENT_ADMIN : APPROVAL_SENT);
    DataLayer.onError = (e) {
      toast?.call(e is ApiError && e.auth ? 'Session expired — please log in again' : (e is ApiError ? e.message : 'Save failed — please retry'));
    };
    try {
      // round 108 (speed): the change number and the book are asked for at the same time (one wait, not two)
      final rev = Api.checkRev(force: true).then<String?>((v) => v, onError: (_) => null);
      // round 116: a last safety net only – a stalled call already fails after 30 s with no data; a slow network that is
      // still bringing the book is given time (the screen shows how much has come)
      final (d, isFull) = await DataLayer.loadMasters().timeout(const Duration(minutes: 5));
      final rv = await rev;
      if (my != _loadGen) return; // a Retry started a newer load
      _loadedRev = rv;
      trace('load: got db (${isFull ? 'whole book' : 'masters'})');
      _raw = d;
      db = isFull ? DataLayer.copyOf(d) : d;
      _settled = false;
      full = isFull;
      fullErr = '';
      _fullRun = null;
      err = '';
      _sliced.clear();
      _slicedIds.clear();
      _slicedOb = false;
      // round 119: the rest of the book is NOT downloaded any more. Each action loads the rows of the parties it works
      // on (need); the stock and the numbers of everything else come as totals.
      if (!isFull) _rebase(asMap(d['_tot']));
      if (isFull) _floor(asMap(asMap(d['_tot'])['nos'])); // round 169
    } on ApiError catch (e) {
      if (my != _loadGen) return;
      if (e.auth) {
        // round 116: the session ended (token expired / password changed). The sign-in page must come at once: db
        // stays null, so without this the splash "Loading your data…" stayed while the logout was still running
        err = '';
        onAuthFail?.call();
      } else {
        err = e.message.isNotEmpty ? e.message : 'Could not reach the server';
        errKind = e.offline && !await Api.hasInternet() ? 'net' : 'server';
      }
    } catch (e, st) {
      if (my != _loadGen) return;
      trace('loadAll failed: $e\n$st');
      err = 'Could not reach the server';
      errKind = await Api.hasInternet() ? 'server' : 'net';
    }
    notifyListeners();
  }

  void clear() {
    _loadGen++; // round 116: a load still running for the old login is dropped when it ends
    _loading = null;
    full = false;
    _sliced.clear();
    _slicedIds.clear();
    _slicedOb = false;
    noFloor.clear();
    _resyncT?.cancel();
    _fullRun = null;
    fullErr = '';
    db = null;
    _raw = null;
    err = '';
    notifyListeners();
  }

  /// change the book in memory, then save the difference to the server
  Future<void> up([void Function(M d)? fn, bool slice = false]) async {
    if (db == null) return;
    // round 119: only part of the book is on the phone. A refresh brings the masters and the loaded parties again; a
    // change marked [slice] (its caller loaded the parties it works on with need()) is saved on that part; any other
    // change still waits for the whole book (round 116)
    if (!full && fn == null) return _lazyRefresh();
    if (!full && !slice) {
      Api.hold();
      try {
        await ensureFull();
      } finally {
        Api.release();
      }
      if (!full || db == null) {
        DataLayer.lastFailed = true;
        toast?.call(fullErr.isNotEmpty ? fullErr : 'Could not load the entries – please try again');
        return;
      }
    }
    if (fn != null) {
      // "paid" on each challan as the book works it out before this change: a save then sends only the challans whose
      // paid amount this change really moves (a receipt, an approval…), not every challan whose stored figure is old.
      final sw = Stopwatch()..start();
      // after the first save the book is already settled, so its own figures are the base (no second settle)
      final base = _settled ? db! : (deepCopy(db) as M);
      if (!_settled) settle(base);
      DataLayer.paidBase = {for (final ch in maps(base['challans'])) str(ch['id']): jsonOf(ch['paid'])};
      final c = deepCopy(db) as M;
      fn(c);
      settle(c);
      trace('up: ${sw.elapsedMilliseconds}ms');
      db = c;
      _settled = true;
      notifyListeners();
      _quiet++;
      Api.hold(); // round 42: one loader from the first write to the last (and the reload after a refusal)
      try {
        await DataLayer.saveTables(c, onOfflineRevert: (rev) {
          db = rev;
          notifyListeners();
        });
      } finally {
        _quiet--;
      }
      try {
        if ((DataLayer.lastFailed || DataLayer.lastQueued) && !full) {
          await _resync(); // round 119: the loaded parties as the server has them
        } else if (DataLayer.lastFailed || DataLayer.lastQueued) {
          // the server refused (permission, validation…): show what the server really has, not the unsaved change.
          // round 45: the same after a change that waits for the Admin – it must not count anywhere until approved
          try {
            db = await DataLayer.loadAll();
            _settled = false;
            notifyListeners();
          } catch (_) {}
        }
      } finally {
        Api.release();
      }
      emitDataChanged(true);
      return;
    }
    // refresh the live book from the server (after direct module writes)
    try {
      await DataLayer.whenSaved();
      // round 39: nothing changed on the server since the book was loaded → nothing to load (one tiny call instead of
      // the whole book)
      final r0 = await Api.checkRev(force: true);
      if (r0 != null && r0 == _loadedRev && db != null) return;
      final d = await DataLayer.loadAll();
      _loadedRev = r0;
      // nothing changed on the server: keep the screen as it is (no second round of page reloads)
      // round 113 (speed): only checked when the change number could not be read – the server's number already said
      // that something changed, and writing two whole books out as text to compare them froze the app for a moment
      if (db != null && r0 == null && jsonOf(d) == jsonOf(_raw)) return;
      _raw = d;
      db = DataLayer.copyOf(d);
      _settled = false;
      notifyListeners();
      emitDataChanged(true);
    } catch (_) {}
  }

  /// up(fn) that tells whether the server took the change (false: it refused, the error was shown, the book was reloaded)
  Future<bool> save(void Function(M d) fn, {bool slice = false}) async {
    await up(fn, slice);
    return !DataLayer.lastFailed;
  }

  /// round 119: a change that works only on parties its caller loaded with need() – saved without the whole book
  Future<void> upSlice(void Function(M d) fn) => up(fn, true);

  // ───────────── round 119: only the rows an action needs are on the phone ─────────────

  /// parties whose own rows (challans, returns, entries, quotations, purchases) are in [db], lower-case
  final Set<String> _sliced = {};
  /// single rows (by id) loaded on their own: an expense, a transfer, a purchase of no supplier …
  final Set<String> _slicedIds = {};
  /// round 120: every opening entry is on the phone (the Opening Balance page)
  bool _slicedOb = false;
  bool hasParty(dynamic id) => full || _sliced.contains(str(id).toLowerCase());

  /// load the rows of [parties] (once each). True when they are in (or the whole book is). With them, every figure of
  /// these parties (balance, dues, advance, what each receipt cleared…) is the same as on the whole book.
  Future<bool> need({Iterable<dynamic> parties = const [], Iterable<dynamic> ids = const [], bool ob = false}) async {
    if (full) return true;
    if (db == null) return false;
    final rowIds = <String>{for (final i in ids) if (str(i).trim().isNotEmpty) str(i).trim()}..removeAll(_slicedIds);
    final pIds = <String>{for (final p in parties) if (str(p).trim().isNotEmpty) str(p).trim()}..removeWhere((p) => _sliced.contains(p.toLowerCase()));
    final wantOb = ob && !_slicedOb;
    if (pIds.isEmpty && rowIds.isEmpty && !wantOb) return true;
    await DataLayer.whenSaved();
    Api.hold();
    try {
      final my = _loadGen;
      final r = await Api.api('/data', params: {'part': 'slice', 'parties': pIds.join(','), if (rowIds.isNotEmpty) 'ids': rowIds.join(','), if (wantOb) 'ob': '1'});
      if (my != _loadGen || db == null) return false;
      if (r is! Map || r['part'] != 'slice') {
        // an older server: no slices – the whole book, as before
        await ensureFull();
        return full;
      }
      if (wantOb && r['ob'] != true) {
        // a round 119 server: no opening entries on their own – the whole book, as before
        await ensureFull();
        return full;
      }
      _putSlice(asMap(r), pIds, rowIds);
      return true;
    } on ApiError catch (e) {
      toast?.call(e.message.isNotEmpty ? e.message : 'Could not load the entries');
      return false;
    } catch (_) {
      toast?.call('Could not load the entries. Please check the internet connection.');
      return false;
    } finally {
      Api.release();
    }
  }

  bool _isP(dynamic a, Set<String> ids) {
    final s = str(a);
    return s.length > 2 && s.substring(0, 2).toLowerCase() == 'p:' && ids.contains(s.substring(2).toLowerCase());
  }

  /// the rows of [ids] in [book] replaced by [rows] (same choice of rows as the server's slice)
  M _swapRows(M book, Set<String> ids, M rows, [Set<String> rowIds = const {}]) {
    bool mine(dynamic x) => x != null && ids.contains(str(x).toLowerCase());
    bool one(M x) => rowIds.contains(str(x['id']));
    final keep = <String, bool Function(M)>{
      'challans': (c) => !mine(c['party']) && !one(c),
      'vouchers': (v) => !_isP(v['dr'], ids) && !_isP(v['cr'], ids) && !one(v) && !(rows['ob'] == true && truthy(v['ob'])),
      'quotes': (q) => !mine(q['party']) && !one(q),
      'purchases': (p) => !mine(p['sup']) && !one(p) && !rowIds.contains(str(p['inv'])),
    };
    final b = {...book};
    keep.forEach((t, k) {
      final add = maps(rows[t]);
      final have = {for (final x in add) str(x['id'])};
      b[t] = [...maps(book[t]).where((x) => k(x) && !have.contains(str(x['id']))), ...(deepCopy(add) as List).cast<M>()];
    });
    return b;
  }

  void _putSlice(M r, Iterable<String> ids, [Set<String> rowIds = const {}]) {
    final low = {for (final i in ids) i.toLowerCase()};
    db = _swapRows(db!, low, r, rowIds);
    if (_raw != null) _raw = _swapRows(_raw!, low, r, rowIds);
    DataLayer.putSnapshot((b) => _swapRows(b, low, r, rowIds));
    _sliced.addAll(low);
    _slicedIds.addAll(rowIds);
    if (r['ob'] == true) _slicedOb = true;
    _rebase(r);
    _settled = false;
    notifyListeners();
  }

  /// the stock and purchase totals of the rows NOT on the phone = server totals − what the phone's rows add up to
  /// round 169: the highest number used of each prefix on the server, in the whole book (STP entries included)
  void _floor(M nos) {
    if (nos.isEmpty) return;
    noFloor
      ..clear()
      ..addAll({for (final e in nos.entries) e.key: n0(e.value).toInt()});
  }

  void _rebase(M tot) {
    if (db == null) return;
    final stock = asMap(tot['stock']), nos = asMap(tot['nos']), bals = asMap(tot['bals']);
    if (bals.isNotEmpty) {
      // every account's balance of the entries NOT on the phone = server balance − what the phone's entries add up to
      final rows = balRowsIndex({...db!}..remove('_balO'));
      final o = <String, Map<String, double>>{};
      bals.forEach((k, v) {
        final e = <String, double>{};
        asMap(v).forEach((b, x) => e[b] = n0(x).toDouble());
        o[k] = e;
      });
      rows.forEach((k, e) {
        final t = o.putIfAbsent(str(k), () => <String, double>{});
        e.forEach((b, x) => t[b] = (t[b] ?? 0) - x);
      });
      db = {...db!, '_balO': o};
    }
    if (nos.isNotEmpty) {
      noFloor
        ..clear()
        ..addAll({for (final e in nos.entries) e.key: n0(e.value).toInt()});
    }
    if (stock.isEmpty) return;
    final rows = stockRowsIndex(db!);
    final q = <String, double>{};
    asMap(stock['q']).forEach((k, v) => q[k] = n0(v).toDouble());
    rows.forEach((k, v) => q[k] = (q[k] ?? 0) - v);
    final aq = <String, List<double>>{};
    asMap(stock['aq']).forEach((k, v) {
      final l = asList(v);
      aq[k] = [n0(l.isNotEmpty ? l[0] : 0).toDouble(), n0(l.length > 1 ? l[1] : 0).toDouble()];
    });
    for (final p in purchasesOf(db!)) {
      if (truthy(p['pend'])) continue;
      final a = aq[str(p['pid'])] ??= [0, 0];
      a[0] -= n0(p['amt']);
      a[1] -= n0(p['qty']);
    }
    // round 120: bought − sold after the opening, per product (Edit product / stock adjust)
    final tn = <String, double>{};
    asMap(stock['tn']).forEach((k, v) => tn[k] = n0(v).toDouble());
    txnNetIndex(db!).forEach((k, v) => tn[k] = (tn[k] ?? 0) - v);
    final o = {'q': q, 'aq': aq, if (stock['tn'] != null) 'tn': tn};
    db = {...db!, '_stkO': o};
  }

  /// the loaded parties' rows and the totals again, as the server has them now
  Future<void> _resync() async {
    if (full || db == null) return;
    try {
      final my = _loadGen;
      final ids = {..._sliced}, rowIds = {..._slicedIds};
      final r = await Api.api('/data', params: {'part': 'slice', 'parties': ids.join(','), if (rowIds.isNotEmpty) 'ids': rowIds.join(','), if (_slicedOb) 'ob': '1'});
      if (my != _loadGen || db == null || full || r is! Map) return;
      db = {...db!}..remove('_stkO');
      _putSlice(asMap(r), ids, rowIds);
      emitDataChanged(true);
    } catch (_) {}
  }

  Timer? _resyncT;
  void _resyncSoon() {
    _resyncT?.cancel();
    _resyncT = Timer(const Duration(milliseconds: 300), () async {
      await DataLayer.whenSaved();
      await _resync();
    });
  }

  /// another device saved something: the masters and the loaded parties again
  Future<void> _lazyRefresh() async {
    if (db == null) return;
    try {
      await DataLayer.whenSaved();
      final my = _loadGen;
      final r0 = await Api.checkRev(force: true);
      if (r0 != null && r0 == _loadedRev) return;
      final (d, isFull) = await DataLayer.loadMasters();
      if (my != _loadGen) return;
      _loadedRev = r0;
      _raw = d;
      db = isFull ? DataLayer.copyOf(d) : d;
      _settled = false;
      if (isFull) {
        full = true;
        _sliced.clear();
        _floor(asMap(asMap(d['_tot'])['nos'])); // round 169
      } else {
        _rebase(asMap(d['_tot']));
        // round 120: single rows and the opening entries too (they were kept as loaded but no longer on the phone)
        if (_sliced.isNotEmpty || _slicedIds.isNotEmpty || _slicedOb) await _resync();
      }
      notifyListeners();
      emitDataChanged(true);
    } catch (_) {}
  }

  @override
  void dispose() {
    _sub?.cancel();
    _revSub?.cancel();
    super.dispose();
  }
}
