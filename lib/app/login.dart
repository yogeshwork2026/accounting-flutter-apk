// Port of the Login screen in App.jsx: hero panel with the illustration, sign-in form, server address (desktop / Android).
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../core/api.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'ctl.dart';
import 'shell.dart';

String _authArt() {
  final b = StringBuffer();
  const hs = [38, 62, 46, 78, 58, 88, 70];
  for (var i = 0; i < hs.length; i++) {
    final h = hs[i];
    b.write('<rect x="${38 + i * 26}" y="${142 - h * .62}" width="9" height="${h * .62}" rx="3" fill="#3870e3"/>');
    b.write('<rect x="${49 + i * 26}" y="${142 - h * .4}" width="9" height="${h * .4}" rx="3" fill="#1a9aa6"/>');
  }
  final ply = StringBuffer();
  for (var i = 0; i < 4; i++) {
    ply.write('<path d="M${232 - i * 4} ${178 - i * 9}l26 -10h96l-26 10z" fill="url(#ply)" stroke="#c99a5b" stroke-width=".8"/>');
    ply.write('<rect x="${232 - i * 4}" y="${178 - i * 9}" width="96" height="4" fill="#d3a466"/>');
  }
  return '''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 360 190" fill="none">
<defs><linearGradient id="ply" x1="0" x2="1"><stop offset="0" stop-color="#f6d9a8"/><stop offset="1" stop-color="#e2b77a"/></linearGradient></defs>
<rect x="20" y="14" width="210" height="140" rx="12" fill="#fff" fill-opacity=".95"/>
<rect x="20" y="14" width="210" height="22" rx="12" fill="#fff"/><circle cx="34" cy="25" r="3" fill="#f5a3b0"/><circle cx="44" cy="25" r="3" fill="#f3c27a"/><circle cx="54" cy="25" r="3" fill="#6ad3b5"/>
<rect x="34" y="46" width="54" height="30" rx="6" fill="#eaf1ff"/><rect x="40" y="53" width="26" height="4" rx="2" fill="#9db9ee"/><rect x="40" y="62" width="38" height="7" rx="3" fill="#3870e3"/>
<rect x="96" y="46" width="54" height="30" rx="6" fill="#e6f6f1"/><rect x="102" y="53" width="26" height="4" rx="2" fill="#8fd1bd"/><rect x="102" y="62" width="34" height="7" rx="3" fill="#238c6e"/>
<rect x="158" y="46" width="58" height="30" rx="6" fill="#fdf3e3"/><rect x="164" y="53" width="26" height="4" rx="2" fill="#efc98c"/><rect x="164" y="62" width="30" height="7" rx="3" fill="#be8228"/>
$b
<line x1="34" x2="216" y1="142" y2="142" stroke="#c9d6f0"/>
<g transform="rotate(6 290 70)"><rect x="244" y="18" width="92" height="118" rx="8" fill="#fff"/><rect x="256" y="32" width="40" height="6" rx="3" fill="#3870e3"/><rect x="256" y="46" width="68" height="3" rx="1.5" fill="#d8e0ee"/><rect x="256" y="54" width="60" height="3" rx="1.5" fill="#d8e0ee"/>
<rect x="256" y="66" width="68" height="28" rx="4" fill="#f4f7fc"/><rect x="262" y="72" width="30" height="3" rx="1.5" fill="#b8c6e0"/><rect x="262" y="80" width="40" height="3" rx="1.5" fill="#b8c6e0"/><rect x="262" y="86" width="22" height="3" rx="1.5" fill="#b8c6e0"/>
<rect x="290" y="104" width="34" height="9" rx="4" fill="#238c6e"/></g>
$ply
<circle cx="16" cy="170" r="10" fill="#fff" fill-opacity=".18"/><circle cx="345" cy="10" r="6" fill="#fff" fill-opacity=".25"/></svg>''';
}

final _art = _authArt();

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final u = TextEditingController(), p = TextEditingController();
  String? eu, ep;
  bool show = false, busy = false, srv = false;

  void _r() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    ctl.addListener(_r); // theme toggle: the screen is const, so it redraws itself
  }

  @override
  void dispose() {
    ctl.removeListener(_r);
    super.dispose();
  }

  Future<void> _submit() async {
    final er1 = u.text.trim().isEmpty ? 'Enter your username' : null, er2 = p.text.isEmpty ? 'Enter your password' : null;
    if (er1 != null || er2 != null) {
      setState(() {
        eu = er1;
        ep = er2;
      });
      return;
    }
    setState(() {
      eu = ep = null;
      busy = true;
    });
    try {
      final me = await Api.login(u.text.trim(), p.text);
      ctl.login(me);
    } catch (e) {
      setState(() {
        ep = e is ApiError ? e.message : 'Login failed';
        busy = false;
      });
    }
  }

  Widget _field(String label, TextEditingController c, String icon, String ph, String? err, {bool pw = false, bool auto = false, bool big = false}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: ts(size: big ? 13 : 12, w: FontWeight.w600, color: C.tx2)),
        SizedBox(height: big ? 7 : 5),
        SizedBox(
          height: big ? null : 36,
          child: TextField(
            controller: c,
            autofocus: auto,
            obscureText: pw && !show,
            style: ts(size: big ? 15 : 13),
            textInputAction: pw ? TextInputAction.go : TextInputAction.next,
            keyboardType: pw ? TextInputType.visiblePassword : TextInputType.text,
            autocorrect: false,
            enableSuggestions: !pw,
            onSubmitted: (_) => big && !pw ? FocusScope.of(context).nextFocus() : _submit(),
            decoration: _big(big, inputDeco(
              ph: ph,
              err: err != null,
              prefix: Padding(padding: EdgeInsets.only(left: big ? 14 : 10, right: big ? 10 : 6), child: Ic(icon, size: big ? 18 : 14, color: C.mu)),
              suffix: pw
                  ? IconBtn(show ? 'EyeOff' : 'Eye', size: big ? 18 : 14, box: big ? 40 : 28, tip: show ? 'Hide password' : 'Show password', onTap: () => setState(() => show = !show))
                  : null,
            )),
          ),
        ),
        if (err != null) Padding(padding: const EdgeInsets.only(top: 3), child: Text(err, style: ts(size: Z.fsXs, color: C.bad))),
        const SizedBox(height: 12),
      ]);

  InputDecoration _big(bool big, InputDecoration d) {
    if (!big) return d;
    OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: c, width: w));
    return d.copyWith(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
      fillColor: C.hd,
      enabledBorder: b(d.enabledBorder?.borderSide.color ?? C.bdIn),
      focusedBorder: b(d.focusedBorder?.borderSide.color ?? C.ac, 1.6),
      prefixIconConstraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      suffixIconConstraints: const BoxConstraints(minWidth: 44, minHeight: 44),
    );
  }

  Widget _hero() {
    const feats = [
      ['Receipt', 'GST & cash bills'],
      ['CheckCircle', 'Challan approval'],
      ['BookMarked', 'Party ledgers'],
      ['BarChart3', 'P&L, balance sheet'],
      ['Shield', 'Role-based access'],
      ['Cloud', 'Live data, always current']
    ];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 32),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: const Alignment(-.6, -1),
          end: const Alignment(.6, 1),
          colors: C.dark ? const [Color(0xFF5A4FC9), Color(0xFF4A40AC), Color(0xFF39318A)] : const [Color(0xFF9088F6), Color(0xFF7367F0), Color(0xFF5E52D6)],
          stops: C.dark ? const [0, .6, 1] : const [0, .52, 1],
        ),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
        Row(children: [
          Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: .18), borderRadius: BorderRadius.circular(9)),
              alignment: Alignment.center,
              child: const Ic('Package', size: 17, color: Colors.white)),
          const SizedBox(width: 10),
          Text('Plywood Accounts', style: ts(size: 14, w: FontWeight.w600, color: Colors.white)),
        ]),
        const SizedBox(height: 18),
        Text('Stock, billing and books —\nall in one place.', style: ts(size: 22, w: FontWeight.w700, color: Colors.white, ls: -.4, height: 1.2)),
        const SizedBox(height: 6),
        ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 380),
            child: Text('Run quotations, challans, approvals, payments and financial reports from your own computer.', style: ts(color: Colors.white.withValues(alpha: .82)))),
        const SizedBox(height: 14),
        AspectRatio(aspectRatio: 360 / 190, child: SvgPicture.string(_art, fit: BoxFit.contain)),
        const SizedBox(height: 14),
        for (var r = 0; r < feats.length; r += 2)
          Padding(
            padding: const EdgeInsets.only(bottom: 7),
            child: Row(children: [
              for (final f in feats.sublist(r, r + 2))
                Expanded(
                  child: Row(children: [
                    Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .15), borderRadius: BorderRadius.circular(6)),
                        alignment: Alignment.center,
                        child: Ic(f[0], size: 12, color: Colors.white)),
                    const SizedBox(width: 7),
                    Flexible(child: Text(f[1], style: ts(size: 11.5, color: Colors.white.withValues(alpha: .9)))),
                  ]),
                ),
            ]),
          ),
      ]),
    );
  }

  Widget _panel() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 38, vertical: 40),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
          const Align(alignment: Alignment.centerLeft, child: Logo(size: 44)),
          const SizedBox(height: 14),
          Text('Welcome back', style: ts(size: 20, w: FontWeight.w600, ls: -.3)),
          Padding(padding: const EdgeInsets.only(top: 2, bottom: 14), child: Text('Sign in to your accounting workspace', style: ts(color: C.mu))),
          _field('Username or email', u, 'User', 'e.g. admin', eu, auto: true),
          _field('Password', p, 'Lock', '••••••••', ep, pw: true),
          const SizedBox(height: 6),
          Btn.primary(busy ? 'Signing in…' : 'Sign in', icon: 'LogIn', full: true, onTap: busy ? null : _submit),
          const SizedBox(height: 16),
          const ServerBox(),
          Container(
            margin: const EdgeInsets.only(top: 16),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            decoration: BoxDecoration(color: C.mutedBg, borderRadius: BorderRadius.circular(8)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(top: 1), child: Ic('Info', size: 14, color: C.acIc)),
              const SizedBox(width: 8),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Default admin login:', style: ts(size: 11, color: C.tx2)),
                const SizedBox(height: 6),
                Hover(
                  onTap: () => setState(() {
                    u.text = 'admin';
                    p.text = 'admin123';
                    eu = ep = null;
                  }),
                  builder: (h) => Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                    decoration: BoxDecoration(color: C.card, border: Border.all(color: h ? C.acIc : C.bdIn), borderRadius: BorderRadius.circular(99)),
                    child: Text('admin', style: ts(size: 10.5, color: h ? C.acTx : C.tx2)),
                  ),
                ),
              ]),
            ]),
          ),
        ]),
      );

  /// phone: app-style sign in — brand header on top, the form on a rounded sheet, server address folded away
  Widget _phone(BuildContext context) {
    final mq = MediaQuery.of(context);
    final kb = mq.viewInsets.bottom > 0;
    return Container(
      color: C.card,
      child: Column(children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(24, mq.padding.top + 16, 16, kb ? 22 : 40),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: const Alignment(-.8, -1),
              end: const Alignment(.8, 1),
              colors: C.dark ? const [Color(0xFF5A4FC9), Color(0xFF39318A)] : const [Color(0xFF9088F6), Color(0xFF5E52D6)],
            ),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: .2), borderRadius: BorderRadius.circular(11)),
                  alignment: Alignment.center,
                  child: const Ic('Package', size: 21, color: Colors.white)),
              const SizedBox(width: 10),
              Expanded(child: Text('Plywood Accounts', style: ts(size: 16, w: FontWeight.w700, color: Colors.white))),
              IconButton(
                  tooltip: 'Toggle theme',
                  onPressed: () => ctl.setDark(!ctl.dark),
                  icon: Icon(ctl.dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined, color: Colors.white)),
            ]),
            if (!kb) ...[
              const SizedBox(height: 18),
              Text('Stock, billing and books,\nall in one place.', style: ts(size: 23, w: FontWeight.w700, color: Colors.white, ls: -.4, height: 1.2)),
              const SizedBox(height: 14),
              SizedBox(height: 120, child: SvgPicture.string(_art, fit: BoxFit.contain, alignment: Alignment.centerLeft)),
            ],
          ]),
        ),
        Expanded(
          child: Transform.translate(
            offset: const Offset(0, -20),
            child: Container(
              decoration: BoxDecoration(color: C.card, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(24, 26, 24, 24 + mq.padding.bottom),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('Welcome back', style: ts(size: 22, w: FontWeight.w700, ls: -.3)),
                  Padding(padding: const EdgeInsets.only(top: 3, bottom: 20), child: Text('Sign in to your accounting workspace', style: ts(size: 14, color: C.mu))),
                  _field('Username or email', u, 'User', 'e.g. admin', eu, big: true),
                  const SizedBox(height: 4),
                  _field('Password', p, 'Lock', '••••••••', ep, pw: true, big: true),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: C.ac, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                      onPressed: busy ? null : _submit,
                      child: busy
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white))
                          : Text('Sign in', style: ts(size: 16, w: FontWeight.w700, color: Colors.white)),
                    ),
                  ),
                  const SizedBox(height: 18),
                  InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () => setState(() => srv = !srv),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(children: [
                        Ic('Globe', size: 16, color: C.mu),
                        const SizedBox(width: 8),
                        Expanded(child: Text('Server: ${Api.serverUrl()}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 13, color: C.tx2))),
                        Icon(srv ? Icons.expand_less : Icons.expand_more, color: C.mu),
                      ]),
                    ),
                  ),
                  if (srv) const ServerBox(),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > 820;
    if (MediaQuery.sizeOf(context).width < 600) return _phone(context);
    return Container(
      color: C.authBg,
      child: Stack(children: [
        Positioned.fill(child: CustomPaint(painter: _Dots(C.dark ? Colors.white.withValues(alpha: .06) : const Color(0x2E3870E3)))),
        Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Container(
              constraints: BoxConstraints(maxWidth: wide ? 940 : 440),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(18), boxShadow: C.shPop, border: Border.all(color: C.bd)),
              child: wide
                  ? IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(flex: 105, child: _hero()), Expanded(flex: 100, child: _panel())]))
                  : _panel(),
            ),
          ),
        ),
        Positioned(
          top: 16,
          right: 16,
          child: Container(
            decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(8)),
            child: IconBtn(ctl.dark ? 'Sun' : 'Moon', size: 16, box: 32, tip: 'Toggle theme', onTap: () => ctl.setDark(!ctl.dark)),
          ),
        ),
      ]),
    );
  }
}

class _Dots extends CustomPainter {
  final Color c;
  _Dots(this.c);
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = c;
    for (double y = 9; y < size.height; y += 18) {
      for (double x = 9; x < size.width; x += 18) {
        canvas.drawCircle(Offset(x, y), 1, p);
      }
    }
  }

  @override
  bool shouldRepaint(_Dots o) => o.c != c;
}
