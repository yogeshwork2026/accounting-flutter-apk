// Round 45: the bilty (transport receipt) photo of a challan / sale, kept on the shop's Wasabi cloud storage.
// Add and Edit Challan: take a photo with the camera or pick one from the gallery; on Edit the saved photo is shown
// and can be changed or removed. The photo is sent after the challan itself is saved (POST /challans/:id/bilty).
// The Super Admin sets up each shop's storage; without it the box says so and the challan saves as before.
// Round 56: View Challan has Add Bilty (no photo yet) or View Bilty / Edit Bilty (Admin and Manager with challan rights);
// Round 58: a Manager may only Add a bilty while the challan has none; Edit / Remove (also next to Share) are the Admin's.
// a photo from the camera or the gallery opens a Crop step first; the Bilty view has Share (WhatsApp from the share sheet).
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:crop_your_image/crop_your_image.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart' as sp;

import '../app/ctl.dart';
import '../core/logic.dart' show can, quotesOf;
import 'common.dart' show saveExportFile, gmailShareOn, gmailShareFile;

import '../core/api.dart';
import '../core/js.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

/// what the form picked: a new photo, "remove the saved one", or nothing
class BiltyPick {
  /// round 154: '/challans' (a challan or sale) or '/quotations' (a quotation's bilty)
  final String base;
  BiltyPick({this.base = '/challans'});
  String get word => base == '/quotations' ? 'quotation' : base == '/purchases' ? 'purchase' : 'challan'; // round 159: + purchase
  Uint8List? bytes;
  String type = 'image/jpeg';
  bool remove = false;
  bool get changed => bytes != null || remove;

  /// after the challan is saved: send / remove the photo. Returns a note to show ('' = nothing to say).
  Future<String> apply(String challanId) async {
    if (!changed || challanId.isEmpty) return '';
    try {
      if (bytes != null) {
        await Api.api('$base/$challanId/bilty', method: 'POST', body: {'image': base64Encode(bytes!), 'type': type}, timeout: const Duration(seconds: 90));
        return 'Bilty photo saved';
      }
      await Api.api('$base/$challanId/bilty', method: 'DELETE');
      return 'Bilty photo removed';
    } catch (e) {
      // round 154: a Manager's new quotation may wait for the Admin's approval – it is not on the server yet
      if (base == '/purchases' && e is ApiError && e.status == 404) return 'The purchase is saved, but the bilty photo was not: the purchase is waiting for the Admin\'s approval. Add the photo with Edit once it is approved.'; // round 159
      if (base == '/quotations' && e is ApiError && e.status == 404) return 'The quotation is saved, but the bilty photo was not: the quotation is waiting for the Admin\'s approval. Add the photo with Edit once it is approved.';
      return 'The $word is saved, but the bilty photo was not: ${e is ApiError ? e.message : e}. Open the $word with Edit to try again.';
    }
  }
}

bool? _ready; // is the shop's photo storage set up? (asked once)
void devBiltyReady() => _ready = true; // development only: screenshots without the shop's storage
Future<bool> biltyStorageReady() async {
  if (_ready != null) return _ready!;
  try {
    final r = await Api.api('/challans/storage/status');
    _ready = r is Map && r['ready'] == true;
  } catch (_) {
    return false;
  }
  return _ready!;
}

/// a link to see a challan's saved bilty photo (works for about 15 minutes)
Future<String?> biltyUrl(String challanId, {String base = '/challans'}) async {
  try {
    final r = await Api.rawApi('$base/$challanId/bilty');
    return r is Map && truthy(r['url']) ? str(r['url']) : null;
  } catch (_) {
    return null;
  }
}

/// round 56: may this user add / change a challan's (or sale's) bilty? Admin, or a Manager with Add or Edit of it.
/// round 58: a Manager may only ADD one, while the challan has no bilty yet; Edit / Remove are the Admin's.
bool canBilty(M? c) {
  final me = ctl.me;
  if (me == null) return false;
  if (isAdminRole(me)) return true;
  final mod = c != null && c['_purchase'] == true ? 'purchase' : isQuoteDoc(c) ? 'quote' : c != null && (truthy(c['direct']) || str(c['no']).toUpperCase().startsWith('SALE-')) ? 'sales' : 'challan';
  return (can(me, mod, 'a') || can(me, mod, 'e')) && !truthy(c?['bilty']);
}

/// round 58: may this user change or remove a saved bilty? Admin only
bool canEditBilty() => ctl.me != null && isAdminRole(ctl.me!);

bool isAdminRole(M u) => u['role'] == 'admin';

/// the Bilty view: the photo (zoom with fingers / wheel), Share (the phone's share sheet – WhatsApp) and, for [c] when
/// the user may change it, Edit Bilty
void showBilty(String url, {String title = 'Bilty photo', M? c, VoidCallback? changed}) => openModal(
  (ctx) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
    Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.end, children: [
      Btn.primary('Share', icon: 'Share2', tip: 'Share the bilty photo (WhatsApp)', onTap: () => shareBilty(url, title)),
      if (c != null && canEditBilty()) // round 58: not for a Manager
        Btn('Edit Bilty', icon: 'Pencil', onTap: () {
          Navigator.of(ctx).pop();
          openBiltyEditor(c, changed: changed);
        }),
    ]),
    const SizedBox(height: 10),
    InteractiveViewer(
      maxScale: 5,
      child: Image.network(url, fit: BoxFit.contain, errorBuilder: (_, __, ___) => Padding(padding: const EdgeInsets.all(24), child: Text('Could not load the photo', style: ts(color: C.mu)))),
    ),
  ]),
  title: title,
  wide: true,
);

/// round 154: is [c] a quotation (its bilty is under /quotations)?
bool isQuoteDoc(M? c) {
  if (c == null) return false;
  if (str(c['no']).toUpperCase().startsWith('QT-')) return true;
  final d = store.db;
  return d != null && quotesOf(d).any((q) => str(q['id']) == str(c['id']));
}

String biltyBase(M? c) => c != null && c['_purchase'] == true ? '/purchases' : isQuoteDoc(c) ? '/quotations' : '/challans'; // round 159: + purchase

/// round 56: open the saved bilty of challan [c] (View Bilty); round 154: or of a quotation
Future<void> viewBilty(M c, {VoidCallback? changed}) async {
  final u = await biltyUrl(str(c['id']), base: biltyBase(c));
  if (u == null) return notify('Could not load the bilty photo. Check the internet connection and try again.');
  showBilty(u, title: 'Bilty · ${c['no']}', c: c, changed: changed);
}

/// round 56: share the bilty photo itself – on the phone the share sheet (WhatsApp, …); on a computer, where files
/// cannot be shared, the photo is saved to Downloads to send from there
Future<void> shareBilty(String url, String title) async {
  try {
    final r = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 60));
    if (r.statusCode != 200 || r.bodyBytes.isEmpty) return notify('Could not load the bilty photo to share');
    final ct = r.headers['content-type'] ?? 'image/jpeg';
    final ext = ct.contains('png') ? 'png' : ct.contains('webp') ? 'webp' : 'jpg';
    final name = '${title.replaceAll(RegExp(r'[^A-Za-z0-9-]+'), '_')}.$ext';
    // round 65 / 148 (Windows / Linux app): Share opens WhatsApp with the photo ready to attach
    if (gmailShareOn) return await gmailShareFile(name, r.bodyBytes, subject: title);
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS || Platform.isMacOS || Platform.isWindows)) {
      await sp.SharePlus.instance.share(sp.ShareParams(files: [sp.XFile.fromData(r.bodyBytes, mimeType: ct, name: name)], fileNameOverrides: [name])); // round 73: the photo only, no text under it
      return;
    }
    await saveExportFile(name, r.bodyBytes, 'Bilty photo');
  } catch (e) {
    notify('Could not share the bilty photo: $e');
  }
}

/// round 56: Add Bilty / Edit Bilty of a saved challan on its own (from View Challan or the Bilty view)
Future<void> openBiltyEditor(M c, {VoidCallback? changed}) {
  final pick = BiltyPick(base: biltyBase(c)); // round 154: a quotation's bilty too
  final has = truthy(c['bilty']);
  return openModal(
    (ctx) => StatefulBuilder(builder: (ctx, ss) {
      var busy = false;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        BiltyBox(pick: pick, challanId: str(c['id']), hasSaved: has, onChange: () => ss(() {})),
        const SizedBox(height: 14),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          Btn('Cancel', onTap: () => Navigator.of(ctx).pop()),
          const SizedBox(width: 8),
          Btn.primary(has ? 'Save bilty' : 'Add bilty', icon: 'Save', onTap: !pick.changed || busy
              ? null
              : () async {
                  ss(() => busy = true);
                  final note = await pick.apply(str(c['id']));
                  if (note == 'Bilty photo saved' || note == 'Bilty photo removed') {
                    store.upSlice((d) {
                      if (pick.base == '/purchases') {
                        // round 159: a purchase is one row per product line in the book
                        for (final x in maps(d['purchases'])) {
                          if (str(x['inv']) == str(c['id'])) x['bilty'] = note == 'Bilty photo saved' ? true : null;
                        }
                      } else {
                      for (final x in maps(d[pick.base == '/quotations' ? 'quotes' : 'challans'])) {
                        if (x['id'] == c['id']) x['bilty'] = note == 'Bilty photo saved' ? (truthy(x['bilty']) ? x['bilty'] : true) : null;
                      }
                      }
                    });
                    // round 58: the open View Challan knows at once (a Manager then sees View Bilty only, no Edit)
                    c['bilty'] = note == 'Bilty photo saved' ? (truthy(c['bilty']) ? c['bilty'] : true) : null;
                    notify(note, 'ok');
                    if (ctx.mounted) Navigator.of(ctx).pop();
                    changed?.call();
                  } else {
                    ss(() => busy = false);
                    notify(note.replaceFirst('The ${pick.word} is saved, but the bilty photo was not', 'The bilty photo was not saved'));
                  }
                }),
        ]),
      ]);
    }),
    title: '${has ? 'Edit' : 'Add'} Bilty · ${c['no']}',
    maxWidth: 560,
  );
}

/// round 56: Crop the bilty photo (camera or gallery) before it is used. Answers the cropped photo, the photo as it is
/// ("Use full photo"), or null when cancelled.
Future<Uint8List?> cropBilty(Uint8List bytes) => cropPhoto(bytes, title: 'Crop bilty photo', hint: 'Drag the corners to keep only the bilty, then tap Crop.');

/// round 132: the same crop for a camera photo of the AI Assistant, Pending Challan and SPH Orders – the photo as
/// cropped, the full photo ("Use full photo"), or null when cancelled (nothing is sent)
Future<Uint8List?> cropPhoto(Uint8List bytes, {String title = 'Crop photo', String hint = 'Drag the corners to keep only the part to read, then tap Crop.'}) {
  final c = CropController();
  return openModal<Uint8List>(
    (ctx) {
      var busy = false;
      return StatefulBuilder(builder: (ctx, ss) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text(hint, style: ts(size: 12.5, color: C.mu)),
            const SizedBox(height: 8),
            SizedBox(
              height: math.min(520, MediaQuery.of(ctx).size.height * 0.6),
              child: Crop(
                image: bytes,
                controller: c,
                baseColor: C.hd,
                maskColor: Colors.black.withValues(alpha: 0.45),
                progressIndicator: const Center(child: CircularProgressIndicator()),
                onCropped: (r) {
                  if (r is CropSuccess) {
                    Navigator.of(ctx).pop(r.croppedImage);
                  } else {
                    ss(() => busy = false);
                    notify('Could not crop this photo. Use the full photo instead.');
                  }
                },
              ),
            ),
            const SizedBox(height: 12),
            Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: [
              Btn('Cancel', onTap: () => Navigator.of(ctx).pop()),
              Btn('Use full photo', icon: 'Image', onTap: () => Navigator.of(ctx).pop(bytes)),
              Btn.primary(busy ? 'Cropping…' : 'Crop', icon: 'Crop', onTap: busy
                  ? null
                  : () {
                      ss(() => busy = true);
                      c.crop();
                    }),
            ]),
          ]));
    },
    title: title,
    maxWidth: 640,
  );
}

class BiltyBox extends StatefulWidget {
  final BiltyPick pick;
  final String? challanId; // the saved challan (Edit), null on Add
  final bool hasSaved; // the saved challan has a photo
  final VoidCallback? onChange; // round 56: the pick changed (the Add / Edit Bilty box turns its Save on)
  final bool? locked; // round 58: a saved photo that may only be viewed (a Manager); null = worked out from the user
  const BiltyBox({super.key, required this.pick, this.challanId, this.hasSaved = false, this.onChange, this.locked});
  @override
  State<BiltyBox> createState() => _BiltyBoxState();
}

class _BiltyBoxState extends State<BiltyBox> {
  bool? ready;
  String? url;
  bool loadingUrl = false;

  bool get _mobile => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  void initState() {
    super.initState();
    biltyStorageReady().then((v) {
      if (mounted) setState(() => ready = v);
    });
    if (widget.hasSaved && widget.challanId != null) {
      loadingUrl = true;
      biltyUrl(widget.challanId!, base: widget.pick.base).then((u) {
        if (mounted) {
          setState(() {
            url = u;
            loadingUrl = false;
          });
        }
      });
    }
  }

  Future<void> _take(bool camera) async {
    try {
      Uint8List? b;
      String type = 'image/jpeg';
      if (camera || _mobile) {
        final x = await ImagePicker().pickImage(source: camera ? ImageSource.camera : ImageSource.gallery, maxWidth: 2000, imageQuality: 80);
        if (x == null) return;
        b = await x.readAsBytes();
        final n = x.name.toLowerCase();
        type = n.endsWith('.png') ? 'image/png' : n.endsWith('.webp') ? 'image/webp' : 'image/jpeg';
      } else {
        final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png', 'webp'], dialogTitle: 'Pick the bilty photo');
        final f = r.firstOrNull;
        if (f == null) return;
        b = await f.readAsBytes();
        final n = f.name.toLowerCase();
        type = n.endsWith('.png') ? 'image/png' : n.endsWith('.webp') ? 'image/webp' : 'image/jpeg';
      }
      if (b.isEmpty) return notify('The photo is empty');
      // round 56: crop the photo (camera or gallery) before it is used
      final cropped = await cropBilty(b);
      if (cropped == null) return;
      if (!identical(cropped, b)) {
        final png = cropped.length > 3 && cropped[0] == 0x89 && cropped[1] == 0x50;
        if (png) type = 'image/png';
      }
      b = cropped;
      if (b.length > 8 * 1024 * 1024) return notify('The photo is larger than 8 MB');
      setState(() {
        widget.pick
          ..bytes = b
          ..type = type
          ..remove = false;
      });
      widget.onChange?.call();
    } catch (e) {
      notify(camera ? 'Could not open the camera: $e' : 'Could not read the photo');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.pick;
    final camOk = () {
      try {
        return ImagePicker().supportsImageSource(ImageSource.camera);
      } catch (_) {
        return false;
      }
    }();
    if (ready == false) {
      return Text('Bilty photos are not set up for this shop yet. The Super Admin turns on the photo storage (Wasabi) for the shop.', style: ts(size: 12.5, color: C.mu));
    }
    Widget thumb() {
      if (p.bytes != null) return Image.memory(p.bytes!, height: 120, fit: BoxFit.cover);
      if (!p.remove && url != null) {
        return MouseRegion(
          cursor: SystemMouseCursors.click, // round 106
          child: GestureDetector(
            onTap: () => showBilty(url!),
            child: Image.network(url!, height: 120, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox(height: 120, width: 120, child: Center(child: Icon(Icons.broken_image_outlined)))),
          ),
        );
      }
      if (!p.remove && loadingUrl) return const SizedBox(height: 60, width: 60, child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
      return const SizedBox();
    }

    final has = p.bytes != null || (!p.remove && (url != null || (widget.hasSaved && loadingUrl)));
    // round 58: a Manager sees a saved bilty but cannot change or remove it
    final lock = widget.hasSaved && (widget.locked ?? !canEditBilty());
    if (lock) {
      return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        if (has) Padding(padding: const EdgeInsets.only(bottom: 8), child: ClipRRect(borderRadius: BorderRadius.circular(8), child: thumb())),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (url != null) Btn('View Bilty', icon: 'Eye', sm: true, onTap: () => showBilty(url!)),
          Text('Bilty added. Only the Admin can change it.', style: ts(size: 12, color: C.mu)),
        ]),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      if (has)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: ClipRRect(borderRadius: BorderRadius.circular(8), child: thumb()),
        ),
      // round 56: Add Bilty (no photo yet) or View / Edit Bilty – each with Camera or Gallery, then Crop
      Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text(has ? 'Edit Bilty:' : 'Add Bilty:', style: ts(size: 12.5, w: FontWeight.w600)),
        if (camOk || _mobile) Btn('Camera', icon: 'Camera', sm: true, onTap: ready == null ? null : () => _take(true)),
        Btn('Gallery', icon: 'Image', sm: true, onTap: ready == null ? null : () => _take(false)),
        if (p.bytes != null)
          Btn('Crop', icon: 'Crop', sm: true, onTap: () async {
            final c = await cropBilty(p.bytes!);
            if (c == null || identical(c, p.bytes)) return;
            setState(() => p.bytes = c);
            widget.onChange?.call();
          }),
        if (!p.remove && p.bytes == null && url != null) Btn('View Bilty', icon: 'Eye', sm: true, onTap: () => showBilty(url!)),
        if (has)
          Btn.bad('Remove', icon: 'Trash', sm: true, onTap: () {
            setState(() {
              p.bytes = null;
              p.remove = widget.hasSaved;
            });
            widget.onChange?.call();
          }),
      ]),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
          p.bytes != null
              ? 'New photo – saved with the ${p.word}'
              : p.remove
              ? 'The saved photo is removed when you save'
              : has
              ? 'Tap the photo to see it full size'
              : 'Optional · a photo of the transport bilty',
          style: ts(size: 12, color: C.mu),
        ),
      ),
    ]);
  }
}
