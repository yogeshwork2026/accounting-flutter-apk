// Round 13: the "Speak now" box on Windows / Linux (the phone uses Google's own). Tap the mic in any field → this
// opens, listens, shows the words as they are heard, and closes by itself after a pause (or press Done).
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/voice.dart';
import '../core/voice_desktop.dart';
import 'icons.dart';
import 'theme.dart';
import 'widgets.dart';

Future<String?> listenDesktop({String? prompt}) async {
  final s = VoiceSession.start();
  final r = await showDialog<String>(
    context: rootCtx,
    barrierColor: C.overlay,
    barrierDismissible: false,
    builder: (_) => _VoiceBox(session: s, prompt: prompt),
  );
  final t = r?.trim();
  if (t == null || t.isEmpty) return null;
  Voice.lastAlternatives = VoiceSession.alternatives.isNotEmpty && VoiceSession.alternatives.first == t ? VoiceSession.alternatives : [t];
  return t;
}

class _VoiceBox extends StatefulWidget {
  final VoiceSession session;
  final String? prompt;
  const _VoiceBox({required this.session, this.prompt});
  @override
  State<_VoiceBox> createState() => _VoiceBoxState();
}

class _VoiceBoxState extends State<_VoiceBox> with SingleTickerProviderStateMixin {
  late final AnimationController pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat(reverse: true);
  StreamSubscription<VoiceEvent>? sub;
  String status = 'Starting…', heard = '';
  String? error;
  double? progress;
  bool listening = false, closed = false;

  @override
  void initState() {
    super.initState();
    sub = widget.session.events.listen((e) {
      if (!mounted) return;
      switch (e) {
        case VoiceStatus():
          setState(() {
            status = e.text;
            progress = e.progress;
            listening = e.listening;
          });
        case VoicePartial():
          setState(() => heard = e.text);
        case VoiceFinal():
          final t = e.text.isNotEmpty ? e.text : heard;
          if (t.trim().isEmpty) {
            setState(() {
              error = 'Nothing heard. Try again and speak a little louder.';
              listening = false;
            });
          } else {
            _close(t);
          }
        case VoiceFail():
          setState(() {
            // round 14: a short message, never a long technical dump
            final m = e.message.split('\n').first;
            error = m.length > 220 ? '${m.substring(0, 220)}…' : m;
            listening = false;
            progress = null;
          });
      }
    });
  }

  void _close(String? v) {
    if (closed) return;
    closed = true;
    Navigator.of(context).pop(v);
  }

  void _cancel() {
    widget.session.cancel();
    _close(null);
  }

  @override
  void dispose() {
    sub?.cancel();
    widget.session.cancel();
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = (widget.prompt ?? '').trim();
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _cancel,
        const SingleActivator(LogicalKeyboardKey.enter): () => widget.session.canStop && listening ? widget.session.stop() : null,
      },
      child: Focus(
        autofocus: true,
        child: ModalBox(
          title: p.isEmpty ? 'Speak now' : 'Speak · $p',
          maxWidth: 400,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: 14),
            Center(
              child: AnimatedBuilder(
                animation: pulse,
                builder: (_, _) {
                  final k = listening ? pulse.value : 0.0;
                  return Container(
                    width: 84,
                    height: 84,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: (error != null ? C.bad : C.ac).withValues(alpha: .10 + .12 * k)),
                    child: Container(
                      width: 58 + 6 * k,
                      height: 58 + 6 * k,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: error != null ? C.bad : (listening ? C.ac : C.mu)),
                      alignment: Alignment.center,
                      child: Ic(error != null ? 'MicOff' : 'Mic', size: 26, color: Colors.white),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 14),
            Text(error ?? status, textAlign: TextAlign.center, style: ts(size: 14, w: FontWeight.w600, color: error != null ? C.bad : C.tx)),
            if (progress != null && error == null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: progress, minHeight: 6, color: C.ac, backgroundColor: C.mutedBg)),
              ),
            const SizedBox(height: 10),
            Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: C.mutedBg, borderRadius: BorderRadius.circular(10), border: Border.all(color: C.bd)),
              child: Text(heard.isEmpty ? (listening ? (widget.session.canStop ? 'Your words will appear here…' : 'Listening… it stops by itself when you pause') : ' ') : heard,
                  style: ts(size: 14, color: heard.isEmpty ? C.ph : C.tx, height: 1.4)),
            ),
            const SizedBox(height: 14),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              Btn(error != null ? 'Close' : 'Cancel', tip: 'Esc', onTap: _cancel),
              if (widget.session.canStop && error == null) ...[
                const SizedBox(width: 10),
                Btn.primary('Done', icon: 'Check', tip: 'Enter', onTap: listening ? widget.session.stop : null),
              ],
            ]),
          ]),
        ),
      ),
    );
  }
}
