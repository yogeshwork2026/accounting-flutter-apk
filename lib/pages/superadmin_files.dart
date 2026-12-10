// Round 111: Super Admin › Shops › ⋮ › Files & API access.
//   Files: which storage each kind of file of the shop uses (Wasabi or the database), how many there are, and the
//   controls: move the logos to Wasabi now, keep AI scan photos / PDFs in Wasabi on / off.
//   API access: WhatsApp (MSG91) and the GST data API – off for the whole shop, on for every user, or only for the
//   users ticked. The server checks it on every send / lookup.
import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/js.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'superadmin_storage.dart' show superApi;

String _size(num b) => b >= 1 << 30
    ? '${(b / (1 << 30)).toStringAsFixed(1)} GB'
    : b >= 1 << 20
    ? '${(b / (1 << 20)).toStringAsFixed(1)} MB'
    : b >= 1024
    ? '${(b / 1024).toStringAsFixed(0)} KB'
    : '$b B';

class ShopFilesForm extends StatefulWidget {
  final String shopId, shopName;
  const ShopFilesForm({super.key, required this.shopId, required this.shopName});
  @override
  State<ShopFilesForm> createState() => _ShopFilesFormState();
}

class _ShopFilesFormState extends State<ShopFilesForm> {
  M? files, feats;
  String err = '';
  bool busy = false, moving = false, dirty = false;

  String get _p => '/shops/${Uri.encodeComponent(widget.shopId)}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => err = '');
    try {
      final r = await Future.wait([superApi('$_p/files'), superApi('$_p/features')]);
      if (!mounted) return;
      setState(() {
        files = asMap(r[0]);
        feats = asMap(r[1]);
        dirty = false;
      });
    } catch (e) {
      if (mounted) setState(() => err = e is ApiError ? e.message : 'Could not load the files of this shop');
    }
  }

  Future<void> _moveLogos() async {
    setState(() => moving = true);
    try {
      final r = asMap(await superApi('$_p/files/move-logos', method: 'POST', body: {}));
      notify(str(r['message']).ifEmpty('Logos moved'), 'ok');
      await _load();
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not move the logos');
    } finally {
      if (mounted) setState(() => moving = false);
    }
  }

  Future<void> _save([M? only]) async {
    final f = feats!;
    setState(() => busy = true);
    try {
      final body = only ?? {'wa': f['wa'], 'gst': f['gst'], 'aiSave': f['aiSave']};
      final r = asMap(await superApi('$_p/features', method: 'PUT', body: body));
      setState(() {
        feats = r;
        if (only == null) dirty = false;
        if (files != null && only != null && only.containsKey('aiSave')) files!['aiSave'] = r['aiSave'];
      });
      notify('Saved for ${widget.shopName}', 'ok');
      if (only != null && only.containsKey('aiSave')) _load();
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not save');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _kindRow(M k) {
    final b = asMap(k['bucket']);
    final parts = <String>[
      if (k['count'] != null) '${k['count']} file(s)',
      if (k['bytes'] != null && n0(k['bytes']) > 0) _size(n0(k['bytes'])),
      if (b.isNotEmpty && b['error'] == null) 'in Wasabi: ${b['files']}${truthy(b['more']) ? '+' : ''} · ${_size(n0(b['bytes']))}',
      if (b['error'] != null) 'Wasabi could not be read now',
    ];
    final where = str(k['where']);
    final tone = where.startsWith('Wasabi (not') ? 'warn' : where.startsWith('Wasabi') ? 'ok' : where == 'Database' ? 'info' : 'mute';
    return Container(
      key: ValueKey('kind-${k['kind']}'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.bd))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(str(k['label']), style: ts(w: FontWeight.w700)),
            if (str(k['note']).isNotEmpty) Text(str(k['note']), style: ts(size: Z.fsXs, color: C.mu)),
            if (parts.isNotEmpty) Text(parts.join(' · '), style: ts(size: Z.fsXs, color: C.tx2)),
          ]),
        ),
        const SizedBox(width: 8),
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          toneTag(where, tone),
          const SizedBox(height: 4),
          Text(str(k['keep']), style: ts(size: Z.fsXs, color: C.mu)),
        ]),
      ]),
    );
  }

  Widget _access(String key, String title) {
    final f = feats!;
    final a = asMap(f[key]);
    final on = a['on'] != false;
    final users = a['users'] is List ? (a['users'] as List).map(str).toList() : null;
    final all = maps(f['users']);
    void put(M v) => setState(() {
      f[key] = {...a, ...v};
      dirty = true;
    });
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Switch(key: ValueKey('$key-on'), value: on, onChanged: (v) => put({'on': v})),
        const SizedBox(width: 6),
        Expanded(child: Text(on ? '$title: on' : '$title: off for the whole shop', style: ts(w: FontWeight.w600))),
      ]),
      if (on) ...[
        Wrap(spacing: 8, children: [
          ChoiceChip(key: ValueKey('$key-all'), label: const Text('Every user'), selected: users == null, onSelected: (_) => put({'users': null})),
          ChoiceChip(key: ValueKey('$key-some'), label: const Text('Only these users'), selected: users != null, onSelected: (_) => put({'users': users ?? [for (final u in all) str(u['id'])]})),
        ]),
        if (users != null)
          for (final u in all)
            CheckTile(
              key: ValueKey('$key-user-${u['id']}'),
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: users.contains(str(u['id'])),
              onChanged: (v) => put({'users': v == true ? [...users, str(u['id'])] : users.where((x) => x != str(u['id'])).toList()}),
              title: Text('${str(u['name']).ifEmpty(str(u['username']))} (${str(u['role'])})', style: ts()),
            ),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    if (err.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [Text(err, style: ts(color: C.bad)), const SizedBox(height: 10), Btn('Try again', onTap: _load)]),
      );
    }
    final fl = files, f = feats;
    if (fl == null || f == null) return const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()));
    final kinds = maps(fl['kinds']);
    final logos = kinds.where((k) => k['kind'] == 'logos').firstOrNull ?? {};
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text('Files', style: ts(size: 15, w: FontWeight.w700)),
      Text(truthy(fl['wasabi']) ? 'Wasabi bucket set up${str(fl['folder']).isNotEmpty ? ' · folder ${fl['folder']}' : ''}' : 'Wasabi is not set up for this shop (⋮ › Cloud storage) – logos stay in the database and AI files are not kept.',
          style: ts(size: Z.fsXs, color: truthy(fl['wasabi']) ? C.mu : C.warn)),
      const SizedBox(height: 4),
      for (final k in kinds) _kindRow(k),
      const SizedBox(height: 8),
      Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (truthy(fl['wasabi']) && n0(logos['inDb']) > 0)
          Btn.primary(moving ? 'Moving…' : 'Move logos to Wasabi now', key: const ValueKey('moveLogos'), icon: 'Cloud', onTap: moving ? null : _moveLogos),
        Row(mainAxisSize: MainAxisSize.min, children: [
          Switch(key: const ValueKey('aiSave'), value: f['aiSave'] != false, onChanged: busy ? null : (v) => _save({'aiSave': v})),
          Text('Keep AI scan photos / PDFs in Wasabi', style: ts(size: 13)),
        ]),
      ]),
      const SizedBox(height: 16),
      Text('API access', style: ts(size: 15, w: FontWeight.w700)),
      Text('Who in this shop may use WhatsApp (MSG91) and the GST data API.', style: ts(size: Z.fsXs, color: C.mu)),
      const SizedBox(height: 6),
      _access('wa', 'WhatsApp after approval'),
      const SizedBox(height: 8),
      _access('gst', 'GST data API'),
      const SizedBox(height: 12),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        Btn('Close', onTap: () => Navigator.of(context).pop()),
        const SizedBox(width: 8),
        Btn.primary(busy ? 'Saving…' : 'Save API access', key: const ValueKey('saveAccess'), icon: 'Save', onTap: busy || !dirty ? null : () => _save()),
      ]),
    ]);
  }
}
