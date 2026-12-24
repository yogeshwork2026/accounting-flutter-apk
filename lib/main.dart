// Accounting – pure Flutter client (Windows / Linux desktop and Android) for the same backend as the React web app.
import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'app/ctl.dart';
import 'app/login.dart';
import 'app/shell.dart';
import 'app/resume_state.dart';
import 'pages/dev.dart';
import 'pages/superadmin.dart' show SuperAdminHome; // round 97: bottom bar – Dashboard, Shops, Users, My Profile
import 'core/api.dart';
import 'core/brand.dart'; // round 145: Accounting / SmartVyapari
import 'core/js.dart';
import 'core/logic.dart' show partiesOf, snoOffset, stpHidden;
import 'ui/icons.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';
import 'ui/desk_keys.dart';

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
  Api.onModuleOff = () => ctl.refreshMe(force: true); // round 140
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
  // round 100: opened again within 10 minutes of leaving it in GST + STP → GST + STP again (before the books load)
  if (ctl.me != null && ctl.me!['role'] != 'superadmin') StpGuard.restore(ctl.me);
  if (ctl.me != null && ctl.me!['role'] != 'superadmin') {
    // round 116: the book first – on a slow phone network the alerts, the user's rights, the chats and the live
    // connection used to start at the same moment and share the connection with the 3 MB book
    store.load(onAuthFail: ctl.logout).whenComplete(ctl.afterLoad);
  }
  stpHidden = () => Api.gstOnly; // round 92: GST mode hides the STP account everywhere
  StpGuard.install(); // round 92 / 100: back to GST after 10 minutes with no activity or away from the app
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
          title: Brand.name,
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
            // round 92: every touch / click is activity (GST + STP stays open while the app is being used)
            child: Listener(behavior: HitTestBehavior.translucent, onPointerDown: (_) => StpGuard.poke(), child: _KeyboardGuard(child: Stack(children: [if (child != null) Positioned.fill(child: SwipeTabs(child: DeskKeys(root: navKey, shell: () => shellNavKey, home: _escHome, child: SelectAll(child: child)))), const Positioned.fill(child: BusyOverlay()), const Positioned.fill(child: OpeningNote()), const ToastHost()]))),
          ),
          home: const _Root(),
        ),
      );
}

/// round 89: the phone kept an empty keyboard-sized space at the bottom after the app was closed with the keyboard
/// open and opened again (Android did not tell the app that the keyboard had gone while it was in the background, so
/// the screen stayed pushed up). Now:
///   • (round 139: the text box now KEEPS the cursor while the app is away, and the keyboard opens again when the app
///     comes back to the front with it – see app/resume_state.dart)
///   • while no text box has focus, the keyboard space is never kept (a stale value from the system is ignored)
/// round 103 (desktop): Esc on a page with nothing open → the Dashboard (false when already there / not signed in)
bool _escHome() {
  if (ctl.me == null || store.db == null) return false;
  // round 164: Esc steps back like the phone's Back – the page's own steps first (Debtors & Creditors / Outstanding:
  // a tab, a category), then the page seen before; on other pages Esc still goes to the Dashboard
  if (popInnerBack()) return true;
  if (ctl.cur() == 'Debtors & Creditors' && (deskBackHook?.call() ?? false)) return true;
  final h = ctl.home();
  if (ctl.cur() == h || ctl.cur().isEmpty) return false;
  FocusManager.instance.primaryFocus?.unfocus();
  ctl.go(h);
  return true;
}

class _KeyboardGuard extends StatefulWidget {
  final Widget child;
  const _KeyboardGuard({required this.child});
  @override
  State<_KeyboardGuard> createState() => _KeyboardGuardState();
}

class _KeyboardGuardState extends State<_KeyboardGuard> with WidgetsBindingObserver {
  final bool _on = !kIsWeb && (Platform.isAndroid || Platform.isIOS);
  @override
  void initState() {
    super.initState();
    if (!_on) return;
    WidgetsBinding.instance.addObserver(this);
    FocusManager.instance.addListener(_focus);
  }

  @override
  void dispose() {
    if (_on) {
      WidgetsBinding.instance.removeObserver(this);
      FocusManager.instance.removeListener(_focus);
    }
    super.dispose();
  }

  void _focus() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    // round 139: the text box keeps the cursor while the app is away (round 89 took it away, which lost the keyboard);
    // the page, the box, its text, the cursor position and whether the keyboard was open are kept (ResumeState) and
    // given back when the app is in front again
    if (s == AppLifecycleState.inactive || s == AppLifecycleState.paused || s == AppLifecycleState.hidden) {
      final up = mounted && MediaQuery.maybeOf(context) != null && MediaQuery.of(context).viewInsets.bottom > 0;
      ResumeState.away(keyboardUp: up);
      if (s != AppLifecycleState.inactive) SystemChannels.textInput.invokeMethod('TextInput.hide').ignore();
    } else if (s == AppLifecycleState.resumed) {
      ResumeState.back();
      if (mounted) setState(() {});
      // the system's own size update can come a moment later – look again once it has
      Future.delayed(const Duration(milliseconds: 350), () => mounted ? setState(() {}) : null);
      Future.delayed(const Duration(milliseconds: 1000), () => mounted ? setState(() {}) : null);
    }
  }

  @override
  void didChangeMetrics() {
    if (mounted) setState(() {});
  }

  static bool _typing() => ResumeState.editableOf(FocusManager.instance.primaryFocus) != null;

  @override
  Widget build(BuildContext context) {
    if (!_on) return widget.child;
    final mq = MediaQuery.of(context);
    if (mq.viewInsets.bottom <= 0 || _typing()) return widget.child;
    return MediaQuery(data: mq.copyWith(viewInsets: mq.viewInsets.copyWith(bottom: 0)), child: widget.child);
  }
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
      body = const _Splash(child: ConnError());
    } else if (store.db == null) {
      body = const _Splash(child: _LoadingData());
    } else {
      body = const Shell();
      // round 139: Android closed the app while it was in the background – the same page and text box come back
      WidgetsBinding.instance.addPostFrameCallback((_) => ResumeState.restoreAfterStart());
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


/// round 116: "Loading your data…" never stays without a way out. After 15 s a note says it is taking longer than
/// usual with Try again (drops the stuck connection and loads again) and Logout; if nothing is loading at all (the load
/// ended without a book, which should not happen) it starts one.
class _LoadingData extends StatefulWidget {
  const _LoadingData();
  @override
  State<_LoadingData> createState() => _LoadingDataState();
}

class _LoadingDataState extends State<_LoadingData> {
  Timer? _t;
  bool slow = false;

  @override
  void initState() {
    super.initState();
    _t = Timer(const Duration(seconds: 15), () {
      if (mounted) setState(() => slow = true);
    });
    // nothing is loading (e.g. the load ended while the screen was being changed): load now
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ctl.me != null && store.db == null && store.err.isEmpty && !store.loading) store.load(onAuthFail: ctl.logout).whenComplete(ctl.afterLoad);
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  void _again() {
    Api.resetClient(abort: true); // the old download stops – it no longer shares the slow network with the new one
    setState(() => slow = false);
    _t?.cancel();
    _t = Timer(const Duration(seconds: 15), () {
      if (mounted) setState(() => slow = true);
    });
    store.load(onAuthFail: ctl.logout, retry: true).whenComplete(() {
      if (store.db != null) ctl.afterLoad();
    });
  }

  @override
  Widget build(BuildContext context) {
    // round 122: only the loader – no "MB received" line under it
    if (!slow) return const Loader(label: 'Loading your data…');
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Loader(label: 'Loading your data…'),
          const SizedBox(height: 10),
          Text('This is taking longer than usual. The network is slow – the data is still coming, please wait.', key: const ValueKey('load-slow'), style: ts(size: 13, color: C.mu), textAlign: TextAlign.center),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: Btn('Logout', key: const ValueKey('load-logout'), icon: 'LogOut', full: true, onTap: ctl.logout)),
            const SizedBox(width: 12),
            Expanded(child: Btn.primary('Try again', key: const ValueKey('load-retry'), icon: 'RotateCcw', full: true, onTap: _again)),
          ]),
        ]),
      ),
    );
  }
}

/// round 99: the data could not be loaded (no internet, or the server is down / answered with an error – e.g. right
/// after sending photos). A plain message and only two buttons: Refresh and Logout. "Change server" is not shown here
/// any more (the server address is still changed from the sign-in page, as before).
class ConnError extends StatefulWidget {
  const ConnError({super.key});
  static const netMsg = 'Please check your internet connection and try again.';
  static const serverMsg = 'There may be a server issue. Please try again later.';
  @override
  State<ConnError> createState() => _ConnErrorState();
}

class _ConnErrorState extends State<ConnError> {
  bool busy = false;
  Future<void> refresh() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await store.load(onAuthFail: ctl.logout);
      if (store.db != null) ctl.afterLoad();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final net = store.errKind == 'net';
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(color: C.badBg, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: Ic(net ? 'CloudOff' : 'AlertTriangle', size: 26, color: C.bad),
          ),
          const SizedBox(height: 14),
          Text(net ? 'No internet connection' : 'Server not responding', key: const ValueKey('conn-err-title'), style: ts(w: FontWeight.w700, size: 16), textAlign: TextAlign.center),
          const SizedBox(height: 6),
          Text(net ? ConnError.netMsg : ConnError.serverMsg, key: const ValueKey('conn-err-msg'), style: ts(size: 13.5, color: C.mu), textAlign: TextAlign.center),
          const SizedBox(height: 20),
          Row(children: [
            Expanded(child: Btn('Logout', key: const ValueKey('conn-err-logout'), icon: 'LogOut', full: true, onTap: ctl.logout)),
            const SizedBox(width: 12),
            Expanded(child: Btn.primary(busy ? 'Refreshing…' : 'Refresh', key: const ValueKey('conn-err-refresh'), icon: 'RotateCcw', full: true, onTap: busy ? null : refresh)),
          ]),
        ]),
      ),
    );
  }
}


/// round 107: text can be selected with the mouse (drag, double-click a word) and copied (Ctrl + C or the right-click
/// menu) on every page, form, table and dialog – the whole app sits in one SelectionArea. It has its own Overlay (the
/// selection handles and the Copy menu need one, and the app's Navigator is below it). Text keeps the arrow / hand of
/// what it sits on (a button stays the hand, round 106), so the cursor does not turn into an I-beam over buttons.
class SelectAll extends StatefulWidget {
  final Widget child;
  const SelectAll({super.key, required this.child});
  @override
  State<SelectAll> createState() => _SelectAllState();
}

class _SelectAllState extends State<SelectAll> {
  late final OverlayEntry _e = OverlayEntry(builder: (_) => DefaultSelectionStyle.merge(mouseCursor: MouseCursor.defer, child: SelectionArea(child: widget.child)));

  @override
  void didUpdateWidget(SelectAll old) {
    super.didUpdateWidget(old);
    if (!identical(old.child, widget.child)) _e.markNeedsBuild();
  }

  // round 162: on a phone (Android / iOS) the app is NOT one selection area – a long press on a card, a total or a list
  // brought up "Select all" (and the phone's own menu, e.g. "Create a study guide"). Text boxes still select and edit
  // as usual, and the few texts meant to be copied (chat messages, AI answers) are SelectableText of their own.
  static bool get mobileOs => defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  @override
  Widget build(BuildContext context) => mobileOs ? widget.child : Overlay(initialEntries: [_e]);
}
