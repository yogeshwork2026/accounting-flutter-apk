// Round 156: Party-Wise Product Rates – the rate one party gets for one product (Product Inventory › Party-Wise
// Product Rates, set by the Admin). A challan for that party fills this rate for that product instead of the product's
// selling price; every other party keeps the selling price.
//
// The rows come from GET /api/party-rates and are kept here (not in the book), loaded when the app opens a challan
// form or the Party-Wise Product Rates page, and again after every save.
import 'package:flutter/foundation.dart';
import 'api.dart';
import 'js.dart';

class PartyRates {
  static List<M> rows = [];
  static Map<String, double> _by = {};
  /// round 165: the Including-GST and Excluding-GST rate of each party + product
  static Map<String, double> _inc = {}, _exc = {};
  static bool loaded = false;
  static Future<void>? _busy;

  /// goes up whenever the rows change (a form listening fills its rates again)
  static final changed = ValueNotifier<int>(0);

  static String _k(dynamic party, dynamic pid) => '${str(party).trim().toLowerCase()}|${str(pid).trim().toLowerCase()}';

  static void _set(List<M> r) {
    rows = r;
    _by = {for (final x in r) if (n0(x['rate']) > 0) _k(x['party'], x['pid']): n0(x['rate']).toDouble()};
    _inc = {for (final x in r) if (incOfRow(x) > 0) _k(x['party'], x['pid']): incOfRow(x)};
    _exc = {for (final x in r) if (n0(x['rateExc']) > 0) _k(x['party'], x['pid']): n0(x['rateExc']).toDouble()};
    loaded = true;
    changed.value++;
  }

  /// round 165: a row's Including-GST rate (an older row has only `rate`: that is its Including rate)
  static double incOfRow(M x) => n0(x['rateInc']) > 0 ? n0(x['rateInc']).toDouble() : (x['rateInc'] == null || str(x['rateInc']).isEmpty) && (x['rateExc'] == null || str(x['rateExc']).isEmpty) ? n0(x['rate']).toDouble() : 0;

  /// the party's own rate of the product, or null when it has none. round 165: [inc] false (an Exclusive challan) takes
  /// the Excluding-GST rate first; otherwise the Including-GST rate first
  static double? rateOf(dynamic party, dynamic pid, {bool? inc}) {
    if (str(party).isEmpty || str(pid).isEmpty) return null;
    final k = _k(party, pid), i = _inc[k], e = _exc[k];
    if (i == null && e == null) return _by[k];
    return inc == false ? (e ?? i) : (i ?? e);
  }

  /// round 165: 'inc' / 'exc' / 'both' – which rates the party has for the product – or '' for none
  static String kindOf(dynamic party, dynamic pid) {
    final k = _k(party, pid), i = _inc[k] != null, e = _exc[k] != null;
    return i && e ? 'both' : i ? 'inc' : e ? 'exc' : '';
  }

  /// round 165: the GST type a challan of these products takes from the party's rates – true Inclusive, false Exclusive
  /// (every product with a party rate has only an Excluding rate), null when none of them has a party rate
  static bool? incFor(dynamic party, Iterable<dynamic> pids) {
    final ks = pids.map((p) => kindOf(party, p)).where((k) => k.isNotEmpty).toList();
    if (ks.isEmpty) return null;
    return ks.any((k) => k != 'exc');
  }

  /// the AI Assistant's forms name the party (name or id): its own rate of the product, or null
  static double? rateOfNamed(List<M> parties, String party, dynamic pid) {
    final t = party.trim().toLowerCase();
    if (t.isEmpty) return null;
    final p = parties.where((x) => str(x['id']).toLowerCase() == t).firstOrNull ?? parties.where((x) => str(x['name']).trim().toLowerCase() == t).firstOrNull;
    return p == null ? null : rateOf(p['id'], pid);
  }

  /// load (or reload) every party rate of the shop. Never throws: an older server or no network leaves the last rows.
  static Future<void> load({bool force = false}) {
    if (!force && _busy != null) return _busy!;
    if (!force && loaded) return Future.value();
    final f = () async {
      try {
        final r = asMap(await Api.api('/party-rates'));
        _set(maps(r['rows']));
      } catch (_) {/* older server / offline: the selling price is used, as before */}
    }();
    _busy = f;
    f.whenComplete(() {
      if (identical(_busy, f)) _busy = null;
    });
    return f;
  }

  /// Save (Admin): adds the rate of party + product, or changes it when the pair has one. Returns the server's message.
  static Future<String> save({required String party, required String product, String rate = '', String? rateInc, String? rateExc, String? id}) async {
    final body = rateInc != null || rateExc != null
        ? {'party': party, 'product': product, 'rateInc': (rateInc ?? '').trim(), 'rateExc': (rateExc ?? '').trim()} // round 165
        : {'party': party, 'product': product, 'rate': rate.trim()};
    await Api.api(id == null || id.isEmpty ? '/party-rates' : '/party-rates/${Uri.encodeComponent(id)}', method: id == null || id.isEmpty ? 'POST' : 'PUT', body: body);
    await load(force: true);
    return id == null || id.isEmpty ? 'Party rate saved' : 'Party rate updated';
  }

  /// round 165: the rates of many products for one party in one Save – rows: [{product, rateInc, rateExc}]
  static Future<String> saveMany(String party, List<M> rows) async {
    final r = await Api.api('/party-rates/bulk', method: 'POST', body: {'party': party, 'rows': rows});
    await load(force: true);
    final n = n0(asMap(r)['saved']).toInt();
    return n == 1 ? 'Party rate saved' : '$n party rates saved';
  }

  /// round 168: remove many rates of one party (the products themselves stay) → the message
  static Future<String> removeMany(String party, List<String> ids) async {
    final r = await Api.api('/party-rates/bulk-delete', method: 'POST', body: {'party': party, 'ids': ids});
    await load(force: true);
    final n = n0(asMap(r)['removed']).toInt();
    return n == 1 ? 'Party rate removed' : '$n party rates removed';
  }

  static Future<void> remove(String id) async {
    await Api.api('/party-rates/${Uri.encodeComponent(id)}', method: 'DELETE');
    await load(force: true);
  }

  @visibleForTesting
  static void setForTest(List<M> r) => _set(r);
}
