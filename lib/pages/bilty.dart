// Round 45: the bilty (transport receipt) photo of a challan / sale, kept on the shop's Wasabi cloud storage.
// Add and Edit Challan: take a photo with the camera or pick one from the gallery; on Edit the saved photo is shown
// and can be changed or removed. The photo is sent after the challan itself is saved (POST /challans/:id/bilty).
// The Super Admin sets up each shop's storage; without it the box says so and the challan saves as before.
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/api.dart';
import '../core/js.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

/// what the form picked: a new photo, "remove the saved one", or nothing
class BiltyPick {
  Uint8List? bytes;
  String type = 'image/jpeg';
  bool remove = false;
  bool get changed => bytes != null || remove;

  /// after the challan is saved: send / remove the photo. Returns a note to show ('' = nothing to say).
  Future<String> apply(String challanId) async {
    if (!changed || challanId.isEmpty) return '';
    try {
      if (bytes != null) {
        await Api.api('/challans/$challanId/bilty', method: 'POST', body: {'image': base64Encode(bytes!), 'type': type}, timeout: const Duration(seconds: 90));
        return 'Bilty photo saved';
      }
      await Api.api('/challans/$challanId/bilty', method: 'DELETE');
      return 'Bilty photo removed';
    } catch (e) {
      return 'The challan is saved, but the bilty photo was not: ${e is ApiError ? e.message : e}. Open the challan with Edit to try again.';
    }
  }
}

bool? _ready; // is the shop's photo storage set up? (asked once)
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
Future<String?> biltyUrl(String challanId) async {
  try {
    final r = await Api.rawApi('/challans/$challanId/bilty');
    return r is Map && truthy(r['url']) ? str(r['url']) : null;
  } catch (_) {
    return null;
  }
}

void showBilty(String url, {String title = 'Bilty photo'}) => openModal(
  (ctx) => InteractiveViewer(
    maxScale: 5,
    child: Image.network(url, fit: BoxFit.contain, errorBuilder: (_, __, ___) => Padding(padding: const EdgeInsets.all(24), child: Text('Could not load the photo', style: ts(color: C.mu)))),
  ),
  title: title,
  wide: true,
);

class BiltyBox extends StatefulWidget {
  final BiltyPick pick;
  final String? challanId; // the saved challan (Edit), null on Add
  final bool hasSaved; // the saved challan has a photo
  const BiltyBox({super.key, required this.pick, this.challanId, this.hasSaved = false});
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
      biltyUrl(widget.challanId!).then((u) {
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
      if (b.length > 8 * 1024 * 1024) return notify('The photo is larger than 8 MB');
      setState(() {
        widget.pick
          ..bytes = b
          ..type = type
          ..remove = false;
      });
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
        return GestureDetector(
          onTap: () => showBilty(url!),
          child: Image.network(url!, height: 120, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox(height: 120, width: 120, child: Center(child: Icon(Icons.broken_image_outlined)))),
        );
      }
      if (!p.remove && loadingUrl) return const SizedBox(height: 60, width: 60, child: Center(child: CircularProgressIndicator(strokeWidth: 2)));
      return const SizedBox();
    }

    final has = p.bytes != null || (!p.remove && (url != null || (widget.hasSaved && loadingUrl)));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      if (has)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: ClipRRect(borderRadius: BorderRadius.circular(8), child: thumb()),
        ),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (camOk || _mobile) Btn(has ? 'Retake photo' : 'Camera', icon: 'Camera', sm: true, onTap: ready == null ? null : () => _take(true)),
        Btn(has ? 'Change photo' : 'Gallery', icon: 'Image', sm: true, onTap: ready == null ? null : () => _take(false)),
        if (has)
          Btn.bad('Remove', icon: 'Trash', sm: true, onTap: () => setState(() {
                p.bytes = null;
                p.remove = widget.hasSaved;
              })),
      ]),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(
          p.bytes != null
              ? 'New photo – saved with the challan'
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
