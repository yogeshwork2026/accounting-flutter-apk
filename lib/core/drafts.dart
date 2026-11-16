// Round 36: drafts of a New Challan / New Purchase that was left without saving. The form writes its fields here
// (a second after each change and when it closes); opening the same new form again brings them back. Saving the
// form, or "Discard draft", removes it. Kept on this device, per server, per user and per form.
import 'dart:convert';

import 'api.dart';

class Drafts {
  Drafts._();

  static String _key(String user, String kind) => 'draft|${Api.serverUrl()}|$user|$kind';

  /// the saved draft ({...fields, '_at': ISO time}) or null
  static Map<String, dynamic>? load(String user, String kind) {
    try {
      final s = Api.prefs.getString(_key(user, kind));
      if (s == null || s.isEmpty) return null;
      final j = jsonDecode(s);
      return j is Map ? Map<String, dynamic>.from(j) : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(String user, String kind, Map<String, dynamic> data) async {
    try {
      await Api.prefs.setString(_key(user, kind), jsonEncode({...data, '_at': DateTime.now().toIso8601String()}));
    } catch (_) {}
  }

  static Future<void> clear(String user, String kind) async {
    try {
      await Api.prefs.remove(_key(user, kind));
    } catch (_) {}
  }

  /// "just now", "5 min ago", "2 h ago", "3 days ago"
  static String ago(dynamic at) {
    final t = DateTime.tryParse('${at ?? ''}');
    if (t == null) return '';
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    if (d.inHours < 24) return '${d.inHours} h ago';
    return '${d.inDays} day${d.inDays == 1 ? '' : 's'} ago';
  }
}
