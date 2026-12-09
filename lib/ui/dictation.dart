// Round 110: the microphone of the chat boxes (AI Assistant, Pending Challan, SPH Orders, AI Thread).
//
// Tap the mic → it listens and writes the words into the box as they are heard. A pause does NOT send anything and
// does not stop it: it keeps listening, and what is said after the pause is added to the same box. Tap the mic again
// (it shows a red Stop square) to stop listening. Only the Send button sends the message.
//
// Phone: Android's own speech recognition inside the app (no "Speak now" pop-up), started again after every pause.
// Phones without it fall back to the Google "Speak now" box: the words go into the box, nothing is sent.
// Windows / Linux: the desktop engine of round 13 (voice_desktop.dart), started again after every pause.
import 'dart:async';
import 'package:flutter/material.dart';
import '../core/voice.dart';
import '../core/voice_desktop.dart';
import 'icons.dart';
import 'theme.dart';
import 'widgets.dart';

class Dictation extends ChangeNotifier {
  final TextEditingController input;
  /// spoken words → text for the box (the chat boxes use [voiceSentence]: "five pieces" → "5 pieces")
  final String Function(String said) convert;
  Dictation(this.input, {String Function(String said)? convert}) : convert = convert ?? ((s) => s);

  bool active = false;
  /// a short line for the box's hint / tooltip while listening
  String status = '';
  String _partial = ''; // the not-yet-final words at the end of the box (with their leading space)
  int _gen = 0; // events of an earlier start are ignored
  int _quiet = 0; // pauses in a row with nothing heard (desktop) – it stops itself after a few
  VoiceSession? _desk;
  StreamSubscription<VoiceEvent>? _sub;
  bool _disposed = false;

  /// only one box listens at a time (the phone has one recogniser)
  static Dictation? _current;

  static bool get available => debugAvailable ?? Voice.available;
  /// tests: force the phone (false) or the desktop (true) way, and show the mic on any machine
  static bool? debugDesktop, debugAvailable;
  bool get _desktop => debugDesktop ?? Voice.isDesktop;

  Future<void> toggle() => active ? stop() : start();

  Future<void> start() async {
    if (active || !available || _disposed) return;
    if (_current != null && _current != this) await _current!.stop();
    _current = this;
    active = true;
    _partial = '';
    _quiet = 0;
    final gen = ++_gen;
    _setStatus('Starting the microphone…');
    if (_desktop) return _deskNext(gen);
    VoiceDictation.onEvent = (k, v) => _onPhone(gen, k, v);
    try {
      final r = await VoiceDictation.start();
      if (gen != _gen) return;
      if (r == 'ok') return _setStatus('Listening… pauses are fine. Tap the mic to stop, then press Send.');
      if (r == 'denied') {
        _end();
        return notify('Allow the microphone for this app (phone Settings › Apps › Permissions) to speak');
      }
      // no speech service inside the app: the Google "Speak now" box once – the words go into the box, never sent
      _end();
      final said = await Voice.listen(prompt: 'Speak now');
      if (said != null && said.trim().isNotEmpty) _add(said);
    } on VoiceError catch (e) {
      _end();
      notify(e.message);
    } catch (_) {
      _end();
      notify('Could not start the microphone. Please try again or type.');
    }
  }

  /// stops listening; the words already in the box stay there (nothing is sent)
  Future<void> stop() async {
    if (!active) return;
    _gen++;
    _partial = ''; // what is shown stays in the box as it is
    final d = _desk;
    _end();
    if (_desktop) {
      d?.cancel();
    } else {
      await VoiceDictation.stop();
    }
  }

  void _end() {
    active = false;
    status = '';
    _desk = null;
    _sub?.cancel();
    _sub = null;
    if (_current == this) _current = null;
    if (!_disposed) notifyListeners();
  }

  void _setStatus(String s) {
    status = s;
    if (!_disposed) notifyListeners();
  }

  /// tests: one event of the phone's recogniser, as if it came from MainActivity.kt
  @visibleForTesting
  void debugEvent(String kind, String text) => _onPhone(_gen, kind, text);

  // ── the phone ──
  void _onPhone(int gen, String kind, String v) {
    if (gen != _gen || !active) return;
    switch (kind) {
      case 'partial':
        _show(v);
      case 'final':
        if (v.trim().isNotEmpty) _add(v);
        _partial = '';
      case 'state':
        _setStatus(v == 'listening' ? 'Listening… pauses are fine. Tap the mic to stop, then press Send.' : status);
      case 'error':
        _partial = '';
        _end();
        if (v.isNotEmpty) notify(v);
      case 'end':
        _partial = '';
        _end();
        if (v == 'quiet') notify('Stopped listening (nothing heard for a while). Tap the mic to speak again.', 'info');
    }
  }

  // ── Windows / Linux: one session per sentence, started again after each pause ──
  void _deskNext(int gen) {
    if (gen != _gen || !active) return;
    final s = VoiceSession.start();
    _desk = s;
    _sub?.cancel();
    _sub = s.events.listen((e) {
      if (gen != _gen || !active) return;
      switch (e) {
        case VoiceStatus():
          _setStatus(e.listening
              ? 'Listening… pauses are fine. Click the mic to stop, then press Send.'
              : (e.progress != null ? '${e.text} ${(e.progress! * 100).round()}%' : e.text));
        case VoicePartial():
          _show(e.text);
        case VoiceFinal():
          final t = e.text.trim().isNotEmpty ? e.text : _partialWords;
          if (t.trim().isNotEmpty) {
            _add(t);
            _quiet = 0;
          } else {
            _quiet++;
          }
          _partial = '';
          if (_quiet >= 3) {
            _end();
            notify('Stopped listening (nothing heard for a while). Click the mic to speak again.', 'info');
            return;
          }
          Future.delayed(const Duration(milliseconds: 150), () => _deskNext(gen));
        case VoiceFail():
          _partial = '';
          _end();
          notify(e.message.split('\n').first);
      }
    }, onError: (_) {
      if (gen != _gen) return;
      _end();
    });
  }

  String get _partialWords => _partial.trim();

  // ── the box ──
  /// shows the words heard so far at the end of the box (replacing the earlier guess of the same sentence)
  void _show(String said) {
    final t = input.text;
    var base = _partial.isNotEmpty && t.endsWith(_partial) ? t.substring(0, t.length - _partial.length) : t;
    base = base.trimRight();
    final w = convert(said.trim()).trim();
    final add = w.isEmpty ? '' : (base.isEmpty ? w : ' $w');
    _set(base + add);
    _partial = add;
  }

  /// a finished sentence: it stays in the box
  void _add(String said) {
    _show(said);
    _partial = '';
  }

  void _set(String v) {
    if (_disposed) return;
    input.value = TextEditingValue(text: v, selection: TextSelection.collapsed(offset: v.length));
  }

  @override
  void dispose() {
    _disposed = true; // first: the page is going, nothing may redraw it any more
    if (active) stop();
    super.dispose();
  }
}

/// the round mic button of a chat box: Mic, or a red Stop square while it listens
class DictationMic extends StatelessWidget {
  final Dictation d;
  final bool disabled;
  final double box, icon;
  /// filled (the main button next to the box) or soft (inside the box)
  final bool filled;
  final Key? btnKey;
  final String idleTip;
  final bool tabStop;
  const DictationMic(this.d, {super.key, this.tabStop = false, this.disabled = false, this.box = 34, this.icon = 18, this.filled = false, this.btnKey, this.idleTip = 'Speak – the words are typed here'});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: d,
    builder: (_, _) {
      final on = d.active;
      final bg = on ? C.bad : (filled ? C.ac : (box >= 32 ? C.acSoft : Colors.transparent));
      return Tooltip(
        message: on ? 'Stop listening (the words stay in the box)' : idleTip,
        child: FocusRing(
          key: btnKey,
          radius: box / 2,
          // Tab skips it on the desktop app unless asked (the AI Assistant: box → microphone → Send)
          canFocus: !desktopApp || tabStop,
          onTap: disabled && !on ? null : d.toggle,
          child: Container(
            width: box,
            height: box,
            decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: on
                ? Container(width: icon * .62, height: icon * .62, decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(2)))
                : Ic('Mic', size: icon, color: disabled ? C.mu : (filled ? Colors.white : C.acTx), stroke: 2),
          ),
        ),
      );
    },
  );
}
