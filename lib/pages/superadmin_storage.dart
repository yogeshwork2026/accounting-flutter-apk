// Round 45: Super Admin › Shops › Cloud storage (Wasabi). Only the Super Admin (the platform owner, with their own login)
// sets each shop's Wasabi bucket and keys; each shop then uploads its challan bilty photos with its own settings.
// The secret key is never shown again after it is saved (the server keeps it encrypted); leave it empty to keep it.
// Round 46: no separate Super Admin sign-in any more. The Super Admin signs in on the normal Sign in page and gets
// SuperAdminHome (all shops) instead of a shop's Dashboard.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'superadmin_modules.dart'; // round 140

// round 46: the Super Admin signs in on the normal Sign in page with the Super Admin login. The server then gives a
// Super Admin token (never a shop's), and the app shows this screen instead of a shop's Dashboard.
Future<dynamic> superApi(String path, {String method = 'GET', M? body}) async {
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

/// add or edit a shop (a new shop gets its first Admin login)
class ShopForm extends StatefulWidget {
  final M? shop;
  final VoidCallback done;
  const ShopForm({super.key, this.shop, required this.done});
  @override
  State<ShopForm> createState() => _ShopFormState();
}

class _ShopFormState extends State<ShopForm> {
  late final M f = {
    'name': str(widget.shop?['name']),
    'ownerName': str(widget.shop?['ownerName']),
    'mobile': str(widget.shop?['mobile']),
    'email': str(widget.shop?['email']),
    'address': str(widget.shop?['address']),
    'au': '',
    'ap': '',
  };
  M errs = {};
  bool busy = false;
  bool get isNew => widget.shop == null;
  // round 140: the module access of a new shop (Full unless Custom is picked); the list comes from the server
  M modules = fullAccess();
  M? catalog;

  @override
  void initState() {
    super.initState();
    if (isNew) {
      superApi('/modules').then((r) {
        if (mounted) setState(() => catalog = asMap(r));
      }).catchError((_) {});
    }
  }

  Future<void> _save() async {
    setState(() {
      busy = true;
      errs = {};
    });
    try {
      final body = {'name': f['name'], 'ownerName': f['ownerName'], 'mobile': f['mobile'], 'email': f['email'], 'address': f['address'], if (isNew) 'admin': {'username': f['au'], 'password': f['ap'], 'name': f['ownerName']}, if (isNew) 'modules': modules};
      if (isNew) {
        await superApi('/shops', method: 'POST', body: body);
      } else {
        await superApi('/shops/${widget.shop!['id']}', method: 'PUT', body: body);
      }
      notify(isNew ? 'Shop added' : 'Shop updated', 'ok');
      widget.done();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      // round 97: the field the server named is shown under that field
      final m = e is ApiError ? e.message : 'Could not save the shop';
      final lm = m.toLowerCase();
      final k = lm.contains('username') ? 'au' : lm.contains('password') ? 'ap' : lm.contains('mobile') ? 'mobile' : lm.contains('email') ? 'email' : lm.contains('address') ? 'address' : lm.contains('owner') ? 'ownerName' : lm.contains('shop') ? 'name' : '';
      if (mounted && k.isNotEmpty) setState(() => errs = {k: m});
      notify(m);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    void set(String k, String v) => setState(() => f[k] = v);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      // round 97: Shop name, Owner name, Mobile, Address, Email, then the shop Admin's login (Add shop only)
      Grid(cols: 2, children: [
        Fld(l: 'Shop name', req: true, e: errs['name'], v: f['name'], c: (v) => set('name', v)),
        Fld(l: 'Owner name', req: true, e: errs['ownerName'], v: f['ownerName'], c: (v) => set('ownerName', v)),
      ]),
      Fld(l: 'Mobile number', req: true, e: errs['mobile'], v: f['mobile'], c: (v) => set('mobile', v.trim()), ph: '10-digit mobile', ml: 10),
      Fld(l: 'Address', e: errs['address'], t: 'textarea', v: f['address'], c: (v) => set('address', v), ph: 'Shop address', ml: 400),
      Fld(l: 'Email', e: errs['email'], v: f['email'], c: (v) => set('email', v.trim()), noCaps: true, ph: 'name@example.com'),
      if (isNew) ...[
        const SizedBox(height: 6),
        Text('Shop admin login', style: ts(w: FontWeight.w700)),
        const SizedBox(height: 4),
        Grid(cols: 2, children: [
          Fld(l: 'Admin username', req: true, e: errs['au'], v: f['au'], c: (v) => set('au', v.trim().toLowerCase()), noCaps: true, hint: 'The shop\'s Admin signs in with this'),
          Fld(l: 'Admin password', req: true, e: errs['ap'], t: 'password', v: f['ap'], c: (v) => set('ap', v), hint: 'At least 8 characters with a letter and a number'),
        ]),
        // round 140: which modules the shop can use (can be changed later: Shops › ⋮ › Module access)
        if (catalog != null) ...[
          const SizedBox(height: 10),
          Text('Module access', style: ts(w: FontWeight.w700)),
          const SizedBox(height: 4),
          ModuleAccessEditor(catalog: catalog!, value: modules, onChanged: (v) => setState(() => modules = v)),
        ],
      ],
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
class AdminPwForm extends StatefulWidget {
  final M shop;
  const AdminPwForm({super.key, required this.shop});
  @override
  State<AdminPwForm> createState() => _AdminPwState();
}

class _AdminPwState extends State<AdminPwForm> {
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
                  await superApi('/shops/${widget.shop['id']}/admin-password', method: 'PUT', body: {'username': user, 'password': pw});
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
class MyPwForm extends StatefulWidget {
  const MyPwForm({super.key, this.inline = false});
  /// round 97: shown inside My Profile (no Cancel button, the fields are cleared after a change)
  final bool inline;
  @override
  State<MyPwForm> createState() => _MyPwState();
}

class _MyPwState extends State<MyPwForm> {
  String o = '', n = '', n2 = '';
  int gen = 0; // round 97: a new number clears the boxes after a change
  bool busy = false;
  @override
  Widget build(BuildContext context) => Column(key: ValueKey(gen), crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Fld(l: 'Current password', t: 'password', v: o, c: (v) => setState(() => o = v)),
        Fld(l: 'New password', t: 'password', v: n, c: (v) => setState(() => n = v), hint: 'At least 8 characters with a letter and a number'),
        Fld(l: 'Confirm new password', t: 'password', v: n2, c: (v) => setState(() => n2 = v), e: n2.isNotEmpty && n2 != n ? 'The two new passwords are not the same' : null),
        const SizedBox(height: 10),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          if (!widget.inline) ...[Btn('Cancel', onTap: () => Navigator.of(context).pop()), const SizedBox(width: 8)],
          Btn.primary(busy ? 'Saving…' : 'Change password', icon: 'Lock', onTap: busy
              ? null
              : () async {
                  if (n != n2) return notify('The two new passwords are not the same');
                  setState(() => busy = true);
                  try {
                    await superApi('/password', method: 'PUT', body: {'oldPassword': o, 'newPassword': n});
                    notify('Password changed. Please sign in again with the new password.', 'ok');
                    if (!widget.inline && context.mounted) Navigator.of(context).pop();
                    if (mounted) setState(() { o = n = n2 = ''; gen++; });
                    // round 97: a password change ends the old sessions (this one too)
                    Future.delayed(const Duration(milliseconds: 1200), ctl.logout);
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
    superApi('/shops/${widget.shopId}/storage').then((r) {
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
      final r = asMap(await superApi('/shops/${widget.shopId}/storage', method: 'PUT', body: _body));
      hasSecret = r['hasSecret'] == true;
      secret = '';
      if (test) {
        final t = asMap(await superApi('/shops/${widget.shopId}/storage/test', method: 'POST', body: {}));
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
