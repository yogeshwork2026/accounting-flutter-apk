// Round 144: one photo viewer for Pending Challan, SPH Orders and the AI Assistant.
//
// Before, the photo opened in a see-through pop-up (the page showed through it), a tap anywhere on the photo closed it
// – so a pinch that started as a tap, or a tap to move a zoomed photo, closed the viewer – there was no double tap and
// no zoom buttons, and the AI Assistant showed its small 320-pixel preview when a chat was opened again (blurred when
// zoomed).
//
// Now:
//   • a full black screen; the whole photo is shown first (fit to the screen, nothing cut off), at its own quality
//     (decoded at full size, high quality filtering when zoomed)
//   • pinch or mouse wheel to zoom (up to 10×), drag to move, double tap to zoom in at that point (again: back to the
//     whole photo); + / – / fit buttons (and + − 0 keys on a computer)
//   • several photos of one message: swipe (or ← → / the arrows) from one to the next, "2 / 3" and the photo's own text
//     under it; swiping is off while a photo is zoomed, so dragging moves the photo
//   • closes only with ✕, Back or Esc
//   • a photo still loading shows a spinner (and its small preview, when there is one, until the full photo is there)
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'icons.dart';
import 'theme.dart';

/// one photo of the viewer: its bytes now, or a loader (the full photo from the server / disk), and a small preview
class ViewerPhoto {
  final Uint8List? bytes;
  final Future<Uint8List?> Function()? load;
  final Uint8List? preview;
  final String title;
  final String caption;
  const ViewerPhoto({this.bytes, this.load, this.preview, this.title = '', this.caption = ''});
}

/// one photo, full screen (pinch / double tap / buttons to zoom)
Future<void> showPhotoViewer(BuildContext context, {required Uint8List bytes, String title = '', String caption = ''}) =>
    showPhotoGallery(context, [ViewerPhoto(bytes: bytes, title: title, caption: caption)]);

/// several photos, full screen, starting at [start]
Future<void> showPhotoGallery(BuildContext context, List<ViewerPhoto> photos, {int start = 0}) {
  if (photos.isEmpty) return Future.value();
  return Navigator.of(context, rootNavigator: true).push(
    PageRouteBuilder<void>(
      opaque: true,
      barrierColor: Colors.black,
      transitionDuration: const Duration(milliseconds: 160),
      reverseTransitionDuration: const Duration(milliseconds: 120),
      pageBuilder: (_, __, ___) => PhotoGalleryPage(photos: photos, start: start.clamp(0, photos.length - 1)),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ),
  );
}

class PhotoGalleryPage extends StatefulWidget {
  final List<ViewerPhoto> photos;
  final int start;
  const PhotoGalleryPage({super.key, required this.photos, this.start = 0});
  @override
  State<PhotoGalleryPage> createState() => _PhotoGalleryPageState();
}

class _PhotoGalleryPageState extends State<PhotoGalleryPage> {
  late final PageController _pages = PageController(initialPage: widget.start);
  late int _at = widget.start;
  final Map<int, GlobalKey<ZoomPhotoState>> _keys = {};
  bool _zoomed = false;
  final FocusNode _focus = FocusNode();

  GlobalKey<ZoomPhotoState> _key(int i) => _keys.putIfAbsent(i, () => GlobalKey<ZoomPhotoState>());
  ZoomPhotoState? get _cur => _keys[_at]?.currentState;

  @override
  void dispose() {
    _pages.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _go(int d) {
    final n = _at + d;
    if (n < 0 || n >= widget.photos.length) return;
    _pages.animateToPage(n, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape) {
      Navigator.of(context).maybePop();
    } else if (k == LogicalKeyboardKey.arrowRight) {
      _go(1);
    } else if (k == LogicalKeyboardKey.arrowLeft) {
      _go(-1);
    } else if (k == LogicalKeyboardKey.equal || k == LogicalKeyboardKey.add || k == LogicalKeyboardKey.numpadAdd) {
      _cur?.zoomBy(1.6);
    } else if (k == LogicalKeyboardKey.minus || k == LogicalKeyboardKey.numpadSubtract) {
      _cur?.zoomBy(1 / 1.6);
    } else if (k == LogicalKeyboardKey.digit0 || k == LogicalKeyboardKey.numpad0) {
      _cur?.fit();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Widget _roundBtn(String icon, String tip, VoidCallback? onTap, {Key? key}) => Tooltip(
        message: tip,
        child: Material(
          key: key,
          color: Colors.white.withValues(alpha: .16),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 44, height: 44, child: Center(child: Ic(icon, size: 21, color: onTap == null ? Colors.white38 : Colors.white))),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final n = widget.photos.length;
    final p = widget.photos[_at];
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(children: [
          Positioned.fill(
            child: PageView.builder(
              key: const ValueKey('photoPages'),
              controller: _pages,
              // a zoomed photo is moved by dragging – the pages turn only at the whole-photo size
              physics: _zoomed ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
              itemCount: n,
              onPageChanged: (i) {
                _keys[_at]?.currentState?.fit(animate: false);
                setState(() {
                  _at = i;
                  _zoomed = false;
                });
              },
              itemBuilder: (_, i) => ZoomPhoto(
                key: _key(i),
                photo: widget.photos[i],
                onZoom: (z) {
                  if (i == _at && z != _zoomed) setState(() => _zoomed = z);
                },
              ),
            ),
          ),
          // top bar: name, "2 / 3", close
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            child: Container(
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black54, Colors.transparent])),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 10, 14),
                  child: Row(children: [
                    Expanded(
                      child: Text(
                        [if (n > 1) '${_at + 1} / $n', if (p.title.isNotEmpty) p.title].join('  ·  '),
                        key: const ValueKey('photoTitle'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ts(size: 14, color: Colors.white, w: FontWeight.w600),
                      ),
                    ),
                    _roundBtn('X', 'Close', () => Navigator.of(context).maybePop(), key: const ValueKey('photoClose')),
                  ]),
                ),
              ),
            ),
          ),
          // bottom bar: the photo's own text, zoom buttons, previous / next
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Colors.black54, Colors.transparent])),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (p.caption.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(10)),
                          child: Text('📝 ${p.caption.trim()}', key: const ValueKey('photoCaption'), textAlign: TextAlign.center, style: ts(size: 14, color: Colors.white, w: FontWeight.w600)),
                        ),
                      ),
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      if (n > 1) ...[_roundBtn('ChevronLeft', 'Previous photo', _at > 0 ? () => _go(-1) : null, key: const ValueKey('photoPrev')), const SizedBox(width: 18)],
                      _roundBtn('ZoomOut', 'Zoom out', () => _cur?.zoomBy(1 / 1.6), key: const ValueKey('photoZoomOut')),
                      const SizedBox(width: 10),
                      Tooltip(
                        message: 'Whole photo',
                        child: Material(
                          key: const ValueKey('photoFit'),
                          color: Colors.white.withValues(alpha: .16),
                          borderRadius: BorderRadius.circular(22),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(22),
                            onTap: () => _cur?.fit(),
                            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12), child: Text('Fit', style: ts(size: 14, color: Colors.white, w: FontWeight.w700))),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      _roundBtn('ZoomIn', 'Zoom in', () => _cur?.zoomBy(1.6), key: const ValueKey('photoZoomIn')),
                      if (n > 1) ...[const SizedBox(width: 18), _roundBtn('ChevronRight', 'Next photo', _at < n - 1 ? () => _go(1) : null, key: const ValueKey('photoNext'))],
                    ]),
                  ]),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// one photo with its zoom: whole photo first; pinch / wheel / double tap / buttons
class ZoomPhoto extends StatefulWidget {
  final ViewerPhoto photo;
  final ValueChanged<bool>? onZoom;
  final double maxScale;
  const ZoomPhoto({super.key, required this.photo, this.onZoom, this.maxScale = 10});
  @override
  State<ZoomPhoto> createState() => ZoomPhotoState();
}

class ZoomPhotoState extends State<ZoomPhoto> with SingleTickerProviderStateMixin {
  final TransformationController tc = TransformationController();
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  Animation<Matrix4>? _tween;
  Uint8List? _bytes;
  bool _failed = false;
  Offset? _tapAt;
  Size _box = Size.zero;

  double get scale => tc.value.getMaxScaleOnAxis();

  @override
  void initState() {
    super.initState();
    _bytes = widget.photo.bytes;
    if (_bytes == null && widget.photo.load != null) {
      widget.photo.load!().then((b) {
        if (!mounted) return;
        setState(() {
          _bytes = b;
          _failed = b == null;
        });
      }).catchError((_) {
        if (mounted) setState(() => _failed = true);
      });
    }
    tc.addListener(_changed);
    _anim.addListener(() {
      if (_tween != null) tc.value = _tween!.value;
    });
  }

  bool _wasZoomed = false;
  void _changed() {
    final z = scale > 1.01;
    if (z != _wasZoomed) {
      _wasZoomed = z;
      widget.onZoom?.call(z);
    }
  }

  @override
  void dispose() {
    tc.removeListener(_changed);
    tc.dispose();
    _anim.dispose();
    super.dispose();
  }

  void _animateTo(Matrix4 m, {bool animate = true}) {
    if (!animate) {
      _anim.stop();
      tc.value = m;
      return;
    }
    _tween = Matrix4Tween(begin: tc.value.clone(), end: m).animate(CurvedAnimation(parent: _anim, curve: Curves.easeOut));
    _anim.forward(from: 0);
  }

  /// the whole photo again
  void fit({bool animate = true}) => _animateTo(Matrix4.identity(), animate: animate);

  /// zoom by [f] around [focal] (default: the middle of the screen), kept between 1× and maxScale
  void zoomBy(double f, {Offset? focal}) {
    final s0 = scale;
    final s1 = (s0 * f).clamp(1.0, widget.maxScale);
    if ((s1 - s0).abs() < 0.001) return;
    if (s1 <= 1.0001) return fit();
    final c = focal ?? Offset(_box.width / 2, _box.height / 2);
    // the point of the photo under [c] stays under [c]
    final scene = tc.toScene(c);
    final m = Matrix4.identity()
      ..translateByDouble(c.dx - scene.dx * s1, c.dy - scene.dy * s1, 0, 1)
      ..scaleByDouble(s1, s1, 1, 1);
    _animateTo(_clamp(m, s1));
  }

  /// keep the photo on the screen (no empty space beyond its edges when zoomed)
  Matrix4 _clamp(Matrix4 m, double s) {
    if (_box.isEmpty) return m;
    var tx = m.storage[12], ty = m.storage[13];
    final w = _box.width * s, h = _box.height * s;
    tx = tx.clamp(_box.width - w, 0.0);
    ty = ty.clamp(_box.height - h, 0.0);
    return Matrix4.identity()
      ..translateByDouble(tx, ty, 0, 1)
      ..scaleByDouble(s, s, 1, 1);
  }

  void _doubleTap() {
    if (scale > 1.05) return fit();
    zoomBy(2.5, focal: _tapAt);
  }

  @override
  Widget build(BuildContext context) {
    final b = _bytes;
    final pv = widget.photo.preview;
    Widget img;
    if (b != null) {
      img = Image.memory(
        b,
        key: const ValueKey('photoFull'),
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => _msg('This photo could not be shown'),
      );
    } else if (pv != null) {
      img = Stack(fit: StackFit.expand, children: [
        Image.memory(pv, fit: BoxFit.contain, filterQuality: FilterQuality.medium, gaplessPlayback: true),
        if (!_failed) const Center(child: SizedBox(width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))),
      ]);
    } else if (_failed) {
      img = _msg('This photo could not be loaded');
    } else {
      img = const Center(child: SizedBox(width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white)));
    }
    return LayoutBuilder(builder: (_, cs) {
      _box = Size(cs.maxWidth, cs.maxHeight);
      return GestureDetector(
        onDoubleTapDown: (d) => _tapAt = d.localPosition,
        onDoubleTap: _doubleTap,
        child: InteractiveViewer(
          key: const ValueKey('photoZoom'),
          transformationController: tc,
          minScale: 1,
          maxScale: widget.maxScale,
          clipBehavior: Clip.none,
          child: SizedBox(width: cs.maxWidth, height: cs.maxHeight, child: img),
        ),
      );
    });
  }

  Widget _msg(String t) => Center(child: Text(t, style: ts(size: 14, color: Colors.white70)));
}
