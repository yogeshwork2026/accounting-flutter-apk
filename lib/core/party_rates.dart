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
  static bool loaded = false;
  static Future<void>? _busy;

  /// goes up whenever the rows change (a form listening fills its rates again)
  static final changed = ValueNotifier<int>(0);

  static String _k(dynamic party, dynamic pid) => '${str(party).trim().toLowerCase()}|${str(pid).trim().toLowerCase()}';

  static void _set(List<M> r) {
    rows = r;
    _by = {for (final x in r) if (n0(x['rate']) > 0) _k(x['party'], x['pid']): n0(x['rate']).toDouble()};
    loaded = true;
    changed.value++;
  }

  /// the party's own rate of the product, or null when it has none
  static double? rateOf(dynamic party, dynamic pid) {
    if (str(party).isEmpty || str(pid).isEmpty) return null;
    return _by[_k(party, pid)];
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
  static Future<String> save({required String party, required String product, required String rate, String? id}) async {
    final body = {'party': party, 'product': product, 'rate': rate.trim()};
    await Api.api(id == null || id.isEmpty ? '/party-rates' : '/party-rates/${Uri.encodeComponent(id)}', method: id == null || id.isEmpty ? 'POST' : 'PUT', body: body);
    await load(force: true);
    return id == null || id.isEmpty ? 'Party rate saved' : 'Party rate updated';
  }

  static Future<void> remove(String id) async {
    await Api.api('/party-rates/${Uri.encodeComponent(id)}', method: 'DELETE');
    await load(force: true);
  }

  @visibleForTesting
  static void setForTest(List<M> r) => _set(r);
}
