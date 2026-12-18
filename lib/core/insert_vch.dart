// Round 139: Alt + I in a ledger (Account ledger, a party's ledger / statement, a book statement) – Insert Voucher, as
// in TallyPrime. The new entry form of the same kind as the entry the cursor is on opens with THAT entry's date, so a
// missed transaction is entered on its own day (and shows in its place in the ledger) without changing the date.
//
// The date waits here for the next new entry form that opens (the form takes it once, see [InsertVch.take]); a form
// opened for an insert never brings back an old draft and never writes one (the draft of other work is kept as it is).
import 'logic.dart';

class InsertVch {
  InsertVch._();
  static String? _date, _party;
  static DateTime? _at;

  /// opens the new entry form [kind] ('challan', 'receipt', 'payment', 'purchase', 'party', 'transfer', 'general',
  /// 'sale' or '' = the Create list) – set by the shell
  static void Function(String kind)? open;

  /// round 139: the date (YYYY-MM-DD) and the party (id, optional) for the next new entry form
  static void arm(String date, {String party = ''}) {
    _date = date;
    _party = party.isEmpty ? null : party;
    _at = DateTime.now();
  }

  static bool get _fresh => _at != null && DateTime.now().difference(_at!) < const Duration(seconds: 45);

  /// true while an insert is waiting for its form (the form asks before it takes the date)
  static bool get armed => _date != null && _fresh;

  /// the insert date for the form that is opening now (then it is gone), or null for a normal new entry
  static String? take() {
    if (!armed) {
      _date = _party = null;
      return null;
    }
    final d = _date;
    _date = null;
    return d;
  }

  /// the party of the ledger the insert came from (taken once, with the date)
  static String takeParty() {
    final p = _party ?? '';
    _party = null;
    return _fresh ? p : '';
  }

  static void clear() => _date = _party = null;

  /// the date / party waiting (without taking them)
  static String get pendingDate => armed ? _date! : '';
  static String get pendingParty => armed ? (_party ?? '') : '';

  /// the new entry form that matches a ledger row's type (the same voucher type, as Tally does)
  static String kindOf(String type) {
    final t = type.trim().toLowerCase();
    if (t == 'receipt') return 'receipt';
    if (t == 'payment') return 'payment';
    if (t == 'purchase' || t == 'purchase return') return 'purchase';
    if (t == 'sale' || t == 'sales' || t == 'challan' || t == 'sale return') return 'challan';
    if (t == 'contra' || t == 'transfer') return 'transfer';
    if (t == 'expense' || t == 'income') return 'general';
    if (t == 'journal' || t == 'general entry' || t == 'general') return 'party';
    return '';
  }

  /// the date of the row the cursor is on; a row without a date (a continuation line) takes the one above it
  static String dateAt(List<Map<String, dynamic>> rows, int i, {String fallback = ''}) {
    if (rows.isEmpty) return fallback.isNotEmpty ? fallback : today();
    var j = i.clamp(0, rows.length - 1);
    for (; j >= 0; j--) {
      final d = '${rows[j]['date'] ?? ''}';
      if (RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(d)) return d.substring(0, 10);
    }
    for (final r in rows) {
      final d = '${r['date'] ?? ''}';
      if (RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(d)) return d.substring(0, 10);
    }
    return fallback.isNotEmpty ? fallback : today();
  }

  /// Alt + I on [row] (the entry the cursor is on): the same kind of entry, on its date
  static void insertAt(Map<String, dynamic>? row, String date, {String party = ''}) {
    final kind = kindOf('${row?['type'] ?? ''}');
    arm(date, party: party);
    open?.call(kind);
  }
}
