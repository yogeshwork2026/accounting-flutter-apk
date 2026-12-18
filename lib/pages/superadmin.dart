// Round 97: the Super Admin's app, rebuilt around a bottom bar with four buttons:
//   Dashboard  – Search, Filter and Add shop on top; the four cards (Shops, Active, Suspended, Users) open the lists
//   Shops      – every shop as a card (name, owner, status, created date); tap → Shop details; ⋮ → View, Edit,
//                Change admin password, Cloud storage, Suspend / Activate. 20 shops a page, more load while scrolling.
//   Users      – every user of every shop (name, role, shop), 20 a page, more while scrolling
//   My Profile – the Super Admin's name and Change password
// Shops are kept apart: the Super Admin sees each shop's details, never its books.
import 'package:flutter/material.dart';

import '../app/ctl.dart';
import '../app/shell.dart' show Logo;
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart' show fmtD;
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart' show CardGrid;
import 'superadmin_files.dart';
import 'superadmin_modules.dart'; // round 140
import 'superadmin_storage.dart';

String _created(M s) => str(s['createdAt']).length >= 10 ? fmtD(str(s['createdAt']).substring(0, 10)) : '–';
Widget _statusTag(M s) => toneTag(str(s['status']).ifEmpty('–'), s['status'] == 'Active' ? 'ok' : 'bad');
String _qs(Map<String, Object?> q) => q.entries.where((e) => str(e.value).isNotEmpty).map((e) => '${e.key}=${Uri.encodeQueryComponent(str(e.value))}').join('&');

/// the Super Admin's screen (main.dart shows it instead of a shop's books)
class SuperAdminHome extends StatefulWidget {
  const SuperAdminHome({super.key});
  @override
  State<SuperAdminHome> createState() => _SuperAdminHomeState();
}

class _SuperAdminHomeState extends State<SuperAdminHome> {
  int tab = 0;
  // the Shops list opened from a Dashboard card / the Dashboard search (status, words); a new number reloads it
  String shopStatus = '', shopQ = '';
  int shopGen = 0, userGen = 0, dashGen = 0;

  void openShops({String status = '', String q = ''}) => setState(() {
    shopStatus = status;
    shopQ = q;
    shopGen++;
    tab = 1;
  });
  void openUsers() => setState(() {
    userGen++;
    tab = 2;
  });
  // after a shop is added / changed every list shows it
  void changed() => setState(() {
    dashGen++;
    shopGen++;
    userGen++;
  });

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    final me = ctl.me ?? {};
    const titles = ['Dashboard', 'Shops', 'Users', 'My Profile'];
    return Container(
      color: C.bg,
      child: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: EdgeInsets.symmetric(horizontal: phone ? 14 : 24, vertical: 10),
            decoration: BoxDecoration(color: C.card, border: Border(bottom: BorderSide(color: C.bd))),
            child: Row(children: [
              const Logo(size: 32),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text('Super Admin · ${titles[tab]}', style: ts(size: 16, w: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(str(me['name']).ifEmpty(str(me['username'])), style: ts(size: 12, color: C.mu), maxLines: 1, overflow: TextOverflow.ellipsis),
                ]),
              ),
              Btn('Sign out', icon: 'LogOut', sm: true, onTap: ctl.logout),
            ]),
          ),
          Expanded(
            child: IndexedStack(index: tab, children: [
              _Dashboard(key: ValueKey('d$dashGen'), openShops: openShops, openUsers: openUsers, changed: changed),
              _Shops(key: ValueKey('s$shopGen'), status: shopStatus, q: shopQ, changed: changed),
              _Users(key: ValueKey('u$userGen')),
              const _Profile(),
            ]),
          ),
          // the four buttons at the bottom (phone and desktop)
          NavigationBar(
            key: const ValueKey('superadmin-nav'),
            selectedIndex: tab,
            height: phone ? 64 : 60,
            backgroundColor: C.card,
            indicatorColor: C.acSoft,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            onDestinationSelected: (i) => setState(() {
              // the Shops button always opens every shop (a card's filter is for that visit only)
              if (i == 1 && tab != 1 && (shopStatus.isNotEmpty || shopQ.isNotEmpty)) {
                shopStatus = '';
                shopQ = '';
                shopGen++;
              }
              if (i == 0 && tab != 0) dashGen++; // fresh counts
              tab = i;
            }),
            destinations: [
              NavigationDestination(icon: MouseRegion(cursor: SystemMouseCursors.click, child: Ic('LayoutDashboard', size: 20, color: C.mu)), selectedIcon: MouseRegion(cursor: SystemMouseCursors.click, child: Ic('LayoutDashboard', size: 20, color: C.acIc)), label: 'Dashboard'),
              NavigationDestination(icon: MouseRegion(cursor: SystemMouseCursors.click, child: Ic('Store', size: 20, color: C.mu)), selectedIcon: MouseRegion(cursor: SystemMouseCursors.click, child: Ic('Store', size: 20, color: C.acIc)), label: 'Shops'),
              NavigationDestination(icon: MouseRegion(cursor: SystemMouseCursors.click, child: Ic('Users', size: 20, color: C.mu)), selectedIcon: MouseRegion(cursor: SystemMouseCursors.click, child: Ic('Users', size: 20, color: C.acIc)), label: 'Users'),
              NavigationDestination(icon: MouseRegion(cursor: SystemMouseCursors.click, child: Ic('User', size: 20, color: C.mu)), selectedIcon: MouseRegion(cursor: SystemMouseCursors.click, child: Ic('User', size: 20, color: C.acIc)), label: 'My Profile'),
            ],
          ),
        ]),
      ),
    );
  }
}

// ───────── shared actions on one shop ─────────
void _editShop(M? s, VoidCallback done) => openModal((ctx) => ShopForm(shop: s, done: done), title: s == null ? 'Add shop' : 'Edit ${s['name']}', maxWidth: 640);
void _adminPw(M s) => openModal((ctx) => AdminPwForm(shop: s), title: 'Change admin password · ${s['name']}', maxWidth: 520);
void _files(M s) => openModal((ctx) => ShopFilesForm(shopId: str(s['id']), shopName: str(s['name'])), title: 'Files & API access · ${s['name']}', wide: true); // round 111
void _modules(M s, VoidCallback changed) => openModal((ctx) => ShopModulesForm(shopId: str(s['id']), shopName: str(s['name']), changed: changed), title: 'Module access · ${s['name']}', wide: true); // round 140
void _storage(M s) => openModal((ctx) => StorageForm(shopId: str(s['id']), shopName: str(s['name'])), title: 'Cloud storage · ${s['name']}', wide: true);
void _details(M s, VoidCallback changed) => openModal((ctx) => _ShopDetails(shopId: str(s['id']), changed: changed), title: str(s['name']).ifEmpty('Shop details'), page: true, maxWidth: 760);
Future<void> _setStatus(M s, VoidCallback done) async {
  final on = s['status'] != 'Active';
  if (!await askConfirm(on ? 'Activate ${s['name']}? Its users can sign in again.' : 'Suspend ${s['name']}? Its users cannot sign in until it is activated again. No data is deleted.',
      title: on ? 'Activate shop' : 'Suspend shop', okText: on ? 'Activate' : 'Suspend')) {
    return;
  }
  try {
    await superApi('/shops/${s['id']}/status', method: 'PUT', body: {'status': on ? 'Active' : 'Suspended'});
    notify(on ? '${s['name']} is active' : '${s['name']} is suspended', 'ok');
    done();
  } catch (e) {
    notify(e is ApiError ? e.message : 'Could not change the status');
  }
}

/// the ⋮ menu of a shop: View, Edit, Change admin password, Cloud storage, Suspend / Activate
class _ShopMenu extends StatelessWidget {
  final M shop;
  final VoidCallback changed;
  final bool view;
  const _ShopMenu({required this.shop, required this.changed, this.view = true});
  @override
  Widget build(BuildContext context) {
    final active = shop['status'] == 'Active';
    PopupMenuItem<String> item(String v, String icon, String text, {bool bad = false}) => PopupMenuItem(
      value: v,
      child: Row(children: [Ic(icon, size: 17, color: bad ? C.bad : C.tx2), const SizedBox(width: 10), Flexible(child: Text(text, style: ts(color: bad ? C.bad : null), overflow: TextOverflow.ellipsis))]),
    );
    return PopupMenuButton<String>(
      tooltip: 'More',
      icon: MouseRegion(cursor: SystemMouseCursors.click, child: Ic('MoreVertical', size: 20, color: C.mu)), // round 106
      color: C.card,
      onSelected: (v) {
        switch (v) {
          case 'view':
            _details(shop, changed);
          case 'edit':
            _editShop(shop, changed);
          case 'pw':
            _adminPw(shop);
          case 'storage':
            _storage(shop);
          case 'files':
            _files(shop);
          case 'modules':
            _modules(shop, changed);
          case 'status':
            _setStatus(shop, changed);
        }
      },
      itemBuilder: (_) => [
        if (view) item('view', 'Eye', 'View details'),
        item('edit', 'Pencil', 'Edit'),
        item('pw', 'KeyRound', 'Change admin password'),
        item('storage', 'Cloud', 'Cloud storage'),
        item('files', 'Database', 'Files & API access'), // round 111
        item('modules', 'LayoutGrid', 'Module access'), // round 140
        active ? item('status', 'Ban', 'Suspend', bad: true) : item('status', 'CheckCircle', 'Activate'),
      ],
    );
  }
}

/// one shop as a card: Shop name, Owner name, Status, Created date; tap → details; ⋮ → actions
class _ShopCard extends StatelessWidget {
  final M shop;
  final VoidCallback changed;
  const _ShopCard({required this.shop, required this.changed});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: C.card,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(mouseCursor: kClick, 
        key: ValueKey('shop-card-${shop['id']}'),
        borderRadius: BorderRadius.circular(12),
        onTap: () => _details(shop, changed),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
          decoration: BoxDecoration(border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(12)),
          child: Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(10)),
              child: Center(child: Ic('Store', size: 20, color: C.acIc)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(str(shop['name']), style: ts(w: FontWeight.w700, size: 14.5), maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text(str(shop['ownerName']).ifEmpty('–'), style: ts(size: 12.5, color: C.tx2), maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 6),
                Wrap(spacing: 10, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  _statusTag(shop),
                  if (str(asMap(shop['modules'])['mode']) == 'custom') toneTag('Custom modules', 'info'), // round 140
                  Row(mainAxisSize: MainAxisSize.min, children: [Ic('Calendar', size: 13, color: C.mu), const SizedBox(width: 4), Text(_created(shop), style: ts(size: 12, color: C.mu))]),
                ]),
              ]),
            ),
            _ShopMenu(shop: shop, changed: changed),
          ]),
        ),
      ),
    ),
  );
}

/// pages of rows from the server (20 at a time; the next page loads when the list is scrolled near its end)
mixin _Paged<T extends StatefulWidget> on State<T> {
  final rows = <M>[];
  int page = 0, pages = 1, total = 0;
  bool busy = false, failed = false;
  final scroll = ScrollController();
  String get path;
  Map<String, Object?> get query;

  @override
  void initState() {
    super.initState();
    scroll.addListener(() {
      if (scroll.position.pixels > scroll.position.maxScrollExtent - 300) more();
    });
    reload();
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Future<void> reload() async {
    rows.clear();
    page = 0;
    pages = 1;
    total = 0;
    await more(force: true);
  }

  Future<void> more({bool force = false}) async {
    if (busy || (!force && page >= pages)) return;
    final want = page + 1;
    setState(() {
      busy = true;
      failed = false;
    });
    try {
      final r = asMap(await superApi('$path?${_qs({...query, 'page': want, 'limit': 20})}'));
      if (!mounted) return;
      setState(() {
        rows.addAll(maps(r['rows']));
        page = want;
        pages = n0(r['pages']).toInt().clamp(1, 1 << 30);
        total = n0(r['total']).toInt();
      });
    } catch (e) {
      if (mounted) setState(() => failed = true);
      notify(e is ApiError ? e.message : 'Could not load the list');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// the end of the list: a loader, "Load more", or how many are shown
  Widget foot(String what) {
    if (busy) return const Padding(padding: EdgeInsets.all(18), child: Center(child: CircularProgressIndicator(strokeWidth: 2.4)));
    if (failed) return Center(child: Btn('Try again', icon: 'RefreshCw', onTap: () => more(force: rows.isEmpty)));
    if (rows.isEmpty) return Padding(padding: const EdgeInsets.all(30), child: Center(child: Text('No $what found', style: ts(color: C.mu))));
    if (page < pages) return Center(child: Btn('Load more', icon: 'ChevronDown', onTap: more));
    return Padding(padding: const EdgeInsets.all(12), child: Center(child: Text('Showing all $total $what', style: ts(size: 12, color: C.mu))));
  }
}

// ───────── Dashboard ─────────
class _Dashboard extends StatefulWidget {
  final void Function({String status, String q}) openShops;
  final VoidCallback openUsers, changed;
  const _Dashboard({super.key, required this.openShops, required this.openUsers, required this.changed});
  @override
  State<_Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<_Dashboard> {
  M? stats;
  String q = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = asMap(await superApi('/stats'));
      if (mounted) setState(() => stats = r);
    } catch (e) {
      if (mounted) setState(() => stats = {});
      notify(e is ApiError ? e.message : 'Could not load the dashboard');
    }
  }

  void _filter() => openModal(
    (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      for (final (v, l, ic) in const [('', 'All shops', 'Store'), ('Active', 'Active shops', 'CheckCircle'), ('Suspended', 'Suspended shops', 'Ban')])
        ListTile(
          leading: Ic(ic, size: 19, color: C.tx2),
          title: Text(l, style: ts(w: FontWeight.w600)),
          trailing: Ic('ChevronRight', size: 17, color: C.mu),
          onTap: () {
            Navigator.of(ctx).pop();
            widget.openShops(status: v, q: q);
          },
        ),
    ]),
    title: 'Filter shops',
    maxWidth: 420,
  );

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    final st = stats ?? {};
    final loading = stats == null;
    Widget card(String k, Object? v, String ic, VoidCallback on, {String? tone}) =>
        Stat(key: ValueKey('sa-card-$k'), k: k, v: '${n0(v).toInt()}', ic: ic, tone: tone, loading: loading, on: on, sub: 'Tap to open');
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: EdgeInsets.all(phone ? 12 : 24), children: [
        // Search, Filter and Add shop on top
        Row(children: [
          Expanded(
            child: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search shops', maxWidth: 2000),
          ),
          const SizedBox(width: 8),
          Btn('', icon: 'Search', tip: 'Search shops', onTap: () => widget.openShops(q: q.trim())),
          const SizedBox(width: 8),
          Btn(phone ? '' : 'Filter', icon: 'Filter', tip: 'Filter shops by status', onTap: _filter),
          const SizedBox(width: 8),
          Btn.primary(phone ? 'Add' : 'Add shop', icon: 'Plus', onTap: () => _editShop(null, widget.changed)),
        ]),
        const SizedBox(height: 14),
        CardGrid(cols: 4, children: [
          card('Shops', st['totalShops'], 'Store', () => widget.openShops()),
          card('Active', st['activeShops'], 'CheckCircle', () => widget.openShops(status: 'Active'), tone: 'ok'),
          card('Suspended', st['suspendedShops'], 'Ban', () => widget.openShops(status: 'Suspended'), tone: n0(st['suspendedShops']) > 0 ? 'bad' : null),
          card('Users', st['totalUsers'], 'Users', widget.openUsers),
        ]),
        const SizedBox(height: 16),
        AppCard(
          title: 'Recently added shops',
          ic: 'Store',
          action: Btn('See all', sm: true, onTap: () => widget.openShops()),
          child: loading
              ? const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator(strokeWidth: 2.4)))
              : Column(children: [
                  for (final s in maps(st['recent'])) _ShopCard(shop: s, changed: widget.changed),
                  if (maps(st['recent']).isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text('No shops yet. Tap Add shop to make the first one.', style: ts(color: C.mu))),
                ]),
        ),
        const SizedBox(height: 10),
        Text('Shops are kept apart: the Super Admin sees each shop\'s details and settings here, never its books. A shop\'s Admin signs in on the same page and sees only their own shop.',
            style: ts(size: 12, color: C.mu)),
      ]),
    );
  }
}

// ───────── Shops ─────────
class _Shops extends StatefulWidget {
  final String status, q;
  final VoidCallback changed;
  const _Shops({super.key, this.status = '', this.q = '', required this.changed});
  @override
  State<_Shops> createState() => _ShopsState();
}

class _ShopsState extends State<_Shops> with _Paged<_Shops> {
  late String st = widget.status, q = widget.q;
  @override
  String get path => '/shops';
  @override
  Map<String, Object?> get query => {'status': st, 'q': q};

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    return RefreshIndicator(
      onRefresh: reload,
      child: ListView(controller: scroll, physics: const AlwaysScrollableScrollPhysics(), padding: EdgeInsets.all(phone ? 12 : 24), children: [
        Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: phone ? double.infinity : 360,
            child: SearchIn(v: q, c: (v) {
              q = v;
              reload();
            }, ph: 'Search shop, owner, mobile, email, admin', maxWidth: 2000),
          ),
          Seg(
            v: st,
            c: (v) {
              setState(() => st = v);
              reload();
            },
            o: const [
              ['', 'All'],
              ['Active', 'Active'],
              ['Suspended', 'Suspended'],
            ],
          ),
          Btn.primary('Add shop', icon: 'Plus', onTap: () => _editShop(null, widget.changed)),
        ]),
        const SizedBox(height: 12),
        Text(
          '${st.isEmpty ? 'All shops' : '$st shops'}${q.isNotEmpty ? ' matching "$q"' : ''}${page > 0 ? ' ($total)' : ''}',
          style: ts(w: FontWeight.w700, color: C.tx2),
        ),
        const SizedBox(height: 8),
        for (final s in rows) _ShopCard(shop: s, changed: widget.changed),
        foot('shops'),
      ]),
    );
  }
}

/// Shop details: Shop name, Owner name, Status, Created date, Admin login, Email, User count, Address (+ mobile and
/// the shop's users); the ⋮ menu has Edit, Change admin password, Cloud storage and Suspend / Activate
class _ShopDetails extends StatefulWidget {
  final String shopId;
  final VoidCallback changed;
  const _ShopDetails({required this.shopId, required this.changed});
  @override
  State<_ShopDetails> createState() => _ShopDetailsState();
}

class _ShopDetailsState extends State<_ShopDetails> {
  M? s;
  List<M>? users;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([superApi('/shops/${widget.shopId}'), superApi('/users?${_qs({'shopId': widget.shopId, 'page': 1, 'limit': 100})}')]);
      if (!mounted) return;
      setState(() {
        s = asMap(r[0]);
        users = maps(asMap(r[1])['rows']);
      });
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not load the shop');
      if (mounted) setState(() => s = {});
    }
  }

  void _changed() {
    widget.changed();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final d = s;
    if (d == null) return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
    if (d.isEmpty) return Padding(padding: const EdgeInsets.all(30), child: Center(child: Btn('Try again', icon: 'RefreshCw', onTap: _load)));
    final admins = maps(d['adminLogins']);
    Widget row(String k, Widget v, String ic) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Ic(ic, size: 17, color: C.mu),
        const SizedBox(width: 10),
        SizedBox(width: 130, child: Text(k, style: ts(color: C.mu, size: 13))),
        Expanded(child: v),
      ]),
    );
    Widget txt(String v) => Text(v.ifEmpty('–'), style: ts(w: FontWeight.w600));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppCard(
        title: 'Shop details',
        ic: 'Store',
        action: _ShopMenu(shop: d, changed: _changed, view: false),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          row('Shop name', txt(str(d['name'])), 'Store'),
          row('Owner name', txt(str(d['ownerName'])), 'User'),
          row('Status', Align(alignment: Alignment.centerLeft, child: _statusTag(d)), 'Shield'),
          row('Created date', txt(_created(d)), 'Calendar'),
          row('Admin login', txt(admins.map((a) => str(a['username'])).join(', ').ifEmpty(asList(d['admins']).map(str).join(', '))), 'KeyRound'),
          row('Email', txt(str(d['email']).ifEmpty(admins.map((a) => str(a['email'])).where((e) => e.isNotEmpty).firstOrNull ?? '')), 'Mail'),
          row('Mobile', txt(str(d['mobile'])), 'Phone'),
          row('User count', txt('${n0(d['users']).toInt()}'), 'Users'),
          row('Address', txt(str(d['address'])), 'MapPin'),
        ]),
      ),
      const SizedBox(height: 14),
      AppCard(
        title: 'Users of this shop',
        ic: 'Users',
        child: users == null
            ? const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(strokeWidth: 2.4)))
            : Column(children: [
                for (final u in users!) _UserTile(u: u, showShop: false),
                if (users!.isEmpty) Padding(padding: const EdgeInsets.all(12), child: Text('No users', style: ts(color: C.mu))),
              ]),
      ),
    ]);
  }
}

// ───────── Users ─────────
class _UserTile extends StatelessWidget {
  final M u;
  final bool showShop;
  const _UserTile({required this.u, this.showShop = true});
  @override
  Widget build(BuildContext context) {
    final admin = u['role'] == 'admin';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(10)),
      child: Row(children: [
        CircleAvatar(
          radius: 17,
          backgroundColor: admin ? C.acSoft : C.mutedBg,
          child: Text(str(u['name']).ifEmpty(str(u['username'])).characters.firstOrNull?.toUpperCase() ?? '?', style: ts(w: FontWeight.w700, color: admin ? C.acIc : C.tx2)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(str(u['name']).ifEmpty(str(u['username'])), style: ts(w: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
            Text('@${u['username']}${showShop ? ' · ${str(u['shopName']).ifEmpty('–')}' : ''}', style: ts(size: 12, color: C.mu), maxLines: 1, overflow: TextOverflow.ellipsis),
          ]),
        ),
        const SizedBox(width: 8),
        toneTag(admin ? 'Admin' : 'Manager', admin ? 'info' : 'muted'),
      ]),
    );
  }
}

class _Users extends StatefulWidget {
  const _Users({super.key});
  @override
  State<_Users> createState() => _UsersState();
}

class _UsersState extends State<_Users> with _Paged<_Users> {
  String q = '', role = '';
  @override
  String get path => '/users';
  @override
  Map<String, Object?> get query => {'q': q, 'role': role};

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    return RefreshIndicator(
      onRefresh: reload,
      child: ListView(controller: scroll, physics: const AlwaysScrollableScrollPhysics(), padding: EdgeInsets.all(phone ? 12 : 24), children: [
        Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: phone ? double.infinity : 360,
            child: SearchIn(v: q, c: (v) {
              q = v;
              reload();
            }, ph: 'Search user, login or shop', maxWidth: 2000),
          ),
          Seg(
            v: role,
            c: (v) {
              setState(() => role = v);
              reload();
            },
            o: const [
              ['', 'All'],
              ['admin', 'Admin'],
              ['manager', 'Manager'],
            ],
          ),
        ]),
        const SizedBox(height: 12),
        Text('Users of all shops${page > 0 ? ' ($total)' : ''}', style: ts(w: FontWeight.w700, color: C.tx2)),
        const SizedBox(height: 8),
        for (final u in rows) _UserTile(u: u),
        foot('users'),
      ]),
    );
  }
}

// ───────── My Profile ─────────
class _Profile extends StatelessWidget {
  const _Profile();
  @override
  Widget build(BuildContext context) {
    final me = ctl.me ?? {};
    final phone = isPhone(context);
    return ListView(padding: EdgeInsets.all(phone ? 12 : 24), children: [
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AppCard(
              title: 'My profile',
              ic: 'User',
              child: Row(children: [
                CircleAvatar(radius: 24, backgroundColor: C.acSoft, child: Ic('Shield', size: 22, color: C.acIc)),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(str(me['name']).ifEmpty('Super Admin'), style: ts(size: 16, w: FontWeight.w700)),
                    Text('@${me['username']} · Super Admin', style: ts(size: 12.5, color: C.mu)),
                  ]),
                ),
              ]),
            ),
            const SizedBox(height: 14),
            const AppCard(title: 'Change password', ic: 'Lock', child: MyPwForm(inline: true)),
          ]),
        ),
      ),
    ]);
  }
}

