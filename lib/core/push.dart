// Round 81: notifications when the app is not in front.
//
// Android (APK): Firebase Cloud Messaging. The Firebase part is native (android/app/.../PushService.kt and
// MainActivity.kt) and talks to Dart over the 'plywood/push' channel – so the Windows / Linux builds need no Firebase
// at all. Firebase starts only when android/app/google-services.json is in the project (see APP_ROUND81_CHECKLIST.md);
// without it the app builds and works as before, only without push.
//   • after login the phone's FCM token is sent to the server (POST /api/push/token, with this device's id)
//   • app closed / in the background: Android shows the server's notification by itself; a tap opens the app at that
//     group and message (the data comes back here through getInitial / onTap)
//   • app open: no push is shown – the live connection (core/live.dart) already put it in the app
//
// Windows / Linux: there is no Firebase push for desktop apps. While the app runs (also minimised) the live connection
// stays open, and a new message shows a Windows / Linux desktop notification when the window is not in front
// (Linux: notify-send; Windows: a Windows 10/11 toast through PowerShell). When the app is fully closed nothing can
// arrive; the unread messages are under the bell the next time it is opened.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'api.dart';
import 'brand.dart'; // round 145: Accounting / SmartVyapari
import 'js.dart';
import 'live.dart';

class Push {
  Push._();
  static const _ch = MethodChannel('plywood/push');
  static void Function(M data)? onOpen; // a tapped notification → open that page / message
  static String _sent = '';
  static bool _hooked = false;

  static bool get mobile => Platform.isAndroid;

  /// after login (and at start when already logged in)
  static Future<void> start() async {
    if (!mobile) return;
    if (!_hooked) {
      _hooked = true;
      _ch.setMethodCallHandler((call) async {
        if (call.method == 'onTap' && call.arguments is Map) _open(Map<String, dynamic>.from(call.arguments as Map));
        if (call.method == 'onToken' && call.arguments is String) _register(call.arguments as String);
        return null;
      });
    }
    try {
      final first = await _ch.invokeMethod<Map>('getInitial');
      if (first != null && first.isNotEmpty) _open(Map<String, dynamic>.from(first));
    } catch (_) {}
    try {
      final t = await _ch.invokeMethod<String>('getToken');
      if (t != null && t.isNotEmpty) await _register(t);
    } on PlatformException catch (e) {
      trace('push: ${e.message}'); // Firebase not set up in this build (no google-services.json)
    } on MissingPluginException {
      trace('push: no native part');
    }
  }

  static void _open(M d) {
    if (d.isEmpty) return;
    Future.delayed(const Duration(milliseconds: 400), () => onOpen?.call(d));
  }

  static Future<void> _register(String token) async {
    if (token == _sent || Api.getToken() == null) return;
    try {
      await Api.api('/push/token', method: 'POST', body: {'token': token, 'platform': 'android', 'device': Live.deviceId()});
      _sent = token;
    } catch (e) {
      trace('push token not saved: $e');
    }
  }

  /// sign-out: this phone gets no more pushes for that login
  static Future<void> stop() async {
    if (!mobile || Api.getToken() == null) return;
    try {
      await Api.api('/push/token/remove', method: 'POST', body: {'device': Live.deviceId()});
    } catch (_) {}
    _sent = '';
  }

  /// Windows / Linux: a desktop notification when the window is not in front (best effort, never throws)
  static Future<void> desktop(String title, String body) async {
    if (!(Platform.isLinux || Platform.isWindows)) return;
    final st = WidgetsBinding.instance.lifecycleState;
    if (st == AppLifecycleState.resumed) return; // the window is in front: the in-app toast is enough
    try {
      if (Platform.isLinux) {
        await Process.run('notify-send', ['-a', Brand.name, '-u', 'normal', title, body]);
      } else {
        String esc(String s) => const HtmlEscape().convert(s).replaceAll("'", '&apos;');
        final xml = "<toast><visual><binding template='ToastGeneric'><text>${esc(title)}</text><text>${esc(body)}</text></binding></visual></toast>";
        final ps = '''
[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
[Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null
\$x = New-Object Windows.Data.Xml.Dom.XmlDocument
\$x.LoadXml('${xml.replaceAll("'", "''")}')
\$t = [Windows.UI.Notifications.ToastNotification]::new(\$x)
[Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier('{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\\WindowsPowerShell\\v1.0\\powershell.exe').Show(\$t)
''';
        await Process.run('powershell', ['-NoProfile', '-NonInteractive', '-WindowStyle', 'Hidden', '-Command', ps]);
      }
    } catch (_) {}
  }
}
