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
import '../core/api.dart';
import '../core/js.dart';
import '../core/live.dart';
import '../core/voice.dart';
import '../core/logic.dart' show istOf, istTime, istNow, ymd, fmtD, isAdmin;
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/voice_dialog.dart' show listenDesktop;
import '../ui/widgets.dart';
import 'assistant.dart' show AiChat, AssistantPage, showImagePreview;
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
    setState(() {
      loading = true;
      err = '';
    });
    try {
      final d = asMap(await Api.api('/order-chat/$grp/messages', params: {if (around.isNotEmpty) 'around': around, 'limit': 80}));
      rows = maps(d['rows']);
      more = d['more'] == true;
      party = str(asMap(d['group'])['party']).ifEmpty(party);
      loading = false;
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
        err = e is ApiError ? e.message : 'Could not load the chat: $e';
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
      setState(() {
        rows = [...rows, m];
        if (!_atBottom && str(m['userId']) != myId) _newBelow = true;
      });
      if (_atBottom || str(m['userId']) == myId) WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd());
      _markRead();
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
  // round 83: the mic of the input bar – speak, the words go into the box to check / edit, then Send
  bool listening = false;
  Future<void> _voice() async {
    if (listening || sending) return;
    setState(() => listening = true);
    try {
      final said = Voice.isDesktop ? await listenDesktop(prompt: 'Speak the order') : await Voice.listen(prompt: 'Speak the order');
      final t = (said ?? '').trim();
      if (t.isNotEmpty && mounted) {
        final old = input.text.trim();
        input.text = old.isEmpty ? t : '$old $t';
        input.selection = TextSelection.collapsed(offset: input.text.length);
        focus.requestFocus();
      }
    } on VoiceError catch (e) {
      notify(e.message);
    } catch (_) {
      notify('Could not hear you. Please try again or type the order.');
    } finally {
      if (mounted) setState(() => listening = false);
    }
  }

  Future<void> _send() async {
    final t = input.text.trim();
    final f = staged;
    if ((t.isEmpty && f == null) || sending) return;
    setState(() => sending = true);
    try {
      final body = <String, dynamic>{
        'text': t,
        if (f != null) 'file': {'name': f['name'], 'mime': f['mime'], 'data': 'data:${f['mime']};base64,${base64Encode(f['bytes'] as Uint8List)}'},
      };
      final m = asMap(await Api.api('/order-chat/$grp/messages', method: 'POST', body: body, timeout: const Duration(seconds: 120)));
      input.clear();
      staged = null;
      if (f != null && m['id'] != null) OrderFiles._cache[str(m['id'])] = f['bytes'] as Uint8List;
      if (!rows.any((r) => r['id'] == m['id'])) rows = [...rows, m];
      WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd());
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not send: $e');
    }
    if (mounted) setState(() => sending = false);
    if (!isPhone(context)) focus.requestFocus();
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
    try {
      await Api.api('/order-chat/messages/${m['id']}', method: 'DELETE');
      setState(() => rows = rows.where((r) => r['id'] != m['id']).toList());
    } catch (e) {
      notify(e is ApiError ? e.message : 'Could not delete');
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

  Future<void> _dispatch(M m) => startDispatch(m, grp, party: party, onChange: (fn) {
        if (mounted) setState(fn);
      }, rows: () => rows, setRows: (v) => rows = v);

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
    final canDelete = (mine || isAdmin(ctl.me)) && lock == null;
    final maxW = phone ? MediaQuery.sizeOf(context).width * .82 : 520.0;
    final dispatchBtn = lock == null
        ? _SmallBtn(icon: 'Truck', label: 'Dispatch', primary: true, onTap: () => _dispatch(m))
        : _SmallBtn(icon: 'Lock', label: lockedByMe ? 'You are dispatching' : '${str(lock['name']).ifEmpty('Someone')} is dispatching${lock['saving'] == true ? ' (saving)' : ''}', onTap: null);
    final body = Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: Text(mine ? 'You' : str(m['userName']), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 12.5, w: FontWeight.w700, color: mine ? C.acTx : C.vio))),
        const SizedBox(width: 8),
        Text(istTime(m['createdAt']), style: ts(size: 11, color: C.mu)),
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
        SelectableText(str(m['text']), style: ts(size: 14, height: 1.35)),
      ],
      const SizedBox(height: 8),
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        dispatchBtn,
        if (canDelete) _SmallBtn(icon: 'Trash', label: phone ? '' : 'Delete', onTap: () => _delete(m), tip: 'Delete this message'),
      ]),
    ]);
    return Align(
      key: keys.putIfAbsent(id, () => GlobalKey()),
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 400),
        constraints: BoxConstraints(maxWidth: maxW),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        decoration: BoxDecoration(
          color: light ? C.warnBg : (mine ? C.acSoft : C.card),
          borderRadius: BorderRadius.only(topLeft: const Radius.circular(14), topRight: const Radius.circular(14), bottomLeft: Radius.circular(mine ? 14 : 4), bottomRight: Radius.circular(mine ? 4 : 14)),
          border: Border.all(color: light ? C.warn : (lock != null ? C.bdIn : C.bd), width: light ? 2 : 1),
        ),
        child: body,
      ),
    );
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
    final list = loading
        ? const Center(child: Loader(label: 'Loading messages…'))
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
  final bool primary;
  final VoidCallback? onTap;
  final String? tip;
  const _SmallBtn({required this.icon, required this.label, this.primary = false, this.onTap, this.tip});
  @override
  Widget build(BuildContext context) {
    final off = onTap == null;
    final fg = off ? C.mu : (primary ? Colors.white : C.tx2);
    final w = InkWell(
      borderRadius: BorderRadius.circular(99),
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: label.isEmpty ? 8 : 11, vertical: 5),
        decoration: BoxDecoration(
          color: off ? C.mutedBg : (primary ? C.ac : C.card),
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: off ? C.bd : (primary ? C.ac : C.bdIn)),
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

// ───────────────────────── Dispatch → AI Assistant ─────────────────────────
/// Dispatch one message: hold it (the others' buttons go off at once), open the AI Assistant in a sheet with the
/// message, keep the hold alive while the sheet is open, and let it go when the sheet closes without a challan.
Future<void> startDispatch(M m, String grp, {String party = '', required void Function(VoidCallback fn) onChange, required List<M> Function() rows, required void Function(List<M>) setRows}) async {
  final id = str(m['id']);
  M start;
  try {
    start = asMap(await Api.api('/order-chat/messages/$id/dispatch', method: 'POST', body: {}));
  } catch (e) {
    notify(e is ApiError ? e.message : 'Could not start the dispatch: $e');
    return;
  }
  final fixed = str(asMap(start['party'])['name']).ifEmpty(party);
  onChange(() => setRows([for (final r in rows()) r['id'] == id ? {...r, 'lock': asMap(start['msg'])['lock']} : r]));
  final chat = AiChat.forDispatch({'msgId': id});
  var done = false, lost = false;
  final secs = n0(start['lockSeconds']).toInt();
  final every = Duration(seconds: secs > 30 ? (secs / 3).floor().clamp(10, 25) : 20);
  final ping = Timer.periodic(every, (_) async {
    try {
      await Api.api('/order-chat/messages/$id/dispatch/ping', method: 'POST', body: {});
    } catch (e) {
      if (e is ApiError && e.status == 409 || e is ApiError && e.status == 410) {
        lost = true;
        notify(e.message);
      }
    }
  });
  BuildContext? sheetCtx;
  void close() {
    final c = sheetCtx;
    if (c != null && c.mounted && Navigator.of(c).canPop()) Navigator.of(c).pop();
  }

  chat.onDispatched = (info) {
    done = true;
    ping.cancel();
    onChange(() => setRows(rows().where((r) => r['id'] != id).toList()));
    notify('Challan ${str(info['challanNo'])} created (Pending) ✅ – the order is removed from the chat', 'ok');
    Future.delayed(const Duration(milliseconds: 1600), close);
  };
  chat.onLost = (info) {
    lost = true;
    ping.cancel();
  };

  // what the AI gets first: the text, or the photo / PDF (same as attaching it in the AI Assistant)
  Future<void> kick() async {
    final f = asMap(m['file']);
    if (m['file'] is Map && _readable(m)) {
      try {
        final b = await OrderFiles.bytes(id);
        await chat.stage(str(f['name']).ifEmpty('order'), b, str(f['mime']));
      } catch (e) {
        notify(e is ApiError ? e.message : 'Could not load the file: $e');
      }
    } else if (m['file'] is Map) {
      chat.view = [...chat.view, {'role': 'info', 'text': '📄 **${str(f['name'])}** – the AI can read photos and PDFs only. Type the order details below (party, products, qty).'}];
    }
    chat.send(dispatchPrompt(m, grp, party: fixed));
  }

  final who = str(m['userName']);
  final sub = grp == 'sph'
      ? 'Order from $who · Customer: ${fixed.ifEmpty('SPH 31/10/2026')} (fixed) · saved as Pending'
      : 'Order from $who · the AI asks only what is missing · saved as Pending';
  Widget page(BuildContext ctx) {
    sheetCtx = ctx;
    return AssistantPage(const PageArgs(), chat: chat, title: 'Dispatch → Challan', subtitle: sub, onClose: () => Navigator.of(ctx).pop());
  }

  WidgetsBinding.instance.addPostFrameCallback((_) => kick());
  final phone = MediaQuery.sizeOf(rootCtx).width < 700;
  if (phone) {
    await showModalBottomSheet(
      context: rootCtx,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: true,
      enableDrag: false, // the chat scrolls inside; close with ✕ or Back
      backgroundColor: C.card,
      barrierColor: C.overlay,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: SizedBox(height: MediaQuery.sizeOf(ctx).height * .9, child: Padding(padding: const EdgeInsets.only(top: 10), child: page(ctx))),
      ),
    );
  } else {
    await showDialog(
      context: rootCtx,
      barrierColor: C.overlay,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        backgroundColor: C.card,
        insetPadding: const EdgeInsets.all(24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: SizedBox(width: 760, height: MediaQuery.sizeOf(ctx).height * .86, child: Padding(padding: const EdgeInsets.only(top: 12), child: page(ctx))),
      ),
    );
  }
  ping.cancel();
  if (!done && !lost) {
    // closed without a challan → the order is free again for everyone
    try {
      await Api.api('/order-chat/messages/$id/dispatch/release', method: 'POST', body: {});
    } catch (_) {}
    onChange(() => setRows([for (final r in rows()) r['id'] == id ? {...r, 'lock': null} : r]));
  }
}
