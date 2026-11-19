// Round 45: Super Admin › Shops › Cloud storage (Wasabi). Only the Super Admin (the platform owner, with their own login)
// sets each shop's Wasabi bucket and keys; each shop then uploads its challan bilty photos with its own settings.
// The secret key is never shown again after it is saved (the server keeps it encrypted); leave it empty to keep it.
// Round 46: no separate Super Admin sign-in any more. The Super Admin signs in on the normal Sign in page and gets
// SuperAdminHome (all shops) instead of a shop's Dashboard.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../app/ctl.dart';
import '../app/shell.dart' show Logo;
import '../core/api.dart';
import '../core/logic.dart' show fmtD;
import 'common.dart' show CardGrid;
import '../core/js.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

// round 46: the Super Admin signs in on the normal Sign in page with the Super Admin login. The server then gives a
// Super Admin token (never a shop's), and the app shows this screen instead of a shop's Dashboard.
Future<dynamic> _sa(String path, {String method = 'GET', M? body}) async {
  final uri = Uri.parse('${Api.base}/superadmin$path');
  final t = Api.getToken();
  final req = http.Request(method, uri)..headers.addAll({'Content-Type': 'application/json', if (t != null) 'Authorization': 'Bearer $t'});
  if (body != null) req.body = jsonEncode(body);
  http.Response r;
  try {
    r = await http.Response.fromStream(await req.send().timeout(const Duration(seconds: 40)));
  } catch (_) {
    throw ApiError('Could not reach the server. Check the internet connection and try again.');
  }
  dynamic d;
  try {
    d = jsonDecode(utf8.decode(r.bodyBytes));
  } catch (_) {
    d = {};
  }
  if (r.statusCode == 401 || r.statusCode == 403) {
    notify('Session expired — please sign in again');
    ctl.logout();
  }
  if (r.statusCode < 200 || r.statusCode >= 300 || (d is Map && d['status'] == false)) {
    throw ApiError(str(d is Map ? (d['message'] ?? d['error']) : '').ifEmpty('Request failed (${r.statusCode})'), status: r.statusCode);
  }
  return d is Map && d.containsKey('data') ? d['data'] : d;
}

/// round 46: the Super Admin's screen – every registered shop with its details, and the Super Admin's tools for each
/// (edit, suspend / activate, reset the shop admin's password, cloud storage), plus Add shop.
class SuperAdminHome extends StatefulWidget {
  const SuperAdminHome({super.key});
  @override
  State<SuperAdminHome> createState() => _SuperAdminHomeState();
}

class _SuperAdminHomeState extends State<SuperAdminHome> {
  List<M>? shops;
  M stats = {};
  String q = '', st = '';
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => busy = true);
    try {
      final r = await Future.wait([_sa('/shops'), _sa('/stats').catchError((_) => <String, dynamic>{})]);
      if (!mounted) return;
      setState(() {
        shops = maps(r[0] is Map ? (r[0]['shops'] ?? r[0]['rows']) : r[0]);
        stats = asMap(r[1]);
      });
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not load the shops');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _status(M s) async {
    final on = s['status'] != 'Active';
    if (!await askConfirm(on ? 'Activate ${s['name']}? Its users can sign in again.' : 'Suspend ${s['name']}? Its users cannot sign in until it is activated again. No data is deleted.',
        title: on ? 'Activate shop' : 'Suspend shop', okText: on ? 'Activate' : 'Suspend')) {
      return;
    }
    try {
      await _sa('/shops/${s['id']}/status', method: 'PUT', body: {'status': on ? 'Active' : 'Suspended'});
      notify(on ? '${s['name']} is active' : '${s['name']} is suspended', 'ok');
      _load();
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not change the status');
    }
  }

  void _edit([M? s]) => openModal((ctx) => _ShopForm(shop: s, done: _load), title: s == null ? 'Add shop' : 'Edit ${s['name']}', maxWidth: 620);
  void _pw(M s) => openModal((ctx) => _AdminPw(shop: s), title: 'Admin password · ${s['name']}', maxWidth: 520);
  void _storage(M s) => openModal((ctx) => StorageForm(shopId: str(s['id']), shopName: str(s['name'])), title: 'Cloud storage · ${s['name']}', wide: true);
  void _myPw() => openModal((ctx) => const _MyPw(), title: 'Change my password', maxWidth: 480);

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    final all = shops ?? const <M>[];
    final l = all.where((s) {
      if (st.isNotEmpty && s['status'] != st) return false;
      if (q.isEmpty) return true;
      return '${s['name']} ${s['ownerName']} ${s['mobile']} ${s['email']} ${asList(s['admins']).join(' ')}'.toLowerCase().contains(q.toLowerCase());
    }).toList();
    final me = ctl.me ?? {};
    Widget actions(M s) => Wrap(spacing: 6, runSpacing: 6, children: [
          Btn('Edit', icon: 'Pencil', sm: true, onTap: () => _edit(s)),
          Btn('Admin password', icon: 'KeyRound', sm: true, onTap: () => _pw(s)),
          Btn('Cloud storage', icon: 'Cloud', sm: true, onTap: () => _storage(s)),
          s['status'] == 'Active' ? Btn.bad('Suspend', icon: 'Ban', sm: true, onTap: () => _status(s)) : Btn.primary('Activate', icon: 'Check', sm: true, onTap: () => _status(s)),
        ]);
    String created(M s) => str(s['createdAt']).length >= 10 ? fmtD(str(s['createdAt']).substring(0, 10)) : '–';

    return Container(
      color: C.bg,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: EdgeInsets.symmetric(horizontal: phone ? 14 : 24, vertical: 12),
          decoration: BoxDecoration(color: C.card, border: Border(bottom: BorderSide(color: C.bd))),
          child: Row(children: [
            const Logo(size: 34),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text('Super Admin', style: ts(size: 16, w: FontWeight.w700)),
                Text('${str(me['name']).ifEmpty(str(me['username']))} · all shops on this platform', style: ts(size: 12, color: C.mu), maxLines: 1, overflow: TextOverflow.ellipsis),
              ]),
            ),
            if (!phone) ...[Btn('Change password', icon: 'Lock', sm: true, onTap: _myPw), const SizedBox(width: 8)],
            Btn('Sign out', icon: 'LogOut', sm: true, onTap: ctl.logout),
          ]),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _load,
            child: ListView(padding: EdgeInsets.all(phone ? 12 : 24), children: [
              CardGrid(cols: 4, children: [
                Stat(k: 'Shops', v: '${n0(stats['totalShops'] ?? all.length).toInt()}', ic: 'Store', loading: shops == null),
                Stat(k: 'Active', v: '${n0(stats['activeShops'] ?? all.where((s) => s['status'] == 'Active').length).toInt()}', ic: 'CheckCircle', tone: 'ok', loading: shops == null),
                Stat(k: 'Suspended', v: '${n0(stats['suspendedShops'] ?? all.where((s) => s['status'] == 'Suspended').length).toInt()}', ic: 'Ban', tone: n0(stats['suspendedShops']) > 0 ? 'bad' : null, loading: shops == null),
                Stat(k: 'Users', v: '${n0(stats['totalUsers'] ?? all.fold<num>(0, (t, s) => t + n0(s['users']))).toInt()}', ic: 'Users', loading: shops == null),
              ]),
              const SizedBox(height: 14),
              Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                SizedBox(width: phone ? double.infinity : 360, child: SearchIn(v: q, c: (v) => setState(() => q = v), ph: 'Search shop, owner, mobile, email, admin')),
                Seg(v: st, c: (v) => setState(() => st = v), o: const [
                  ['', 'All'],
                  ['Active', 'Active'],
                  ['Suspended', 'Suspended'],
                ]),
                Btn.primary('Add shop', icon: 'Plus', onTap: () => _edit()),
                if (phone) Btn('Change password', icon: 'Lock', onTap: _myPw),
              ]),
              const SizedBox(height: 12),
              AppCard(
                title: 'Registered shops (${l.length})',
                ic: 'Store',
                child: Tbl(
                  loading: shops == null,
                  empty: busy ? 'Loading…' : 'No shops found',
                  h: const ['Shop', 'Owner', 'Mobile', 'Email', 'Admin login', 'Users', 'Created', 'Status', ''],
                  cardKeys: const ['Shop', 'Owner', 'Mobile', 'Status'],
                  rows: [
                    for (final s in l)
                      [
                        Text(str(s['name']), style: ts(w: FontWeight.w700)),
                        str(s['ownerName']).ifEmpty('–'),
                        str(s['mobile']).ifEmpty('–'),
                        str(s['email']).ifEmpty('–'),
                        asList(s['admins']).map(str).join(', ').ifEmpty('–'),
                        '${n0(s['users']).toInt()}',
                        created(s),
                        toneTag(str(s['status']), s['status'] == 'Active' ? 'ok' : 'bad'),
                        actions(s),
                      ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Text('Shops are kept apart: the Super Admin sees each shop\'s details and settings here, never its books. A shop\'s Admin signs in on the same page and sees only their own shop.',
                  style: ts(size: 12, color: C.mu)),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// add or edit a shop (a new shop gets its first Admin login)
class _ShopForm extends StatefulWidget {
  final M? shop;
  final VoidCallback done;
  const _ShopForm({this.shop, required this.done});
  @override
  State<_ShopForm> createState() => _ShopFormState();
}

class _ShopFormState extends State<_ShopForm> {
  late final M f = {
    'name': str(widget.shop?['name']),
    'ownerName': str(widget.shop?['ownerName']),
    'mobile': str(widget.shop?['mobile']),
    'email': str(widget.shop?['email']),
    'au': '',
    'ap': '',
  };
  M errs = {};
  bool busy = false;
  bool get isNew => widget.shop == null;

  Future<void> _save() async {
    setState(() {
      busy = true;
      errs = {};
    });
    try {
      final body = {'name': f['name'], 'ownerName': f['ownerName'], 'mobile': f['mobile'], 'email': f['email'], if (isNew) 'admin': {'username': f['au'], 'password': f['ap'], 'name': f['ownerName']}};
      if (isNew) {
        await _sa('/shops', method: 'POST', body: body);
      } else {
        await _sa('/shops/${widget.shop!['id']}', method: 'PUT', body: body);
      }
      notify(isNew ? 'Shop added' : 'Shop updated', 'ok');
      widget.done();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not save the shop');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    void set(String k, String v) => setState(() => f[k] = v);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Grid(cols: 2, children: [
        Fld(l: 'Shop name', req: true, v: f['name'], c: (v) => set('name', v)),
        Fld(l: 'Owner name', req: true, v: f['ownerName'], c: (v) => set('ownerName', v)),
        Fld(l: 'Mobile', req: true, v: f['mobile'], c: (v) => set('mobile', v), ph: '10-digit mobile'),
        Fld(l: 'Email', v: f['email'], c: (v) => set('email', v), noCaps: true),
        if (isNew) ...[
          Fld(l: 'Admin username', req: true, v: f['au'], c: (v) => set('au', v.trim()), noCaps: true, hint: 'The shop\'s Admin signs in with this'),
          Fld(l: 'Admin password', req: true, t: 'password', v: f['ap'], c: (v) => set('ap', v), hint: 'At least 8 characters with a letter and a number'),
        ],
      ]),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        Btn('Cancel', onTap: () => Navigator.of(context).pop()),
        const SizedBox(width: 8),
        Btn.primary(busy ? 'Saving…' : 'Save', icon: 'Save', onTap: busy ? null : _save),
      ]),
    ]);
  }
}

/// set a new password for a shop's Admin (the Super Admin's way to help a locked-out shop)
class _AdminPw extends StatefulWidget {
  final M shop;
  const _AdminPw({required this.shop});
  @override
  State<_AdminPw> createState() => _AdminPwState();
}

class _AdminPwState extends State<_AdminPw> {
  late String user = asList(widget.shop['admins']).map(str).firstOrNull ?? '';
  String pw = '';
  bool busy = false;
  @override
  Widget build(BuildContext context) {
    final admins = asList(widget.shop['admins']).map(str).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      admins.length > 1
          ? Fld(l: 'Admin login', ns: true, v: user, c: (v) => setState(() => user = v), o: [for (final a in admins) [a, a]])
          : Fld(l: 'Admin login', v: user, c: (v) => setState(() => user = v.trim()), noCaps: true),
      Fld(l: 'New password', req: true, t: 'password', v: pw, c: (v) => setState(() => pw = v), hint: 'At least 8 characters with a letter and a number'),
      const SizedBox(height: 10),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        Btn('Cancel', onTap: () => Navigator.of(context).pop()),
        const SizedBox(width: 8),
        Btn.primary(busy ? 'Saving…' : 'Set password', icon: 'KeyRound', onTap: busy
            ? null
            : () async {
                setState(() => busy = true);
                try {
                  await _sa('/shops/${widget.shop['id']}/admin-password', method: 'PUT', body: {'username': user, 'password': pw});
                  notify('Password changed for $user', 'ok');
                  if (context.mounted) Navigator.of(context).pop();
                } catch (e) {
                  notify(e is ApiError ? e.message : 'Could not change the password');
                } finally {
                  if (mounted) setState(() => busy = false);
                }
              }),
      ]),
    ]);
  }
}

/// the Super Admin's own password
class _MyPw extends StatefulWidget {
  const _MyPw();
  @override
  State<_MyPw> createState() => _MyPwState();
}

class _MyPwState extends State<_MyPw> {
  String o = '', n = '';
  bool busy = false;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Fld(l: 'Current password', t: 'password', v: o, c: (v) => setState(() => o = v)),
        Fld(l: 'New password', t: 'password', v: n, c: (v) => setState(() => n = v), hint: 'At least 8 characters'),
        const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          Btn('Cancel', onTap: () => Navigator.of(context).pop()),
          const SizedBox(width: 8),
          Btn.primary(busy ? 'Saving…' : 'Change password', icon: 'Lock', onTap: busy
              ? null
              : () async {
                  setState(() => busy = true);
                  try {
                    await _sa('/password', method: 'PUT', body: {'oldPassword': o, 'newPassword': n});
                    notify('Password changed', 'ok');
                    if (context.mounted) Navigator.of(context).pop();
                  } catch (e) {
                    notify(e is ApiError ? e.message : 'Could not change the password');
                  } finally {
                    if (mounted) setState(() => busy = false);
                  }
                }),
        ]),
      ]);
}

const _REGIONS = [
  ['us-east-1', 'US East 1 (N. Virginia)'],
  ['us-east-2', 'US East 2 (N. Virginia)'],
  ['us-central-1', 'US Central 1 (Texas)'],
  ['us-west-1', 'US West 1 (Oregon)'],
  ['ca-central-1', 'CA Central 1 (Toronto)'],
  ['eu-central-1', 'EU Central 1 (Amsterdam)'],
  ['eu-central-2', 'EU Central 2 (Frankfurt)'],
  ['eu-west-1', 'EU West 1 (London)'],
  ['eu-west-2', 'EU West 2 (Paris)'],
  ['ap-northeast-1', 'AP Northeast 1 (Tokyo)'],
  ['ap-northeast-2', 'AP Northeast 2 (Osaka)'],
  ['ap-southeast-1', 'AP Southeast 1 (Singapore)'],
  ['ap-southeast-2', 'AP Southeast 2 (Sydney)'],
];

/// one shop's Wasabi settings: on / off, region (or a full endpoint), bucket, access key, secret key, folder
class StorageForm extends StatefulWidget {
  final String shopId, shopName;
  const StorageForm({super.key, required this.shopId, required this.shopName});
  @override
  State<StorageForm> createState() => _StorageFormState();
}

class _StorageFormState extends State<StorageForm> {
  M? f;
  bool hasSecret = false, busy = false;
  String secret = '', testMsg = '';

  @override
  void initState() {
    super.initState();
    _sa('/shops/${widget.shopId}/storage').then((r) {
      final m = asMap(r);
      if (!mounted) return;
      setState(() {
        hasSecret = m['hasSecret'] == true;
        f = {
          'on': m['on'] == true,
          'region': str(m['region']).ifEmpty('ap-southeast-1'),
          'endpoint': str(m['endpoint']),
          'bucket': str(m['bucket']),
          'accessKey': str(m['accessKey']),
          'folder': str(m['folder']),
        };
        if (truthy(m['testedAt'])) testMsg = 'Last tested: ${str(m['testedAt']).replaceFirst('T', ' ').substring(0, 16)} UTC';
      });
    }).catchError((e) {
      notify(e is ApiError ? e.message : 'Could not load the storage settings');
    });
  }

  M get _body => {...f!, if (secret.trim().isNotEmpty) 'secret': secret.trim()};

  Future<void> _save({bool test = false}) async {
    if (f!['on'] == true && (str(f!['bucket']).isEmpty || str(f!['accessKey']).isEmpty || (!hasSecret && secret.trim().isEmpty))) {
      return notify('Enter the bucket, access key and secret key, or turn the storage off');
    }
    setState(() => busy = true);
    try {
      final r = asMap(await _sa('/shops/${widget.shopId}/storage', method: 'PUT', body: _body));
      hasSecret = r['hasSecret'] == true;
      secret = '';
      if (test) {
        final t = asMap(await _sa('/shops/${widget.shopId}/storage/test', method: 'POST', body: {}));
        setState(() => testMsg = str(t['message']).ifEmpty('Connected'));
        notify('Connected – ${widget.shopName} can upload bilty photos now', 'ok');
      } else {
        notify('Saved the cloud storage of ${widget.shopName}', 'ok');
      }
    } catch (e) {
      final m = e is ApiError ? e.message : '$e';
      setState(() => testMsg = m);
      notify(m);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = f;
    if (v == null) return const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()));
    void set(String k, dynamic x) => setState(() => v[k] = x);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text('Bilty photos of ${widget.shopName} are kept in this Wasabi bucket. Make the bucket and an access key in the Wasabi console (the key needs to put, read and delete files in the bucket).',
          style: ts(size: 12.5, color: C.mu)),
      const SizedBox(height: 10),
      Row(children: [
        Switch(value: v['on'] == true, onChanged: (x) => set('on', x)),
        const SizedBox(width: 6),
        Text(v['on'] == true ? 'On – this shop can upload bilty photos' : 'Off – bilty photos are turned off for this shop', style: ts(w: FontWeight.w600)),
      ]),
      const SizedBox(height: 8),
      Grid(cols: 2, children: [
        Fld(l: 'Region', ns: true, v: v['region'], c: (x) => set('region', x), o: _REGIONS),
        Fld(l: 'Endpoint (optional)', v: v['endpoint'], c: (x) => set('endpoint', x.trim()), ph: 's3.ap-southeast-1.wasabisys.com', hint: 'Leave empty to use the region\'s endpoint', noCaps: true),
        Fld(l: 'Bucket name', req: true, v: v['bucket'], c: (x) => set('bucket', x.trim()), ph: 'e.g. plywood-shop1-bilty', noCaps: true),
        Fld(l: 'Folder (optional)', v: v['folder'], c: (x) => set('folder', x.trim()), ph: 'e.g. bilty', noCaps: true),
        Fld(l: 'Access key', req: true, v: v['accessKey'], c: (x) => set('accessKey', x.trim()), noCaps: true),
        Fld(l: 'Secret key', req: !hasSecret, t: 'password', v: secret, c: (x) => setState(() => secret = x), ph: hasSecret ? 'Saved · leave empty to keep it' : 'Paste the secret key'),
      ]),
      if (testMsg.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(testMsg, style: ts(size: 12, color: testMsg.startsWith('Test failed') || testMsg.startsWith('Could not') ? C.bad : C.mu))),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        Btn('Cancel', onTap: () => Navigator.of(context).pop()),
        const SizedBox(width: 8),
        Btn('Save & test', icon: 'Cloud', onTap: busy || v['on'] != true ? null : () => _save(test: true)),
        const SizedBox(width: 8),
        Btn.primary(busy ? 'Saving…' : 'Save', icon: 'Save', onTap: busy ? null : () => _save()),
      ]),
    ]);
  }
}
