// Plywood Accounts – pure Flutter client (Windows / Linux desktop and Android) for the same backend as the React web app.
import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'app/ctl.dart';
import 'app/login.dart';
import 'app/shell.dart';
import 'pages/dev.dart';
import 'pages/superadmin_storage.dart' show SuperAdminHome;
import 'core/api.dart';
import 'core/js.dart';
import 'core/logic.dart' show partiesOf, snoOffset;
import 'ui/icons.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

String? devOpen;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (kDebugMode) {
    final tf = Platform.environment['PLY_TRACE'];
    if (tf != null) {
      final f = File(tf);
      setTraceSink((m) => f.writeAsStringSync('${DateTime.now().toIso8601String().substring(11, 23)} $m\n', mode: FileMode.append));
    }
    FlutterError.onError = (d) {
      stderr.writeln(d.toString());
      trace(d.toString());
      FlutterError.presentError(d);
    };
    PlatformDispatcher.instance.onError = (e, st) {
      stderr.writeln('UNCAUGHT: $e\n$st');
      trace('UNCAUGHT: $e\n$st');
      return true;
    };
  }
  await Api.init();
  ctl.init();
  Toasts.logHook = ctl.log;
  Pager.globalSize = () => Api.pageSizePref() > 0 ? Api.pageSizePref() : 10;
  snoOffset = (page, ps) => scrollPaging ? 0 : (page < 1 ? 0 : page - 1) * ps; // round 65: S No goes on across desktop pages
  Pager.setGlobalSize = (n) {
    Api.prefs.setInt('pgsz', n);
    store.emitDataChanged(true);
  };
  store.toast = (m) => notify(m);
  Api.onAuthFail = () {
    if (ctl.me != null) {
      notify('Session expired — please log in again');
      ctl.logout();
    }
  };
  // the server's search endpoints that feed the big dropdowns (products / debtors / creditors / all parties)
  // round 11: 5 products per request (the picker asks for more as you scroll, or at once when the list does not fill it)
  remoteSources['products'] = (q, page) => Api.products.list({'search': q, 'page': page, 'pageSize': 10, '_fix': 1}); // round 30: 10 per call (was 5)
  // round 12: main categories for the challan's Category dropdown, 5 at a time (backend round 13; older ones send all)
  remoteSources['categories'] = (q, page) => Api.categories.list({'search': q, 'page': page, 'pageSize': 5, 'top': 1});
  remoteSources['customers'] = (q, page) => Api.parties.list({'search': q, 'page': page, 'pageSize': 15, 'type': 'Customer'});
  remoteSources['suppliers'] = (q, page) => Api.parties.list({'search': q, 'page': page, 'pageSize': 15, 'type': 'Supplier'});
  remoteSources['parties'] = (q, page) => Api.parties.list({'search': q, 'page': page, 'pageSize': 15});
  // round 6: phone cards show the party's full address under its name
  cardAddressOf = (name) {
    final db = store.db;
    if (db == null || name.trim().isEmpty) return '';
    final n = name.trim().toLowerCase();
    final p = partiesOf(db).where((p) => str(p['name']).trim().toLowerCase() == n).firstOrNull;
    if (p == null) return '';
    return [p['address'], p['group'] ?? p['area'], p['state'], p['pincode']].where(truthy).map((x) => str(x).trim()).where((x) => x.isNotEmpty).toSet().join(', ');
  };
  // development helpers for screenshots: PLY_PAGE=<menu page>, PLY_OPEN=<action>
  if (kDebugMode) {
    ctl.tab = Platform.environment['PLY_PAGE'] ?? '';
    final open = Platform.environment['PLY_OPEN'];
    if (open != null) devOpen = open;
    // round 38: PLY_LOGIN=<user>:<password> signs in as that user first (screenshots of another role)
    final lg = Platform.environment['PLY_LOGIN'];
    if (lg != null && lg.contains(':')) {
      try {
        ctl.me = await Api.login(lg.substring(0, lg.indexOf(':')), lg.substring(lg.indexOf(':') + 1));
      } catch (_) {}
    }
  }
  if (ctl.me != null && ctl.me!['role'] != 'superadmin') {
    store.load(onAuthFail: ctl.logout);
    ctl.fetchAlerts();
    ctl.refreshMe(); // permissions may have changed since the last sign-in
    ctl.startLive(); // round 81: live chat / alerts, push token
  }
  // back in front (phone unlocked, window focused) → latest data from the server
  AppLifecycleListener(onResume: () {
    Api.staleRev(); // round 39: back in front → ask whether anything changed meanwhile
    ctl.refreshLive();
  });
  // round 39: every 30 seconds, one tiny call asks whether another device changed the shop's data; only then is
  // anything loaded again (the open page refreshes by itself)
  Timer.periodic(const Duration(seconds: 30), (_) {
    if (ctl.me != null && store.db != null && WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused) Api.checkRev(force: true);
  });
  runApp(const PlywoodApp());
}

class PlywoodApp extends StatelessWidget {
  const PlywoodApp({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([ctl, store]),
        builder: (_, __) => MaterialApp(
          title: 'Plywood Accounts',
          debugShowCheckedModeBanner: false,
          navigatorKey: navKey,
          theme: buildTheme(),
          locale: const Locale('en', 'IN'),
          supportedLocales: const [Locale('en', 'IN'), Locale('en', 'US')],
          localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
          // round 30: the phone's status bar and navigation bar take the app's colours (native look)
          builder: (ctx, child) => AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle(
              statusBarColor: C.card,
              statusBarIconBrightness: C.dark ? Brightness.light : Brightness.dark,
              statusBarBrightness: C.dark ? Brightness.dark : Brightness.light,
              systemNavigationBarColor: C.card,
              systemNavigationBarIconBrightness: C.dark ? Brightness.light : Brightness.dark,
            ),
            child: Stack(children: [if (child != null) Positioned.fill(child: SwipeTabs(child: child)), const Positioned.fill(child: BusyOverlay()), const ToastHost()]),
          ),
          home: const _Root(),
        ),
      );
}

class _Root extends StatelessWidget {
  const _Root();
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: Listenable.merge([ctl, store]), builder: (_, __) => _build());

  Widget _build() {
    Widget body;
    if (ctl.me == null) {
      body = const LoginScreen();
    } else if (ctl.me!['role'] == 'superadmin') {
      body = const SuperAdminHome(); // round 46
    } else if (store.err.isNotEmpty) {
      body = _Splash(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Ic('AlertTriangle', size: 26, color: C.bad),
        const SizedBox(height: 8),
        Text(store.err, style: ts(w: FontWeight.w700, size: 14), textAlign: TextAlign.center),
        const SizedBox(height: 2),
        Text('Check your internet connection and try again.', style: ts(size: 13, color: C.mu), textAlign: TextAlign.center),
        const SizedBox(height: 12),
        Btn.primary('Retry', onTap: () => store.load(onAuthFail: ctl.logout)),
        const SizedBox(height: 14),
        Wrap(spacing: 18, children: [LinkBtn('Change server', onTap: openServerBox), LinkBtn('Sign out', onTap: ctl.logout)]),
      ]));
    } else if (store.db == null) {
      body = const _Splash(child: Loader(label: 'Loading your data…'));
    } else {
      body = const Shell();
      final o = devOpen;
      if (o != null) {
        devOpen = null;
        Future.delayed(const Duration(seconds: 2), () => runDevAction(o));
      }
    }
    return Scaffold(backgroundColor: C.bg, body: SafeArea(child: body));
  }
}

class _Splash extends StatelessWidget {
  final Widget child;
  const _Splash({required this.child});
  @override
  Widget build(BuildContext context) => Container(color: C.authBg, alignment: Alignment.center, padding: const EdgeInsets.all(24), child: child);
}

