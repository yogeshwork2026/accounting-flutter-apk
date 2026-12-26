// Round 140: Super Admin › Shops › ⋮ › Module access (and the same choice on Add shop).
//   Option 1 – Full Module Access: every module, every Dashboard card, every WhatsApp template.
//   Option 2 – Custom Module Access: tick exactly the modules the shop may use, which Dashboard cards it shows and
//   which WhatsApp templates it may send. The list comes from the server (lib/modules.js), so a module added to the
//   software later shows here by itself (and is on until it is unticked).
// The server enforces it on every request (a module that is off is refused, also by a direct URL / API call); the apps
// (desktop, web, phone) hide its menu items, buttons, filters and cards. A change applies to the shop within seconds.
import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart' show autoCatalogModules;
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'superadmin_storage.dart' show superApi;

/// the module access as the server keeps it: {mode: 'full' | 'custom', off: [...], cards: [...], waTpl: [...]} (OFF lists)
M fullAccess() => {'mode': 'full', 'off': <String>[], 'cards': <String>[], 'waTpl': <String>[]};

/// the two options and, for Custom, the module / card / template ticks
class ModuleAccessEditor extends StatelessWidget {
  final M catalog; // {modules: [{key, label, group, always, note}], cards: [{key, label, mod}], templates: [{key, label, name}]}
  final M value;
  final ValueChanged<M> onChanged;
  final bool enabled;
  const ModuleAccessEditor({super.key, required this.catalog, required this.value, required this.onChanged, this.enabled = true});

  List<String> _l(String k) => asList(value[k]).map(str).toList();
  bool get custom => str(value['mode']) == 'custom';

  void _set(String list, String key, bool on) {
    final l = _l(list);
    on ? l.remove(key) : (l.contains(key) ? null : l.add(key));
    onChanged({...value, list: l});
  }

  void _all(String list, List<String> keys, bool on) => onChanged({...value, list: on ? <String>[] : keys});

  Widget _option(String mode, String title, String sub) => InkWell(
    key: ValueKey('modMode-$mode'),
    mouseCursor: kClick,
    borderRadius: BorderRadius.circular(10),
    onTap: enabled ? () => onChanged({...value, 'mode': mode}) : null,
    child: Container(
      padding: const EdgeInsets.fromLTRB(6, 8, 12, 8),
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: str(value['mode']).ifEmpty('full') == mode ? C.acSoft : C.card,
        border: Border.all(color: str(value['mode']).ifEmpty('full') == mode ? C.acIc : C.bd),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(children: [
        Radio<String>(value: mode, groupValue: str(value['mode']).ifEmpty('full'), onChanged: enabled ? (v) => onChanged({...value, 'mode': v}) : null),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: ts(w: FontWeight.w700)),
            Text(sub, style: ts(size: Z.fsXs, color: C.mu)),
          ]),
        ),
      ]),
    ),
  );

  Widget _head(String t, String list, List<String> keys) {
    final off = _l(list);
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 2),
      child: Row(children: [
        Expanded(child: Text(t, style: ts(size: 14, w: FontWeight.w700))),
        Text('${keys.where((k) => !off.contains(k)).length} of ${keys.length} on', style: ts(size: Z.fsXs, color: C.mu)),
        const SizedBox(width: 10),
        if (enabled) ...[
          LinkBtn('All', key: ValueKey('modAll-$list'), onTap: () => _all(list, keys, true)),
          Text(' · ', style: ts(color: C.mu)),
          LinkBtn('None', key: ValueKey('modNone-$list'), onTap: () => _all(list, keys, false)),
        ],
      ]),
    );
  }

  Widget _tick(String list, String key, String label, {String note = '', bool locked = false}) {
    final on = locked || !_l(list).contains(key);
    return CheckTile(
      key: ValueKey('mod-$list-$key'),
      dense: true,
      contentPadding: EdgeInsets.zero,
      value: on,
      onChanged: !enabled || locked ? null : (v) => _set(list, key, v == true),
      title: Text(label, style: ts(size: 13.5)),
      subtitle: note.isEmpty ? null : Text(note, style: ts(size: Z.fsXs, color: C.mu)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mods0 = maps(catalog['modules']), cards = maps(catalog['cards']), tpls = maps(catalog['templates']);
    // round 167: every page of the app that no listed module covers is listed too, by itself (a new page needs no
    // change here or on the server)
    final mods = [...mods0, ...autoCatalogModules(mods0)];
    final groups = <String, List<M>>{};
    for (final m in mods) {
      groups.putIfAbsent(str(m['group']).ifEmpty('Other'), () => []).add(m);
    }
    final wide = MediaQuery.of(context).size.width > 700;
    Widget cols(List<Widget> items) => wide
        ? Wrap(children: [for (final w in items) SizedBox(width: 300, child: w)])
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: items);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      _option('full', 'Option 1 – Full Module Access', 'The shop can use every module and feature (also modules added later).'),
      _option('custom', 'Option 2 – Custom Module Access', 'Tick exactly which modules, Dashboard cards and WhatsApp templates this shop can use.'),
      if (custom) ...[
        _head('Modules', 'off', [for (final m in mods) if (m['always'] != true) str(m['key'])]),
        Text('A module that is off is hidden in the app (menu, buttons, filters, cards) on desktop, web and phone, and the server refuses it.',
            style: ts(size: Z.fsXs, color: C.mu)),
        for (final g in groups.entries) ...[
          Padding(padding: const EdgeInsets.only(top: 8), child: Text(g.key, style: ts(size: 12.5, w: FontWeight.w700, color: C.tx2))),
          cols([for (final m in g.value) _tick('off', str(m['key']), str(m['label']), note: str(m['note']), locked: m['always'] == true)]),
        ],
        _head('Dashboard cards', 'cards', [for (final c in cards) str(c['key'])]),
        Text('A card of a module that is off is never shown.', style: ts(size: Z.fsXs, color: C.mu)),
        cols([for (final c in cards) _tick('cards', str(c['key']), str(c['label']))]),
        _head('WhatsApp templates', 'waTpl', [for (final t in tpls) str(t['key'])]),
        Text('Only the ticked templates are sent for this shop (and shown in its Settings › WhatsApp Message Settings).', style: ts(size: Z.fsXs, color: C.mu)),
        cols([for (final t in tpls) _tick('waTpl', str(t['key']), str(t['label']), note: str(t['name']))]),
      ],
    ]);
  }
}

/// Super Admin › Shops › ⋮ › Module access
class ShopModulesForm extends StatefulWidget {
  final String shopId, shopName;
  final VoidCallback? changed;
  const ShopModulesForm({super.key, required this.shopId, required this.shopName, this.changed});
  @override
  State<ShopModulesForm> createState() => _ShopModulesFormState();
}

class _ShopModulesFormState extends State<ShopModulesForm> {
  M? catalog, value;
  String err = '';
  bool busy = false, dirty = false;
  String get _p => '/shops/${Uri.encodeComponent(widget.shopId)}/modules';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => err = '');
    try {
      final r = asMap(await superApi(_p));
      if (!mounted) return;
      setState(() {
        catalog = asMap(r['catalog']);
        value = {'mode': str(r['mode']).ifEmpty('full'), 'off': asList(r['off']).map(str).toList(), 'cards': asList(r['cards']).map(str).toList(), 'waTpl': asList(r['waTpl']).map(str).toList()};
        dirty = false;
      });
    } catch (e) {
      if (mounted) setState(() => err = e is ApiError ? e.message : 'Could not load the module access of this shop');
    }
  }

  Future<void> _save() async {
    setState(() => busy = true);
    try {
      final r = asMap(await superApi(_p, method: 'PUT', body: value!));
      if (!mounted) return;
      setState(() {
        value = {'mode': str(r['mode']).ifEmpty('full'), 'off': asList(r['off']).map(str).toList(), 'cards': asList(r['cards']).map(str).toList(), 'waTpl': asList(r['waTpl']).map(str).toList()};
        dirty = false;
      });
      notify('Module access saved for ${widget.shopName}', 'ok');
      widget.changed?.call();
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not save');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (err.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [Text(err, style: ts(color: C.bad)), const SizedBox(height: 10), Btn('Try again', onTap: _load)]),
      );
    }
    final c = catalog, v = value;
    if (c == null || v == null) return const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator()));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      ModuleAccessEditor(
        catalog: c,
        value: v,
        enabled: !busy,
        onChanged: (x) => setState(() {
          value = x;
          dirty = true;
        }),
      ),
      const SizedBox(height: 14),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        Btn('Close', onTap: () => Navigator.of(context).pop()),
        const SizedBox(width: 8),
        Btn.primary(busy ? 'Saving…' : 'Save module access', key: const ValueKey('saveModules'), icon: 'Save', onTap: busy || !dirty ? null : _save),
      ]),
    ]);
  }
}
