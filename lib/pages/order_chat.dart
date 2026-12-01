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
import '../core/logic.dart' show istOf, istTime, istNow, ymd, fmtD;
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/voice_dialog.dart' show listenDesktop;
import '../ui/widgets.dart';
import 'assistant.dart' show AiChat, showImagePreview;
import 'common.dart';

const ORDER_GROUPS = {'Pending Orders': 'pending', 'SPH Orders': 'sph'};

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
  M? staged; // {name, mime, bytes}
  bool _atBottom = true, _newBelow = false;

  String get grp => widget.grp;
  String get title => grp == 'sph' ? 'SPH Orders' : 'Pending Orders';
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
    focus.onKeyEvent = (n, e) {
      if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.enter && !HardwareKeyboard.instance.isShiftPressed && !isPhone(context)) {
        Future.delayed(const Duration(milliseconds: 40), () {
          if (mounted) _send();
        });
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    };
    _load(around: str(widget.a.nav?['msg']).ifEmpty(''));
  }

  @override
  void dispose() {
    sub?.cancel();
    _readT?.cancel();
    input.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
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
      if (_mine.remove(id) && str(d['reason']) == 'dispatched') Toasts.push('Challan ${str(d['challanNo'])} created (Pending approval)', 'ok');
      setState(() => rows = rows.where((r) => r['id'] != id).toList());
      if (had && str(d['reason']) == 'dispatched' && str(d['by']) != str(ctl.me?['name'])) {
        notify('${str(d['by']).ifEmpty('A member')} dispatched an order → challan ${str(d['challanNo'])} (Pending)', 'info');
      }
    }
  }

  void _toEnd() {
    if (!scroll.hasClients) return;
    _newBelow = false;
    scroll.animateTo(0, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
  }

  // ── sending ──
  // round 83/84: the mic of the input bar – speak, and the words are sent as a message at once
  bool listening = false;
  Future<void> _voice() async {
    if (listening || sending) return;
    setState(() => listening = true);
    try {
      final said = Voice.isDesktop ? await listenDesktop(prompt: 'Speak the order') : await Voice.listen(prompt: 'Speak the order');
      final t = (said ?? '').trim();
      if (t.isNotEmpty && mounted) {
        // round 84: what was heard is sent at once (no Send press needed)
        final old = input.text.trim();
        input.text = old.isEmpty ? t : '$old $t';
        await _send();
      }
    } on VoiceError catch (e) {
      notify(e.message);
    } catch (_) {
      notify('Could not hear you. Please try again or type the order.');
    } finally {
      if (mounted) setState(() => listening = false);
    }
  }

  // round 85: the message shows at once (no spinner on the Send button); the server call runs in the background
  Future<void> _send() async {
    final t = input.text.trim();
    final f = staged;
    if (t.isEmpty && f == null) return;
    final tmp = 'tmp-${DateTime.now().microsecondsSinceEpoch}';
    final local = <String, dynamic>{
      'id': tmp, 'grp': grp, 'userId': myId, 'userName': str(ctl.me?['name']), 'kind': f == null ? 'text' : (str(f['mime']).startsWith('image/') ? 'image' : 'doc'),
      'text': t, if (f != null) 'file': {'name': f['name'], 'mime': f['mime'], 'size': (f['bytes'] as Uint8List).length},
      'createdAt': DateTime.now().toUtc().toIso8601String(), 'sending': true,
    };
    if (f != null) OrderFiles._cache[tmp] = f['bytes'] as Uint8List;
    setState(() {
      rows = [...rows, local];
      input.clear();
      staged = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd());
    if (!isPhone(context)) focus.requestFocus();
    try {
      final body = <String, dynamic>{
        'text': t,
        if (f != null) 'file': {'name': f['name'], 'mime': f['mime'], 'data': 'data:${f['mime']};base64,${base64Encode(f['bytes'] as Uint8List)}'},
      };
      final m = asMap(await Api.api('/order-chat/$grp/messages', method: 'POST', body: body, timeout: const Duration(seconds: 120)));
      if (f != null && m['id'] != null) OrderFiles._cache[str(m['id'])] = f['bytes'] as Uint8List;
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
        staged ??= f;
      });
      notify(e is ApiError ? e.message : 'Could not send: $e');
    }
  }

  Future<void> _attach({bool camera = false}) async {
    try {
      String name, mime;
      Uint8List bytes;
      if (camera) {
        final x = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1600, maxHeight: 1600, imageQuality: 80);
        if (x == null) return;
        bytes = await x.readAsBytes();
        final n = istNow();
        name = 'Photo ${n.hour.toString().padLeft(2, '0')}-${n.minute.toString().padLeft(2, '0')}.jpg';
        mime = 'image/jpeg';
      } else {
        final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'pdf', 'doc', 'docx', 'xls', 'xlsx', 'txt', 'csv'], dialogTitle: 'Photo or document');
        final f = r.firstOrNull;
        if (f == null) return;
        name = f.name;
        bytes = Uint8List.fromList(await f.readAsBytes());
        mime = mimeOf(name);
      }
      if (mime.startsWith('image/') && bytes.length > 600 * 1024) {
        final small = await AiChat.shrinkPhoto(bytes); // same as the AI Assistant: 1600 px, JPEG 80
        if (small != null) {
          bytes = small;
          mime = 'image/jpeg';
          if (!RegExp(r'\.jpe?g$', caseSensitive: false).hasMatch(name)) name = '${name.replaceFirst(RegExp(r'\.[^.]+$'), '')}.jpg';
        }
      }
      if (bytes.length > 10 * 1024 * 1024) return notify('The file is larger than 10 MB');
      setState(() => staged = {'name': name, 'mime': mime, 'bytes': bytes});
    } catch (e) {
      notify(camera ? 'Could not open the camera: $e' : 'Could not read the file');
    }
  }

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
        ListTile(leading: Ic('FileText', size: 18, color: C.acTx), title: const Text('Photo / document from the phone'), onTap: () {
          Navigator.of(ctx).pop();
          _attach();
        }),
      ]),
      title: 'Send a photo or document',
      maxWidth: 380,
    );
  }

  // ── actions on a message ──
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
    final t = await openModal<String>(
      (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(controller: c, autofocus: true, minLines: 2, maxLines: 8, style: ts(size: 14), decoration: InputDecoration(border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)), hintText: 'Message')),
        const SizedBox(height: 14),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          Btn('Cancel', onTap: () => Navigator.of(ctx).pop()),
          const SizedBox(width: 8),
          Btn.primary('Save', icon: 'Save', onTap: () => Navigator.of(ctx).pop(c.text.trim())),
        ]),
      ]),
      title: 'Edit message',
      maxWidth: 520,
    );
    if (t == null || t == str(m['text']).trim()) return;
    if (t.isEmpty && m['file'] == null) return notify('Type the message');
    final pend = dState(m) == 'pending';
    _put({...m, 'text': t, 'edited': true, if (pend) 'dispatch': {...asMap(m['dispatch']), 'status': 'retry'}});
    try {
      final d = asMap(await Api.api('/order-chat/messages/${m['id']}', method: 'PUT', body: {'text': t}));
      _put(d);
    } catch (e) {
      _put(m);
      notify(e is ApiError ? e.message : 'Could not save the change');
    }
  }

  Future<void> _openFile(M m) async {
    final f = asMap(m['file']);
    try {
      final b = await OrderFiles.bytes(str(m['id']));
      if (!mounted) return;
      if (str(f['mime']).startsWith('image/')) {
        await showImagePreview(context, bytes: b, title: str(f['name']));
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
    setState(() => rows = [for (final r in rows) if (r['id'] == id) msg else r]);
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

  Widget _bubble(M m, bool phone) {
    final mine = str(m['userId']) == myId;
    final lock = m['lock'] is Map ? asMap(m['lock']) : null;
    final lockedByMe = lock != null && str(lock['by']) == myId;
    final f = m['file'] is Map ? asMap(m['file']) : null;
    final img = str(m['kind']) == 'image' && f != null;
    final id = str(m['id']);
    final light = hi == id;
    // round 87: every member of the group can edit and delete any message (not while it is being dispatched)
    final canDelete = lock == null && dState(m) != 'done' && dState(m) != 'working' && m['sending'] != true;
    // round 87: every message box takes the whole width of the chat (like WhatsApp), all the same size; a small gap on
    // one side shows whose it is (mine on the right, the others on the left)
    final side = phone ? 28.0 : 64.0;
    final ds = asMap(m['dispatch']), dst = str(ds['status']);
    final Widget dispatchBtn = dst == 'done'
        ? InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => _thread(m),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(color: C.okBg, border: Border.all(color: C.okBd), borderRadius: BorderRadius.circular(10)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text('✅ Challan ${str(ds['challanNo'])}', style: ts(size: 12.5, w: FontWeight.w700, color: C.ok)),
                Text('ID ${str(ds['challanId']).split('-').first.toUpperCase()} · by ${str(ds['by']).ifEmpty('–')}', style: ts(size: 11, color: C.mu)),
              ]),
            ),
          )
        : dst == 'working'
            ? _SmallBtn(icon: 'Clock', label: lockedByMe || str(ds['by']) == str(ctl.me?['name']) ? 'Working…' : 'Working… (${str(ds['by']).ifEmpty('someone')})', onTap: null)
            : dst == 'pending'
                ? _SmallBtn(icon: 'AlertTriangle', label: 'Pending', warn: true, onTap: () => _dispatch(m), tip: str(ds['note']).replaceAll('**', '').ifEmpty('Open to see what is missing'))
                : dst == 'retry'
                    ? _SmallBtn(icon: 'RotateCcw', label: 'Try Again', primary: true, onTap: () => _dispatch(m), tip: 'The message was changed – send it to the AI again')
                : m['sending'] == true
                    ? _SmallBtn(icon: 'Clock', label: 'Sending…', onTap: null)
                : lock == null
                    ? _SmallBtn(icon: 'Truck', label: 'Dispatch', primary: true, onTap: () => _dispatch(m))
                    : _SmallBtn(icon: 'Lock', label: lockedByMe ? 'You are dispatching' : '${str(lock['name']).ifEmpty('Someone')} is dispatching', onTap: null);
    final body = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: Text(mine ? 'You' : str(m['userName']), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 12.5, w: FontWeight.w700, color: mine ? C.acTx : C.vio))),
        const SizedBox(width: 8),
        Text(istTime(m['createdAt']) + (m['edited'] == true ? ' · edited' : ''), style: ts(size: 11, color: C.mu)),
      ]),
      if (img) ...[
        const SizedBox(height: 6),
        _OrderImage(id: id, onTap: () => _openFile(m)),
      ] else if (f != null) ...[
        const SizedBox(height: 6),
        InkWell(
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
        if (canDelete) _SmallBtn(icon: 'Pencil', label: phone ? '' : 'Edit', onTap: () => _edit(m), tip: 'Edit this message'),
        if (canDelete) _SmallBtn(icon: 'Trash', label: phone ? '' : 'Delete', onTap: () => _delete(m), tip: 'Delete this message'),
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
          color: light ? C.warnBg : (mine ? C.acSoft : C.card),
          borderRadius: BorderRadius.only(topLeft: const Radius.circular(14), topRight: const Radius.circular(14), bottomLeft: Radius.circular(mine ? 14 : 4), bottomRight: Radius.circular(mine ? 4 : 14)),
          border: Border.all(color: light ? C.warn : (lock != null ? C.bdIn : C.bd), width: light ? 2 : 1),
        ),
        child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: () => _thread(m), child: body), // round 85: tap → its AI thread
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
                        Tile('MessageCircle', c: grp == 'sph' ? 'purple' : 'teal', box: 48, icon: 22),
                        const SizedBox(height: 10),
                        Text('No orders here yet', style: ts(w: FontWeight.w700, size: 15)),
                        const SizedBox(height: 4),
                        Text('Send an order as a message, photo or PDF. Anyone can press Dispatch on it to make its challan with the AI Assistant.', textAlign: TextAlign.center, style: ts(size: 13, color: C.mu)),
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
    final f = staged;
    final stagedRow = f == null
        ? null
        : Container(
            padding: EdgeInsets.fromLTRB(phone ? 10 : 16, 8, phone ? 8 : 12, 0),
            color: C.card,
            child: Row(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: str(f['mime']).startsWith('image/')
                    ? Image.memory(f['bytes'] as Uint8List, width: 48, height: 48, fit: BoxFit.cover, cacheWidth: 140)
                    : Container(width: 48, height: 48, color: C.mutedBg, alignment: Alignment.center, child: Ic('FileText', size: 22, color: C.acTx)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(str(f['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 13.5, w: FontWeight.w600)),
                  Text('${sizeOf((f['bytes'] as Uint8List).length)} · add a message (optional) and press Send', style: ts(size: 12, color: C.mu)),
                ]),
              ),
              IconBtn('X', tip: 'Remove', onTap: sending ? null : () => setState(() => staged = null)),
            ]),
          );
    final bar = Container(
      padding: EdgeInsets.fromLTRB(phone ? 8 : 14, 10, phone ? 8 : 14, 10),
      decoration: BoxDecoration(color: C.card, border: Border(top: BorderSide(color: C.bd))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Tooltip(
          message: 'Send a photo or document',
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: sending ? null : _attachMenu,
            child: Container(width: 40, height: 40, decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(20)), alignment: Alignment.center, child: Ic('Paperclip', size: 19, color: C.acTx, stroke: 2)),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(color: C.bg, border: Border.all(color: C.bdIn), borderRadius: BorderRadius.circular(20)),
            child: TextField(
              controller: input,
              focusNode: focus,
              minLines: 1,
              maxLines: 5,
              enabled: !sending,
              textInputAction: phone ? TextInputAction.newline : TextInputAction.send,
              style: ts(size: 14.5),
              decoration: InputDecoration(isDense: true, border: InputBorder.none, hintText: staged != null ? 'Add a message with it (optional)…' : 'Type an order…', hintStyle: ts(size: 14, color: C.ph), contentPadding: const EdgeInsets.symmetric(vertical: 10)),
              onSubmitted: (_) => _send(),
            ),
          ),
        ),
        const SizedBox(width: 8),
        ListenableBuilder(
          listenable: input,
          builder: (_, __) {
            final can = !sending && (input.text.trim().isNotEmpty || staged != null);
            // round 83: empty box (and no file) → the Mic button; as soon as there is text → the Send button
            if (!sending && input.text.trim().isEmpty && staged == null && Voice.available) {
              return Tooltip(
                message: listening ? 'Listening…' : 'Speak the order',
                child: InkWell(
                  key: const ValueKey('orderMic'),
                  borderRadius: BorderRadius.circular(20),
                  onTap: listening ? null : _voice,
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(color: listening ? C.bad : C.ac, borderRadius: BorderRadius.circular(20)),
                    alignment: Alignment.center,
                    child: listening ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : Ic('Mic', size: 18, color: Colors.white, stroke: 2),
                  ),
                ),
              );
            }
            return Tooltip(
              message: 'Send',
              child: InkWell(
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
          Tile('MessageCircle', c: grp == 'sph' ? 'purple' : 'teal', box: 42, icon: 20),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (!phone) Text(title, style: ts(size: Z.fsH - 1, w: FontWeight.w700)),
            Text(
              grp == 'sph' ? 'Customer: ${party.ifEmpty('SPH 31/10/2026')} · Dispatch makes the challan for this customer' : 'All Admins and Managers · press Dispatch on an order to make its challan',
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
                  Positioned.fill(child: Container(color: C.bg.withValues(alpha: .5), child: list)),
                  if (!_atBottom && rows.isNotEmpty)
                    Positioned(
                      right: 14,
                      bottom: 12,
                      child: Material(
                        color: C.card,
                        elevation: 3,
                        shape: const StadiumBorder(),
                        child: InkWell(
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
                ? InkWell(onTap: onTap, child: Image.memory(s.data!, fit: BoxFit.cover, cacheWidth: 520))
                : Container(
                    color: C.mutedBg,
                    alignment: Alignment.center,
                    child: s.hasError ? Text('Photo could not be loaded', style: ts(size: 12, color: C.mu)) : const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
          ),
        ),
      );
}

class _SmallBtn extends StatelessWidget {
  final String icon, label;
  final bool primary, warn;
  final VoidCallback? onTap;
  final String? tip;
  const _SmallBtn({required this.icon, required this.label, this.primary = false, this.warn = false, this.onTap, this.tip});
  @override
  Widget build(BuildContext context) {
    final off = onTap == null;
    final fg = off ? C.mu : (primary || warn ? Colors.white : C.tx2);
    final w = InkWell(
      borderRadius: BorderRadius.circular(99),
      onTap: onTap,
      child: Container(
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
  static Future<void> prefetch(String grp) async {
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
  bool busy = false, listening = false;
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
    // round 85: desktop – Enter sends, Shift+Enter makes a new line
    focus.onKeyEvent = (n, e) {
      if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.enter && !HardwareKeyboard.instance.isShiftPressed && !isPhone(context)) {
        Future.delayed(const Duration(milliseconds: 40), () {
          if (mounted) _send();
        });
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    };
    _get();
    sub = Live.events.listen((e) {
      if (e.type == 'chat' && str(e.data['id']) == widget.id && (str(e.data['type']) == 'state' || str(e.data['type']) == 'unlock' || str(e.data['type']) == 'gone') && !busy) _get();
    });
  }

  @override
  void dispose() {
    sub?.cancel();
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

  Future<void> _reply(M body) async {
    if (busy || status == 'working' || status == 'done') return;
    setState(() {
      busy = true;
      st = {...st, 'status': 'working', 'view': [...asList(st['view']), {'role': 'user', 'text': str(body['label']).ifEmpty(str(body['text'])).ifEmpty(body['confirm'] == true ? '✅ Save as shown' : '🔄 Try again'), 'by': 'You'}], 'choices': null};
    });
    _end();
    try {
      final d = asMap(await Api.api('/order-chat/messages/${widget.id}/dispatch/reply', method: 'POST', body: body, timeout: const Duration(seconds: 240)));
      if (!mounted) return;
      _DispatchThread.cache[widget.id] = d;
      setState(() => st = d);
      if (str(d['status']) == 'done') Toasts.push('Challan ${str(d['challanNo'])} created (Pending approval)', 'ok');
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not send: $e');
      await _get();
    } finally {
      if (mounted) setState(() => busy = false);
      _end();
    }
  }

  void _send() {
    final t = input.text.trim();
    if (t.isEmpty) return;
    input.clear();
    _reply({'text': t});
  }

  Future<void> _voice() async {
    if (listening) return;
    setState(() => listening = true);
    try {
      final said = Voice.isDesktop ? await listenDesktop(prompt: 'Speak your answer') : await Voice.listen(prompt: 'Speak your answer');
      final t = (said ?? '').trim();
      if (t.isNotEmpty && mounted) _reply({'text': t}); // round 84: sent as soon as it is heard
    } on VoiceError catch (e) {
      notify(e.message);
    } catch (_) {
      notify('Could not hear you. Please try again or type.');
    } finally {
      if (mounted) setState(() => listening = false);
    }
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
        Tile('Truck', c: widget.grp == 'sph' ? 'rose' : 'purple', box: 34, icon: 17, radius: 9),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Dispatch → Challan', style: ts(size: 15, w: FontWeight.w700)),
            Text('Order from ${widget.from} · ${widget.grp == 'sph' ? 'SPH Orders' : 'Pending Orders'}', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 12, color: C.mu)),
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
            child: Text('✅ Challan ${str(st['challanNo'])} created · ID ${str(st['challanId']).split('-').first.toUpperCase()} · Pending approval', style: ts(size: 13.5, w: FontWeight.w700, color: C.ok)),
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
                for (final v in view) _line(v),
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
                    child: Text(status == 'retry' ? 'The message was changed. Press Try Again to make its challan with the new text.' : 'Press Dispatch to make the challan of this order.', style: ts(size: 13, color: C.mu)),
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
              if (notYet) _SmallBtn(icon: status == 'retry' ? 'RotateCcw' : 'Truck', label: status == 'retry' ? 'Try Again' : 'Dispatch', primary: true, onTap: _start),
              // the AI's suggestions – one tap answers
              for (final c in choices) _SmallBtn(icon: 'Check', label: str(c.first), onTap: () => _reply({'text': str(c.length > 1 ? c[1] : c[0]), 'label': str(c.first)})),
              if (st['canSave'] == true) _SmallBtn(icon: 'Save', label: 'Save as shown', primary: true, onTap: () => _reply({'confirm': true})),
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
                    style: ts(size: 14),
                    decoration: InputDecoration(isDense: true, border: InputBorder.none, hintText: 'Type what is missing…', hintStyle: ts(size: 14, color: C.ph), contentPadding: const EdgeInsets.symmetric(vertical: 10)),
                    onSubmitted: (_) => _send(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ListenableBuilder(
                listenable: input,
                builder: (_, __) {
                  final mic = input.text.trim().isEmpty && Voice.available;
                  return InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: working ? null : (mic ? _voice : _send),
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(color: working ? C.ac.withValues(alpha: .45) : (listening ? C.bad : C.ac), borderRadius: BorderRadius.circular(20)),
                      alignment: Alignment.center,
                      child: Ic(mic ? 'Mic' : 'Send', size: 17, color: Colors.white, stroke: 2),
                    ),
                  );
                },
              ),
            ]),
          );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [head, banner, list, actions, bar]);
  }
}
