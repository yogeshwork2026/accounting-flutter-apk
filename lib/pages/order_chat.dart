// Round 81: Pending Orders / SPH Orders – WhatsApp-style group chats of all Admins and Managers (Dashboard cards).
//
// • Text, photos and documents (PDF, Word, Excel …), each with the sender's name and the date-time; date-wise groups.
// • Live: new messages, Dispatch started / released and dispatched messages appear for everyone at once (core/live.dart).
// • Dispatch on every message: the member who presses it holds the message – everyone else sees "<name> is
//   dispatching" with the button off. The AI Assistant opens in a sheet with the message (text / photo / PDF), using
//   the assistant's own challan flow: it asks only what is missing, the challan is saved Pending, and the message
//   leaves the chat. Closing the sheet (or the app) without saving frees the message again.
// • SPH Orders: the challan is always for the fixed SPH party – the AI does not ask for the party there.
// • A notification (bell / push) opens the group at that message and highlights it.
import 'dart:async';
import 'dart:math' as math;
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../app/ctl.dart';
import 'assistant.dart' show PickList;
import '../core/api.dart';
import '../core/js.dart';
import '../core/live.dart';
import '../core/voice.dart';
import '../ui/dictation.dart';
import '../core/logic.dart' show istOf, istTime, istNow, ymd, fmtD, canOrder;
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'assistant.dart' show AiChat, showImagePreview, cropForAi;
import '../ui/photo_viewer.dart';
import 'common.dart';
import 'challan_review.dart'; // round 100
import 'receipt_review.dart'; // round 183
import 'print.dart' show printNewChallan; // round 133: Create + Print

const ORDER_GROUPS = {'Pending Orders': 'pending', 'SPH Orders': 'sph', 'Receipt Chat': 'receipt'}; // round 183: + Receipt
const ORDER_TITLES = {'pending': 'Pending Orders', 'sph': 'SPH Orders', 'receipt': 'Receipt'};
String orderTitle(String g) => ORDER_TITLES[g] ?? 'Pending Orders';
bool isReceiptGrp(String g) => g == 'receipt';
/// round 184: the four entries of the Receipt chat
String entryName(String module) => const {'Payment': 'Payment', 'TransferMoney': 'Bank Transfer', 'GeneralEntry': 'General Entry', 'Expense': 'Expense', 'Income': 'Income'}[module] ?? 'Receipt';

/// the photo / document of a message (downloaded once per app run)
class OrderFiles {
  static final Map<String, Uint8List> _cache = {};
  static final Map<String, Future<Uint8List>> _wait = {};
  static Future<Uint8List> bytes(String id) {
    final c = _cache[id];
    if (c != null) return Future.value(c);
    return _wait[id] ??= () async {
      try {
        final r = await http.get(Uri.parse('${Api.base}/order-chat/files/$id'), headers: {if (Api.getToken() != null) 'Authorization': 'Bearer ${Api.getToken()}'}).timeout(const Duration(seconds: 60));
        if (r.statusCode != 200) throw ApiError('The file could not be loaded (${r.statusCode})', status: r.statusCode);
        _cache[id] = r.bodyBytes;
        return r.bodyBytes;
      } finally {
        _wait.remove(id);
      }
    }();
  }
}

/// what goes to the AI Assistant for one message (the SPH party is fixed on the server too)
String dispatchPrompt(M m, String grp, {String party = ''}) {
  final t = str(m['text']).trim();
  final k = str(m['kind']);
  if (grp == 'receipt') return 'Receipt banao: ${t.isNotEmpty ? t : str(asMap(m['file'])['name'])}'; // round 183 (the server builds the same)
  final who = grp == 'sph' && party.isNotEmpty ? ' ($party ke liye)' : '';
  if (k == 'image' || (k == 'doc' && _readable(m))) return 'Is document se challan banao$who${t.isNotEmpty ? '\n$t' : ''}';
  return 'Challan banao$who: ${t.isNotEmpty ? t : str(asMap(m['file'])['name'])}';
}

bool _readable(M m) {
  final mime = str(asMap(m['file'])['mime']).toLowerCase();
  return mime.startsWith('image/') || mime == 'application/pdf';
}

class OrderChatPage extends StatefulWidget {
  final PageArgs a;
  final String grp; // pending | sph
  const OrderChatPage(this.a, {super.key, required this.grp});
  @override
  State<OrderChatPage> createState() => _OrderChatPageState();
}

class _OrderChatPageState extends State<OrderChatPage> {
  List<M> rows = [];
  bool loading = true, more = false, olderBusy = false, sending = false;
  String err = '', party = '';
  String? hi; // the message being highlighted (opened from a notification)
  final keys = <String, GlobalKey>{};
  final input = TextEditingController();
  final focus = FocusNode();
  final scroll = ScrollController();
  StreamSubscription<LiveEvent>? sub;
  Timer? _readT;
  List<M> staged = []; // {name, mime, bytes} – round 96: up to 10 photos together (one message), or one document
  // round 170: "Convert to Text" – how many photos the AI is reading now (0 = none), and which reading is current
  // (Cancel starts a new one, so a late answer is dropped)
  int reading = 0, _readGen = 0;
  bool _atBottom = true, _newBelow = false;
  // round 138 (desktop app): the order the arrow keys are on, and the focus of the message list
  String? sel;
  final listFocus = FocusNode(debugLabel: 'entry list'); // round 149: the page's list – the keyboard starts here
  bool listOn = false;

  String get grp => widget.grp;
  String get title => orderTitle(grp);
  bool get rcp => isReceiptGrp(grp);
  String get myId => str(ctl.me?['id']);

  @override
  void initState() {
    super.initState();
    party = str(asMap(asMap(ctl.orderInfo['groups'])[grp])['party']);
    // round 84: open at once with the messages loaded before (refreshed quietly below)
    final c = OrderChatCache.of(grp);
    if (c != null && str(widget.a.nav?['msg']).isEmpty) {
      rows = maps(c['rows']);
      more = c['more'] == true;
      party = str(c['party']).ifEmpty(party);
      loading = false;
    }
    sub = Live.events.listen(_onLive);
    scroll.addListener(() {
      final b = !scroll.hasClients || scroll.offset < 80;
      if (b != _atBottom) setState(() {
        _atBottom = b;
        if (b) _newBelow = false;
      });
    });
    // round 106: Enter makes a new line (desktop and phone); only the Send button sends
    _load(around: str(widget.a.nav?['msg']).ifEmpty(''));
  }

  @override
  void dispose() {
    for (final c in conv.values) {
      c.dispose();
    }
    sub?.cancel();
    _readT?.cancel();
    dict.dispose();
    input.dispose();
    focus.dispose();
    listFocus.dispose();
    scroll.dispose();
    super.dispose();
  }

  /// round 149 (desktop app): the page opens with the keyboard on its order list (the newest order picked), never on
  /// the menu or the top bar – ↑ / ↓ move, Enter opens. Not while something on the page already has it.
  bool _keysDone = false;
  void _keysOnList() {
    if (!desktopApp || _keysDone || rows.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _keysDone) return;
      final p = FocusManager.instance.primaryFocus;
      final c = p?.context;
      final inPage = c != null && c.mounted && p is! FocusScopeNode && c.findAncestorStateOfType<_OrderChatPageState>() == this;
      if (inPage) return;
      _keysDone = true;
      if (ModalRoute.of(context)?.isCurrent == false) return;
      sel ??= str(rows.last['id']);
      listFocus.requestFocus();
      setState(() {});
    });
  }

  Future<void> _load({String around = ''}) async {
    // round 84: no loading screen – what the chat had stays on screen while it refreshes quietly
    setState(() {
      loading = rows.isEmpty;
      err = '';
    });
    try {
      final d = asMap(await Api.api('/order-chat/$grp/messages', params: {if (around.isNotEmpty) 'around': around, 'limit': 80}));
      rows = maps(d['rows']);
      more = d['more'] == true;
      party = str(asMap(d['group'])['party']).ifEmpty(party);
      loading = false;
      if (around.isEmpty) OrderChatCache.put(grp, rows, more, party);
      if (around.isNotEmpty) {
        if (rows.any((r) => r['id'] == around)) {
          hi = around;
          WidgetsBinding.instance.addPostFrameCallback((_) => _showMsg(around));
          Future.delayed(const Duration(seconds: 4), () {
            if (mounted && hi == around) setState(() => hi = null);
          });
        } else {
          notify('This message is no longer in the chat (it was dispatched or deleted)', 'info');
        }
      }
      if (mounted) setState(() {});
      _markRead();
      _keysOnList();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        loading = false;
        if (rows.isEmpty) err = e is ApiError ? e.message : 'Could not load the chat: $e';
      });
    }
  }

  Future<void> _older() async {
    if (olderBusy || rows.isEmpty) return;
    setState(() => olderBusy = true);
    try {
      final d = asMap(await Api.api('/order-chat/$grp/messages', params: {'before': rows.first['id'], 'limit': 60}));
      final got = maps(d['rows']).where((r) => !rows.any((x) => x['id'] == r['id'])).toList();
      rows = [...got, ...rows];
      more = d['more'] == true;
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not load older messages');
    }
    if (mounted) setState(() => olderBusy = false);
  }

  void _showMsg(String id) {
    final c = keys[id]?.currentContext;
    if (c != null) Scrollable.ensureVisible(c, alignment: .4, duration: const Duration(milliseconds: 250));
  }

  void _markRead() {
    _readT?.cancel();
    _readT = Timer(const Duration(milliseconds: 600), () async {
      try {
        await Api.api('/order-chat/$grp/read', method: 'POST', body: {});
        ctl.fetchAlerts();
        ctl.loadOrderInfo();
      } catch (_) {}
    });
  }

  void _onLive(LiveEvent e) {
    if (!mounted) return;
    final d = e.data;
    if (e.type == 'hello' && !loading) {
      _load(); // reconnected: anything missed
      return;
    }
    if (e.type != 'chat' || str(d['grp']) != grp) return;
    final t = str(d['type']);
    if (t == 'new') {
      final m = asMap(d['msg']);
      if (rows.any((r) => r['id'] == m['id'])) return;
      // my own message that is still shown as "Sending…" → replaced by the real one
      final tmp = str(m['userId']) == myId ? rows.where((r) => r['sending'] == true && str(r['text']) == str(m['text'])).firstOrNull : null;
      setState(() {
        rows = [...rows.where((r) => tmp == null || r['id'] != tmp['id']), m];
        if (!_atBottom && str(m['userId']) != myId) _newBelow = true;
      });
      if (_atBottom || str(m['userId']) == myId) WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd());
      _markRead();
    } else if (t == 'state' || (t == 'unlock' && d['msg'] is Map)) {
      _put(asMap(d['msg'])); // round 84: Working… / Pending / challan number, the same for everybody
      _watchDone(asMap(d['msg']));
    } else if (t == 'lock' || t == 'unlock') {
      final id = str(d['id']);
      setState(() {
        rows = [
          for (final r in rows)
            if (r['id'] == id) {...r, 'lock': t == 'lock' ? d['lock'] : null} else r,
        ];
      });
    } else if (t == 'gone') {
      final id = str(d['id']);
      final had = rows.any((r) => r['id'] == id);
      if (_mine.remove(id) && str(d['reason']) == 'dispatched') Toasts.push(rcp ? 'Entry ${str(d['challanNo'])} saved' : 'Challan ${str(d['challanNo'])} created (Pending approval)', 'ok');
      setState(() => rows = rows.where((r) => r['id'] != id).toList());
      if (had && str(d['reason']) == 'dispatched' && str(d['by']) != str(ctl.me?['name'])) {
        notify(rcp ? '${str(d['by']).ifEmpty('A member')} made entry ${str(d['challanNo'])}' : '${str(d['by']).ifEmpty('A member')} dispatched an order → challan ${str(d['challanNo'])} (Pending)', 'info');
      }
    }
  }

  /// round 138: move the keyboard to another order (by [d]: -1 older, +1 newer) and bring it into view
  void _selMove(int d) {
    final ids = [for (final r in rows) str(r['id'])];
    if (ids.isEmpty) return;
    var at = sel == null ? -1 : ids.indexOf(sel!);
    if (at < 0) {
      at = ids.length - 1; // the newest first
    } else {
      at = (at + d).clamp(0, ids.length - 1);
    }
    setState(() => sel = ids[at]);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = keys[ids[at]]?.currentContext;
      if (c == null || !c.mounted) return;
      Scrollable.ensureVisible(c, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd, duration: const Duration(milliseconds: 120));
      Scrollable.ensureVisible(c, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart, duration: const Duration(milliseconds: 120));
    });
    // the older messages load when the first one is reached
    if (at == 0 && more && !olderBusy) _older();
  }

  /// round 138 (desktop app): keys on the order list
  ///   ↑ / ↓ the order above / below · Enter opens it (as a click) · Ctrl + Enter presses its Dispatch
  ///   Home / End the oldest loaded / the newest · ← / → Pending Orders ⇄ SPH Orders
  ///   typing a letter goes to the message box
  KeyEventResult _listKey(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance, k = e.logicalKey;
    final ctrl = hw.isControlPressed || hw.isMetaPressed;
    if (hw.isAltPressed) return KeyEventResult.ignored;
    M? cur() => sel == null ? null : rows.where((r) => str(r['id']) == sel).firstOrNull;
    if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      if (e is KeyRepeatEvent) return KeyEventResult.handled;
      final m = cur();
      if (m == null) {
        _selMove(0);
        return KeyEventResult.handled;
      }
      if (ctrl) {
        final st = dState(m);
        if (m['lock'] == null && st != 'working' && st != 'done' && m['sending'] != true) _dispatch(m);
      } else {
        _thread(m);
      }
      return KeyEventResult.handled;
    }
    if (ctrl || hw.isShiftPressed) return KeyEventResult.ignored;
    if (k == LogicalKeyboardKey.arrowUp) {
      _selMove(-1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown) {
      _selMove(1);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.home || k == LogicalKeyboardKey.end) {
      _selMove(k == LogicalKeyboardKey.home ? -(1 << 20) : (1 << 20));
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowLeft || k == LogicalKeyboardKey.arrowRight) {
      final to = k == LogicalKeyboardKey.arrowLeft ? 'Pending Orders' : 'SPH Orders';
      if (to != title && canOrder(ctl.me, ORDER_GROUPS[to]!) && ctl.allowed().contains(to)) ctl.go(to, {'back': 'Dashboard'});
      return KeyEventResult.handled;
    }
    final ch = e.character;
    if (ch != null && ch.isNotEmpty && ch.codeUnitAt(0) >= 32 && k != LogicalKeyboardKey.space && k != LogicalKeyboardKey.backspace) {
      focus.requestFocus();
      final t = input.text + ch;
      input.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _toEnd() {
    if (!scroll.hasClients) return;
    _newBelow = false;
    scroll.animateTo(0, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
  }

  // ── sending ──
  // round 110: the mic of the input bar only types – the words go into the box as they are heard; a pause never sends,
  // speaking again after a pause adds to the same box. Only the Send button sends (round 84 sent at once).
  late final dict = Dictation(input, convert: voiceSentence)..addListener(_dictChanged);
  bool get listening => dict.active;
  void _dictChanged() {
    if (mounted) setState(() {});
  }

  // round 85: the message shows at once (no spinner on the Send button); the server call runs in the background
  Future<void> _send() async {
    await dict.stop(); // round 110: Send ends the listening
    final t = input.text.trim();
    final all = List<M>.from(staged);
    final f = all.firstOrNull;
    if (t.isEmpty && f == null) return;
    // round 139: the text written under each photo (several photos) – "2 Pcs" for that photo only
    String capOf(M x) => all.length > 1 && x['capCtl'] is TextEditingController ? (x['capCtl'] as TextEditingController).text.trim() : '';
    final tmp = 'tmp-${DateTime.now().microsecondsSinceEpoch}';
    final local = <String, dynamic>{
      'id': tmp, 'grp': grp, 'userId': myId, 'userName': str(ctl.me?['name']), 'kind': f == null ? 'text' : (str(f['mime']).startsWith('image/') ? 'image' : 'doc'),
      'text': t, if (f != null) 'file': {'name': f['name'], 'mime': f['mime'], 'size': (f['bytes'] as Uint8List).length, if (capOf(f).isNotEmpty) 'caption': capOf(f)},
      // round 96: the other photos of the same message
      if (all.length > 1) 'photos': [for (var i = 1; i < all.length; i++) {'id': '$tmp-$i', 'name': all[i]['name'], 'mime': all[i]['mime'], 'size': (all[i]['bytes'] as Uint8List).length, if (capOf(all[i]).isNotEmpty) 'caption': capOf(all[i])}],
      'createdAt': DateTime.now().toUtc().toIso8601String(), 'sending': true,
    };
    if (f != null) OrderFiles._cache[tmp] = f['bytes'] as Uint8List;
    for (var i = 1; i < all.length; i++) {
      OrderFiles._cache['$tmp-$i'] = all[i]['bytes'] as Uint8List;
    }
    setState(() {
      rows = [...rows, local];
      input.clear();
      staged = [];
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd());
    if (!isPhone(context)) focus.requestFocus();
    try {
      String data(M x) => 'data:${x['mime']};base64,${base64Encode(x['bytes'] as Uint8List)}';
      final body = <String, dynamic>{
        'text': t,
        if (all.length == 1) 'file': {'name': f!['name'], 'mime': f['mime'], 'data': data(f)},
        if (all.length > 1) 'files': [for (final x in all) {'name': x['name'], 'mime': x['mime'], 'data': data(x), if (capOf(x).isNotEmpty) 'caption': capOf(x)}],
      };
      final m = asMap(await Api.api('/order-chat/$grp/messages', method: 'POST', body: body, timeout: Duration(seconds: 120 + 20 * all.length)));
      if (f != null && m['id'] != null) OrderFiles._cache[str(m['id'])] = f['bytes'] as Uint8List;
      final ph = maps(m['photos']);
      for (var i = 0; i < ph.length && i + 1 < all.length; i++) {
        OrderFiles._cache[str(ph[i]['id'])] = all[i + 1]['bytes'] as Uint8List;
      }
      if (!mounted) return;
      setState(() {
        final have = rows.any((r) => r['id'] == m['id']); // the live event came first
        rows = [for (final r in rows) if (r['id'] == tmp) ...(have ? const <M>[] : [m]) else r];
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        rows = rows.where((r) => r['id'] != tmp).toList();
        if (input.text.isEmpty) input.text = t;
        if (staged.isEmpty) staged = all;
      });
      notify(e is ApiError ? e.message : 'Could not send: $e');
    }
  }

  // round 96: several photos can be picked (or taken one after the other) and go as ONE message – up to 10. A PDF /
  // document still goes on its own.
  static const maxPhotos = 10;
  Future<void> _attach({bool camera = false}) async {
    try {
      final got = <M>[];
      if (camera) {
        final x = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 2400, maxHeight: 2400, imageQuality: 88); // round 99: more detail for the AI
        if (x == null) return;
        final n = istNow();
        // round 132: crop the photo before it is sent (Crop, Use full photo, or Cancel = nothing sent)
        final cut = await cropForAi(await x.readAsBytes(), max: 2400, quality: 88);
        if (cut == null) return;
        got.add({'name': 'Photo ${n.hour.toString().padLeft(2, '0')}-${n.minute.toString().padLeft(2, '0')}-${n.second.toString().padLeft(2, '0')}.${cut.$2 == 'image/png' ? 'png' : 'jpg'}', 'mime': cut.$2, 'bytes': cut.$1});
      } else {
        // pickFiles lets the user pick several files at once
        final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'pdf', 'doc', 'docx', 'xls', 'xlsx', 'txt', 'csv'], dialogTitle: 'Photos or a document');
        if (r.isEmpty) return;
        for (final f in r) {
          got.add({'name': f.name, 'mime': mimeOf(f.name), 'bytes': Uint8List.fromList(await f.readAsBytes())});
        }
      }
      for (final g in got) {
        var bytes = g['bytes'] as Uint8List;
        var name = str(g['name']);
        if (str(g['mime']).startsWith('image/') && bytes.length > 1200 * 1024) {
          // round 99: 2400 px, JPEG 88 (was 1600 px, JPEG 80): small handwriting, codes and qty digits stay sharp
          final small = await AiChat.shrinkPhoto(bytes, max: 2400, quality: 88);
          if (small != null) {
            bytes = small;
            g['mime'] = 'image/jpeg';
            if (!RegExp(r'\.jpe?g$', caseSensitive: false).hasMatch(name)) name = '${name.replaceFirst(RegExp(r'\.[^.]+$'), '')}.jpg';
          }
        }
        g['bytes'] = bytes;
        g['name'] = name;
      }
      await takeFiles(got);
    } catch (e) {
      notify(camera ? 'Could not open the camera: $e' : 'Could not read the file');
    }
  }

  /// round 170: the picked / taken files (already made smaller) → the choice for photos, then staged or converted.
  /// Public so a test can hand files in without the camera / file picker.
  Future<void> takeFiles(List<M> got) async {
    if (got.any((g) => (g['bytes'] as Uint8List).length > 10 * 1024 * 1024)) return notify('A file is larger than 10 MB');
    // round 170: photos (camera or gallery) → Convert to Text (the AI writes out what is on them, in the message box,
    // to be edited before sending) or Keep Photo (sent as a photo, as before). A PDF / document is always kept.
    final photos = got.where((g) => str(g['mime']).startsWith('image/')).toList();
    if (photos.isNotEmpty && mounted && await _askConvert(photos.length) == 'text') {
      got.removeWhere(photos.contains);
      _convert(photos); // runs on; the text comes into the box when it is read
      if (got.isEmpty) return;
    }
    final next = mergeStaged(staged, got, max: maxPhotos);
    if (next.note.isNotEmpty) notify(next.note, 'info');
    if (mounted) setState(() => staged = next.files);
  }

  /// round 170: the choice after a photo is picked or taken – 'text' (Convert to Text) or 'photo' (Keep Photo).
  /// Closing the sheet keeps the photo, as before (nothing is lost).
  Future<String> _askConvert(int n) async {
    final many = n > 1;
    Widget opt(BuildContext ctx, String key, String icon, String title, String sub, {bool main = false}) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Material(
            color: main ? C.acSoft : C.bg,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: main ? C.ac.withValues(alpha: .35) : C.bd)),
            child: InkWell(
              mouseCursor: kClick,
              key: ValueKey('photoChoice_$key'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => Navigator.of(ctx).pop(key),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(children: [
                  Container(width: 40, height: 40, decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(10)), alignment: Alignment.center, child: Ic(icon, size: 20, color: C.acTx)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(title, style: ts(size: 15, w: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(sub, style: ts(size: 12.5, color: C.mu)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        );
    final r = await openModal<String>(
      (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        opt(ctx, 'text', 'Type', 'Convert to Text', 'The AI reads everything written on the ${many ? '$n photos' : 'photo'} and puts it in the message box. Check it, edit, add or delete, then send.', main: true),
        opt(ctx, 'photo', 'Image', 'Keep Photo', 'Send the ${many ? 'photos' : 'photo'} as ${many ? 'they are' : 'it is'} – the AI reads ${many ? 'them' : 'it'} at Dispatch, as before.'),
      ]),
      title: many ? '$n photos' : 'Photo',
      maxWidth: 420,
    );
    return r ?? 'photo';
  }

  /// round 170: the photos are read by the AI (/ai/photo-text) and their text goes into the message box – after
  /// what is already typed there, the photos one after the other (a blank line between them). A photo that could not
  /// be read is kept as a photo, so nothing is lost.
  Future<void> _convert(List<M> photos, {bool stageFailed = true}) async {
    final gen = ++_readGen;
    setState(() => reading = photos.length);
    List<M> failed = [];
    var note = '';
    try {
      // round 172: a smaller upload (2000 px, the size the server reads at) – much faster on a phone network
      final imgs = <String>[];
      for (final p in photos) {
        var b = p['bytes'] as Uint8List;
        var mime = str(p['mime']);
        if (b.length > 700 * 1024) {
          final small = await AiChat.shrinkPhoto(b, max: 2000, quality: 85);
          if (small != null && small.length < b.length) {
            b = small;
            mime = 'image/jpeg';
          }
        }
        imgs.add('data:$mime;base64,${base64Encode(b)}');
      }
      if (!mounted || gen != _readGen) return;
      // the server answers within its own limit (about a minute per photo, photos read side by side)
      final r = asMap(await Api.api('/ai/photo-text', method: 'POST', body: {'images': imgs, if (isReceiptGrp(grp)) 'kind': 'receipt'}, timeout: Duration(seconds: 130 + 10 * photos.length)));
      if (!mounted || gen != _readGen) return;
      final texts = maps(r['texts']);
      final parts = <String>[], warns = <String>[];
      for (var i = 0; i < photos.length; i++) {
        final t = i < texts.length ? texts[i] : const <String, dynamic>{};
        final txt = str(t['text']).trim();
        final w = str(t['warn']);
        final tag = photos.length > 1 ? 'Photo ${i + 1}: ' : '';
        if (t['ok'] == true && txt.isNotEmpty) {
          parts.add(txt);
          if (w.isNotEmpty) warns.add('$tag$w');
        } else {
          failed.add(photos[i]);
          warns.add('$tag${str(t['error']).ifEmpty(w.ifEmpty('No writing could be read'))} – kept as a photo.');
        }
      }
      if (parts.isNotEmpty) {
        final add = parts.join('\n\n');
        final cur = input.text.trimRight();
        input.value = TextEditingValue(text: cur.isEmpty ? add : '$cur\n$add', selection: TextSelection.collapsed(offset: (cur.isEmpty ? add : '$cur\n$add').length));
      }
      note = warns.isNotEmpty
          ? warns.join('\n')
          : '${photos.length > 1 ? 'Text of ${photos.length} photos' : 'Text of the photo'} is in the message box – check it, edit if needed, then press Send';
    } catch (e) {
      if (!mounted || gen != _readGen) return;
      failed = photos;
      note = '${e is ApiError ? e.message : 'Could not read the text: $e'}\nThe ${photos.length > 1 ? 'photos are' : 'photo is'} kept – you can send ${photos.length > 1 ? 'them' : 'it'} as ${photos.length > 1 ? 'they are' : 'it is'}.';
    }
    if (!mounted || gen != _readGen) return;
    setState(() {
      reading = 0;
      if (failed.isNotEmpty && stageFailed) staged = mergeStaged(staged, failed, max: maxPhotos).files;
    });
    notify(note, 'info'); // never 'ok': that would also go into the activity log
    focus.requestFocus();
  }

  /// round 183 / 184: Convert to Text on a photo already in the chat (sent here or come in from WhatsApp): the AI reads
  /// its photos and the text takes the photo's place IN THE SAME MESSAGE, to check and correct. Nothing is changed on
  /// the server yet: Back to Photo shows the photo again; Save Text replaces the photo with the text for good.
  final Map<String, TextEditingController> conv = {}; // message id → the text read (shown instead of the photo)
  final Set<String> convBusy = {}, convSaving = {};

  Future<void> convertSent(M m) async {
    final id = str(m['id']);
    if (convBusy.contains(id)) return;
    final f = asMap(m['file']);
    final ids = [id, for (final p in maps(m['photos'])) str(p['id'])];
    setState(() => convBusy.add(id));
    try {
      final imgs = <String>[];
      for (var i = 0; i < ids.length && i < 10; i++) {
        var b = await OrderFiles.bytes(ids[i]);
        var mime = _mimeOf(b);
        if (b.length > 700 * 1024) {
          final small = await AiChat.shrinkPhoto(b, max: 2000, quality: 85);
          if (small != null && small.length < b.length) {
            b = small;
            mime = 'image/jpeg';
          }
        }
        imgs.add('data:$mime;base64,${base64Encode(b)}');
      }
      final r = asMap(await Api.api('/ai/photo-text', method: 'POST', body: {'images': imgs, if (isReceiptGrp(grp)) 'kind': 'receipt'}, timeout: Duration(seconds: 130 + 10 * imgs.length)));
      if (!mounted) return;
      final texts = maps(r['texts']);
      final parts = [for (final t in texts) if (t['ok'] == true && str(t['text']).trim().isNotEmpty) str(t['text']).trim()];
      if (parts.isEmpty) {
        notify(texts.isNotEmpty ? str(texts.first['error']).ifEmpty('No writing could be read on this photo') : 'No writing could be read on this photo');
        return;
      }
      final cap = [str(f['caption']), for (final p in maps(m['photos'])) str(p['caption'])].where((c) => c.trim().isNotEmpty).join('\n');
      setState(() => conv[id] = TextEditingController(text: [parts.join('\n\n'), if (cap.isNotEmpty) cap].join('\n')));
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not read the text: $e');
    } finally {
      if (mounted) setState(() => convBusy.remove(id));
    }
  }

  /// round 184: Back to Photo – the text read is dropped, the photo is shown again (it was never changed)
  void backToPhoto(String id) => setState(() => conv.remove(id)?.dispose());

  /// round 184: Save Text – the photo (and the other photos of the message) is replaced by the text, for everybody
  Future<void> saveConverted(M m) async {
    final id = str(m['id']);
    final t = conv[id]?.text.trim() ?? '';
    if (t.isEmpty) return notify('There is no text – press Back to Photo');
    if (!await askConfirm('The photo will be replaced by this text for everybody, and cannot be brought back. Save the text?', title: 'Save Text', okText: 'Save Text', danger: false)) return;
    setState(() => convSaving.add(id));
    try {
      final msg = asMap(await Api.api('/order-chat/messages/$id/to-text', method: 'POST', body: {'text': t}));
      if (!mounted) return;
      setState(() => conv.remove(id)?.dispose());
      if (msg.isNotEmpty) _put(msg);
      Toasts.push('Photo replaced by its text', 'ok');
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not save the text: $e');
    } finally {
      if (mounted) setState(() => convSaving.remove(id));
    }
  }

  static String _mimeOf(Uint8List b) {
    if (b.length > 3 && b[0] == 0x89 && b[1] == 0x50) return 'image/png';
    if (b.length > 11 && b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50) return 'image/webp';
    return 'image/jpeg';
  }

  void _cancelRead() => setState(() {
        _readGen++;
        reading = 0;
      });

  void _attachMenu() {
    final phone = isPhone(context);
    if (!phone) {
      _attach();
      return;
    }
    openModal(
      (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ListTile(leading: Ic('Camera', size: 18, color: C.acTx), title: const Text('Take a photo'), onTap: () {
          Navigator.of(ctx).pop();
          _attach(camera: true);
        }),
        ListTile(leading: Ic('FileText', size: 18, color: C.acTx), title: const Text('Photos / document from the phone'), subtitle: const Text('Pick several photos to send them together'), onTap: () {
          Navigator.of(ctx).pop();
          _attach();
        }),
      ]),
      title: staged.isNotEmpty ? 'Add another photo' : 'Send photos or a document',
      maxWidth: 380,
    );
  }

  // ── actions on a message ──
  /// round 167: Copy – the message text exactly as written (line breaks, spaces); a photo / file message: its caption
  Future<void> copyMessage(M m) async {
    final t = copyTextOf(m);
    if (t.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: t));
    notify('Message copied', 'ok');
  }

  Future<void> _delete(M m) async {
    final yes = await confirmBox('Delete this message?', 'It is removed from $title for everyone.');
    if (!yes) return;
    final before = rows;
    setState(() => rows = rows.where((r) => r['id'] != m['id']).toList()); // round 85: gone at once
    try {
      await Api.api('/order-chat/messages/${m['id']}', method: 'DELETE');
    } catch (e) {
      if (mounted) setState(() => rows = before);
      notify(e is ApiError ? e.message : 'Could not delete');
    }
  }

  // round 85: change the text of a message (the sender or the admin; not once it has its challan). A Pending order
  // then shows "Try Again" – pressing it sends the new text to the AI.
  Future<void> _edit(M m) async {
    final c = TextEditingController(text: str(m['text']));
    // round 144: a message with several photos – each photo's own text is edited on its own, next to that photo, and the
    // common text separately (the same layout as when the photos were sent). Nothing is mixed: each text is saved back
    // to its own photo.
    final f = asMap(m['file']);
    final ids = <String>[], names = <String>[], caps0 = <String>[];
    if (m['file'] != null && str(f['mime']).startsWith('image/') && (maps(m['photos']).isNotEmpty || str(f['caption']).isNotEmpty)) {
      ids.add(str(m['id']));
      names.add(str(f['name']));
      caps0.add(str(f['caption']));
      for (final p in maps(m['photos'])) {
        ids.add(str(p['id']));
        names.add(str(p['name']));
        caps0.add(str(p['caption']));
      }
    }
    final capCtl = [for (final x in caps0) TextEditingController(text: x)];
    final per = ids.isNotEmpty;
    final dec = (String hint) => InputDecoration(isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)), hintText: hint, hintStyle: ts(size: 13, color: C.ph), contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10));
    final t = await openModal<String>(
      (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (per) ...[
          Text('Text for each photo', style: ts(size: 12.5, w: FontWeight.w700, color: C.mu)),
          const SizedBox(height: 6),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * .42),
            child: SingleChildScrollView(
              child: Column(children: [
                for (var i = 0; i < ids.length; i++)
                  Padding(
                    key: ValueKey('editPhotoRow$i'),
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          width: 52,
                          height: 52,
                          child: Stack(fit: StackFit.expand, children: [
                            InkWell(
                              mouseCursor: kClick,
                              onTap: () => _openPhoto(ids[i], names[i]),
                              child: FutureBuilder<Uint8List>(
                                future: OrderFiles.bytes(ids[i]),
                                builder: (_, s) => s.hasData ? Image.memory(s.data!, fit: BoxFit.cover, cacheWidth: 160) : Container(color: C.mutedBg, alignment: Alignment.center, child: Ic('Image', size: 16, color: C.mu)),
                              ),
                            ),
                            Positioned(
                              left: 3,
                              bottom: 3,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(5)),
                                child: Text('${i + 1}', style: ts(size: 10, w: FontWeight.w700, color: Colors.white)),
                              ),
                            ),
                          ]),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          key: ValueKey('editPhotoCap$i'),
                          controller: capCtl[i],
                          autofocus: i == 0,
                          maxLines: 2,
                          minLines: 1,
                          textInputAction: TextInputAction.next,
                          style: ts(size: 14),
                          decoration: dec('Photo ${i + 1} – e.g. 2 Pcs'),
                        ),
                      ),
                    ]),
                  ),
              ]),
            ),
          ),
          const SizedBox(height: 4),
          Text('Common text for all photos', style: ts(size: 12.5, w: FontWeight.w700, color: C.mu)),
          const SizedBox(height: 6),
        ],
        TextField(key: const ValueKey('editCommon'), controller: c, autofocus: !per, minLines: per ? 1 : 2, maxLines: per ? 4 : 8, style: ts(size: 14), decoration: per ? dec('Party name / Cash or STP…') : InputDecoration(border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)), hintText: 'Message')),
        const SizedBox(height: 14),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          Btn('Cancel', onTap: () => Navigator.of(ctx).pop()),
          const SizedBox(width: 8),
          Btn.primary('Save', key: const ValueKey('editSave'), icon: 'Save', onTap: () => Navigator.of(ctx).pop(c.text.trim())),
        ]),
      ]),
      title: 'Edit message',
      maxWidth: 520,
    );
    final caps = [for (final x in capCtl) x.text.trim()];
    if (t == null) return;
    final capsChanged = [for (var i = 0; i < ids.length; i++) if (caps[i] != caps0[i].trim()) i];
    if (t == str(m['text']).trim() && capsChanged.isEmpty) return;
    if (t.isEmpty && m['file'] == null) return notify('Type the message');
    final pend = dState(m) == 'pending';
    final local = {...m, 'text': t, 'edited': true, if (pend) 'dispatch': {...asMap(m['dispatch']), 'status': 'retry'}};
    if (per) {
      local['file'] = {...f, 'caption': caps[0]};
      local['photos'] = [for (var i = 1; i < ids.length; i++) {...maps(m['photos'])[i - 1], 'caption': caps[i]}];
    }
    _put(local);
    try {
      final d = asMap(await Api.api('/order-chat/messages/${m['id']}', method: 'PUT', body: {'text': t, if (per) 'captions': {for (var i = 0; i < ids.length; i++) ids[i]: caps[i]}}));
      _put(d);
    } catch (e) {
      _put(m);
      notify(e is ApiError ? e.message : 'Could not save the change');
    }
  }

  Future<void> _openPhoto(String id, String name) async {
    try {
      final b = await OrderFiles.bytes(id);
      if (mounted) await showImagePreview(context, bytes: b, title: name);
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not open the photo: $e');
    }
  }

  // round 144: every photo of the message in the full-screen viewer (swipe from one to the next), each with its own text,
  // starting at the photo tapped. The full photo is loaded from the server (the grid shows a small preview).
  Future<void> _openPhotos(M m, String startId) async {
    final f = asMap(m['file']);
    final ids = [str(m['id']), for (final p in maps(m['photos'])) str(p['id'])];
    final names = [str(f['name']), for (final p in maps(m['photos'])) str(p['name'])];
    final caps = [str(f['caption']), for (final p in maps(m['photos'])) str(p['caption'])];
    await showPhotoGallery(context, [
      for (var i = 0; i < ids.length; i++)
        ViewerPhoto(
          load: () async {
            try {
              return await OrderFiles.bytes(ids[i]);
            } catch (_) {
              return null;
            }
          },
          title: names[i].ifEmpty('Photo ${i + 1}'),
          caption: caps[i],
        ),
    ], start: ids.indexOf(startId) < 0 ? 0 : ids.indexOf(startId));
  }

  Future<void> _openFile(M m) async {
    final f = asMap(m['file']);
    try {
      final b = await OrderFiles.bytes(str(m['id']));
      if (!mounted) return;
      if (str(f['mime']).startsWith('image/')) {
        await showImagePreview(context, bytes: b, title: str(f['name']), caption: str(f['caption']));
        return;
      }
      final name = str(f['name']).replaceAll(RegExp(r'[\\/:*?"<>|]+'), '-').ifEmpty('document');
      if (Platform.isAndroid) {
        final where = await const MethodChannel('plywood/files').invokeMethod<String>('saveDownload', {'name': name, 'bytes': b, 'mime': str(f['mime']).ifEmpty('application/octet-stream')});
        Toasts.push('Downloaded: ${where ?? name}', 'ok');
        return;
      }
      Directory? dir = await getDownloadsDirectory();
      dir ??= await getApplicationDocumentsDirectory();
      final file = File('${dir.path}${Platform.pathSeparator}$name');
      await file.writeAsBytes(b);
      final opened = await openOnDesktop(file.path);
      Toasts.push(opened ? 'Opened ${file.path}' : 'Saved: ${file.path}', 'ok');
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not open the file: $e');
    }
  }

  // round 84: Dispatch runs on the server. The button turns into "Working…" for everybody at once; when the AI needs
  // something the order becomes "Pending" and a tap opens its conversation.
  void _put(M msg) {
    final id = str(msg['id']);
    if (id.isEmpty || !mounted) return;
    // round 96: a state update from the server may come without the other photos of the message – they are kept
    setState(() => rows = [for (final r in rows) if (r['id'] == id) (msg['photos'] == null && r['photos'] != null ? {...msg, 'photos': r['photos']} : msg) else r]);
  }

  // round 86: the orders this member sent to the AI – when one stops at Pending, its AI thread opens by itself
  final Set<String> _mine = {};
  bool _threadOpen = false;
  void _watchDone(M msg) {
    final id = str(msg['id']);
    if (!_mine.contains(id)) return;
    final s = dState(msg);
    if (s == 'working' || s.isEmpty) return;
    _mine.remove(id);
    if (s == 'pending' && mounted && !_threadOpen && (ModalRoute.of(context)?.isCurrent ?? true)) _thread(msg);
  }

  Future<void> _dispatch(M m) async {
    final st = dState(m);
    if (st == 'pending') return _thread(m);
    if (st == 'working' || st == 'done' || str(m['id']).startsWith('tmp-')) return;
    _mine.add(str(m['id']));
    _put({...m, 'dispatch': {'status': 'working', 'by': str(ctl.me?['name'])}});
    try {
      final d = asMap(await Api.api('/order-chat/messages/${str(m['id'])}/dispatch', method: 'POST', body: {}));
      if (d['msg'] is Map) _put(asMap(d['msg']));
      if (str(d['status']) == 'pending' && mounted) {
        _mine.remove(str(m['id']));
        _thread(m);
      }
    } catch (e) {
      _put(m);
      notify(e is ApiError ? e.message : 'Could not start the dispatch: $e');
      _load();
    }
  }

  // ── drawing ──
  String _day(String ymd0) {
    final t = ymd(istNow());
    final y = ymd(istNow().subtract(const Duration(days: 1)));
    return ymd0 == t ? 'Today' : ymd0 == y ? 'Yesterday' : fmtD(ymd0);
  }

  Widget _dateChip(String d) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(99), border: Border.all(color: C.bd)),
            child: Text(_day(d), style: ts(size: 12, w: FontWeight.w600, color: C.mu)),
          ),
        ),
      );

  /// round 182: the background of an edited message – light orange (solid, so it looks the same on every background)
  static Color get _editedBg => Color.alphaBlend(C.warnBg, C.card);

  Widget _bubble(M m, bool phone) {
    final mine = str(m['userId']) == myId;
    final lock = m['lock'] is Map ? asMap(m['lock']) : null;
    final lockedByMe = lock != null && str(lock['by']) == myId;
    final f = m['file'] is Map ? asMap(m['file']) : null;
    final img = str(m['kind']) == 'image' && f != null;
    final id = str(m['id']);
    final light = hi == id;
    final picked = listOn && sel == id && !light; // round 138: the order the keyboard is on
    // round 87: every member of the group can edit and delete any message (not while it is being dispatched)
    final canDelete = lock == null && dState(m) != 'done' && dState(m) != 'working' && m['sending'] != true;
    // round 87: every message box takes the whole width of the chat (like WhatsApp), all the same size; a small gap on
    // one side shows whose it is (mine on the right, the others on the left)
    final side = phone ? 28.0 : 64.0;
    final ds = asMap(m['dispatch']), dst = str(ds['status']);
    final Widget dispatchBtn = dst == 'done'
        ? InkWell(mouseCursor: kClick, 
            borderRadius: BorderRadius.circular(10),
            onTap: () => _thread(m),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: C.okBg, border: Border.all(color: C.okBd), borderRadius: BorderRadius.circular(10)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text('✅ ${rcp ? 'Saved' : 'Challan'} ${str(ds['challanNo'])}', style: ts(size: 12.5, w: FontWeight.w700, color: C.ok)),
                Text('ID ${str(ds['challanId']).split('-').first.toUpperCase()} · by ${str(ds['by']).ifEmpty('–')}', style: ts(size: 11, color: C.mu)),
              ]),
            ),
          )
        : dst == 'working'
            ? _SmallBtn(focusable: false, icon: 'Clock', label: lockedByMe || str(ds['by']) == str(ctl.me?['name']) ? 'Working…' : 'Working… (${str(ds['by']).ifEmpty('someone')})', onTap: null)
            : dst == 'pending'
                ? _SmallBtn(focusable: false, icon: 'AlertTriangle', label: 'Pending', warn: true, onTap: () => _dispatch(m), tip: str(ds['note']).replaceAll('**', '').ifEmpty('Open to see what is missing'))
                : dst == 'retry'
                    ? _SmallBtn(focusable: false, icon: 'RotateCcw', label: 'Try Again', primary: true, onTap: () => _dispatch(m), tip: 'The message was changed – send it to the AI again')
                : m['sending'] == true
                    ? _SmallBtn(focusable: false, icon: 'Clock', label: 'Sending…', onTap: null)
                : lock == null
                    ? _SmallBtn(focusable: false, icon: 'Truck', label: 'Dispatch', primary: true, onTap: () => _dispatch(m))
                    : _SmallBtn(focusable: false, icon: 'Lock', label: lockedByMe ? 'You are dispatching' : '${str(lock['name']).ifEmpty('Someone')} is dispatching', onTap: null);
    final body = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: Text(mine ? 'You' : str(m['userName']), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 12.5, w: FontWeight.w700, color: mine ? C.acTx : C.vio))),
        const SizedBox(width: 8),
        Text(istTime(m['createdAt']) + (m['edited'] == true ? ' · edited' : ''), style: ts(size: 11, color: C.mu)),
        // round 179: the message came in from WhatsApp (sent / forwarded to the shop's MSG91 number)
        if (str(m['source']) == 'whatsapp') ...[const SizedBox(width: 6), WaBadge(fwd: m['fwd'] == true)],
      ]),
      if (img && conv[id] != null) ...[
        // round 184: the text read from the photo, in its place – check / correct it, then Save Text or Back to Photo
        const SizedBox(height: 6),
        Container(
          key: ValueKey('ocConvText-$id'),
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
          decoration: BoxDecoration(color: C.card, borderRadius: BorderRadius.circular(10), border: Border.all(color: C.ac.withValues(alpha: .4))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text('📝 Text of the photo – check it, correct it if needed, then Save Text', style: ts(size: 11.5, w: FontWeight.w600, color: C.acTx)),
            TextField(key: ValueKey('ocConvField-$id'), controller: conv[id], maxLines: null, minLines: 2, style: ts(size: 14, height: 1.35), decoration: const InputDecoration(isDense: true, border: InputBorder.none)),
          ]),
        ),
      ] else if (img && maps(m['photos']).isNotEmpty) ...[
        // round 96: several photos in one message – a grid; tap one to see it big
        const SizedBox(height: 6),
        _PhotoGrid(
          ids: [id, for (final p in maps(m['photos'])) str(p['id'])],
          names: [str(f['name']), for (final p in maps(m['photos'])) str(p['name'])],
          caps: [str(f['caption']), for (final p in maps(m['photos'])) str(p['caption'])], // round 139
          onTap: (pid, name) => _openPhotos(m, pid), // round 144: all photos of the message, swipe between them
        ),
      ] else if (img) ...[
        const SizedBox(height: 6),
        _OrderImage(id: id, onTap: () => _openFile(m)),
        if (str(f['caption']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text('📝 ${str(f['caption'])}', style: ts(size: 12.5, color: C.mu))),
      ] else if (f != null) ...[
        const SizedBox(height: 6),
        InkWell(mouseCursor: kClick, 
          borderRadius: BorderRadius.circular(10),
          onTap: () => _openFile(m),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(color: C.mutedBg, borderRadius: BorderRadius.circular(10), border: Border.all(color: C.bd)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Ic('FileText', size: 20, color: C.acTx),
              const SizedBox(width: 8),
              Flexible(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(str(f['name']), maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(size: 13, w: FontWeight.w600)),
                  Text('${sizeOf(n0(f['size']).toInt())} · tap to open', style: ts(size: 11, color: C.mu)),
                ]),
              ),
            ]),
          ),
        ),
      ],
      if (str(m['text']).isNotEmpty) ...[
        const SizedBox(height: 4),
        SelectableText(str(m['text']), style: ts(size: 14, height: 1.35), onTap: () => _thread(m)),
      ],
      const SizedBox(height: 8),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        dispatchBtn,
        // round 183: a photo → its text into the message box (the photo stays as it is)
        if (img && m['sending'] != true && conv[id] == null)
          _SmallBtn(key: ValueKey('ocConvert-$id'), focusable: false, icon: convBusy.contains(id) ? 'Clock' : 'Type', label: convBusy.contains(id) ? 'Reading…' : 'Convert to Text', onTap: convBusy.contains(id) || !canDelete ? null : () => convertSent(m), tip: 'The AI reads the writing on this photo and shows it in place of the photo'),
        // round 184: the text is shown instead of the photo – keep it (for good) or go back to the photo
        if (img && conv[id] != null) ...[
          _SmallBtn(key: ValueKey('ocConvSave-$id'), focusable: false, icon: 'Save', label: convSaving.contains(id) ? 'Saving…' : 'Save Text', primary: true, onTap: convSaving.contains(id) ? null : () => saveConverted(m), tip: 'Replace the photo with this text'),
          _SmallBtn(key: ValueKey('ocConvBack-$id'), focusable: false, icon: 'Image', label: 'Back to Photo', onTap: convSaving.contains(id) ? null : () => backToPhoto(id), tip: 'Show the photo again (nothing is changed)'),
        ],
        // round 167: Copy – the whole message text, line breaks and spacing as written
        if (copyTextOf(m).isNotEmpty)
          _SmallBtn(key: ValueKey('ocCopy-$id'), focusable: false, icon: 'Copy', label: phone ? '' : 'Copy', onTap: () => copyMessage(m), tip: 'Copy this message'),
        if (canDelete) _SmallBtn(focusable: false, icon: 'Pencil', label: phone ? '' : 'Edit', onTap: () => _edit(m), tip: 'Edit this message'),
        if (canDelete) _SmallBtn(focusable: false, icon: 'Trash', label: phone ? '' : 'Delete', onTap: () => _delete(m), tip: 'Delete this message'),
      ]),
    ]);
    return Align(
      key: keys.putIfAbsent(id, () => GlobalKey()),
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 400),
        width: double.infinity,
        margin: EdgeInsets.only(top: 4, bottom: 4, left: mine ? side : 0, right: mine ? 0 : side),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        decoration: BoxDecoration(
          // round 182: an edited message is light orange, so it is easy to see it was changed
          color: light ? C.warnBg : m['edited'] == true ? _editedBg : (mine ? C.acSoft : C.card),
          borderRadius: BorderRadius.only(topLeft: const Radius.circular(14), topRight: const Radius.circular(14), bottomLeft: Radius.circular(mine ? 14 : 4), bottomRight: Radius.circular(mine ? 4 : 14)),
          border: Border.all(color: light ? C.warn : picked ? C.ac : m['edited'] == true ? C.warnBd : (lock != null ? C.bdIn : C.bd), width: light || picked ? 2 : 1),
          boxShadow: picked ? [BoxShadow(color: C.ac.withValues(alpha: .22), blurRadius: 8)] : null,
        ),
        // round 151 (desktop app): one click picks the order, a double click opens its thread (phone: one tap opens)
        child: MouseRegion(cursor: SystemMouseCursors.click, child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: () {
          if (sel != id) setState(() => sel = id); // round 138: the arrow keys go on from the order clicked
          if (!desktopApp) _thread(m);
        }, onDoubleTap: desktopApp ? () {
          if (sel != id) setState(() => sel = id);
          _thread(m);
        } : null, child: body)), // round 85: tap → its AI thread (round 106: pointer cursor)
      ),
    );
  }

  Future<void> _thread(M m) async {
    if (str(m['id']).startsWith('tmp-') || _threadOpen) return;
    _threadOpen = true;
    try {
      await openDispatchThread(context, m, grp);
    } finally {
      _threadOpen = false;
      // round 148 (desktop app): back on the order list, on the order that was open (↑ / ↓ / Enter go on from there)
      if (mounted && desktopApp) {
        setState(() => sel = str(m['id']));
        listFocus.requestFocus();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    // oldest first, with a date chip before each new day; shown from the bottom (newest at the bottom)
    final items = <Widget>[];
    String last = '';
    for (final m in rows) {
      final d = ymd(istOf(m['createdAt']) ?? istNow());
      if (d != last) {
        items.add(_dateChip(d));
        last = d;
      }
      items.add(_bubble(m, phone));
    }
    keys.removeWhere((k, _) => !rows.any((r) => r['id'] == k));
    if (!loading && err.isEmpty) OrderChatCache.put(grp, rows, more, party);
    final list = loading
        ? const SizedBox.expand()
        : err.isNotEmpty
            ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Text(err, style: ts(color: C.bad)), const SizedBox(height: 8), Btn('Try again', onTap: () => _load())]))
            : rows.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Tile('MessageCircle', c: rcp ? 'green' : grp == 'sph' ? 'purple' : 'teal', box: 48, icon: 22),
                        const SizedBox(height: 10),
                        Text(rcp ? 'No receipts here yet' : 'No orders here yet', style: ts(w: FontWeight.w700, size: 15)),
                        const SizedBox(height: 4),
                        Text(rcp ? 'Send a receipt, payment, bank transfer or general entry as a message, photo or PDF (party, amount, account). Anyone can press Dispatch on it to make the entry with the AI Assistant.' : 'Send an order as a message, photo or PDF. Anyone can press Dispatch on it to make its challan with the AI Assistant.', textAlign: TextAlign.center, style: ts(size: 13, color: C.mu)),
                      ]),
                    ),
                  )
                : SingleChildScrollView(
                    controller: scroll,
                    reverse: true,
                    padding: EdgeInsets.fromLTRB(phone ? 10 : 18, 10, phone ? 10 : 18, 12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (more)
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: olderBusy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : LinkBtn('Load older messages', onTap: _older),
                          ),
                        ),
                      ...items,
                    ]),
                  );
    // round 96: the photos waiting to be sent (several = one message); tap × on one to take it out
    // round 139: several photos → a small box under each photo for its own text ("2 Pcs"); the big box below is the
    // common text for all of them (party name, Cash or STP …)
    // round 170: Convert to Text is reading the photo(s) – the text comes into the box below; Cancel drops it
    final readRow = Container(
      key: const ValueKey('photoTextReading'),
      padding: EdgeInsets.fromLTRB(phone ? 14 : 18, 10, phone ? 8 : 12, 2),
      color: C.card,
      child: Row(children: [
        const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
        const SizedBox(width: 10),
        // round 177: no time note (it was "usually 10–30 s")
        Expanded(child: Text(reading > 1 ? 'Reading the text of $reading photos…' : 'Reading the text of the photo…', style: ts(size: 13, w: FontWeight.w600, color: C.acTx))),
        LinkBtn('Cancel', onTap: _cancelRead),
      ]),
    );
    final capsOn = staged.length > 1 && staged.every((x) => str(x['mime']).startsWith('image/'));
    final stagedRow = staged.isEmpty
        ? null
        : Container(
            padding: EdgeInsets.fromLTRB(phone ? 10 : 16, 8, phone ? 8 : 12, 0),
            color: C.card,
            child: Row(children: [
              Expanded(
                child: SizedBox(
                  height: capsOn ? 92 : 56,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (var i = 0; i < staged.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(right: 8, top: 4),
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Stack(clipBehavior: Clip.none, children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: str(staged[i]['mime']).startsWith('image/')
                                  ? Image.memory(staged[i]['bytes'] as Uint8List, width: capsOn ? 84 : 48, height: 48, fit: BoxFit.cover, cacheWidth: 200)
                                  : Container(width: 48, height: 48, color: C.mutedBg, alignment: Alignment.center, child: Ic('FileText', size: 22, color: C.acTx)),
                            ),
                            if (capsOn)
                              Positioned(
                                left: 4,
                                bottom: 3,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(6)),
                                  child: Text('${i + 1}', style: ts(size: 10.5, w: FontWeight.w700, color: Colors.white)),
                                ),
                              ),
                            Positioned(
                              right: -6,
                              top: -6,
                              child: InkWell(mouseCursor: kClick, 
                                key: ValueKey('unstage$i'),
                                onTap: sending ? null : () => setState(() => staged = [...staged]..removeAt(i)),
                                child: Container(width: 18, height: 18, decoration: BoxDecoration(color: C.bad, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.5)), alignment: Alignment.center, child: Ic('X', size: 10, color: Colors.white, stroke: 2.5)),
                              ),
                            ),
                          ]),
                          if (capsOn) ...[
                            const SizedBox(height: 4),
                            SizedBox(
                              width: 84,
                              height: 30,
                              child: TextField(
                                key: ValueKey('photoCap$i'),
                                controller: staged[i]['capCtl'] ??= TextEditingController(),
                                enabled: !sending,
                                maxLines: 1,
                                textInputAction: TextInputAction.next,
                                style: ts(size: 12),
                                decoration: InputDecoration(
                                  isDense: true,
                                  hintText: 'e.g. 2 Pcs',
                                  hintStyle: ts(size: 11.5, color: C.ph),
                                  filled: true,
                                  fillColor: C.bg,
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: C.bdIn)),
                                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: C.bdIn)),
                                ),
                              ),
                            ),
                          ],
                          ]),
                        ),
                      if (staged.length < maxPhotos && str(staged.first['mime']).startsWith('image/'))
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Tooltip(
                            message: 'Add another photo',
                            child: InkWell(mouseCursor: kClick, 
                              key: const ValueKey('addPhoto'),
                              borderRadius: BorderRadius.circular(8),
                              onTap: sending ? null : _attachMenu,
                              child: Container(width: 48, height: 48, decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(8), border: Border.all(color: C.bdIn)), alignment: Alignment.center, child: Ic('Plus', size: 20, color: C.acTx, stroke: 2)),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: phone ? 110 : 220,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(staged.length > 1 ? '${staged.length} photos · one message' : str(staged.first['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 13, w: FontWeight.w600)),
                  Text(
                      capsOn
                          ? (phone ? 'Text under each photo (qty) · party name below' : 'Write each photo\'s own text under it (e.g. 2 Pcs) and the common text – party name, Cash or STP – below')
                          : (phone ? 'Add the party name below' : 'Write the party name / Cash or STP below (optional) and press Send'),
                      maxLines: capsOn ? 3 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: ts(size: 11.5, color: C.mu)),
                ]),
              ),
              IconBtn('X', tip: 'Remove all', onTap: sending ? null : () => setState(() => staged = [])),
            ]),
          );
    final bar = Container(
      padding: EdgeInsets.fromLTRB(phone ? 8 : 14, 10, phone ? 8 : 14, 10),
      decoration: BoxDecoration(color: C.card, border: Border(top: BorderSide(color: C.bd))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Tooltip(
          message: 'Send a photo or document',
          child: InkWell(mouseCursor: kClick, 
            borderRadius: BorderRadius.circular(20),
            onTap: sending ? null : _attachMenu,
            child: Container(width: 40, height: 40, decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(20)), alignment: Alignment.center, child: Ic('Paperclip', size: 19, color: C.acTx, stroke: 2)),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            decoration: BoxDecoration(color: C.bg, border: Border.all(color: C.bdIn), borderRadius: BorderRadius.circular(20)),
            // round 99: a photo / PDF is attached → the Mic is inside the box, at its right end (speak the party name /
            // Cash or STP / the order: it is sent together with the photo)
            padding: EdgeInsets.only(left: 12, right: Dictation.available && (staged.isNotEmpty || listening || input.text.trim().isNotEmpty) ? 4 : 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: TextField(
                  controller: input,
                  focusNode: focus,
                  minLines: 1,
                  maxLines: 8, // round 170: a converted photo is often a long list
                  enabled: !sending,
                  keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.newline, // round 106: Enter = new line
                  style: ts(size: 14.5),
                  decoration: InputDecoration(isDense: true, border: InputBorder.none, hintText: listening ? 'Listening… speak – pauses are fine, then press Send' : staged.length > 1 ? 'Common text for all photos – party name / Cash or STP…' : staged.isNotEmpty ? 'Party name / Cash or STP (optional)…' : 'Type an order…', hintStyle: ts(size: 14, color: C.ph), contentPadding: const EdgeInsets.symmetric(vertical: 10)),
                  // round 106: no send on Enter – the Send button sends
                ),
              ),
              // round 110: once there is text (or a photo, or it is listening) the mic sits inside the box and Send is next
              // to it: tap it to stop listening, or to speak more into the same box
              if (Dictation.available && (staged.isNotEmpty || listening || input.text.trim().isNotEmpty))
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 3),
                  child: DictationMic(dict, disabled: sending, box: 32, icon: 17, btnKey: const ValueKey('orderMic'), idleTip: staged.isNotEmpty ? 'Speak – sent with the photo when you press Send' : 'Speak – the words are added to the box'),
                ),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        ListenableBuilder(
          listenable: input,
          builder: (_, __) {
            final can = !sending && reading == 0 && (input.text.trim().isNotEmpty || staged.isNotEmpty); // round 170: not while a photo is read
            Widget micB() => DictationMic(dict, disabled: sending, box: 40, icon: 18, filled: true, btnKey: const ValueKey('orderMic'), idleTip: 'Speak the order (the words are typed in the box)');
            // round 83: empty box (and no file) → the Mic button; as soon as there is text → the Send button
            if (!sending && reading == 0 && input.text.trim().isEmpty && staged.isEmpty && !listening && Dictation.available) return micB();
            final send = Tooltip(
              message: 'Send',
              child: InkWell(mouseCursor: kClick, 
                borderRadius: BorderRadius.circular(20),
                onTap: can ? _send : null,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: can ? C.ac : C.ac.withValues(alpha: .45), borderRadius: BorderRadius.circular(20)),
                  alignment: Alignment.center,
                  child: sending ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Ic('Send', size: 17, color: Colors.white, stroke: 2),
                ),
              ),
            );
            // round 98: a photo / PDF is attached → the Mic stays next to Send: speak the party name / Cash or STP / the
            // order, and it is sent together with the photo (as typed text would be)
            // round 99: … and it is now inside the input box (see above), so only Send is here
            return send;
          },
        ),
      ]),
    );
    final head = Padding(
      padding: EdgeInsets.fromLTRB(phone ? 10 : 0, 0, phone ? 10 : 0, phone ? 8 : 12),
      child: Row(children: [
        if (!phone) ...[
          Btn('Back to Dashboard', icon: 'ArrowLeft', sm: true, onTap: () => ctl.go('Dashboard')),
          const SizedBox(width: 12),
        ],
        // phone: the app bar already shows the page name
        if (!phone) ...[
          Tile('MessageCircle', c: rcp ? 'green' : grp == 'sph' ? 'purple' : 'teal', box: 42, icon: 20),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!phone) Text(title, style: ts(size: Z.fsH - 1, w: FontWeight.w700)),
            Text(
              rcp ? 'Receipt, Payment, Bank Transfer, General Entry, Expense, Income · press Dispatch on a message to make its entry' : grp == 'sph' ? 'Customer: ${party.ifEmpty('SPH 31/10/2026')} · Dispatch makes the challan for this customer' : 'All Admins and Managers · press Dispatch on an order to make its challan',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: ts(size: 12, color: C.mu),
            ),
          ]),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: Live.connected,
          builder: (_, on, __) => Tooltip(
            message: on ? 'Live – new messages appear by themselves' : 'Connecting… (messages load when the connection is back)',
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: on ? C.ok : C.warn, shape: BoxShape.circle)),
              if (!phone) ...[const SizedBox(width: 6), Text(on ? 'Live' : 'Connecting', style: ts(size: 12, color: C.mu))],
            ]),
          ),
        ),
        const SizedBox(width: 6),
        IconBtn('RotateCcw', tip: 'Reload', onTap: loading ? null : () => _load()),
      ]),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(phone ? 0 : 22, phone ? 8 : 18, phone ? 0 : 22, phone ? 0 : 18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        head,
        Expanded(
          child: Container(
            decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bdCard), borderRadius: BorderRadius.circular(phone ? 0 : 12), boxShadow: phone ? null : C.sh),
            clipBehavior: Clip.antiAlias,
            child: Column(children: [
              Expanded(
                child: Stack(children: [
                  // round 138 (desktop app): the order list has the keyboard when the page opens (↑ / ↓ / Enter)
                  Positioned.fill(
                    child: Container(
                      color: C.bg.withValues(alpha: .5),
                      child: phone || !desktopApp
                          ? list
                          : Focus(
                              focusNode: listFocus,
                              autofocus: true,
                              onKeyEvent: _listKey,
                              onFocusChange: (v) => setState(() {
                                listOn = v;
                                if (v && (sel == null || !rows.any((r) => str(r['id']) == sel)) && rows.isNotEmpty) sel = str(rows.last['id']);
                              }),
                              child: Listener(behavior: HitTestBehavior.translucent, onPointerDown: (_) => listFocus.requestFocus(), child: list),
                            ),
                    ),
                  ),
                  if (!_atBottom && rows.isNotEmpty)
                    Positioned(
                      right: 14,
                      bottom: 12,
                      child: Material(
                        color: C.card,
                        elevation: 3,
                        shape: const StadiumBorder(),
                        child: InkWell(mouseCursor: kClick, 
                          customBorder: const StadiumBorder(),
                          onTap: () => setState(_toEnd),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Ic('ChevronDown', size: 15, color: C.acTx, stroke: 2),
                              const SizedBox(width: 6),
                              Text(_newBelow ? 'New message' : 'Latest', style: ts(size: 12.5, w: FontWeight.w600, color: C.acTx)),
                            ]),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
              ?stagedRow,
              if (reading > 0) readRow,
              bar,
            ]),
          ),
        ),
      ]),
    );
  }
}

class _OrderImage extends StatelessWidget {
  final String id;
  final VoidCallback onTap;
  const _OrderImage({required this.id, required this.onTap});
  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 240,
          height: 170,
          child: FutureBuilder<Uint8List>(
            future: OrderFiles.bytes(id),
            builder: (_, s) => s.hasData
                ? InkWell(mouseCursor: kClick, onTap: onTap, child: Image.memory(s.data!, fit: BoxFit.cover, cacheWidth: 520))
                : Container(
                    color: C.mutedBg,
                    alignment: Alignment.center,
                    child: s.hasError ? Text('Photo could not be loaded', style: ts(size: 12, color: C.mu)) : const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
          ),
        ),
      );
}

/// round 96: the photos of one message, 2 or 3 in a row (more than 6 → "+N" on the last one)
class _PhotoGrid extends StatelessWidget {
  final List<String> ids, names;
  final List<String> caps; // round 139: the text written for each photo
  final void Function(String id, String name) onTap;
  const _PhotoGrid({required this.ids, required this.names, required this.onTap, this.caps = const []});
  @override
  Widget build(BuildContext context) {
    final n = ids.length;
    final shown = n > 6 ? 6 : n;
    final per = n == 2 || n == 4 ? 2 : 3;
    final size = per == 2 ? 130.0 : 92.0;
    return Wrap(spacing: 4, runSpacing: 4, children: [
      for (var i = 0; i < shown; i++)
        ClipRRect(
          key: ValueKey('photo-${ids[i]}'),
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: size,
            height: size,
            child: InkWell(mouseCursor: kClick, 
              onTap: () => onTap(ids[i], i < names.length ? names[i] : 'Photo ${i + 1}'),
              child: Stack(fit: StackFit.expand, children: [
                FutureBuilder<Uint8List>(
                  future: OrderFiles.bytes(ids[i]),
                  builder: (_, s) => s.hasData
                      ? Image.memory(s.data!, fit: BoxFit.cover, cacheWidth: 300)
                      : Container(
                          color: C.mutedBg,
                          alignment: Alignment.center,
                          child: s.hasError ? Ic('Image', size: 18, color: C.mu) : const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                        ),
                ),
                if (i < caps.length && caps[i].isNotEmpty && !(i == shown - 1 && n > shown))
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      key: ValueKey('photoCapShown$i'),
                      color: Colors.black54,
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                      child: Text(caps[i], maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(size: 11.5, w: FontWeight.w600, color: Colors.white)),
                    ),
                  ),
                if (i == shown - 1 && n > shown)
                  Container(color: Colors.black54, alignment: Alignment.center, child: Text('+${n - shown}', style: ts(size: 20, w: FontWeight.w700, color: Colors.white))),
              ]),
            ),
          ),
        ),
    ]);
  }
}

class _SmallBtn extends StatelessWidget {
  final String icon, label;
  final bool primary, warn;
  final VoidCallback? onTap;
  final String? tip;
  /// round 149: the order thread's main action (Dispatch / Create) – the keyboard starts on it
  final bool main;
  /// round 149: false for the buttons of the order list (the list has its own keys: Enter, Ctrl + Enter)
  final bool focusable;
  const _SmallBtn({super.key, required this.icon, required this.label, this.primary = false, this.warn = false, this.onTap, this.tip, this.main = false, this.focusable = true});
  @override
  Widget build(BuildContext context) {
    final off = onTap == null;
    final fg = off ? C.mu : (primary || warn ? Colors.white : C.tx2);
    // round 148 (desktop app): a Hover button – the keyboard can reach it with a clear ring, Enter presses it, and the
    // main action (Dispatch / Create) is where the keyboard starts when an order is opened
    final w = Hover(
      onTap: onTap,
      ring: 99,
      main: main && !off,
      focusable: focusable,
      cursor: off ? SystemMouseCursors.basic : kClick,
      builder: (_) => Container(
        padding: EdgeInsets.symmetric(horizontal: label.isEmpty ? 8 : 11, vertical: 5),
        decoration: BoxDecoration(
          color: off ? C.mutedBg : (warn ? C.warn : primary ? C.ac : C.card),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: off ? C.bd : (warn ? C.warn : primary ? C.ac : C.bdIn)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Ic(icon, size: 14, color: fg, stroke: 2),
          if (label.isNotEmpty) ...[const SizedBox(width: 5), Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 12, w: FontWeight.w600, color: fg)))],
        ]),
      ),
    );
    return tip == null ? w : Tooltip(message: tip!, child: w);
  }
}

/// round 96: the files waiting to be sent after more are picked: photos add up (up to [max]); a document goes alone
({List<M> files, String note}) mergeStaged(List<M> have, List<M> got, {int max = 10}) {
  bool img(M x) => str(x['mime']).startsWith('image/');
  final docs = got.where((x) => !img(x)).toList();
  final photos = got.where(img).toList();
  if (docs.isNotEmpty) {
    final note = got.length > 1 ? 'A PDF / document is sent on its own: only "${str(docs.first['name'])}" was kept. Send the photos in another message.' : (have.isNotEmpty ? 'A PDF / document is sent on its own – the photos picked before were taken out.' : '');
    return (files: [docs.first], note: note);
  }
  final base = have.where(img).toList();
  final all = [...base, ...photos];
  if (all.length > max) return (files: all.take(max).toList(), note: 'Up to $max photos go in one message – the first $max were kept.');
  return (files: all, note: have.isNotEmpty && base.length != have.length ? 'The document picked before was taken out (photos and a document go separately).' : '');
}

String sizeOf(int b) => b >= 1024 * 1024 ? '${(b / 1024 / 1024).toStringAsFixed(1)} MB' : '${(b / 1024).ceil()} KB';
String mimeOf(String name) {
  final e = name.split('.').last.toLowerCase();
  return const {
        'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'webp': 'image/webp', 'pdf': 'application/pdf',
        'doc': 'application/msword', 'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'xls': 'application/vnd.ms-excel', 'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'txt': 'text/plain', 'csv': 'text/csv',
      }[e] ??
      'application/octet-stream';
}

Future<bool> confirmBox(String title, String text) async {
  final r = await openModal<bool>(
    (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(text, style: ts(size: 14)),
      const SizedBox(height: 16),
      Row(mainAxisAlignment: MainAxisAlignment.end, children: [
        Btn('Cancel', onTap: () => Navigator.of(ctx).pop(false)),
        const SizedBox(width: 8),
        Btn('Delete', kind: BtnKind.bad, onTap: () => Navigator.of(ctx).pop(true)),
      ]),
    ]),
    title: title,
    maxWidth: 420,
  );
  return r == true;
}

// ───────────────────────── round 84: Dispatch on the server ─────────────────────────
/// the chats of both groups, kept between visits: a chat opens at once with what it had and refreshes quietly
class OrderChatCache {
  static final Map<String, M> _c = {};
  static M? of(String grp) => _c[grp];
  static void put(String grp, List<M> rows, bool more, String party) => _c[grp] = {'rows': rows, 'more': more, 'party': party};
  static void clear() => _c.clear();
  /// loads a group's last messages in the background (after login / when the Dashboard cards come)
  static final _pf = <String, Future<void>>{}; // round 116: a group's messages asked once at a time
  static Future<void> prefetch(String grp) {
    if (_c.containsKey(grp)) return Future.value();
    return _pf[grp] ??= _prefetch(grp).whenComplete(() => _pf.remove(grp));
  }

  static Future<void> _prefetch(String grp) async {
    if (_c.containsKey(grp)) return;
    try {
      final d = asMap(await Api.api('/order-chat/$grp/messages', params: {'limit': 80}));
      _c.putIfAbsent(grp, () => {'rows': maps(d['rows']), 'more': d['more'] == true, 'party': str(asMap(d['group'])['party'])});
    } catch (_) {}
  }
}

/// the state of a message's Dispatch: '' (not pressed) | working | pending | done
String dState(M m) => str(asMap(m['dispatch'])['status']);

/// the AI conversation of one order (Pending: what is missing; answer it and the server goes on)
/// round 100 (tests): what a thread shows before the server answers
void seedDispatchState(String id, M state) => _DispatchThread.cache[id] = state;

Future<void> openDispatchThread(BuildContext context, M m, String grp) async {
  final phone = MediaQuery.sizeOf(context).width < 700;
  final w = _DispatchThread(id: str(m['id']), grp: grp, from: str(m['userName']), msg: m);
  if (phone) {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: C.card,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      // round 86: the input sits above the phone's navigation bar (and above the keyboard while typing)
      builder: (ctx) {
        final mq = MediaQuery.of(ctx);
        final kb = mq.viewInsets.bottom;
        final below = kb > 0 ? kb : mq.viewPadding.bottom + 12;
        return Padding(
          padding: EdgeInsets.only(bottom: below),
          child: SizedBox(height: math.min(mq.size.height * .9, mq.size.height - mq.viewPadding.top - below - 8), child: w),
        );
      },
    );
  } else {
    await showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: C.card,
        insetPadding: const EdgeInsets.all(24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: SizedBox(width: 680, height: math.min(760, MediaQuery.sizeOf(ctx).height - 48), child: w),
      ),
    );
  }
}

class _DispatchThread extends StatefulWidget {
  final String id, grp, from;
  final M msg;
  const _DispatchThread({required this.id, required this.grp, required this.from, required this.msg});
  static final Map<String, M> cache = {}; // round 85: a thread opens at once with what it showed last time
  @override
  State<_DispatchThread> createState() => _DispatchThreadState();
}

class _DispatchThreadState extends State<_DispatchThread> {
  M st = {};
  bool busy = false;
  // round 110: the mic types into the box and keeps listening through pauses; Send sends
  late final dict = Dictation(input, convert: voiceSentence)..addListener(_dictChanged);
  bool get listening => dict.active;
  void _dictChanged() {
    if (mounted) setState(() {});
  }
  String err = '';
  final input = TextEditingController();
  final scroll = ScrollController();
  final focus = FocusNode();
  StreamSubscription<LiveEvent>? sub;

  String get status => str(st['status']);

  @override
  void initState() {
    super.initState();
    // round 85: no loader – the last known state (or the message itself) shows at once, the server answer follows
    final ds = asMap(widget.msg['dispatch']);
    st = _DispatchThread.cache[widget.id] ?? {'status': str(ds['status']), 'challanNo': ds['challanNo'], 'challanId': ds['challanId'], 'view': const []};
    // round 106: Enter makes a new line (desktop and phone); only the Send button sends
    _get();
    // round 148 (desktop app): the keyboard starts in the order – on its main action (Dispatch / Create), else the box
    if (desktopApp) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (focusMainHook != null && focusMainHook!(context)) return;
        focus.requestFocus();
      });
    }
    sub = Live.events.listen((e) {
      if (e.type == 'chat' && str(e.data['id']) == widget.id && (str(e.data['type']) == 'state' || str(e.data['type']) == 'unlock' || str(e.data['type']) == 'gone') && !busy) _get();
    });
  }

  @override
  void dispose() {
    sub?.cancel();
    dict.dispose();
    input.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _end() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scroll.hasClients) scroll.animateTo(scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      });

  Future<void> _get() async {
    try {
      final d = asMap(await Api.api('/order-chat/messages/${widget.id}/dispatch'));
      if (!mounted) return;
      _DispatchThread.cache[widget.id] = d;
      setState(() {
        st = d;
        err = '';
      });
      _end();
    } catch (e) {
      if (mounted) setState(() => err = e is ApiError ? e.message : 'Could not load: $e');
    }
  }

  // Dispatch / Try Again from inside the thread (an order not sent to the AI yet, or changed after Pending)
  Future<void> _start() async {
    setState(() => st = {...st, 'status': 'working'});
    try {
      final d = asMap(await Api.api('/order-chat/messages/${widget.id}/dispatch', method: 'POST', body: {}));
      if (mounted) setState(() => st = {...st, ...d});
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not start: $e');
      _get();
    }
  }

  /// round 100: the challan is ready to save → its details are shown INSIDE the AI's last message of the thread, with
  /// Save as shown (or Checked – Save) and Make Any Changes right below it (no pop-up, no new screen)
  bool get _rcp => isReceiptGrp(widget.grp);
  bool get _canReview => status == 'pending' && st['canSave'] == true && st['form'] is Map;

  Future<void> _reviewDone(M? r, List<String> checks) async {
    if (r == null) return;
    final pr = r['print'] == true; // round 133: Create + Print
    if (r['action'] == 'save') await _reply({'confirm': true, if (checks.isNotEmpty) 'checked': true, if (pr) 'label': checks.isNotEmpty ? '✅ Checked – Create + Print' : '🖨️ Create + Print'}, print: pr);
    if (r['action'] == 'edits') await _reply({'confirm': true, 'checked': true, 'edits': r['edits'], 'label': pr ? '✏️ Changed the details – Create + Print' : '✏️ Changed the details – Create'}, print: pr);
  }

  /// the AI message bubble that holds the challan details and the two buttons
  Widget _reviewLine(M v, int i, bool working) {
    final checks = st['needCheck'] == true ? asList(st['checks']).map(str).toList() : <String>[];
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        key: const ValueKey('threadReviewCard'),
        constraints: const BoxConstraints(maxWidth: 620),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        decoration: BoxDecoration(color: C.mutedBg, borderRadius: const BorderRadius.only(topLeft: Radius.circular(14), topRight: Radius.circular(14), bottomLeft: Radius.circular(4), bottomRight: Radius.circular(14))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('AI', style: ts(size: 11.5, w: FontWeight.w700, color: C.vio)),
          const SizedBox(height: 2),
          Text(_rcp ? '📋 Please check the ${entryName(str(asMap(st['form'])['module'])).toLowerCase()}, then save' : '📋 Please check the challan, then save', style: ts(size: 13.5, w: FontWeight.w600)),
          const SizedBox(height: 8),
          if (_rcp && const ['Receipt', 'Payment', 'TransferMoney', 'GeneralEntry', 'Expense', 'Income'].contains(str(asMap(st['form'])['module'])))
            ReceiptReview(key: ValueKey('rreview-${widget.id}-$i'), form: asMap(st['form']), enabled: !working, onDone: (r) => _reviewDone(r, const []))
          else
          ChallanReview(
            key: ValueKey('review-${widget.id}-$i'),
            form: asMap(st['form']),
            checks: checks,
            source: str(asMap(widget.msg)['kind']) == 'text' ? 'order message' : 'photo',
            enabled: !working,
            onDone: (r) => _reviewDone(r, checks),
          ),
        ]),
      ),
    );
  }

  /// round 99: the lines the AI was not sure about are shown once more; the challan is saved only after "Yes, save"
  Future<void> _checkedSave(List<String> checks, {bool print = false}) async {
    final ok = await askConfirm(
      'Compare these with the photo before saving:\n${checks.take(10).map((c) => '• $c').join('\n')}${checks.length > 10 ? '\n… +${checks.length - 10}' : ''}\n\nIf something is wrong, press Cancel and type the correction or press Try Again.',
      title: 'Checked with the photo?',
      okText: 'Yes, save',
      danger: false,
    );
    if (ok) await _reply({'confirm': true, 'checked': true}, print: print);
  }

  Future<void> _reply(M body, {bool print = false}) async {
    if (busy || status == 'working' || status == 'done') return;
    setState(() {
      busy = true;
      st = {...st, 'status': 'working', 'view': [...asList(st['view']), {'role': 'user', 'text': str(body['label']).ifEmpty(str(body['text'])).ifEmpty(body['confirm'] == true ? (body['checked'] == true ? '✅ Checked – Create' : '✅ Create') : '🔄 Try again'), 'by': 'You'}], 'choices': null};
    });
    _end();
    try {
      final d = asMap(await Api.api('/order-chat/messages/${widget.id}/dispatch/reply', method: 'POST', body: body, timeout: const Duration(seconds: 240)));
      if (!mounted) return;
      _DispatchThread.cache[widget.id] = d;
      setState(() => st = d);
      if (str(d['status']) == 'done') {
        Toasts.push(_rcp ? 'Entry ${str(d['challanNo'])} saved' : 'Challan ${str(d['challanNo'])} created (Pending approval)', 'ok');
        // round 133: Create + Print – the new challan's print opens by itself, 2 copies
        if (print) printNewChallan(str(d['challanId']), str(d['challanNo']));
      }
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not send: $e');
      await _get();
    } finally {
      if (mounted) setState(() => busy = false);
      _end();
    }
  }

  void _send() {
    dict.stop(); // round 110: Send ends the listening
    final t = input.text.trim();
    if (t.isEmpty) return;
    input.clear();
    _reply({'text': t});
  }

  Widget _line(M v) {
    final me = str(v['role']) == 'user';
    final t = str(v['text']).replaceAll('**', '');
    return Align(
      alignment: me ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
        decoration: BoxDecoration(
          color: me ? C.acSoft : C.mutedBg,
          borderRadius: BorderRadius.only(topLeft: const Radius.circular(14), topRight: const Radius.circular(14), bottomLeft: Radius.circular(me ? 14 : 4), bottomRight: Radius.circular(me ? 4 : 14)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(me ? str(v['by']).ifEmpty('Order') : 'AI', style: ts(size: 11.5, w: FontWeight.w700, color: me ? C.acTx : C.vio)),
          const SizedBox(height: 2),
          SelectableText(t, style: ts(size: 13.5, height: 1.35)),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final view = maps(st['view']);
    final choices = asList(st['choices']).whereType<List>().toList();
    final working = status == 'working' || busy;
    final done = status == 'done';
    final head = Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: C.bd))),
      child: Row(children: [
        Tile(_rcp ? 'Wallet' : 'Truck', c: _rcp ? 'green' : widget.grp == 'sph' ? 'rose' : 'purple', box: 34, icon: 17, radius: 9),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_rcp ? 'Dispatch → ${st['form'] is Map ? entryName(str(asMap(st['form'])['module'])) : 'Entry'}' : 'Dispatch → Challan', style: ts(size: 15, w: FontWeight.w700)),
            Text('${_rcp ? 'Message' : 'Order'} from ${widget.from} · ${orderTitle(widget.grp)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 12, color: C.mu)),
          ]),
        ),
        IconBtn('X', tip: 'Close', onTap: () => Navigator.of(context).pop()),
      ]),
    );
    final banner = done
        ? Container(
            margin: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: C.okBg, border: Border.all(color: C.okBd), borderRadius: BorderRadius.circular(10)),
            child: Text(_rcp ? '✅ Entry ${str(st['challanNo'])} saved' : '✅ Challan ${str(st['challanNo'])} created · ID ${str(st['challanId']).split('-').first.toUpperCase()} · Pending approval', style: ts(size: 13.5, w: FontWeight.w700, color: C.ok)),
          )
        : const SizedBox.shrink();
    final first = <String, dynamic>{'role': 'user', 'by': widget.from, 'text': str(widget.msg['text']).ifEmpty(str(asMap(widget.msg['file'])['name']))};
    final notYet = status.isEmpty || status == 'retry';
    final list = Expanded(
      child: err.isNotEmpty && view.isEmpty
          ? Center(child: Text(err, style: ts(color: C.bad)))
          : ListView(
              controller: scroll,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              children: [
                if (view.isEmpty) _line(first),
                // round 100: the last AI message of a challan ready to save shows the challan itself, with its buttons
                for (var i = 0; i < view.length; i++)
                  if (i == view.length - 1 && _canReview && !working && str(view[i]['role']) != 'user') _reviewLine(view[i], i, working) else _line(view[i]),
                // round 86: party / product not understood → the whole list to search and pick (parties: Debtors / Creditors)
                if (!working && !done && status == 'pending' && st['pick'] is Map)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: PickList(
                      key: ValueKey('pick-${widget.id}-${view.length}'),
                      kind: str(asMap(st['pick'])['kind']),
                      open: false,
                      grouped: true,
                      hi: RegExp(r'\b(chuniye|kijiye|bataiye|likhiye|naam|ki|ka|hai)\b').hasMatch(str(view.isNotEmpty ? view.last['text'] : '')),
                      names: asMap(st['pick'])['names'] is List ? asList(asMap(st['pick'])['names']).map(str).toList() : null,
                      onPick: (n) => _reply({'text': n, 'label': n}),
                    ),
                  ),
                if (notYet && !working)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(status == 'retry' ? 'The message was changed. Press Try Again to make its ${_rcp ? 'entry' : 'challan'} with the new text.' : _rcp ? 'Press Dispatch to make the entry of this message (Receipt, Payment, Bank Transfer, General Entry, Expense or Income).' : 'Press Dispatch to make the challan of this order.', style: ts(size: 13, color: C.mu)),
                  ),
                if (working)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(children: [
                      const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 10),
                      Text('Working… ${str(st['by']).isNotEmpty && !busy ? '(${str(st['by'])})' : ''}', style: ts(size: 13, color: C.mu)),
                    ]),
                  ),
              ],
            ),
    );
    final actions = (!working && !done)
        ? Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              if (notYet) _SmallBtn(icon: status == 'retry' ? 'RotateCcw' : 'Truck', label: status == 'retry' ? 'Try Again' : 'Dispatch', primary: true, main: true, onTap: _start),
              // the AI's suggestions – one tap answers
              for (final c in choices) _SmallBtn(icon: 'Check', label: str(c.first), onTap: () => _reply({'text': str(c.length > 1 ? c[1] : c[0]), 'label': str(c.first)})),
              // round 99: a photo order with lines to check (the two readings did not agree, a row with no qty, rows missing):
                              // the button says so and tells the server the member compared them with the photo
                              // round 100: the confirmation window (all the challan details, Save as shown / Make Any Changes)
                              // round 100: with the challan shown in the AI message, its own buttons are there (no extra ones here)
                              if (st['canSave'] == true && !(st['form'] is Map && view.isNotEmpty && str(view.last['role']) != 'user'))
                                st['needCheck'] == true
                                    ? _SmallBtn(icon: 'CheckCircle', label: 'Checked – Save', primary: true, main: true, onTap: () => _checkedSave(asList(st['checks']).map(str).toList()))
                                    : _SmallBtn(icon: 'Save', label: 'Create', primary: true, main: true, onTap: () => _reply({'confirm': true})),
                              // round 133: Create + Print (2 copies)
                              if (!_rcp && st['canSave'] == true && !(st['form'] is Map && view.isNotEmpty && str(view.last['role']) != 'user'))
                                _SmallBtn(key: const ValueKey('threadCreatePrint'), icon: 'Printer', label: 'Create + Print', onTap: () => st['needCheck'] == true ? _checkedSave(asList(st['checks']).map(str).toList(), print: true) : _reply({'confirm': true, 'label': '🖨️ Create + Print'}, print: true)),
              // round 96: not sure what to do next (a GST / STP mode message, a question that is not clear …) → the AI reads
              // the whole order again from the start, in the mode the app is in now
              if (status == 'pending') _SmallBtn(key: const ValueKey('threadTryAgain'), icon: 'RotateCcw', label: 'Try Again', onTap: () => _reply({'again': true}), tip: 'Read the order again from the start'),
            ]),
          )
        : const SizedBox.shrink();
    final bar = done || notYet
        ? const SizedBox.shrink()
        : Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 14),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: C.bd))),
            child: Row(children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(color: C.bg, border: Border.all(color: C.bdIn), borderRadius: BorderRadius.circular(20)),
                  child: TextField(
                    controller: input,
                    focusNode: focus,
                    enabled: !working,
                    minLines: 1,
                    maxLines: 4,
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline, // round 106: Enter = new line
                    style: ts(size: 14),
                    decoration: InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: listening ? 'Listening… speak – pauses are fine, then press Send' : 'Type what is missing…',
                      hintStyle: ts(size: 14, color: listening ? C.bad : C.ph),
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      // round 96: the mic sits inside the box – speak, the words are written here, then press Send
                      suffixIconConstraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                      suffixIcon: Dictation.available
                          ? DictationMic(dict, disabled: working, box: 34, icon: 18, btnKey: const ValueKey('threadMic'))
                          : null,
                    ),
                    // round 106: no send on Enter – the Send button sends
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ListenableBuilder(
                listenable: input,
                builder: (_, _) {
                  final can = !working && input.text.trim().isNotEmpty;
                  return InkWell(mouseCursor: kClick, 
                    key: const ValueKey('threadSend'),
                    borderRadius: BorderRadius.circular(20),
                    onTap: can ? _send : null,
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: can ? C.ac : C.ac.withValues(alpha: .45), borderRadius: BorderRadius.circular(20)),
                      alignment: Alignment.center,
                      child: Ic('Send', size: 17, color: Colors.white, stroke: 2),
                    ),
                  );
                },
              ),
            ]),
          );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [head, banner, list, actions, bar]);
  }
}

/// round 167: the text the Copy button of an order message copies – the message as typed (never trimmed inside, so
/// line breaks and spacing stay), else the caption(s) of its photo / file
String copyTextOf(M m) {
  final t = str(m['text']);
  if (t.trim().isNotEmpty) return t;
  final f = m['file'] is Map ? asMap(m['file']) : const <String, dynamic>{};
  final caps = [str(f['caption']), for (final p in maps(m['photos'])) str(p['caption'])].where((c) => c.trim().isNotEmpty).toList();
  return caps.join('\n');
}

/// round 179: the small badge on a chat message that came in from WhatsApp (MSG91 inbound webhook)
class WaBadge extends StatelessWidget {
  final bool fwd;
  const WaBadge({super.key, this.fwd = false});
  static const green = Color(0xFF128C4A);
  @override
  Widget build(BuildContext context) => Tooltip(
        message: fwd ? 'Forwarded on WhatsApp to the shop\'s number' : 'Sent on WhatsApp to the shop\'s number',
        child: Container(
          key: const ValueKey('waBadge'),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
          decoration: BoxDecoration(color: const Color(0x1A25D366), borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0x6625D366))),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Ic('MessageCircle', size: 11, color: green),
            const SizedBox(width: 3),
            Text(fwd ? 'WhatsApp · Forwarded' : 'WhatsApp', style: ts(size: 10.5, w: FontWeight.w700, color: green)),
          ]),
        ),
      );
}
