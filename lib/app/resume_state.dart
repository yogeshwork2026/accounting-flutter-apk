// Round 139 (phone app): the app keeps what the user was typing when they switch to another app and come back.
//
//   • Going to the background no longer closes the text box: the page, the box that has the cursor, its text and the
//     cursor position all stay as they are (round 89 took the focus away here, which closed the keyboard for good).
//   • Back in front, the same box gets the cursor again at the same place, and the keyboard opens by itself when it
//     was open before the switch (Android closes it while the app is away).
//   • Android may close the whole app while it is in the background (low memory). Then the app opens again on the same
//     page (within 15 minutes, same login), and the box that had the cursor gets its text and cursor back – only when
//     the box is still empty and has the same label, so nothing typed is overwritten. Password boxes are never kept.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/api.dart';
import '../core/js.dart';
import 'ctl.dart';

class ResumeState {
  ResumeState._();
  static const _pref = 'resume139';
  static const keepFor = Duration(minutes: 15);
  static bool get on => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  // ── what had the cursor when the app went away ──
  static FocusNode? _node;
  static bool _kb = false; // the keyboard was open (or a box was being typed in)
  static TextSelection? _sel;
  static String _text = '';
  static bool _away = false;

  /// the text box state of a focus node: its EditableText (null when the node is not a text box)
  static EditableTextState? editableOf(FocusNode? n) {
    final c = n?.context;
    if (c == null || !c.mounted) return null;
    if (c is StatefulElement && c.state is EditableTextState) return c.state as EditableTextState;
    return c.findAncestorStateOfType<EditableTextState>();
  }

  /// the app is going to the background (inactive → hidden → paused): remember the box, its text and the cursor
  static void away({required bool keyboardUp}) {
    final n = FocusManager.instance.primaryFocus;
    final ed = editableOf(n);
    if (!_away) {
      _away = true;
      _node = ed == null ? null : n;
      _kb = ed != null && (keyboardUp || n!.hasFocus);
    } else if (ed != null && _node == null) {
      _node = n;
      _kb = true;
    }
    if (ed != null) {
      _sel = ed.widget.controller.selection;
      _text = ed.widget.controller.text;
    }
    _save(ed);
  }

  /// back in front: the same box gets the cursor at the same place; the keyboard opens again when it was open
  static void back() {
    if (!_away) return;
    _away = false;
    final n = _node, kb = _kb, sel = _sel, text = _text;
    _node = null;
    _sel = null;
    _text = '';
    _forget(); // the app was not closed – nothing to bring back at the next start
    if (n == null || !kb) return;
    // Android gives the window its focus back a moment after "resumed"; the keyboard opens only after that
    for (final ms in const [120, 450, 900]) {
      Future.delayed(Duration(milliseconds: ms), () => _reopen(n, sel, text, last: ms == 900));
    }
  }

  static void _reopen(FocusNode n, TextSelection? sel, String text, {bool last = false}) {
    if (_away) return; // gone again meanwhile
    final ed = editableOf(n);
    if (ed == null || !ed.mounted) return;
    final c = ed.widget.controller;
    if (!n.hasFocus) {
      // something else took the cursor since (a pop-up) – leave it
      final p = FocusManager.instance.primaryFocus;
      if (p != null && p != n && editableOf(p) != null) return;
      n.requestFocus();
    }
    // round 154: only the cursor comes back – a selected text (e.g. all of it) is not selected again
    final cur = sel == null || !sel.isValid ? null : TextSelection.collapsed(offset: sel.extentOffset);
    if (cur != null && c.text == text && cur.end <= c.text.length && c.selection != cur) c.selection = cur;
    ed.requestKeyboard();
    if (last) SystemChannels.textInput.invokeMethod('TextInput.show').ignore();
  }

  // ── Android closed the app while it was away: the page and the box come back at the next start ──
  static void _save(EditableTextState? ed) {
    if (!on) return;
    try {
      final u = ctl.me;
      if (u == null || store.db == null) return _forget();
      M? field;
      if (ed != null && !ed.widget.obscureText && ed.widget.controller.text.length <= 4000) {
        final all = _boxes();
        final i = all.indexOf(ed);
        field = {'i': i, 'n': all.length, 'label': _label(ed), 'text': ed.widget.controller.text, 'base': ed.widget.controller.selection.baseOffset, 'ext': ed.widget.controller.selection.extentOffset, 'kb': _kb};
      }
      String? nav;
      try {
        nav = ctl.nav == null ? null : jsonEncode(ctl.nav);
      } catch (_) {}
      Api.prefs.setString(_pref, jsonEncode({'uid': str(u['id']), 'tab': ctl.cur(), 'nav': nav, 'at': DateTime.now().millisecondsSinceEpoch, 'field': field}));
    } catch (_) {}
  }

  static void _forget() {
    try {
      Api.prefs.remove(_pref);
    } catch (_) {}
  }

  static String _label(EditableTextState ed) {
    final tf = ed.context.findAncestorWidgetOfExactType<TextField>();
    final d = tf?.decoration;
    return str(d?.labelText ?? d?.hintText ?? '');
  }

  /// every text box on the screen the user sees (the top page / pop-up), in order
  static List<EditableTextState> _boxes() {
    final out = <EditableTextState>[];
    void visit(Element e) {
      if (e is StatefulElement && e.state is EditableTextState) {
        final r = ModalRoute.of(e);
        if (r == null || r.isCurrent) out.add(e.state as EditableTextState);
      }
      e.visitChildren(visit);
    }

    final root = WidgetsBinding.instance.rootElement;
    if (root != null) visit(root);
    return out;
  }

  static bool _restored = false;

  /// at start-up, once the books are in: the page the app was on, then the box with its text and cursor
  static void restoreAfterStart() {
    if (!on || _restored) return;
    _restored = true;
    M? s;
    try {
      final raw = Api.prefs.getString(_pref);
      if (raw != null) s = asMap(jsonDecode(raw));
    } catch (_) {}
    _forget();
    if (s == null || ctl.me == null) return;
    final at = DateTime.fromMillisecondsSinceEpoch(n0(s['at']).toInt());
    if (DateTime.now().difference(at) > keepFor || str(s['uid']) != str(ctl.me!['id'])) return;
    final tab = str(s['tab']);
    if (tab.isEmpty || !ctl.allowed().contains(tab)) return;
    M? nav;
    try {
      if (s['nav'] is String) nav = asMap(jsonDecode(s['nav'] as String));
    } catch (_) {}
    if (ctl.cur() != tab) ctl.go(tab, nav);
    final f = s['field'] is Map ? asMap(s['field']) : null;
    if (f == null) return;
    // the page builds (and may load its rows) first
    for (final ms in const [700, 1600, 3000]) {
      Future.delayed(Duration(milliseconds: ms), () => _fill(f));
    }
  }

  static bool _filled = false;
  static void _fill(M f) {
    if (_filled || ctl.me == null) return;
    final all = _boxes();
    final i = n0(f['i']).toInt();
    if (i < 0 || i >= all.length) return;
    final ed = all[i];
    if (_label(ed) != str(f['label'])) return;
    final c = ed.widget.controller;
    final text = str(f['text']);
    if (c.text.isNotEmpty && c.text != text) return; // never over something already there
    _filled = true;
    if (c.text != text) c.text = text;
    final b = n0(f['base']).toInt(), x = n0(f['ext']).toInt();
    // round 154: the cursor only, never a selected text
    if (b >= 0 && b <= text.length && x >= 0 && x <= text.length) c.selection = TextSelection.collapsed(offset: x);
    ed.widget.focusNode.requestFocus();
    if (f['kb'] == true) {
      Future.delayed(const Duration(milliseconds: 150), () {
        if (ed.mounted) ed.requestKeyboard();
      });
    }
  }
}
