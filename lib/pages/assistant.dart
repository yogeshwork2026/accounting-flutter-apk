// Round 25: the AI Assistant, ported from the React website (src/ai/Assistant.jsx).
// Same backend as the website: POST /api/ai/chat (Gemini + the app's own tools, run on the server with the
// user's real permissions), /api/ai/pdf (supplier bill → purchase form), /api/ai/conversations (saved chats)
// and /api/ai/config (round 25: is the AI set up, and the quick-start chips this user may use).
//
// The chat keeps its state while you open other pages (the AI can open a page for you; come back with the
// AI button and the chat is still there). Replies can carry:
//   • a table   (show / list / report requests)  → scrollable table, PDF export, "Open page", row buttons
//   • a form    (create / edit requests)          → fields filled with what the AI understood; fill the rest
//   • a pending action                            → a confirm card; nothing is saved until you press Yes / type "yes"
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../app/ctl.dart';
import '../core/api.dart';
import '../core/js.dart';
import '../core/logic.dart' show money, numStr, istNow, istOf;
import '../core/voice.dart' show voiceSentence, voiceNumber;
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'common.dart';

const _WELCOME = "👋 **Welcome to your AI Accounting Assistant!**\nAsk me about your stock, challans, parties, payments and reports, or tell me what to create. I only help with this app.";
// round 33: only the 3–4 most useful chips (the server sends the ones this user may use, in this order)
const _SUGGESTIONS = ['+ Create Challan', "Today's business summary", 'Show pending challans', 'Check stock balance'];

// typed / spoken confirmation words (English + Hinglish), same as the website
final _yesWords = RegExp(
  r'^\s*(?:(?:yes|y|yeah|yep|yup|ok|okay|okk|k|confirm|confirmed|save|it|done|haan|han|ha|haa|hn|ji|jee|theek|thik|hai|he|sahi|correct|sure|proceed|go|ahead|please|pls|kar|kr|do|karo|kro|de|dijiye|kardo|krdo|bilkul|right)[\s,.!]*)+$',
  caseSensitive: false,
);
final _yesStrong = RegExp(r'\b(yes|y|yeah|yep|yup|ok|okay|okk|k|confirm|confirmed|save|done|haan|han|ha|haa|hn|ji|jee|theek|thik|sahi|correct|sure|proceed|bilkul|kardo|krdo)\b', caseSensitive: false);
final _noWords = RegExp(r'^\s*(no|nope|nahi|nhi|na|cancel|stop|mat\s*karo|rehne\s*do|rahne\s*do|chhodo|chodo|nahi\s*chahiye|abort)\s*[.!]*\s*$', caseSensitive: false);
bool _isYes(String t) => _yesWords.hasMatch(t) && _yesStrong.hasMatch(t);
bool _isNo(String t) => _noWords.hasMatch(t);

String _errText(Object e) => e is ApiError ? (e.auth ? 'Session expired — please log in again.' : e.message) : 'Something went wrong: $e';

// ───────────────────────── chat state (kept while other pages are open) ─────────────────────────
class AiChat extends ChangeNotifier {
  AiChat._();
  static final i = AiChat._();

  List<M> view = [
    {'role': 'bot', 'text': _WELCOME},
  ];
  List<dynamic> history = [];
  M? pending;
  bool busy = false;
  String err = '';
  String? sessionId;
  int _chatNo = 0; // a reply that comes back after the user started / opened another chat is dropped
  String? _forUser; // a new login starts a new chat
  String draft = ''; // text put in the box from outside (Change / Use this)
  // round 30: an attached document (PDF / image / camera photo) waiting for "create a challan from this document"
  M? doc; // {name, pdf?: dataUrl, image?: dataUrl}
  String? docPrompt; // details read from it, shown to the user: nothing goes further until they say yes
  String docKind = '';
  int draftNo = 0;
  // round 37: a photo / PDF picked or taken, waiting above the box so a message can go with it (sent together)
  M? staged; // {name, mime, bytes, url, pdf, size, thumb?}
  // round 37: the full photos of this session (the chat keeps a small copy; tapping it shows this one)
  static final Map<String, Uint8List> fullImages = {};

  // server settings for this user
  M config = {};
  bool configLoaded = false;

  // saved conversations
  List<M> sessions = [];
  int histPage = 1, histTotal = 0;
  bool histMore = true, histLoading = false;

  void _set() => notifyListeners();

  /// called when the page opens: a different user than last time gets a fresh chat
  void attach() {
    final uid = str(ctl.me?['id']);
    if (_forUser != uid) {
      _forUser = uid;
      newChat(silent: true);
      configLoaded = false;
      sessions = [];
      histTotal = 0;
    }
    if (!configLoaded) loadConfig();
  }

  Future<void> loadConfig() async {
    try {
      config = asMap(await Api.api('/ai/config'));
    } catch (_) {
      config = {};
    }
    configLoaded = true;
    _set();
  }

  List<String> get suggestions {
    final s = asList(config['suggestions']).map(str).toList();
    return (s.isNotEmpty || configLoaded && config.isNotEmpty ? s : _SUGGESTIONS).take(4).toList();
  }

  /// round 33: can the server read photos (Gemini / an Ollama vision model)? null = not known (older server)
  bool? get visionReady => config['vision'] is Map ? truthy(asMap(config['vision'])['ready']) : null;
  String get visionMsg => str(asMap(config['vision'])['message']).ifEmpty('Photos cannot be read yet: no vision AI is set up on the server (GEMINI_API_KEY).');

  bool get notReady => configLoaded && config.isNotEmpty && config['ready'] == false;
  bool get off => configLoaded && config['enabled'] == false;

  void newChat({bool silent = false}) {
    _chatNo++;
    history = [];
    busy = false;
    view = [
      {'role': 'bot', 'text': _WELCOME},
    ];
    sessionId = null;
    pending = null;
    doc = null;
    docPrompt = null;
    staged = null;
    err = '';
    if (!silent) _set();
  }

  void putDraft(String t) {
    draft = t;
    draftNo++;
    _set();
  }

  /// only the newest form (with no user message after it) can still be filled
  int get lastFormIdx {
    var f = -1, u = -1;
    for (var k = 0; k < view.length; k++) {
      if (view[k]['form'] != null) f = k;
      if (view[k]['role'] == 'user') u = k;
    }
    return f > u ? f : -1;
  }

  Future<void> _call(M body, List<M> currentView) async {
    err = '';
    busy = true;
    _set();
    final my = _chatNo;
    try {
      final res = asMap(
        await Api.api(
          '/ai/chat',
          method: 'POST',
          body: {
            ...body,
            'history': [...asList(body['history'])],
          },
          timeout: const Duration(seconds: 120),
        ),
      );
      if (my != _chatNo) return;
      final nextHistory = res['history'] is List ? List<dynamic>.from(res['history']) : history;
      history = nextHistory;
      final newMsgs = maps(res['messages'])
          .map((m) => <String, dynamic>{'role': m['role'] == 'info' ? 'info' : 'bot', 'text': str(m['text']), if (m['table'] != null) 'table': m['table'], if (m['form'] != null) 'form': m['form'], if (m['choices'] is List) 'choices': m['choices']})
          .toList();
      // one live form per draft: a follow-up that returns the same form moves the card down (with the new values)
      var base = currentView;
      for (final nm in newMsgs) {
        if (nm['form'] == null) continue;
        final fm = asMap(nm['form']);
        var pi = -1;
        for (var k = base.length - 1; k >= 0; k--) {
          final m = base[k];
          if (m['role'] == 'info' || RegExp('cancelled', caseSensitive: false).hasMatch(str(m['text']))) break;
          if (m['form'] != null && asMap(m['form'])['module'] == fm['module']) {
            pi = k;
            break;
          }
        }
        if (pi < 0) continue;
        final prev = {for (final x in maps(asMap(base[pi]['form'])['fields'])) str(x['key']): str(x['value']).trim()};
        nm['form'] = {
          ...fm,
          'reused': true,
          'changed': [
            for (final x in maps(fm['fields']))
              if (str(x['value']).trim().isNotEmpty && str(x['value']).trim() != prev[str(x['key'])]) str(x['key']),
          ],
        };
        base = [
          for (var k = 0; k < base.length; k++)
            k == pi
                ? ({...base[k]}
                    ..remove('form')
                    ..['formMoved'] = true)
                : base[k],
        ];
      }
      view = [...base, ...newMsgs];
      pending = res['pending'] is Map ? asMap(res['pending']) : null;
      final nav = str(res['navigate']);
      if (body['confirm'] != null) store.up();
      busy = false;
      _set();
      _save(my);
      if (nav.isNotEmpty && ctl.allowed().contains(nav)) {
        ctl.go(nav, {'back': 'AI Assistant'});
      }
    } catch (e) {
      if (my == _chatNo) {
        err = _errText(e);
        busy = false;
        _set();
      }
    }
  }

  void send(String text) {
    final t = text.trim();
    final p = pending;
    if ((t.isEmpty && staged == null) || busy) return;
    if (staged != null) return _sendAttached(t); // round 37: the photo / PDF and the text go as ONE message
    // round 30: the read details are waiting for the user's yes
    if (docPrompt != null) {
      if (_isYes(t) || RegExp(r'^yes, fill', caseSensitive: false).hasMatch(t)) return docYes(t);
      if (_isNo(t) || t == 'Cancel') return docNo(t);
      docPrompt = null;
    }
    final dk = docAsk(t) ?? (doc != null ? docIntent(t, justAttached: _justAttached) : null);
    if (dk == 'ask') {
      view = [...view, {'role': 'user', 'text': t}];
      askDoc(t);
      return;
    }
    if (dk != null) {
      if (doc == null) {
        view = [...view, {'role': 'user', 'text': t}, {'role': 'bot', 'text': '📎 Please attach the document first: tap **+** and pick **Attach PDF / image**, or **Take a photo**. Then say it again.'}];
        _set();
        return;
      }
      view = [...view, {'role': 'user', 'text': t}];
      readDoc(dk);
      return;
    }
    if (p != null) {
      // a confirm card is open: "yes / ok / haan" saves it, "no / cancel" closes it, anything else is a change
      if (_isYes(t)) return confirmYes(t);
      if (_isNo(t)) return confirmNo(t);
      pending = null;
      if (p['source'] != 'wf')
        history.add({
          'role': 'tool',
          'tool_name': p['name'],
          'content': jsonEncode({'cancelled': true, 'message': 'User changed the request'}),
        });
    }
    final v = [
      ...view,
      {'role': 'user', 'text': t},
    ];
    view = v;
    history.add({'role': 'user', 'content': t});
    _call({'history': history}, v);
  }

  List<M> _echo(String? said) => (said == null || said.isEmpty)
      ? view
      : [
          ...view,
          {'role': 'user', 'text': said},
        ];

  void confirmYes([String? said]) {
    final p = pending;
    if (p == null || busy) return;
    pending = null;
    final v = _echo(said);
    view = v;
    _call({
      'history': history,
      'confirm': {'name': p['name'], 'args': p['args'], if (p['source'] != null) 'source': p['source'], if (p['source'] != null) 'wf': p['wf']},
    }, v);
  }

  void confirmNo([String? said]) {
    final p = pending;
    if (p == null) return;
    final base = _echo(said);
    pending = null;
    if (p['source'] == 'wf') {
      history.add({'role': 'assistant', 'content': 'Okay, cancelled 👍 Nothing was saved.'});
    } else {
      history.add({
        'role': 'tool',
        'tool_name': p['name'],
        'content': jsonEncode({'cancelled': true, 'message': 'User cancelled'}),
      });
    }
    view = [
      ...base,
      {'role': 'bot', 'text': 'Okay, cancelled 👍'},
    ];
    _set();
    _save(_chatNo);
  }

  /// true right after a document is attached (the next message is about it, whatever it says)
  bool get _justAttached {
    for (var k = view.length - 1; k >= 0; k--) {
      if (view[k]['role'] == 'user') return view[k]['att'] != null || str(view[k]['text']).startsWith('📷 ') || str(view[k]['text']).startsWith('📄 ');
    }
    return false;
  }

  /// round 33: what to do with the attached document for any message: 'purchase' (incl. "stock add karna hai"),
  /// 'challan', 'ask' (a question about it: "isme kya hai", "maine image diya na") or null (not about the document)
  static String? docIntent(String t, {bool justAttached = false}) {
    final l = t.toLowerCase();
    final ref = RegExp(r'\b(this|that|it|attached|uploaded|above|document|doc|photo|pic|picture|image|img|pdf|file|scan|bill|invoice|isme|is\s*me|isse|is\s*se|ise|iss|diya|di|bheja|bheji|dekho|dekh|padho|padh|read|check)\b').hasMatch(l);
    final list = RegExp(r'\b(show|list|dikhao|dikha|pending|today|aaj|report|ledger|balance)\b').hasMatch(l);
    if (!ref && !justAttached) return null;
    if (list && !ref) return null;
    if (RegExp(r'\bpurchase|\bkharid|\bkhareed|\bstock\b|\bmaal\s*(aaya|aya|aayi|liya)|\bsupplier|\bcreditor').hasMatch(l)) return 'purchase';
    if (RegExp(r'\bchallan|\bsale\b|\bbech|\bbikri|\bcustomer|\bdebtor').hasMatch(l)) return 'challan';
    // round 37: "add this", "entry kar do", "isko save karo", "expense me daal do" → the AI works out what it is
    if (RegExp(r'\b(add|enter|entry|save|record|daal|dal|daalo|dalo|bana|banao|create|insert|fill|bhar|bharo|form|expense|kharcha|kharch|receipt|payment|jama)\b').hasMatch(l)) return 'auto';
    return 'ask';
  }

  /// round 33: a free question about the attached document → read on the server (vision for photos) → the answer.
  /// The answer goes into the chat history too, so the next questions know what the document says.
  Future<void> askDoc(String q) async {
    final d = doc;
    if (d == null || busy) return;
    err = '';
    busy = true;
    _set();
    final my = _chatNo;
    final shown = view;
    final before = [
      for (final m in history)
        if (m is Map && m['role'] == 'user') str(m['content']),
    ].reversed.take(2).toList().reversed.join(' · ');
    try {
      final res = asMap(await Api.api('/ai/pdf', method: 'POST', body: {'name': d['name'], 'kind': 'ask', 'question': q, if (before.isNotEmpty) 'context': before, if (d['pdf'] != null) 'data': d['pdf'], if (d['image'] != null) 'image': d['image']}, timeout: const Duration(seconds: 180)));
      if (my != _chatNo) return;
      busy = false;
      final a = str(res['answer']).ifEmpty('I could not read anything from this document.');
      history.add({'role': 'user', 'content': '$q\n[About the attached ${d['image'] != null ? 'photo' : 'PDF'} ${d['name']}]'});
      history.add({'role': 'assistant', 'content': a});
      view = [...shown, {'role': 'bot', 'text': a}];
      _set();
      _save(my);
    } catch (e) {
      if (my != _chatNo) return;
      busy = false;
      view = [...shown, {'role': 'bot', 'text': '❌ ${_errText(e).replaceAllMapped(RegExp(r'\b[A-Z]+(?:_[A-Z]+)+\b'), (m) => '`${m[0]}`')}'}];
      _set();
    }
  }

  /// "create a challan from this document / photo", "is bill se purchase banao" → 'challan' | 'purchase'
  static String? docAsk(String t) {
    final l = t.toLowerCase();
    final kind = RegExp(r'\bpurchase\b|\bkharid').hasMatch(l) ? 'purchase' : RegExp(r'\bchallan|\bsale\b|\bbill banao').hasMatch(l) ? 'challan' : null;
    if (kind == null) return null;
    final ref = RegExp(r'\b(this|that|attached|uploaded|above|document|doc|photo|pic|picture|image|pdf|file|scan|isse|is se|ise|iss|in|is)\b').hasMatch(l) && RegExp(r'\b(from|se|using|with|of|is|isse)\b').hasMatch(l);
    return ref ? kind : null;
  }

  /// round 30 / 37: attach a PDF / image or take a photo. It waits above the message box with a preview, so a message
  /// can be written with it; Send sends both together. Nothing is read or saved before that.
  Future<void> attachDoc({bool camera = false}) async {
    if (busy) return;
    String name;
    List<int> bytes;
    String mime;
    try {
      if (camera) {
        final x = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 2200, imageQuality: 85);
        if (x == null) return;
        name = 'Photo ${istNow().hour.toString().padLeft(2, '0')}:${istNow().minute.toString().padLeft(2, '0')}';
        bytes = await x.readAsBytes();
        mime = 'image/jpeg';
      } else {
        final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp'], dialogTitle: 'Pick a PDF or an image');
        final f = r.firstOrNull;
        if (f == null) return;
        name = f.name;
        bytes = await f.readAsBytes();
        final ext = name.split('.').last.toLowerCase();
        mime = ext == 'pdf' ? 'application/pdf' : ext == 'png' ? 'image/png' : ext == 'webp' ? 'image/webp' : 'image/jpeg';
      }
    } catch (e) {
      return notify(camera ? 'Could not open the camera: $e' : 'Could not read the file');
    }
    await stage(name, bytes, mime);
  }

  /// dev-only screenshots: attach a file from disk
  Future<void> devAttach(String name, List<int> bytes) => stage(name, bytes, name.toLowerCase().endsWith('.pdf') ? 'application/pdf' : 'image/jpeg');

  /// round 37: keep the picked file above the box (with a small preview) until Send
  Future<void> stage(String name, List<int> bytes, String mime) async {
    if (bytes.length > 10 * 1024 * 1024) return notify('The file is larger than 10 MB');
    if (bytes.isEmpty) return notify('The file is empty');
    final b = Uint8List.fromList(bytes);
    final pdf = mime == 'application/pdf';
    final kb = (b.length / 1024).round();
    staged = {'name': name, 'mime': mime, 'bytes': b, 'url': 'data:$mime;base64,${base64Encode(b)}', 'pdf': pdf, 'size': kb >= 1024 ? '${(kb / 1024).toStringAsFixed(1)} MB' : '$kb KB'};
    _set();
    if (!pdf) {
      final t = await thumbOf(b);
      if (staged != null && identical(staged!['bytes'], b) && t != null) {
        staged!['thumb'] = t;
        _set();
      }
    }
  }

  void unstage() {
    staged = null;
    _set();
  }

  /// a small PNG copy of a photo for the chat bubble (kept in the saved conversation; the full photo stays in memory)
  static Future<String?> thumbOf(Uint8List bytes, {int width = 320}) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes, targetWidth: width);
      final fr = await codec.getNextFrame();
      final bd = await fr.image.toByteData(format: ui.ImageByteFormat.png);
      if (bd == null) return null;
      return 'data:image/png;base64,${base64Encode(bd.buffer.asUint8List())}';
    } catch (_) {
      return null;
    }
  }

  /// round 37: the photo / PDF and the text typed with it are one chat message. With no text the AI reads it and works out
  /// what it is (supplier bill → purchase, our bill → challan, expense, money received / paid) and prepares that form.
  void _sendAttached(String t) {
    final a = staged!;
    staged = null;
    docPrompt = null;
    final pdf = a['pdf'] == true;
    final id = 'img${DateTime.now().microsecondsSinceEpoch}';
    if (!pdf) fullImages[id] = a['bytes'] as Uint8List;
    final bubble = <String, dynamic>{
      'role': 'user',
      'text': t,
      'att': {'id': id, 'name': a['name'], 'kind': pdf ? 'pdf' : 'image', 'size': a['size'], if (a['thumb'] != null) 'thumb': a['thumb']},
    };
    if (!pdf && visionReady == false) {
      // the server cannot read photos: say so, and still answer the text
      doc = null;
      view = [
        ...view,
        bubble,
        {'role': 'bot', 'text': '⚠️ ${visionMsg.replaceAllMapped(RegExp(r'\b[A-Z]+(?:_[A-Z]+)+\b'), (m) => '`${m[0]}`')}\nYou can type the details instead, e.g. **21x20x8 Plain ka stock 10 add karo**.'},
      ];
      if (t.isEmpty) return _set();
      history.add({'role': 'user', 'content': t});
      _call({'history': history}, view);
      return;
    }
    doc = {'name': a['name'], if (pdf) 'pdf': a['url'] else 'image': a['url']};
    view = [...view, bubble];
    if (t.isEmpty) {
      readDoc('auto');
      return;
    }
    final dk = docAsk(t) ?? docIntent(t, justAttached: true);
    if (dk == 'ask') {
      askDoc(t);
    } else {
      readDoc(dk ?? 'auto');
    }
  }

  /// round 37: what the AI could not read for sure on the photo – shown so the user checks it
  static String _unclear(M sm) {
    final u = asList(sm['unclear']).map(str).where((x) => x.isNotEmpty).toList();
    return u.isEmpty ? '' : '\n❓ **Not clear on the document:** ${u.join('; ')}. Please check these, or tell me the right values.';
  }

  /// read the attached document on the server → show every detail read → ask before going further
  Future<void> readDoc(String kind) async {
    final d = doc;
    if (d == null || busy) return;
    err = '';
    busy = true;
    _set();
    final my = _chatNo;
    final shown = view;
    try {
      final res = asMap(await Api.api('/ai/pdf', method: 'POST', body: {'name': d['name'], 'kind': kind, if (d['pdf'] != null) 'data': d['pdf'], if (d['image'] != null) 'image': d['image']}, timeout: const Duration(seconds: 120)));
      if (my != _chatNo) return;
      busy = false;
      // round 37: 'auto' – the server says what the document is (purchase, challan, expense, receipt, payment or 'ask')
      final k = str(res['kind']).ifEmpty(kind == 'auto' ? 'purchase' : kind);
      if (str(res['answer']).isNotEmpty || k == 'ask') {
        final a = str(res['answer']).ifEmpty('I could not tell what this document is. Tell me what to make from it.');
        history.add({'role': 'user', 'content': '[Attached ${d['image'] != null ? 'photo' : 'PDF'} ${d['name']}]'});
        history.add({'role': 'assistant', 'content': a});
        view = [...shown, {'role': 'bot', 'text': a}];
        _set();
        _save(my);
        return;
      }
      final sm = asMap(res['summary']);
      if (const ['expense', 'receipt', 'payment'].contains(k)) {
        final what = {'expense': 'Expense', 'receipt': 'Receipt (money received)', 'payment': 'Payment (money paid)'}[k]!;
        final who = str(sm['party']).ifEmpty(str(sm['partyRead']));
        view = [
          ...shown,
          {
            'role': 'info',
            'text': '🔎 **Details read from ${str(sm['file']).ifEmpty(str(d['name']))}**\n'
                'It looks like: **$what**'
                '${who.isNotEmpty ? ' · ${k == 'expense' ? 'Paid to' : k == 'receipt' ? 'From' : 'To'}: **$who**' : ''}'
                '${n0(sm['total']) > 0 ? ' · Amount **${money(n0(sm['total']))}**' : ''}'
                '${str(sm['date']).isNotEmpty ? ' · Date ${sm['date']}' : ''}${str(sm['mode']).isNotEmpty ? ' · ${sm['mode']}' : ''}'
                '${str(sm['note']).isNotEmpty ? '\n${sm['note']}' : ''}'
                '${str(sm['warning']).isNotEmpty ? '\n⚠️ ${sm['warning']}' : ''}'
                '${_unclear(sm)}',
          },
          {'role': 'bot', 'text': '✋ **Nothing is created yet.** Are these details right? Say **yes** and I will fill the ${k == 'expense' ? 'expense' : k} form for you to check (and add anything missing) before saving, or **cancel**.'},
        ];
        docPrompt = str(res['prompt']);
        docKind = k;
        _set();
        return;
      }
      final sale = k == 'challan';
      final party = str(sale ? sm['customer'] : sm['supplier']);
      final read = str(sm['partyRead']);
      final rows = asList(sm['lines']).map((x) {
        final l = asMap(x);
        return [str(l['desc']), numStr(l['qty']), money(n0(l['rate'])), money(n0(l['amt']) > 0 ? n0(l['amt']) : n0(l['qty']) * n0(l['rate'])), str(l['product']).ifEmpty(str(l['guess']).isNotEmpty ? '❓ maybe ${l['guess']} (I will ask)' : '❓ not found (I will ask)')];
      }).toList();
      final who = sale ? 'Customer' : 'Supplier';
      final un = asList(sm['unmatched']).length;
      view = [
        ...shown,
        {
          'role': 'info',
          'text': '🔎 **Details read from ${str(sm['file']).ifEmpty(str(d['name']))}**\n'
              '$who: ${party.isNotEmpty ? '**$party**' : read.isNotEmpty ? '“$read” — not an exact match, I will ask you about it' : '⚠️ not found, I will ask you'}'
              '${str(sm['billNo']).isNotEmpty ? ' · Bill no ${sm['billNo']}' : ''}${str(sm['date']).isNotEmpty ? ' · Date ${sm['date']}' : ''}'
              '\nType: ${str(res['prompt']).contains('GST') ? 'Tax (GST)' : 'Cash'} · ${rows.length} item line(s), ${n0(sm['matched']).toInt()} matched to your products · Total ${money(n0(sm['total']))}'
              '${un > 0 ? '\n⚠️ $un line(s) are not an exact match to your products. I will show the closest products and ask which one, or offer to add a new product.' : ''}'
              '${str(sm['warning']).isNotEmpty ? '\n⚠️ ${sm['warning']}' : ''}'
              '${_unclear(sm)}',
          if (rows.isNotEmpty) 'table': {'title': 'Items read', 'columns': ['As written', 'Qty', 'Rate', 'Amount', 'Your product'], 'align': ['left', 'right', 'right', 'right', 'left'], 'rows': rows},
        },
        {'role': 'bot', 'text': '✋ **Nothing is created yet.** Are these details right? Say **yes** and I will fill the ${sale ? 'challan' : 'purchase'} form for you to check once more before saving, or **cancel**.${sale ? '' : ' The stock is added when the purchase is accepted.'}'},
      ];
      docPrompt = str(res['prompt']);
      docKind = k;
      _set();
    } catch (e) {
      if (my != _chatNo) return;
      busy = false;
      view = [...shown, {'role': 'bot', 'text': '❌ ${_errText(e).replaceAllMapped(RegExp(r'\b[A-Z]+(?:_[A-Z]+)+\b'), (m) => '`${m[0]}`')}'}];
      _set();
    }
  }

  void docYes(String said) {
    final pr = docPrompt;
    if (pr == null) return;
    docPrompt = null;
    doc = null;
    final v = [...view, {'role': 'user', 'text': said}];
    history.add({'role': 'user', 'content': pr});
    _call({'history': history}, v); // the workflow opens the filled form + confirm card; saving still needs "yes"
  }

  void docNo(String said) {
    docPrompt = null;
    view = [...view, {'role': 'user', 'text': said}, {'role': 'bot', 'text': 'Okay, nothing was created 👍'}];
    _set();
  }

  /// supplier invoice PDF → read on the server → continues as a "create purchase" prompt (form opens filled in)
  Future<void> uploadPdf() async {
    if (busy) return;
    final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf'], dialogTitle: 'Pick the supplier invoice (PDF)');
    final f = r.firstOrNull;
    if (f == null) return;
    final List<int> bytes;
    try {
      bytes = await f.readAsBytes();
    } catch (_) {
      return notify('Could not read the file');
    }
    if (bytes.length > 10 * 1024 * 1024) return notify('The PDF is larger than 10 MB');
    final shown = [
      ...view,
      {'role': 'user', 'text': '📎 ${f.name}'},
    ];
    view = shown;
    err = '';
    busy = true;
    _set();
    final my = _chatNo;
    try {
      final res = asMap(await Api.api('/ai/pdf', method: 'POST', body: {'name': f.name, 'data': 'data:application/pdf;base64,${base64Encode(bytes)}'}, timeout: const Duration(seconds: 120)));
      if (my != _chatNo) return;
      final sm = asMap(res['summary']);
      final un = asList(sm['unmatched']).map(str).toList();
      final note = {
        'role': 'info',
        'text':
            '📄 Read **${str(sm['file']).ifEmpty(f.name)}**: ${n0(sm['items']).toInt()} item line(s), ${n0(sm['matched']).toInt()} matched to your products'
            '${str(sm['supplier']).isNotEmpty ? ' · supplier **${sm['supplier']}**' : ' · supplier not found, please tell me who sent it'}'
            '${str(sm['billNo']).isNotEmpty ? ' · bill no ${sm['billNo']}' : ''}'
            '${un.isNotEmpty ? '\n⚠️ Not matched: ${un.take(5).join('; ')} — add them in the form if needed.' : ''}',
      };
      history.add({'role': 'user', 'content': str(res['prompt'])});
      busy = false;
      await _call({'history': history}, [...shown, note]);
    } catch (e) {
      if (my != _chatNo) return;
      busy = false;
      err = _errText(e);
      view = [
        ...shown,
        {'role': 'bot', 'text': '❌ ${_errText(e)}'},
      ];
      _set();
    }
  }

  // ── saved conversations (same table as the website) ──
  Future<void> _save(int my) async {
    if (!view.any((m) => m['role'] == 'user')) return;
    final first = str(view.firstWhere((m) => m['role'] == 'user')['text']).ifEmpty('Conversation');
    final title = first.length > 36 ? '${first.substring(0, 34)}…' : first;
    try {
      final saved = asMap(await Api.api('/ai/conversations', method: 'POST', body: {if (sessionId != null) 'id': sessionId, 'title': title, 'view': view, 'history': history}));
      if (saved['id'] != null && my == _chatNo) {
        final isNew = sessionId == null;
        sessionId = str(saved['id']);
        sessions = [
          {'id': sessionId, 'title': str(saved['title']).ifEmpty(title), 'updatedAt': saved['updatedAt'] ?? DateTime.now().toUtc().toIso8601String()},
          ...sessions.where((s) => s['id'] != sessionId),
        ];
        if (isNew) histTotal++;
      }
    } catch (_) {}
  }

  Future<void> fetchSessions({bool reset = false}) async {
    if (histLoading) return;
    final page = reset ? 1 : histPage + 1;
    histLoading = true;
    _set();
    try {
      final r = asMap(await Api.api('/ai/conversations', params: {'page': page, 'pageSize': 12}));
      final rows = maps(r['rows']);
      histTotal = n0(r['total']).toInt();
      histMore = page < n0(r['pages'] ?? 1).toInt();
      histPage = page;
      sessions = reset ? rows : [...sessions, ...rows];
    } catch (_) {}
    histLoading = false;
    _set();
  }

  Future<void> open(M s) async {
    var v = s['view'], h = s['history'];
    if (v is! List || v.isEmpty) {
      try {
        final full = asMap(await Api.api('/ai/conversations/${s['id']}'));
        v = full['view'];
        h = full['history'];
      } catch (e) {
        return notify(_errText(e));
      }
    }
    _chatNo++;
    busy = false;
    history = h is List ? List<dynamic>.from(h) : [];
    view = v is List && v.isNotEmpty
        ? maps(v)
        : [
            {'role': 'bot', 'text': _WELCOME},
          ];
    sessionId = str(s['id']);
    pending = null;
    err = '';
    _set();
  }

  Future<void> remove(String id) async {
    try {
      await Api.api('/ai/conversations/$id', method: 'DELETE');
      sessions = sessions.where((s) => s['id'] != id).toList();
      histTotal = histTotal > 0 ? histTotal - 1 : 0;
      if (sessionId == id) newChat(silent: true);
      _set();
    } catch (e) {
      notify(_errText(e));
    }
  }
}

// ───────────────────────── the page ─────────────────────────
class AssistantPage extends StatefulWidget {
  final PageArgs a;
  const AssistantPage(this.a, {super.key});
  @override
  State<AssistantPage> createState() => _AssistantPageState();
}

class _AssistantPageState extends State<AssistantPage> {
  static final bool _camDesktop = () {
    try {
      return ImagePicker().supportsImageSource(ImageSource.camera);
    } catch (_) {
      return false;
    }
  }();
  final chat = AiChat.i;
  final input = TextEditingController();
  final focus = FocusNode();
  final scroll = ScrollController();
  int _seen = 0, _draft = 0;
  // round 37: the list is drawn from the bottom (reverse), so the newest message is always at offset 0: opening the
  // chat shows the latest message, and new messages stay in view without measuring heights. When the user has scrolled
  // up to read, new messages do not pull them down; a "Latest" button takes them back.
  bool _atBottom = true, _newBelow = false;
  bool _refocus = false; // round 37: the message box is off while the AI answers; it gets the cursor back after

  @override
  void initState() {
    super.initState();
    chat.attach();
    chat.addListener(_changed);
    _draft = chat.draftNo;
    focus.onKeyEvent = (n, e) {
      // desktop: Enter sends, Shift + Enter makes a new line
      if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.enter && !HardwareKeyboard.instance.isShiftPressed && !isPhone(context)) {
        // round 37: a moment later, so the last letters typed reach the box before it is sent
        Future.delayed(const Duration(milliseconds: 60), () {
          if (mounted) _send();
        });
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    };
    scroll.addListener(() {
      final b = !scroll.hasClients || scroll.offset < 60;
      if (b != _atBottom) setState(() {
        _atBottom = b;
        if (b) _newBelow = false;
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd(jump: true));
  }

  void _changed() {
    if (!mounted) return;
    if (chat.draftNo != _draft) {
      _draft = chat.draftNo;
      input.text = chat.draft;
      input.selection = TextSelection.collapsed(offset: chat.draft.indexOf(': ') >= 0 ? chat.draft.indexOf(': ') + 2 : chat.draft.length);
      focus.requestFocus();
    }
    final n = chat.view.length + (chat.busy ? 1 : 0) + (chat.pending != null ? 1 : 0);
    final mine = chat.view.isNotEmpty && chat.view.last['role'] == 'user';
    setState(() {});
    if (_refocus && !chat.busy) {
      _refocus = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !isPhone(context)) focus.requestFocus();
      });
    }
    if (n != _seen) {
      final opened = (n - _seen).abs() > 3; // another conversation opened from History
      _seen = n;
      if (_atBottom || mine || opened) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd(jump: opened));
      } else {
        setState(() => _newBelow = true);
      }
    }
  }

  /// newest message = offset 0 of the reversed list
  void _toEnd({bool jump = false}) {
    if (!scroll.hasClients) return;
    _newBelow = false;
    if (jump || scroll.offset > 2500) {
      scroll.jumpTo(0);
    } else if (scroll.offset > 0) {
      scroll.animateTo(0, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
    }
  }

  @override
  void dispose() {
    chat.removeListener(_changed);
    input.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  void _send([String? t]) {
    final text = t ?? input.text;
    if ((text.trim().isEmpty && chat.staged == null) || chat.busy) return;
    if (t == null) input.clear();
    _refocus = focus.hasFocus || t == null;
    chat.send(text);
    WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd());
  }

  void _history() {
    chat.fetchSessions(reset: true);
    openModal((ctx) => _HistoryBox(close: () => Navigator.of(ctx).pop()), title: 'Recent conversations', maxWidth: 520);
  }

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    final lf = chat.lastFormIdx;
    final mic = micBtn(
      (said) {
        // round 37: number words become digits ("five pieces" → "5 pieces", "nine eight seven…" → "987…"), so the
        // values said go into the right form fields; text already typed in the box is kept in front of it
        final heard = voiceSentence(said);
        input.text = [input.text.trim(), heard].where((x) => x.isNotEmpty).join(' ');
        _send();
      },
      prompt: 'Ask the assistant',
      dis: chat.busy,
      size: 18,
    );
    final header = Padding(
      padding: EdgeInsets.only(bottom: phone ? 8 : 14),
      child: Row(
        children: [
          if (!phone) ...[
            const Tile('Wand', c: 'purple', box: 40, icon: 19),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'AI Assistant',
                    style: ts(size: Z.fsH - 1, w: FontWeight.w700),
                  ),
                  Text(
                    'Ask questions, see reports and make entries by chat — as per your role',
                    style: ts(size: Z.fsSm, color: C.mu),
                  ),
                ],
              ),
            ),
          ] else
            Expanded(
              child: Text('Ask, see reports, make entries', style: ts(size: 13, color: C.mu)),
            ),
          Btn(phone ? null : 'History${chat.histTotal > 0 ? ' (${chat.histTotal})' : ''}', icon: 'Clock', sm: true, tip: 'Recent conversations', onTap: _history),
          const SizedBox(width: 8),
          Btn(phone ? null : 'New chat', icon: 'Plus', sm: true, tip: 'Start a new conversation', onTap: chat.busy ? null : () => chat.newChat()),
        ],
      ),
    );

    final msgs = ListView(
      controller: scroll,
      reverse: true, // round 37: newest at the bottom, always in view
      padding: EdgeInsets.fromLTRB(phone ? 10 : 18, 14, phone ? 10 : 18, 14),
      children: [
        if (chat.off) _Banner('The AI assistant is turned off on the server (AI_ENABLED=false).', bad: true),
        if (chat.notReady) const _Banner('The AI model is not set up on the server yet (GEMINI_API_KEY is missing). Lists, forms, reports and saving still work; free questions need the key.'),
        for (var k = 0; k < chat.view.length; k++)
          _Bubble(m: chat.view[k], formActive: k == lf && !chat.busy && chat.pending == null, onSend: chat.busy ? null : _send, onUse: (code) => chat.putDraft(code)),
        // round 37: the answers to the AI's question (which customer? add new? rate?) as one-tap buttons
        if (chat.view.isNotEmpty && !chat.busy && chat.pending == null && chat.view.last['choices'] is List && (chat.view.last['choices'] as List).isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 8),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in chat.view.last['choices'] as List)
                if (c is List && c.length >= 2) _Chip(str(c[0]), () => _send(str(c[1]))),
            ]),
          ),
        if (chat.view.length <= 1)
          Padding(
            padding: const EdgeInsets.only(top: 4, bottom: 8),
            child: Wrap(spacing: 8, runSpacing: 8, children: [for (final s in chat.suggestions) _Chip(s, () => _send(s))]),
          ),
        if (chat.docPrompt != null && !chat.busy)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 8),
            child: Wrap(spacing: 8, runSpacing: 8, children: [_Chip('Yes, fill the ${chat.docKind.ifEmpty('challan')}', () => _send('Yes, fill the ${chat.docKind.ifEmpty('challan')}')), _Chip('Cancel', () => _send('Cancel'))]),
          )
        else if (chat.doc != null && !chat.busy && chat.pending == null && !(chat.doc!['image'] != null && chat.visionReady == false))
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 8),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in const ['Create a purchase from this bill', 'Create a challan from this document', 'What is in this document?']) _Chip(c, () => _send(c)),
            ]),
          ),
        if (chat.err.isNotEmpty) _Banner(chat.err, bad: true),
        if (chat.busy) const _Typing(),
      ].reversed.toList(),
    );
    final msgArea = Stack(
      children: [
        Positioned.fill(child: msgs),
        if (!_atBottom)
          Positioned(
            right: 14,
            bottom: 12,
            child: Material(
              color: C.card,
              elevation: 3,
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () => _toEnd(),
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
      ],
    );

    final p = chat.pending;
    final st = chat.staged;
    final stagedRow = st == null
        ? null
        : Container(
            padding: EdgeInsets.fromLTRB(phone ? 10 : 16, 8, phone ? 8 : 12, 0),
            color: C.card,
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: st['pdf'] == true
                      ? Container(width: 52, height: 52, color: C.mutedBg, alignment: Alignment.center, child: Ic('FileText', size: 22, color: C.acTx))
                      : InkWell(
                          onTap: () => showImagePreview(context, bytes: st['bytes'] as Uint8List, title: str(st['name'])),
                          child: Image.memory(st['bytes'] as Uint8List, width: 52, height: 52, fit: BoxFit.cover, cacheWidth: 160),
                        ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(str(st['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 13.5, w: FontWeight.w600)),
                    Text('${st['size']} · add a message (optional) and press Send', style: ts(size: 12, color: C.mu)),
                  ]),
                ),
                IconBtn('X', tip: 'Remove', onTap: chat.busy ? null : chat.unstage),
              ],
            ),
          );
    final bar = Container(
      padding: EdgeInsets.fromLTRB(phone ? 8 : 14, 10, phone ? 8 : 14, 10),
      decoration: BoxDecoration(
        color: C.card,
        border: Border(top: BorderSide(color: C.bd)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          PopupMenuButton<String>(
            tooltip: 'Attach a PDF / image, take a photo, new conversation',
            enabled: !chat.busy,
            color: C.card,
            onSelected: (v) => v == 'doc' ? chat.attachDoc() : v == 'cam' ? chat.attachDoc(camera: true) : chat.newChat(),
            itemBuilder: (_) => [
              PopupMenuItem(value: 'doc', child: _MenuRow('FileText', 'Attach PDF / image', 'Then say “Create a challan from this document”')),
              if (phone || _camDesktop) PopupMenuItem(value: 'cam', child: _MenuRow('Camera', 'Take a photo', 'Photo of a bill → the AI reads it and fills the form')),
              PopupMenuItem(value: 'new', child: _MenuRow('Plus', 'New conversation', 'Start a fresh chat')),
            ],
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(20)),
              alignment: Alignment.center,
              child: Ic('Plus', size: 20, color: C.acTx, stroke: 2),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 40),
              padding: const EdgeInsets.only(left: 12, right: 4),
              decoration: BoxDecoration(
                color: C.bg,
                border: Border.all(color: C.bdIn),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: input,
                      focusNode: focus,
                      enabled: !chat.busy,
                      minLines: 1,
                      maxLines: 5,
                      textInputAction: phone ? TextInputAction.newline : TextInputAction.send,
                      style: ts(size: 14.5),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: st != null ? 'Add a message with it (optional)…' : p != null ? 'Type yes to save, or a change…' : 'Type instruction or ask anything…',
                        hintStyle: ts(size: 14, color: C.ph),
                        contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  if (mic != null) mic,
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          ListenableBuilder(
            listenable: input,
            builder: (_, __) {
              final can = !chat.busy && (input.text.trim().isNotEmpty || chat.staged != null);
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
                    child: Ic('Send', size: 17, color: Colors.white, stroke: 2),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );

    final card = Container(
      decoration: BoxDecoration(
        color: C.card,
        border: Border.all(color: C.bdCard),
        borderRadius: BorderRadius.circular(phone ? 0 : 12),
        boxShadow: phone ? null : C.sh,
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Expanded(
            child: Container(color: C.bg.withValues(alpha: .5), child: msgArea),
          ),
          if (p != null) _ConfirmCard(p: p, busy: chat.busy),
          ?stagedRow,
          bar,
        ],
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(phone ? 0 : 22, phone ? 8 : 18, phone ? 0 : 22, phone ? 0 : 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: phone ? 10 : 0),
            child: header,
          ),
          Expanded(child: card),
        ],
      ),
    );
  }
}

// ───────────────────────── pieces ─────────────────────────
class _Banner extends StatelessWidget {
  final String text;
  final bool bad;
  const _Banner(this.text, {this.bad = false});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    decoration: BoxDecoration(
      color: bad ? C.badBg : C.warnBg,
      border: Border.all(color: bad ? C.badBd : C.warnBd),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Ic('AlertTriangle', size: 15, color: bad ? C.bad : C.warn),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(text, style: ts(size: 13, color: bad ? C.bad : C.tx)),
        ),
      ],
    ),
  );
}

class _Chip extends StatelessWidget {
  final String text;
  final VoidCallback onTap;
  const _Chip(this.text, this.onTap);
  @override
  Widget build(BuildContext context) => Hover(
    onTap: onTap,
    builder: (h) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: h ? C.acSoft : C.card,
        border: Border.all(color: h ? C.ac : C.bd),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(
        text,
        style: ts(size: 13, color: C.acTx, w: FontWeight.w500),
      ),
    ),
  );
}

class _MenuRow extends StatelessWidget {
  final String ic, title, sub;
  const _MenuRow(this.ic, this.title, this.sub);
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Ic(ic, size: 17, color: C.acTx),
      const SizedBox(width: 10),
      Flexible(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: ts(size: 14, w: FontWeight.w600)),
            Text(sub, style: ts(size: 12, color: C.mu)),
          ],
        ),
      ),
    ],
  );
}

class _Typing extends StatefulWidget {
  const _Typing();
  @override
  State<_Typing> createState() => _TypingState();
}

class _TypingState extends State<_Typing> with SingleTickerProviderStateMixin {
  late final AnimationController a = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat();
  @override
  void dispose() {
    a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: Container(
      margin: const EdgeInsets.only(top: 4, bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: C.card,
        border: Border.all(color: C.bd),
        borderRadius: BorderRadius.circular(14),
      ),
      child: AnimatedBuilder(
        animation: a,
        builder: (_, __) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var k = 0; k < 3; k++)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 2.5),
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: C.ac.withValues(alpha: .25 + .75 * (((a.value * 3 - k) % 3) < 1 ? 1 - ((a.value * 3 - k) % 3) : 0)),
                  shape: BoxShape.circle,
                ),
              ),
            const SizedBox(width: 8),
            Text('Thinking…', style: ts(size: 12.5, color: C.mu)),
          ],
        ),
      ),
    ),
  );
}

class _Bubble extends StatelessWidget {
  final M m;
  final bool formActive;
  final void Function(String)? onSend;
  final void Function(String) onUse;
  const _Bubble({required this.m, required this.formActive, required this.onSend, required this.onUse});
  @override
  Widget build(BuildContext context) {
    final role = str(m['role']);
    final user = role == 'user', info = role == 'info';
    final wide = m['table'] != null || m['form'] != null;
    final maxW = MediaQuery.sizeOf(context).width * (isPhone(context) ? .86 : .72);
    final body = Container(
      constraints: BoxConstraints(maxWidth: wide ? double.infinity : (maxW < 720 ? maxW : 720)),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      decoration: BoxDecoration(
        color: user ? C.ac : (info ? C.okBg : C.card),
        border: user ? null : Border.all(color: info ? C.okBd : C.bd),
        borderRadius: BorderRadius.only(
          topLeft: const Radius.circular(14),
          topRight: const Radius.circular(14),
          bottomLeft: Radius.circular(user ? 14 : 4),
          bottomRight: Radius.circular(user ? 4 : 14),
        ),
      ),
      child: user
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (m['att'] is Map) _AttView(a: asMap(m['att'])),
                if (str(m['text']).isNotEmpty)
                  Padding(
                    padding: EdgeInsets.only(top: m['att'] is Map ? 8 : 0),
                    child: SelectableText(str(m['text']), style: ts(size: 14, color: Colors.white, height: 1.4)),
                  ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (info)
                      Padding(
                        padding: const EdgeInsets.only(top: 2, right: 6),
                        child: Ic('CheckCircle', size: 15, color: C.ok),
                      ),
                    Expanded(child: FormattedMsg(str(m['text']), onUse: onUse)),
                  ],
                ),
                if (m['table'] != null) ChatTable(t: asMap(m['table']), onSend: onSend),
                if (m['formMoved'] == true)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text('↓ Form updated below', style: ts(size: 12, color: C.mu)),
                  ),
                if (m['form'] != null) ChatForm(key: ObjectKey(m['form']), form: asMap(m['form']), active: formActive, onSend: onSend),
              ],
            ),
    );
    return Align(alignment: user ? Alignment.centerRight : Alignment.centerLeft, child: body);
  }
}

// ───────────────────────── round 37: a photo / PDF inside a user message, and the large preview ─────────────────────────
class _AttView extends StatelessWidget {
  final M a;
  const _AttView({required this.a});
  @override
  Widget build(BuildContext context) {
    if (a['kind'] == 'pdf') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(color: Colors.white.withValues(alpha: .16), borderRadius: BorderRadius.circular(10)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Ic('FileText', size: 18, color: Colors.white),
          const SizedBox(width: 8),
          Flexible(child: Text('${str(a['name'])}${str(a['size']).isNotEmpty ? ' · ${a['size']}' : ''}', style: ts(size: 13, color: Colors.white, w: FontWeight.w600))),
        ]),
      );
    }
    final full = AiChat.fullImages[str(a['id'])];
    final th = str(a['thumb']);
    Uint8List? small;
    if (full == null && th.startsWith('data:')) {
      try {
        small = base64Decode(th.substring(th.indexOf(',') + 1));
      } catch (_) {}
    }
    final img = full ?? small;
    final w = isPhone(context) ? 210.0 : 260.0;
    return Tooltip(
      message: 'Open the photo',
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: img == null ? null : () => showImagePreview(context, bytes: img, title: str(a['name'])),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: img == null
              ? Container(width: w, height: 90, color: Colors.white.withValues(alpha: .16), alignment: Alignment.center, child: Text('📷 ${str(a['name'])}', style: ts(size: 13, color: Colors.white)))
              : Stack(children: [
                  Image.memory(img, width: w, fit: BoxFit.cover, cacheWidth: 640, gaplessPlayback: true),
                  Positioned(
                    right: 6,
                    bottom: 6,
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(color: Colors.black.withValues(alpha: .45), borderRadius: BorderRadius.circular(6)),
                      child: Ic('ZoomIn', size: 14, color: Colors.white),
                    ),
                  ),
                ]),
        ),
      ),
    );
  }
}

/// round 37: a photo in a large view: pinch / scroll to zoom, drag to move, tap outside, ✕ or Esc to close
Future<void> showImagePreview(BuildContext context, {required Uint8List bytes, String title = ''}) {
  return showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: .88),
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (ctx, _, __) => SafeArea(
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: () => Navigator.of(ctx).pop(),
              child: InteractiveViewer(
                minScale: 1,
                maxScale: 6,
                child: Center(child: Image.memory(bytes, fit: BoxFit.contain, gaplessPlayback: true)),
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 64,
            top: 12,
            child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 14, color: Colors.white, w: FontWeight.w600)),
          ),
          Positioned(
            right: 10,
            top: 6,
            child: Material(
              color: Colors.white.withValues(alpha: .14),
              shape: const CircleBorder(),
              child: IconButton(tooltip: 'Close', onPressed: () => Navigator.of(ctx).pop(), icon: Ic('X', size: 20, color: Colors.white)),
            ),
          ),
        ],
      ),
    ),
    transitionBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
  );
}

// ───────────────────────── text: paragraphs, bullets, **bold**, tables written by the model, ``` templates ─────────────────────────
final _inlineRx = RegExp(r'(\*\*[^*]+\*\*|`[^`]+`|\*[^*\s][^*]*\*|_[^_\s][^_]*_)');
List<InlineSpan> _inline(String text, TextStyle base) {
  final out = <InlineSpan>[];
  var last = 0;
  for (final mt in _inlineRx.allMatches(text)) {
    if (mt.start > last) out.add(TextSpan(text: text.substring(last, mt.start), style: base));
    final p = mt.group(0)!;
    if (p.startsWith('**') && p.length > 4) {
      out.add(
        TextSpan(
          text: p.substring(2, p.length - 2),
          style: base.copyWith(fontWeight: FontWeight.w700),
        ),
      );
    } else if (p.startsWith('`')) {
      out.add(
        TextSpan(
          text: p.substring(1, p.length - 1),
          style: base.copyWith(fontFamily: 'monospace', backgroundColor: C.mutedBg),
        ),
      );
    } else {
      out.add(
        TextSpan(
          text: p.substring(1, p.length - 1),
          style: base.copyWith(fontStyle: FontStyle.italic),
        ),
      );
    }
    last = mt.end;
  }
  if (last < text.length) out.add(TextSpan(text: text.substring(last), style: base));
  return out;
}

final _tblRow = RegExp(r'^\s*\|.*\|\s*$');
final _sepRow = RegExp(r'^\s*\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?\s*$');
List<String> _cells(String l) => l.trim().replaceFirst(RegExp(r'^\|'), '').replaceFirst(RegExp(r'\|$'), '').split('|').map((c) => c.trim()).toList();

class FormattedMsg extends StatelessWidget {
  final String text;
  final void Function(String)? onUse;
  const FormattedMsg(this.text, {super.key, this.onUse});
  @override
  Widget build(BuildContext context) {
    final base = ts(size: 14, color: C.tx, height: 1.45);
    final lines = text.split('\n');
    final out = <Widget>[];
    for (var k = 0; k < lines.length; k++) {
      final line = lines[k];
      if (RegExp(r'^\s*```').hasMatch(line)) {
        final body = <String>[];
        k++;
        while (k < lines.length && !RegExp(r'^\s*```').hasMatch(lines[k])) {
          body.add(lines[k++]);
        }
        final code = body.join('\n');
        out.add(
          Container(
            margin: const EdgeInsets.symmetric(vertical: 4),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: C.mutedBg, borderRadius: BorderRadius.circular(8)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(code, style: ts(size: 13, height: 1.4).copyWith(fontFamily: 'monospace')),
                if (onUse != null)
                  Align(
                    alignment: Alignment.centerRight,
                    child: LinkBtn('Use this', onTap: () => onUse!(code)),
                  ),
              ],
            ),
          ),
        );
        continue;
      }
      if (_tblRow.hasMatch(line) && k + 1 < lines.length && _sepRow.hasMatch(lines[k + 1])) {
        final head = _cells(line), rows = <List<String>>[];
        k += 2;
        while (k < lines.length && _tblRow.hasMatch(lines[k])) {
          rows.add(_cells(lines[k++]));
        }
        k--;
        out.add(_SimpleTable(head: head, rows: rows));
        continue;
      }
      if (RegExp(r'^\s*---+\s*$').hasMatch(line)) {
        out.add(Divider(color: C.bd, height: 14));
        continue;
      }
      if (line.trim().isEmpty) {
        out.add(const SizedBox(height: 6));
        continue;
      }
      final bl = RegExp(r'^\s*(?:[•\-*]|(\d+)\.)\s+(.*)$').firstMatch(line);
      if (bl != null && !RegExp(r'^\s*\*\*').hasMatch(line)) {
        out.add(
          Padding(
            padding: const EdgeInsets.only(left: 2, top: 1, bottom: 1),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 18,
                  child: Text(bl.group(1) != null ? '${bl.group(1)}.' : '•', style: base.copyWith(color: C.acTx)),
                ),
                Expanded(child: SelectableText.rich(TextSpan(children: _inline(bl.group(2)!, base)))),
              ],
            ),
          ),
        );
        continue;
      }
      out.add(SelectableText.rich(TextSpan(children: _inline(line, base))));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: out);
  }
}

class _SimpleTable extends StatelessWidget {
  final List<String> head;
  final List<List<String>> rows;
  const _SimpleTable({required this.head, required this.rows});
  @override
  Widget build(BuildContext context) {
    final b = ts(size: 13);
    Widget cell(String s, {bool h = false}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Text.rich(
        TextSpan(
          children: _inline(s, h ? b.copyWith(fontWeight: FontWeight.w600, color: C.tx2) : b),
        ),
      ),
    );
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        border: Border.all(color: C.bd),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          defaultColumnWidth: const IntrinsicColumnWidth(),
          border: TableBorder(horizontalInside: BorderSide(color: C.bd)),
          children: [
            TableRow(
              decoration: BoxDecoration(color: C.hd),
              children: [for (final h in head) cell(h, h: true)],
            ),
            for (final r in rows) TableRow(children: [for (var j = 0; j < head.length; j++) cell(j < r.length ? r[j] : '')]),
          ],
        ),
      ),
    );
  }
}

// ───────────────────────── structured table (show / list / reports) ─────────────────────────
class ChatTable extends StatelessWidget {
  final M t;
  final void Function(String)? onSend;
  const ChatTable({super.key, required this.t, this.onSend});

  @override
  Widget build(BuildContext context) {
    final cols = asList(t['columns']).map(str).toList();
    final rows = asList(t['rows']).map((r) => asList(r).map(str).toList()).toList();
    final footer = t['footer'] is List ? asList(t['footer']).map(str).toList() : null;
    final align = asList(t['align']).map(str).toList();
    final acts = asList(t['rowActions']);
    final hasActs = acts.any((a) => asList(a).isNotEmpty);
    final summary = asList(t['summary']).map((x) => asList(x).map(str).toList()).where((x) => x.length >= 2).toList();
    final page = str(t['page']);
    final canOpen = page.isNotEmpty && ctl.allowed().contains(page);
    bool right(int j) => j < align.length && align[j] == 'r';
    final b = ts(size: 13);
    final hb = ts(size: 12.5, w: FontWeight.w600, color: C.tx2);
    Widget cell(String s, {bool h = false, bool r = false, bool bold = false}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Text(
        s,
        textAlign: r ? TextAlign.right : TextAlign.left,
        style: h ? hb : (bold ? b.copyWith(fontWeight: FontWeight.w700) : b),
      ),
    );
    return Container(
      margin: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(
        color: C.card,
        border: Border.all(color: C.bd),
        borderRadius: BorderRadius.circular(10),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 4,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Ic('Table', size: 14, color: C.acTx),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text('${str(t['title'])}${str(t['filters']).isNotEmpty ? ' · ${t['filters']}' : ''}', style: ts(size: 13.5, w: FontWeight.w700)),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (rows.isNotEmpty)
                      LinkBtn(
                        'PDF',
                        onTap: () => csv(str(t['title']).ifEmpty('report').replaceAll(RegExp(r'[^\w\- ]+'), '').trim().replaceAll(RegExp(r'\s+'), '_'), cols, [...rows, if (footer != null) footer]),
                      ),
                    if (canOpen) ...[
                      const SizedBox(width: 10),
                      LinkBtn('Open page ↗', onTap: () => ctl.go(page, {'back': 'AI Assistant'})),
                    ],
                  ],
                ),
              ],
            ),
          ),
          if (summary.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final s in summary)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(color: C.mutedBg, borderRadius: BorderRadius.circular(8)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s[0], style: ts(size: 11, color: C.mu)),
                          Text(s[1], style: ts(size: 13, w: FontWeight.w700)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Table(
              defaultColumnWidth: const IntrinsicColumnWidth(),
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              border: TableBorder(
                top: BorderSide(color: C.bd),
                horizontalInside: BorderSide(color: C.bd),
              ),
              children: [
                TableRow(
                  decoration: BoxDecoration(color: C.hd),
                  children: [
                    cell('#', h: true),
                    if (hasActs) cell('', h: true),
                    for (var j = 0; j < cols.length; j++) cell(cols[j], h: true, r: right(j)),
                  ],
                ),
                for (var k = 0; k < rows.length; k++)
                  TableRow(
                    children: [
                      cell('${k + 1}'),
                      if (hasActs)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              for (final a in maps(k < acts.length ? acts[k] : const []))
                                Padding(
                                  padding: const EdgeInsets.only(right: 4),
                                  child: Btn(str(a['label']), sm: true, kind: BtnKind.primary, onTap: onSend == null ? null : () => onSend!(str(a['send']))),
                                ),
                            ],
                          ),
                        ),
                      for (var j = 0; j < cols.length; j++) cell(j < rows[k].length ? rows[k][j] : '', r: right(j)),
                    ],
                  ),
                if (footer != null)
                  TableRow(
                    decoration: BoxDecoration(color: C.mutedBg),
                    children: [
                      cell(''),
                      if (hasActs) cell(''),
                      for (var j = 0; j < cols.length; j++) cell(j < footer.length ? footer[j] : '', r: right(j), bold: true),
                    ],
                  ),
              ],
            ),
          ),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text('No entries', style: ts(size: 13, color: C.mu)),
            ),
          if (str(t['note']).isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Text(str(t['note']), style: ts(size: 12, color: C.mu)),
            ),
        ],
      ),
    );
  }
}

// ───────────────────────── form inside the chat (create / edit drafts) ─────────────────────────
/// The open draft as a form: what the AI understood is filled in; the user fills / corrects the rest and presses the
/// button. It goes back as "label: value" lines, so the server checks it with the same rules as a typed message.
class ChatForm extends StatefulWidget {
  final M form;
  final bool active;
  final void Function(String)? onSend;
  const ChatForm({super.key, required this.form, required this.active, required this.onSend});
  @override
  State<ChatForm> createState() => _ChatFormState();
}

class _ChatFormState extends State<ChatForm> with AutomaticKeepAliveClientMixin {
  late final List<M> fields = maps(widget.form['fields']);
  late final Map<String, String> init = {for (final f in fields) str(f['key']): str(f['value'])};
  // round 37: what was typed is kept on the message itself, so it survives scrolling the form out of view, a redraw,
  // the keyboard opening on a phone or another page being opened in between (before: the card started empty again)
  late final Map<String, String> v = () {
    final saved = widget.form['_v'];
    final m = saved is Map ? {...init, ...saved.map((k, x) => MapEntry(str(k), str(x)))} : {...init};
    widget.form['_v'] = m;
    return m;
  }();
  late bool done = widget.form['_done'] == true;
  // round 41: the products of a challan / quotation / purchase as separate rows: Product, Qty, Rate (one input each)
  late final List<Map<String, String>> lines = () {
    final saved = widget.form['_lines'];
    if (saved is List) return [for (final x in saved) if (x is Map) x.map((k, y) => MapEntry(str(k), str(y)))];
    final f = fields.where((f) => str(f['type']) == 'items').firstOrNull;
    if (f == null) return <Map<String, String>>[];
    final given = asList(f['lines']);
    final l = given.isNotEmpty
        ? [for (final x in given) if (x is Map) {'product': str(x['product']), 'qty': str(x['qty']), 'rate': str(x['rate']), 'gst': str(x['gst'])}]
        : parseItemLines(str(f['value']));
    if (l.isEmpty) l.add({'product': '', 'qty': '', 'rate': '', 'gst': ''});
    widget.form['_lines'] = l;
    return l;
  }();
  final List<(TextEditingController, TextEditingController)> _lc = [];
  (TextEditingController, TextEditingController) _ctl(int i) {
    while (_lc.length <= i) {
      final n = _lc.length;
      _lc.add((TextEditingController(text: n < lines.length ? lines[n]['qty'] : ''), TextEditingController(text: n < lines.length ? lines[n]['rate'] : '')));
    }
    return _lc[i];
  }

  @override
  bool get wantKeepAlive => widget.active && !done;

  @override
  void dispose() {
    for (final (a, b) in _lc) {
      a.dispose();
      b.dispose();
    }
    super.dispose();
  }

  /// the rows → the "items" value sent back to the server ("18mm BWP x 10 @ 2100; Hinges x 5 @ 45")
  void _syncItems() {
    v['items'] = lines.where((l) => str(l['product']).trim().isNotEmpty).map(itemLineText).join('; ');
    widget.form['_lines'] = lines;
  }

  List<M> get missing => fields.where((f) => f['req'] == true && (v[str(f['key'])] ?? '').trim().isEmpty).toList();

  void _submit() {
    if (!widget.active || done || widget.onSend == null) return;
    String text;
    final compose = asList(widget.form['compose']);
    if (compose.isNotEmpty) {
      text = compose
          .map((c) {
            final x = asList(c);
            final val = (v[str(x.length > 1 ? x[1] : '')] ?? '').trim();
            return val.isNotEmpty ? '${str(x[0])}$val' : '';
          })
          .join()
          .trim();
    } else {
      final changed = fields.where((f) => (v[str(f['key'])] ?? '').trim() != (init[str(f['key'])] ?? '').trim()).toList();
      final send = changed.isNotEmpty ? changed : fields.where((f) => (v[str(f['key'])] ?? '').trim().isNotEmpty).toList();
      text = send.map((f) => '${str(f['alias']).ifEmpty(str(f['label']))}: ${(v[str(f['key'])] ?? '').trim().ifEmpty('-')}').join('\n');
    }
    if (text.isEmpty) return;
    setState(() => done = true);
    widget.form['_done'] = true;
    updateKeepAlive();
    widget.onSend!(text);
  }

  void _addLine() => setState(() {
        lines.add({'product': '', 'qty': '', 'rate': '', 'gst': ''});
        _syncItems();
      });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final dis = !widget.active || done || widget.onSend == null;
    final changed = asList(widget.form['changed']).map(str).toSet();
    final products = asList(widget.form['products']).map(str).toList();
    final miss = missing.length;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: dis ? C.mutedBg : C.card,
        border: Border.all(color: dis ? C.bd : C.ac.withValues(alpha: .45)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Opacity(
        opacity: dis && !done ? .7 : 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(str(widget.form['title']), style: ts(size: 14.5, w: FontWeight.w700)),
                if (widget.form['reused'] == true && changed.isNotEmpty && !dis)
                  Text(
                    'Updated: ${fields.where((f) => changed.contains(str(f['key']))).map((f) => str(f['label']).replaceAll(RegExp(r'\s*\(.*?\)'), '')).join(', ')}',
                    style: ts(size: 12, color: C.ok),
                  ),
                if (!dis && miss > 0) Text('$miss required field${miss > 1 ? 's' : ''} left', style: ts(size: 12, color: C.mu)),
              ],
            ),
            const SizedBox(height: 8),
            for (final f in fields)
              if (str(f['type']) == 'items') _itemsEditor(f, products, dis, changed.contains('items')) else _field(f, dis, changed.contains(str(f['key']))),
            if (!dis)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    if (!isPhone(context))
                      Expanded(
                        child: Text('Fill the missing values, then press the button', style: ts(size: 11.5, color: C.mu)),
                      )
                    else
                      const Spacer(),
                    Btn(
                      str(widget.form['submit']).ifEmpty(miss > 0 ? 'Continue' : 'Review & confirm'),
                      icon: 'Send',
                      kind: BtnKind.primary,
                      onTap: asList(widget.form['compose']).isNotEmpty && miss > 0 ? null : _submit,
                    ),
                  ],
                ),
              ),
            if (done)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('Sent ✓', style: ts(size: 12, color: C.mu)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _field(M f, bool dis, bool chg) {
    final k = str(f['key']), type = str(f['type']);
    final val = v[k] ?? '';
    final showErr = str(f['error']).isNotEmpty && val.trim().isNotEmpty && val.trim() == (init[k] ?? '').trim();
    final opts = asList(f['options']).map((o) => o is List ? [str(o.isNotEmpty ? o[0] : ''), str(o.length > 1 ? o[1] : o[0])] : [str(o), str(o)]).toList();
    final label = str(f['label']);
    final t = switch (type) {
      'date' => 'date',
      'password' => 'password',
      'items' || 'note' => 'textarea',
      'amount' => 'number',
      _ => null,
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 4),
      decoration: chg ? BoxDecoration(color: C.okBg, borderRadius: BorderRadius.circular(8)) : null,
      padding: chg ? const EdgeInsets.symmetric(horizontal: 6) : EdgeInsets.zero,
      child: Fld(
        key: ValueKey('ai-${widget.form['module']}-$k'),
        l: label,
        v: val,
        req: f['req'] == true,
        dis: dis,
        ns: true,
        noCheck: true,
        t: type == 'select' ? null : t,
        o: type == 'select' ? opts : null,
        ph: type == 'select' ? 'Select ${label.toLowerCase()}' : str(f['hint']), // the hint is the placeholder (not shown twice)
        e: showErr ? str(f['error']) : null,
        hint: !showErr && type == 'select' && str(f['hint']).isNotEmpty ? str(f['hint']) : null,
        c: (x) => setState(() => v[k] = x),
      ),
    );
  }

  Widget _itemsEditor(M f, List<String> products, bool dis, bool chg) {
    final err = str(f['error']);
    final showErr = err.isNotEmpty && (v['items'] ?? '').trim() == (init['items'] ?? '').trim();
    Widget head(String t, {double? w}) => SizedBox(width: w, child: Text(t, style: ts(size: 11.5, w: FontWeight.w600, color: C.mu)));
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 6),
      decoration: BoxDecoration(color: chg ? C.okBg : C.mutedBg.withValues(alpha: .5), border: Border.all(color: showErr ? C.badBd : C.bd), borderRadius: BorderRadius.circular(8)),
      child: LayoutBuilder(builder: (ctx, bc) {
        final narrow = bc.maxWidth < 430;
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('${str(f['label']).replaceAll(RegExp(r'\s*\(.*?\)'), '')}${f['req'] == true ? ' *' : ''}', style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2))),
            Text('${lines.where((l) => str(l['product']).isNotEmpty).length} line(s)', style: ts(size: 11.5, color: C.mu)),
          ]),
          const SizedBox(height: 6),
          if (!narrow)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(children: [Expanded(child: head('Product name')), const SizedBox(width: 6), head('Quantity', w: 78), const SizedBox(width: 6), head('Rate (₹)', w: 96), const SizedBox(width: 34)]),
            ),
          for (var i = 0; i < lines.length; i++) _itemRow(i, products, dis, narrow),
          if (!dis)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(padding: const EdgeInsets.only(top: 2), child: Btn('Add product', icon: 'Plus', sm: true, onTap: _addLine, tip: 'Add another product line')),
            ),
          if (showErr) Padding(padding: const EdgeInsets.only(top: 4), child: Text(err, style: ts(size: 12, color: C.bad))),
        ]);
      }),
    );
  }

  Widget _itemRow(int i, List<String> products, bool dis, bool narrow) {
    final l = lines[i];
    final (qC, rC) = _ctl(i);
    final p = str(l['product']);
    final prod = Combo(
      key: ValueKey('ai-line-$i-${widget.form['module']}'),
      v: p,
      dis: dis,
      ns: true,
      c: (x) => setState(() {
        l['product'] = x;
        _syncItems();
      }),
      o: [
        if (p.isNotEmpty && !products.contains(p)) [p, p],
        for (final n in products) [n, n],
      ],
      ph: 'Product name',
    );
    final qty = _mini('Qty', qC, dis, (x) {
      l['qty'] = x;
      _syncItems();
    });
    final rate = _mini('Rate', rC, dis, (x) {
      l['rate'] = x;
      _syncItems();
    });
    final del = SizedBox(
      width: 34,
      child: dis
          ? null
          : IconButton(
              tooltip: 'Remove this line',
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              icon: Ic('Trash', size: 16, color: C.mu),
              onPressed: () => setState(() {
                lines.removeAt(i);
                if (i < _lc.length) {
                  final (a, b) = _lc.removeAt(i);
                  a.dispose();
                  b.dispose();
                }
                if (lines.isEmpty) lines.add({'product': '', 'qty': '', 'rate': '', 'gst': ''});
                _syncItems();
              }),
            ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: narrow
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              prod,
              const SizedBox(height: 4),
              Row(children: [Expanded(child: qty), const SizedBox(width: 6), Expanded(child: rate), del]),
            ])
          : Row(children: [Expanded(child: prod), const SizedBox(width: 6), SizedBox(width: 78, child: qty), const SizedBox(width: 6), SizedBox(width: 96, child: rate), del]),
    );
  }

  // round 37: one controller per box for the life of the card (a new one on every redraw lost the cursor and, on
  // phones, the letters being typed)
  Widget _mini(String ph, TextEditingController c, bool dis, void Function(String) set) => TextField(
    controller: c,
    enabled: !dis,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    style: ts(size: 13.5),
    decoration: InputDecoration(
      isDense: true,
      hintText: ph,
      hintStyle: ts(size: 13, color: C.ph),
      // the label stays in sight after a number is typed
      prefixText: ph == 'Rate' ? 'Rate ₹ ' : '$ph ',
      prefixStyle: ts(size: 12.5, color: C.mu),
      // round 43: speak the qty / rate
      suffixIcon: micBtn((said) {
        final v = voiceNumber(said);
        c.value = TextEditingValue(text: v, selection: TextSelection.collapsed(offset: v.length));
        setState(() => set(v));
      }, prompt: ph, dis: dis, size: 14),
      suffixIconConstraints: const BoxConstraints(minWidth: 28, minHeight: 28),
      filled: true,
      fillColor: C.card,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: C.bdIn)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: C.bdIn)),
    ),
    onChanged: (x) => setState(() => set(x)),
  );
}

/// round 41: "18mm BWP x 10 @ 2100; Hinges x 5" → rows (the items text the server sends in a chat form)
List<Map<String, String>> parseItemLines(String s) => [
      for (final part in s.split(';').map((e) => e.trim()).where((e) => e.isNotEmpty))
        () {
          final m = RegExp(r'^(.*?)\s+[x×]\s*([\d.]+)(?:\s*@\s*₹?\s*([\d.]+))?(?:\s*\((\d+(?:\.\d+)?)% GST\))?\s*$').firstMatch(part);
          return m == null ? {'product': part, 'qty': '', 'rate': '', 'gst': ''} : {'product': m.group(1)!.trim(), 'qty': m.group(2) ?? '', 'rate': m.group(3) ?? '', 'gst': m.group(4) ?? ''};
        }(),
    ];

/// one row → "Product x qty @ rate (gst% GST)"
String itemLineText(Map<String, String> l) {
  final q = str(l['qty']).trim(), r = str(l['rate']).trim(), g = str(l['gst']).trim();
  return '${str(l['product']).trim()}${q.isNotEmpty ? ' x $q' : ''}${r.isNotEmpty ? ' @ $r' : ''}${g.isNotEmpty ? ' ($g% GST)' : ''}';
}

// ───────────────────────── confirm card ─────────────────────────
class _ConfirmCard extends StatelessWidget {
  final M p;
  final bool busy;
  const _ConfirmCard({required this.p, required this.busy});
  @override
  Widget build(BuildContext context) {
    final danger = p['danger'] == true;
    final details = asList(p['details']).map((x) => asList(x).map(str).toList()).where((x) => x.length >= 2).toList();
    final warnings = asList(p['warnings']).map(str).where((x) => x.isNotEmpty).toList();
    final chat = AiChat.i;
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .48),
      decoration: BoxDecoration(
        color: danger ? C.badBg : C.acSoft,
        border: Border(top: BorderSide(color: danger ? C.badBd : C.ac.withValues(alpha: .4))),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Ic('Shield', size: 18, color: danger ? C.bad : C.acTx),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(str(p['title']).isNotEmpty ? 'Please check & confirm — ${p['title']}' : 'Please confirm this action', style: ts(size: 14, w: FontWeight.w700)),
                            const SizedBox(height: 2),
                            Text(str(p['summary']), style: ts(size: 13.5, color: C.tx2)),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (details.isNotEmpty)
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      decoration: BoxDecoration(
                        color: C.card,
                        border: Border.all(color: C.bd),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Table(
                        columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth()},
                        border: TableBorder(horizontalInside: BorderSide(color: C.bd)),
                        children: [
                          for (final d in details)
                            TableRow(
                              children: [
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  child: Text(
                                    d[0],
                                    style: ts(size: 12.5, color: C.mu, w: FontWeight.w600),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  child: Text(d[1], style: ts(size: 13)),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  for (final w in warnings)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        children: [
                          Ic('AlertTriangle', size: 13, color: C.warn),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(w, style: ts(size: 12.5, color: C.warn)),
                          ),
                        ],
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Nothing is saved until you confirm. Press the button, or type / say yes, ok, confirm or haan.${str(p['editText']).isNotEmpty ? ' Something wrong? Press Change.' : ''}',
                      style: ts(size: 12, color: C.mu),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // the buttons stay in view, however long the details are
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 10),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                Btn('Cancel', onTap: busy ? null : () => chat.confirmNo()),
                if (str(p['editText']).isNotEmpty) Btn('Change', icon: 'Pencil', onTap: busy ? null : () => chat.putDraft(str(p['editText']))),
                Btn(
                  danger ? 'Yes, delete / cancel it' : (p['source'] == 'wf' ? 'Yes, save it' : 'Yes, do it'),
                  icon: 'CheckCircle',
                  kind: danger ? BtnKind.bad : BtnKind.primary,
                  onTap: busy ? null : () => chat.confirmYes(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ───────────────────────── saved conversations ─────────────────────────
String _when(dynamic dt) {
  final d = istOf(dt); // round 41: IST
  if (d == null) return str(dt);
  final now = istNow();
  final hm = '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  if (d.year == now.year && d.month == now.month && d.day == now.day) return 'Today, $hm';
  const mo = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${mo[d.month - 1]}, $hm';
}

class _HistoryBox extends StatelessWidget {
  final VoidCallback close;
  const _HistoryBox({required this.close});
  @override
  Widget build(BuildContext context) {
    final chat = AiChat.i;
    return ListenableBuilder(
      listenable: chat,
      builder: (_, __) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (chat.sessions.isEmpty && !chat.histLoading)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Center(
                child: Text('No saved conversations yet', style: ts(color: C.mu)),
              ),
            ),
          for (final s in chat.sessions)
            Hover(
              onTap: () {
                close();
                chat.open(s);
              },
              builder: (h) => Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: s['id'] == chat.sessionId ? C.acSoft : (h ? C.mutedBg : null),
                  border: Border(bottom: BorderSide(color: C.bd)),
                ),
                child: Row(
                  children: [
                    Ic('Clock', size: 15, color: C.mu),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            str(s['title']).ifEmpty('Conversation'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ts(size: 14, w: FontWeight.w600),
                          ),
                          Text(_when(s['updatedAt'] ?? s['time']), style: ts(size: 12, color: C.mu)),
                        ],
                      ),
                    ),
                    IconBtn('Trash', tip: 'Delete conversation', onTap: () => chat.remove(str(s['id']))),
                  ],
                ),
              ),
            ),
          if (chat.histLoading)
            const Padding(
              padding: EdgeInsets.all(14),
              child: Center(child: Spinner(s: 20)),
            ),
          if (chat.histMore && !chat.histLoading && chat.sessions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(10),
              child: Center(child: Btn('Load more', onTap: () => chat.fetchSessions())),
            ),
        ],
      ),
    );
  }
}
