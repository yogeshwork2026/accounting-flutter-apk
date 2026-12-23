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
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../app/ctl.dart';
import '../core/api.dart';
import '../core/brand.dart'; // round 145: Accounting / SmartVyapari
import '../core/js.dart';
import '../core/party_rates.dart';
import '../core/search.dart' show similarScore;
import '../core/logic.dart' show money, numStr, numRaw, pname, acc, istNow, istOf, partiesOf, productsOf, calc, Calc, aiSqPer, aiPieceUnit, r2, isAdmin;
import 'party_areas.dart' show AreaList, areaOptions, isPendingOption, pendingAreaMsg; // round 153
import 'doc.dart' show gstIncChoice;
import '../core/voice.dart' show voiceSentence, voiceNumber;
import '../ui/dictation.dart';
import '../ui/photo_viewer.dart';
import '../ui/icons.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'bilty.dart' show cropPhoto;
import 'common.dart';
import 'transfers.dart' show JournalEntryForm;

const _WELCOME = "👋 **${Brand.aiWelcome}**\nAsk me about your stock, challans, parties, payments and reports, or tell me what to create. I only help with this app.";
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
  AiChat._() : dispatch = null {
    // round 92: GST and GST + STP keep separate chats – a switch (or the automatic return to GST) starts a new one
    // and the saved conversations of the other mode are not listed
    Api.bookView.addListener(() {
      newChat(silent: true);
      sessions = [];
      histTotal = 0;
      histPage = 1;
      histMore = true;
      _set();
    });
  }
  static final i = AiChat._();

  /// round 81: a chat of its own for one Dispatch from Pending Orders / SPH Orders (the main chat is not touched).
  /// Every call carries {msgId}; the server makes the challan of that message (Pending; SPH party fixed) and says so
  /// in `dispatched`. `dispatchLost`: someone else has it now / it was already dispatched.
  AiChat.forDispatch(M this.dispatch);
  final M? dispatch;
  void Function(M info)? onDispatched, onLost;

  /// the chat of the nearest AiChatScope (the Dispatch sheet), else the main one
  static AiChat of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AiChatScope>()?.chat ?? i;

  void _dispatchResult(M res) {
    if (dispatch == null) return;
    if (res['dispatched'] is Map) onDispatched?.call(asMap(res['dispatched']));
    if (res['dispatchLost'] is Map) onLost?.call(asMap(res['dispatchLost']));
  }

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
  /// round 65: the other files' entries when "a separate purchase for each file" was asked (sent with the first one)
  List<dynamic>? docQueue;
  String docKind = '';
  int draftNo = 0;
  // round 37: a photo / PDF picked or taken, waiting above the box so a message can go with it (sent together)
  /// round 58: the files waiting above the message box (one, or several photos / pages of ONE bill)
  final List<M> stagedAll = []; // each {name, mime, bytes, url, pdf, size, thumb?}
  static VoidCallback? devPickDate; // development only: screenshots of the calendar
  M? get staged => stagedAll.isEmpty ? null : stagedAll.first;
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
    if (dispatch != null) {
      if (!configLoaded) loadConfig();
      return;
    }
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
    _resetChat();
    history = [];
    view = [
      {'role': 'bot', 'text': _WELCOME},
    ];
    sessionId = null;
    if (!silent) _set();
  }

  /// round 64: everything that belongs to one conversation is dropped when another one starts or is opened – the
  /// attached photo / PDF, the details read from it and waiting for "yes", the files above the box, an open
  /// confirmation card, an error. Before, opening a chat from History kept the photo and the read details of the
  /// chat that was open, so "yes" / "create challan" there used the other chat's document. Any answer still on its
  /// way for the old chat is dropped (_chatNo).
  void _resetChat() {
    _chatNo++;
    busy = false;
    pending = null;
    doc = null;
    docPrompt = null;
    docQueue = null; // round 65
    docKind = '';
    stagedAll.clear();
    err = '';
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
      if (view[k]['form'] != null || view[k]['cform'] != null) f = k;
      if (view[k]['role'] == 'user') u = k;
    }
    return f > u ? f : -1;
  }

  /// one answer of the server → a chat message (round 58: + the search list `pick` and the calendar `datePick`)
  static M _msgOf(M m) => <String, dynamic>{
        'role': m['role'] == 'info' ? 'info' : 'bot',
        'text': str(m['text']),
        if (m['table'] != null) 'table': m['table'],
        if (m['form'] != null) 'form': m['form'],
        if (m['choices'] is List) 'choices': m['choices'],
        if (m['cform'] != null) 'cform': m['cform'],
        if (m['pick'] is Map) 'pick': m['pick'],
        if (m['datePick'] == true) 'datePick': true,
      };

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
            if (dispatch != null) 'dispatch': dispatch,
          },
          timeout: const Duration(seconds: 120),
        ),
      );
      if (my != _chatNo) return;
      final nextHistory = res['history'] is List ? List<dynamic>.from(res['history']) : history;
      history = nextHistory;
      final newMsgs = maps(res['messages'])
          .map(_msgOf)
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
      _dispatchResult(res); // round 81
      if (dispatch == null && nav.isNotEmpty && ctl.allowed().contains(nav)) {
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
      readDoc(dk, text: t);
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

  /// round 59: Confirm on the final form of any module → what is in the form now goes with it; the server checks it
  /// all again (like a new message) and saves only when everything is right, otherwise it asks / shows the form again
  void confirmForm(M form, M edits) {
    if (busy) return;
    pending = null;
    final v = [...view, {'role': 'user', 'text': '✔ Confirm'}];
    view = v;
    _call({'history': history, 'confirm': {'source': 'wf', 'wf': form['wf'], 'edits': edits}}, v);
  }

  /// round 73: an entry saved from the manual form shown in the chat (General Entry) – the chat notes it
  void savedByForm(String text) {
    pending = null;
    for (final m in view) {
      if (m['form'] is Map) (m['form'] as Map)['_done'] = true;
    }
    history.add({'role': 'assistant', 'content': text});
    view = [...view, {'role': 'bot', 'text': text}];
    _set();
    _save(_chatNo);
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
      // round 74: only a photo / PDF sent WITHOUT words waits for the next message; one sent with words ("read this")
      // was answered already, so a later "hello" is a normal chat message and the photo is not sent again
      if (view[k]['role'] == 'user') {
        final tx = str(view[k]['text']).trim();
        return (view[k]['att'] != null && tx.isEmpty) || tx.startsWith('📷 ') || tx.startsWith('📄 ');
      }
    }
    return false;
  }

  /// round 33: what to do with the attached document for any message: 'purchase' (incl. "stock add karna hai"),
  /// 'challan', 'ask' (a question about it: "isme kya hai", "maine image diya na") or null (not about the document)
  static String? docIntent(String t, {bool justAttached = false}) {
    final l = t.toLowerCase();
    // round 74: a greeting / thanks / ok is never about the document (the photo is not sent again for it)
    if (RegExp(r'^\s*(hi+|hello+|hey+|hii+|namaste|namaskar|thanks?|thank\s*you|thx|ok+|okay|theek\s*hai|thik\s*hai|accha|acha|good\s*(morning|evening|night)|bye)\s*[.!?]*\s*$').hasMatch(l)) return null;
    final ref = RegExp(r'\b(this|that|it|attached|uploaded|above|document|doc|photo|pic|picture|image|img|pdf|file|scan|bill|invoice|isme|is\s*me|isse|is\s*se|ise|iss|diya|di|bheja|bheji|dekho|dekh|padho|padh|read|check)\b').hasMatch(l);
    final list = RegExp(r'\b(show|list|dikhao|dikha|pending|today|aaj|report|ledger|balance)\b').hasMatch(l);
    if (!ref && !justAttached) return null;
    if (list && !ref) return null;
    // round 67: a receipt / payment / transfer slip (UPI screenshot, cheque, deposit slip …) → that entry's questions
    if (RegExp(r'\b(transfer|contra|deposit|withdraw|nikala|nikalo)\b').hasMatch(l) || RegExp(r'\bcash\b.*\bbank\b.*\bjama\b').hasMatch(l)) return 'transfer';
    if (RegExp(r'\b(receipt|rasid|raseed|received|jama)\b').hasMatch(l) && !RegExp(r'\b(challan|purchase|quotation|sale)\b').hasMatch(l)) return 'receipt';
    if (RegExp(r'\b(payment|paid|chukaya)\b').hasMatch(l) && !RegExp(r'\b(challan|purchase|quotation|sale)\b').hasMatch(l)) return 'payment';
    if (RegExp(r'\bpurchase|\bkharid|\bkhareed|\bstock\b|\bmaal\s*(aaya|aya|aayi|liya)|\bsupplier|\bcreditor').hasMatch(l)) return 'purchase';
    // round 64: a quotation / a sale (Sales page, without challan) from the document too
    if (RegExp(r'\bquot(e|ation)s?\b|\bestimates?\b').hasMatch(l)) return 'quotation';
    if (!RegExp(r'\bchallan').hasMatch(l) && RegExp(r'\bsales?\b').hasMatch(l)) return 'sale';
    if (RegExp(r'\bchallan|\bbech|\bbikri|\bcustomer|\bdebtor').hasMatch(l)) return 'challan';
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
      final res = asMap(await Api.api('/ai/pdf', method: 'POST', body: {'name': d['name'], 'kind': 'ask', 'question': q, if (before.isNotEmpty) 'context': before, if (d['pdf'] != null) 'data': d['pdf'], if (d['image'] != null) 'image': d['image'], if (d['images'] != null) 'images': d['images']}, timeout: const Duration(seconds: 180)));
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
    final kind = RegExp(r'\bpurchase\b|\bkharid').hasMatch(l)
        ? 'purchase'
        : RegExp(r'\bquot(e|ation)s?\b|\bestimates?\b').hasMatch(l)
            ? 'quotation' // round 64
            : RegExp(r'\bchallan|\bbill banao').hasMatch(l)
                ? 'challan'
                : RegExp(r'\bsales?\b').hasMatch(l)
                    ? 'sale' // round 64: Sales page (without challan)
                    : null;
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
        final x = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1600, maxHeight: 1600, imageQuality: 80); // round 74: smaller = faster
        if (x == null) return;
        name = 'Photo ${istNow().hour.toString().padLeft(2, '0')}:${istNow().minute.toString().padLeft(2, '0')}';
        bytes = await x.readAsBytes();
        mime = 'image/jpeg';
        // round 132: crop the photo before it is sent (Crop, Use full photo, or Cancel = nothing sent)
        final cut = await cropForAi(Uint8List.fromList(bytes));
        if (cut == null) return;
        bytes = cut.$1;
        mime = cut.$2;
      } else {
        // round 58: several photos / PDFs of one bill can be picked together (they make ONE challan / purchase)
        final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp'], dialogTitle: 'Pick PDFs or images');
        if (r.isEmpty) return;
        for (final f in r.skip(1)) {
          final e = f.name.split('.').last.toLowerCase();
          await stage(f.name, await f.readAsBytes(), e == 'pdf' ? 'application/pdf' : e == 'png' ? 'image/png' : e == 'webp' ? 'image/webp' : 'image/jpeg');
        }
        final f = r.first;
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
    if (bytes.isEmpty) return notify('The file is empty');
    // round 74: a big photo from the gallery is made smaller (1600 px, JPEG 80) before it is sent – a phone photo of
    // 3–8 MB becomes about 300 KB, so it uploads and is read much faster (and stays under the web server's limits)
    if (mime != 'application/pdf' && bytes.length > 600 * 1024) {
      final small = await shrinkPhoto(Uint8List.fromList(bytes));
      if (small != null) {
        bytes = small;
        mime = 'image/jpeg';
      }
    }
    if (bytes.length > 10 * 1024 * 1024) return notify('The file is larger than 10 MB');
    final b = Uint8List.fromList(bytes);
    final pdf = mime == 'application/pdf';
    final kb = (b.length / 1024).round();
    if (stagedAll.length >= 8) return notify('Up to 8 photos / files at a time');
    final one = <String, dynamic>{'name': name, 'mime': mime, 'bytes': b, 'url': 'data:$mime;base64,${base64Encode(b)}', 'pdf': pdf, 'size': kb >= 1024 ? '${(kb / 1024).toStringAsFixed(1)} MB' : '$kb KB'};
    stagedAll.add(one);
    _set();
    if (!pdf) {
      final t = await thumbOf(b);
      if (stagedAll.contains(one) && t != null) {
        one['thumb'] = t;
        _set();
      }
    }
  }

  void unstage([M? one]) {
    if (one == null) {
      stagedAll.clear();
    } else {
      stagedAll.remove(one);
    }
    _set();
  }

  /// round 74: a photo made at most 1600 px on its longer side, JPEG quality 80 (in a background isolate); null when it
  /// cannot be read or would not get smaller
  /// round 99: [max] / [quality] – order photos (Pending Challan / SPH Orders) keep more detail (2400 px, JPEG 88) so
  /// small handwriting and product codes stay readable for the AI
  static Future<Uint8List?> shrinkPhoto(Uint8List bytes, {int max = 1600, int quality = 80}) async {
    try {
      final out = max == 1600 && quality == 80 ? await compute(_shrinkJpeg, bytes) : await compute(_shrinkJpegTo, [bytes, max, quality]);
      return out != null && out.length < bytes.length ? out : null;
    } catch (_) {
      return null;
    }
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
    final all = [...stagedAll];
    final a = all.first;
    stagedAll.clear();
    docPrompt = null;
    final pdf = all.every((x) => x['pdf'] == true);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final atts = <M>[];
    for (var k = 0; k < all.length; k++) {
      final x = all[k], id = 'img$stamp-$k', xp = x['pdf'] == true;
      if (!xp) {
        fullImages[id] = x['bytes'] as Uint8List;
        AiPhotoStore.save(id, x['bytes'] as Uint8List); // round 144: the full photo stays on this device for later
      }
      atts.add({'id': id, 'name': x['name'], 'kind': xp ? 'pdf' : 'image', 'size': x['size'], if (x['thumb'] != null) 'thumb': x['thumb']});
    }
    final bubble = <String, dynamic>{
      'role': 'user',
      'text': t,
      'att': atts.first,
      if (atts.length > 1) 'atts': atts, // round 58: several photos / pages of one bill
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
    doc = {
      'name': all.length > 1 ? '${all.length} ${pdf ? 'PDFs' : 'photos'}' : a['name'],
      if (a['pdf'] == true) 'pdf': a['url'] else 'image': a['url'],
      if (all.length > 1) 'images': [for (final x in all) x['url']], // round 58: the server reads each (round 65: one entry, one per file, or asks)
      if (all.length > 1) 'names': [for (final x in all) str(x['name'])],
      'text': t, // round 65: what was typed with the files (one / separate entries, which files, bill type, date)
    };
    view = [...view, bubble];
    if (t.isEmpty) {
      readDoc('auto');
      return;
    }
    final dk = docAsk(t) ?? docIntent(t, justAttached: true);
    if (dk == 'ask') {
      askDoc(t);
    } else {
      readDoc(dk ?? 'auto', text: t);
    }
  }

  /// round 102: the bill type only as the document says it – a bill that shows no tax is no longer called "STP"; the
  /// chat asks GST or STP (GST mode: "create this entry in GST mode?")
  static String _typeRead(M res) {
    final sm = asMap(res['summary']);
    final t = sm.containsKey('billType') ? str(sm['billType']) : (RegExp(r'^(?:Bill type|Type): (GST|CASH)', multiLine: true).firstMatch(str(res['prompt']))?.group(1) ?? '');
    return t == 'GST' ? 'Tax (GST)' : t == 'CASH' ? 'STP' : 'not shown on the bill – I will ask GST or STP';
  }

  /// round 37: what the AI could not read for sure on the photo – shown so the user checks it
  static String _unclear(M sm) {
    final u = asList(sm['unclear']).map(str).where((x) => x.isNotEmpty).toList();
    return u.isEmpty ? '' : '\n❓ **Not clear on the document:** ${u.join('; ')}. Please check these, or tell me the right values.';
  }

  /// read the attached document on the server → show every detail read → ask before going further
  Future<void> readDoc(String kind, {String text = ''}) async {
    final d = doc;
    if (d == null || busy) return;
    err = '';
    busy = true;
    _set();
    final my = _chatNo;
    final shown = view;
    try {
      // round 57: a challan (or a document the AI has to work out) goes through the challan flow first
      if (kind == 'challan' || kind == 'auto' || kind == 'quotation' || kind == 'sale') {
        if (await _challanDoc(kind, text)) return;
        if (my != _chatNo) return;
      }
      final res = asMap(await Api.api('/ai/pdf', method: 'POST', body: {'name': d['name'], 'kind': kind, if (d['pdf'] != null) 'data': d['pdf'], if (d['image'] != null) 'image': d['image'], if (d['images'] != null) 'images': d['images'], if (d['names'] != null) 'names': d['names'], 'text': text.isNotEmpty ? text : str(d['text'])}, timeout: const Duration(seconds: 120)));
      if (my != _chatNo) return;
      busy = false;
      // round 37: 'auto' – the server says what the document is (purchase, challan, expense, receipt, payment or 'ask')
      final k = str(res['kind']).ifEmpty(kind == 'auto' ? 'purchase' : kind);
      if (str(res['answer']).isNotEmpty || k == 'ask') {
        final a = str(res['answer']).ifEmpty('I could not tell what this document is. Tell me what to make from it.');
        history.add({'role': 'user', 'content': '[Attached ${d['image'] != null ? 'photo' : 'PDF'} ${d['name']}]'});
        // round 65: several files for different parties – "one entry or one per file?" (the files read are kept on it)
        history.add({'role': 'assistant', 'content': a, if (res['multi'] is Map) 'multi': res['multi']});
        if (res['multi'] is Map) doc = null; // the answer (one / separate) goes to the chat, the files read are on the question
        view = [...shown, {'role': 'bot', 'text': a, if (res['choices'] is List) 'choices': res['choices']}];
        _set();
        _save(my);
        return;
      }
      final sm = asMap(res['summary']);
      if (const ['expense', 'receipt', 'payment', 'transfer'].contains(k)) {
        final what = {'expense': 'Expense', 'receipt': 'Receipt (money received)', 'payment': 'Payment (money paid)', 'transfer': 'Transfer (Contra)'}[k]!;
        final who = str(sm['party']).ifEmpty(str(sm['partyRead']));
        view = [
          ...shown,
          {
            'role': 'info',
            'text': '🔎 **Details read from ${str(sm['file']).ifEmpty(str(d['name']))}**\n'
                'It looks like: **$what**'
                '${who.isNotEmpty ? ' · ${k == 'expense' ? 'Paid to' : k == 'receipt' ? 'From' : k == 'transfer' ? 'Accounts' : 'To'}: **$who**' : ''}'
                '${n0(sm['total']) > 0 ? ' · Amount **${money(n0(sm['total']))}**' : ''}'
                '${str(sm['date']).isNotEmpty ? ' · Date ${sm['date']}' : ''}${str(sm['mode']).isNotEmpty ? ' · ${sm['mode']}' : ''}'
                '${str(sm['note']).isNotEmpty ? '\n${sm['note']}' : ''}'
                '${str(sm['warning']).isNotEmpty ? '\n⚠️ ${sm['warning']}' : ''}'
                '${_unclear(sm)}',
          },
        ];
        docPrompt = str(res['prompt']);
        docKind = k;
        docQueue = res['queue'] is List && (res['queue'] as List).isNotEmpty ? List<dynamic>.from(res['queue']) : null; // round 65
        if (str(res['note']).isNotEmpty) view = [...view, {'role': 'info', 'text': str(res['note'])}];
        docYes(''); // round 59: straight into the questions
        return;
      }
      final sale = k == 'challan';
      final party = str(sale ? sm['customer'] : sm['supplier']);
      final read = str(sm['partyRead']);
      var sn = 0; // round 157: each line read gets its number (1, 2, 3 …)
      final rows = asList(sm['lines']).map((x) {
        final l = asMap(x);
        return ['${++sn}', str(l['desc']), numStr(l['qty']), money(n0(l['rate'])), money(n0(l['amt']) > 0 ? n0(l['amt']) : n0(l['qty']) * n0(l['rate'])), str(l['product']).ifEmpty(str(l['guess']).isNotEmpty ? '❓ maybe ${l['guess']} (I will ask)' : '❓ not found (I will ask)')];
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
              '\nType: ${_typeRead(res)} · ${rows.length} item line(s)${n0(sm['rowsCounted']) > rows.length ? ' (the bill shows ${n0(sm['rowsCounted']).toInt()})' : ''}, ${n0(sm['matched']).toInt()} matched to your products · Total ${money(n0(sm['total']))}'
              '${un > 0 ? '\n⚠️ $un line(s) are not an exact match to your products. I will show the closest products and ask which one, or offer to add a new product.' : ''}'
              '${str(sm['warning']).isNotEmpty ? '\n⚠️ ${sm['warning']}' : ''}'
              '${_unclear(sm)}',
          if (rows.isNotEmpty) 'table': {'title': 'Items read', 'columns': ['#', 'As written', 'Qty', 'Rate', 'Amount', 'Your product'], 'align': ['r', 'left', 'r', 'r', 'r', 'left'], 'rows': rows},
        },
      ];
      docPrompt = str(res['prompt']);
      docKind = k;
      // round 65: "a separate entry for each file" → the other files' entries open one by one after each save
      docQueue = res['queue'] is List && (res['queue'] as List).isNotEmpty ? List<dynamic>.from(res['queue']) : null;
      if (str(res['note']).isNotEmpty) view = [...view, {'role': 'info', 'text': str(res['note'])}];
      // round 59: straight into the same step-by-step questions and the final form (nothing is saved before Confirm)
      docYes('');
    } catch (e) {
      if (my != _chatNo) return;
      busy = false;
      view = [...shown, {'role': 'bot', 'text': '❌ ${_errText(e).replaceAllMapped(RegExp(r'\b[A-Z]+(?:_[A-Z]+)+\b'), (m) => '`${m[0]}`')}'}];
      _set();
    }
  }

  /// round 57: Confirm on the challan form → the server checks everything again and saves (nothing is saved before)
  void confirmChallan(M data) {
    if (busy) return;
    M? cf;
    for (var k = history.length - 1; k >= 0; k--) {
      final h = history[k];
      if (h is Map && (h['role'] == 'assistant' || h['role'] == 'bot')) {
        if (h['cf'] is Map) cf = asMap(h['cf']);
        break;
      }
    }
    final v = [...view, {'role': 'user', 'text': '✔ Confirm'}];
    view = v;
    _call({'history': history, 'confirm': {'source': 'cflow', 'data': data, if (cf != null) 'cf': cf}}, v);
  }

  /// round 144: where the server keeps the photos just read (Wasabi) goes on the photos of the message, so a saved chat
  /// opened again (on any device) can show the full photo, not only its small preview
  void _keepFileKeys(List<M> shown, List<dynamic> h) {
    try {
      final last = h.isEmpty ? null : h.last;
      final files = last is Map ? maps(last['files']) : <M>[];
      if (files.isEmpty) return;
      final bubble = shown.lastWhere((x) => x['role'] == 'user' && (x['att'] != null || x['atts'] != null), orElse: () => <String, dynamic>{});
      if (bubble.isEmpty) return;
      final atts = bubble['atts'] is List ? maps(bubble['atts']) : [asMap(bubble['att'])];
      for (var i = 0; i < atts.length && i < files.length; i++) {
        final k = str(files[i]['key']);
        if (k.isNotEmpty && atts[i]['kind'] != 'pdf') atts[i]['key'] = k;
      }
      if (bubble['atts'] is List) {
        bubble['atts'] = atts;
        bubble['att'] = atts.first;
      } else {
        bubble['att'] = atts.first;
      }
    } catch (_) {}
  }

  /// round 57: a photo / PDF for a challan → the challan flow (party, project, products matched; questions one by one;
  /// then the form). false when it is not one of our challans, or the server cannot read it this way (older path then).
  Future<bool> _challanDoc(String kind, String text) async {
    final d = doc;
    if (d == null) return false;
    final my = _chatNo;
    final shown = view;
    final res = asMap(await Api.api('/ai/challan-doc', method: 'POST', body: {'name': d['name'], 'kind': kind, 'text': text, 'history': history, if (d['pdf'] != null) 'data': d['pdf'], if (d['image'] != null) 'image': d['image'], if (d['images'] != null) 'images': d['images'], if (d['names'] != null) 'names': d['names'], if (dispatch != null) 'dispatch': dispatch}, timeout: const Duration(seconds: 150)));
    if (my != _chatNo) return true;
    if (res['dispatchLost'] is Map) {
      _dispatchResult(res);
      doc = null;
      view = [...shown, ...maps(res['messages']).map(_msgOf)];
      busy = false;
      _set();
      return true;
    }
    if (res['fallback'] == true || res['history'] is! List) return false;
    history = List<dynamic>.from(res['history']);
    _keepFileKeys(shown, history); // round 144
    doc = null;
    final msgs = maps(res['messages']).map(_msgOf).toList();
    view = [...shown, ...msgs];
    busy = false;
    _set();
    _save(my);
    return true;
  }

  void docYes(String said) {
    final pr = docPrompt;
    if (pr == null) return;
    docPrompt = null;
    doc = null;
    final v = said.trim().isEmpty ? view : [...view, {'role': 'user', 'text': said}];
    history.add({'role': 'user', 'content': pr});
    final q = docQueue;
    docQueue = null;
    _call({'history': history, if (q != null) 'docQueue': q}, v); // the workflow opens the filled form + confirm card; saving still needs "yes"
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
  // round 64: one save at a time per chat – a second answer that came before the first save finished used to save
  // the same chat again as another conversation (it had no id yet)
  Future<void>? _saving;
  Future<void> _save(int my) {
    final prev = _saving;
    final f = () async {
      if (prev != null) await prev.catchError((_) {});
      if (my != _chatNo) return;
      await _save0(my);
    }();
    _saving = f;
    return f;
  }

  Future<void> _save0(int my) async {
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
    // round 64: the conversation is always read again from the server, so it is exactly as it was last saved (the
    // History list keeps a copy from when it was loaded, which can be older)
    var v = s['view'], h = s['history'];
    try {
      final full = asMap(await Api.api('/ai/conversations/${s['id']}'));
      if (full['view'] is List && (full['view'] as List).isNotEmpty) {
        v = full['view'];
        h = full['history'];
      }
    } catch (e) {
      if (v is! List || v.isEmpty) return notify(_errText(e));
    }
    _resetChat();
    history = h is List ? List<dynamic>.from(h) : [];
    view = v is List && v.isNotEmpty
        ? maps(v)
        : [
            {'role': 'bot', 'text': _WELCOME},
          ];
    sessionId = str(s['id']);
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
  /// round 81: the Dispatch sheet of Pending Orders / SPH Orders shows this page with its own chat and title
  final AiChat? chat;
  final String? title, subtitle;
  final VoidCallback? onClose;
  const AssistantPage(this.a, {super.key, this.chat, this.title, this.subtitle, this.onClose});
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
  late final AiChat chat = widget.chat ?? AiChat.i;
  bool get _embedded => widget.chat != null;
  final input = TextEditingController();
  late final dict = Dictation(input, convert: voiceSentence); // round 110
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
    dict.addListener(_dictChanged); // round 110: the box's hint says when it is listening
    if (!_embedded) AiChat.devPickDate = _pickDate;
    _draft = chat.draftNo;
    // round 106: Enter makes a new line (desktop and phone); only the Send button sends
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
    dict.dispose();
    input.dispose();
    focus.dispose();
    scroll.dispose();
    super.dispose();
  }

  bool _wasListening = false;
  void _dictChanged() {
    if (mounted && dict.active != _wasListening) setState(() => _wasListening = dict.active);
  }

  void _send([String? t]) {
    final text = t ?? input.text;
    if ((text.trim().isEmpty && chat.staged == null) || chat.busy) return;
    if (t == null) dict.stop(); // round 110: Send ends the listening; nothing heard later goes into the next message
    if (t == null) input.clear();
    _refocus = focus.hasFocus || t == null;
    chat.send(text);
    WidgetsBinding.instance.addPostFrameCallback((_) => _toEnd());
  }

  /// round 58: the calendar for the challan date → "dd-mm-yyyy" goes to the AI like a typed date
  Future<void> _pickDate() async {
    final now = istNow();
    final first = DateTime.tryParse(Api.entryMinDate) ?? DateTime(now.year - 3); // round 101: no date before the start date
    final d = await showDatePicker(context: context, initialDate: DateTime(now.year, now.month, now.day), firstDate: first, lastDate: DateTime(now.year + 1, 12, 31), helpText: 'Challan date');
    if (d == null || !mounted) return;
    _send('${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}');
  }

  /// round 58: one more photo / page of the same bill (camera on a phone, else a file)
  void _addPage() {
    if (isPhone(context) || _camDesktop) {
      openModal(
        (ctx) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ListTile(leading: Ic('Camera', size: 18, color: C.acTx), title: const Text('Take a photo'), onTap: () {
            Navigator.of(ctx).pop();
            chat.attachDoc(camera: true);
          }),
          ListTile(leading: Ic('FileText', size: 18, color: C.acTx), title: const Text('Pick from gallery / files'), onTap: () {
            Navigator.of(ctx).pop();
            chat.attachDoc();
          }),
        ]),
        title: 'Add a page',
        maxWidth: 380,
      );
    } else {
      chat.attachDoc();
    }
  }

  void _history() {
    chat.fetchSessions(reset: true);
    openModal((ctx) => _HistoryBox(close: () => Navigator.of(ctx).pop()), title: 'Recent conversations', maxWidth: 520);
  }

  @override
  Widget build(BuildContext context) {
    final phone = isPhone(context);
    final lf = chat.lastFormIdx;
    // round 110: the mic only types: the words go into the box as they are heard, a pause never sends, speaking again
    // after a pause adds to the same box; the Send button sends. (round 37: number words become digits.)
    final Widget? mic = Dictation.available
        ? Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: DictationMic(dict, disabled: chat.busy, box: 34, icon: 18, btnKey: const ValueKey('micTabStop'), tabStop: true), // round 107: Tab – input → microphone → Send
          )
        : null;
    final header = _embedded
        ? Padding(
            padding: EdgeInsets.only(bottom: phone ? 6 : 10),
            child: Row(children: [
              const Tile('Wand', c: 'purple', box: 36, icon: 17),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(widget.title ?? 'AI Assistant', maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 16, w: FontWeight.w700)),
                  if (widget.subtitle != null) Text(widget.subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: ts(size: 12, color: C.mu)),
                ]),
              ),
              if (widget.onClose != null) IconBtn('X', tip: 'Close', size: 20, box: 36, onTap: widget.onClose),
            ]),
          )
        : Padding(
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
        // round 58: "📅 …" opens the calendar (the date picked is sent as dd-mm-yyyy)
        if (chat.view.isNotEmpty && !chat.busy && chat.pending == null && ((chat.view.last['choices'] is List && (chat.view.last['choices'] as List).isNotEmpty) || chat.view.last['datePick'] == true))
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 8),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in asList(chat.view.last['choices']))
                if (c is List && c.length >= 2) _Chip(str(c[0]), () => str(c[0]).startsWith('📅') && chat.view.last['datePick'] == true ? _pickDate() : _send(str(c[1]))),
              if (chat.view.last['datePick'] == true && !asList(chat.view.last['choices']).any((c) => c is List && str(c[0]).startsWith('📅')))
                _Chip(chat.view.last['text'].toString().contains('Date samajh') || RegExp(r'\b(aaj|kal|chuniye)\b').hasMatch(str(chat.view.last['text'])) ? '📅 Calendar se date chuniye' : '📅 Pick a date', _pickDate),
            ]),
          ),
        // round 58: every party / product in a list that can be searched (typed or spoken) right in the chat
        if (chat.view.isNotEmpty && !chat.busy && chat.pending == null && chat.view.last['pick'] is Map)
          PickList(
            key: ObjectKey(chat.view.last),
            kind: str(asMap(chat.view.last['pick'])['kind']),
            open: asMap(chat.view.last['pick'])['open'] == true,
            hi: RegExp(r'\b(chuniye|kijiye|bataiye|likhiye|naam|ki|ka)\b').hasMatch(str(chat.view.last['text'])),
            names: asMap(chat.view.last['pick'])['names'] is List ? asList(asMap(chat.view.last['pick'])['names']).map(str).toList() : null,
            onPick: (n) => _send(n),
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
              child: InkWell(mouseCursor: kClick, 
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
    final many = chat.stagedAll.length;
    Widget thumb(M x) => ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: x['pdf'] == true
              ? Container(width: 52, height: 52, color: C.mutedBg, alignment: Alignment.center, child: Ic('FileText', size: 22, color: C.acTx))
              : InkWell(mouseCursor: kClick, 
                  onTap: () => showImagePreview(context, bytes: x['bytes'] as Uint8List, title: str(x['name'])),
                  child: Image.memory(x['bytes'] as Uint8List, width: 52, height: 52, fit: BoxFit.cover, cacheWidth: 160),
                ),
        );
    // round 58: several photos / pages wait together; each has its own ✕, and "+ page" adds one more
    final stagedRow = st == null
        ? null
        : Container(
            padding: EdgeInsets.fromLTRB(phone ? 10 : 16, 8, phone ? 8 : 12, 0),
            color: C.card,
            child: many == 1
                ? Row(
                    children: [
                      thumb(st),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(str(st['name']), maxLines: 1, overflow: TextOverflow.ellipsis, style: ts(size: 13.5, w: FontWeight.w600)),
                          Text('${st['size']} · add a message (optional) and press Send', style: ts(size: 12, color: C.mu)),
                        ]),
                      ),
                      if (!chat.busy) IconBtn('Plus', tip: 'Add another photo / page of the same bill', onTap: () => _addPage()),
                      IconBtn('X', tip: 'Remove', onTap: chat.busy ? null : () => chat.unstage()),
                    ],
                  )
                : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(
                      height: 60,
                      child: ListView(scrollDirection: Axis.horizontal, children: [
                        for (final x in chat.stagedAll)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Stack(clipBehavior: Clip.none, children: [
                              thumb(x),
                              Positioned(
                                right: -6,
                                top: -6,
                                child: InkWell(mouseCursor: kClick, 
                                  onTap: chat.busy ? null : () => chat.unstage(x),
                                  child: Container(width: 20, height: 20, decoration: BoxDecoration(color: Colors.black.withValues(alpha: .6), shape: BoxShape.circle), alignment: Alignment.center, child: Ic('X', size: 12, color: Colors.white, stroke: 2.4)),
                                ),
                              ),
                            ]),
                          ),
                        if (!chat.busy && many < 8)
                          InkWell(mouseCursor: kClick, 
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => _addPage(),
                            child: Container(width: 52, height: 52, decoration: BoxDecoration(border: Border.all(color: C.bdIn), borderRadius: BorderRadius.circular(8)), alignment: Alignment.center, child: Ic('Plus', size: 20, color: C.acTx)),
                          ),
                      ]),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(children: [
                        Expanded(child: Text('$many files · all are read together as ONE challan / purchase. Add a message (optional) and press Send', style: ts(size: 12, color: C.mu))),
                        IconBtn('X', tip: 'Remove all', onTap: chat.busy ? null : () => chat.unstage()),
                      ]),
                    ),
                  ]),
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
            child: MouseRegion(
              cursor: chat.busy ? SystemMouseCursors.basic : SystemMouseCursors.click, // round 106: the pointer over the (+)
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: C.acSoft, borderRadius: BorderRadius.circular(20)),
                alignment: Alignment.center,
                child: Ic('Plus', size: 20, color: C.acTx, stroke: 2),
              ),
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
                      // round 111: a taller box – grows up to about a third of the screen (6–12 lines), so long dictated
                      // text is readable without scrolling much
                      minLines: dict.active ? 3 : 1,
                      maxLines: (MediaQuery.sizeOf(context).height / 3 / 21).floor().clamp(6, 12),
                      keyboardType: TextInputType.multiline,
                  textInputAction: TextInputAction.newline, // round 106: Enter = new line
                      style: ts(size: 14.5),
                      decoration: InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        hintText: dict.active ? 'Listening… speak – pauses are fine, then press Send' : st != null ? 'Add a message with it (optional)…' : p != null ? 'Type yes to save, or a change…' : 'Type instruction or ask anything…',
                        hintStyle: ts(size: 14, color: C.ph),
                        contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      ),
                      // round 106: no send on Enter – the Send button sends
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
                // round 107: Tab reaches it after the microphone; Enter or Space on it sends (a ring shows it has the focus)
                child: FocusRing(
                  key: const ValueKey('aiSend'),
                  radius: 20,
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
    return AiChatScope(
      chat: chat,
      child: Padding(
        padding: _embedded ? EdgeInsets.fromLTRB(phone ? 0 : 14, 4, phone ? 0 : 14, phone ? 0 : 14) : EdgeInsets.fromLTRB(phone ? 0 : 22, phone ? 8 : 18, phone ? 0 : 22, phone ? 0 : 18),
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
      ),
    );
  }
}

/// round 81: which chat the cards inside the page use (the Dispatch sheet has its own)
class AiChatScope extends InheritedWidget {
  final AiChat chat;
  const AiChatScope({super.key, required this.chat, required super.child});
  @override
  bool updateShouldNotify(AiChatScope old) => old.chat != chat;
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
    final wide = m['table'] != null || m['form'] != null || m['cform'] != null;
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
                if (m['atts'] is List)
                  Wrap(spacing: 6, runSpacing: 6, alignment: WrapAlignment.end, children: [for (final x in maps(m['atts'])) _AttView(a: x, small: true, all: maps(m['atts']))])
                else if (m['att'] is Map)
                  _AttView(a: asMap(m['att'])),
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
                if (m['form'] != null) ChatForm(key: ObjectKey(m['form']), form: m['form'] is Map<String, dynamic> ? m['form'] as Map<String, dynamic> : asMap(m['form']), active: formActive, onSend: onSend),
                if (m['cform'] != null) ChallanFormCard(key: ObjectKey(m['cform']), form: _live(m), active: formActive && onSend != null, onCancel: () => onSend?.call('Cancel Changes'), onConfirm: (d) => AiChat.of(context).confirmChallan(d)),
              ],
            ),
    );
    return Align(alignment: user ? Alignment.centerRight : Alignment.centerLeft, child: body);
  }
}

// ───────────────────────── round 37: a photo / PDF inside a user message, and the large preview ─────────────────────────
class _AttView extends StatelessWidget {
  final M a;
  final bool small; // round 58: one of several photos in one message
  final List<M> all; // round 144: every photo of the message (the viewer swipes between them)
  const _AttView({required this.a, this.small = false, this.all = const []});

  /// round 144: the photos of the message in the full-screen viewer, each at full quality: the photo in memory, else
  /// the copy kept on this device, else the original from the server (Wasabi); the small preview shows meanwhile
  void _open(BuildContext context) {
    final list = [for (final x in (all.isEmpty ? [a] : all)) if (x['kind'] != 'pdf') x];
    final at = list.indexWhere((x) => str(x['id']) == str(a['id']));
    showPhotoGallery(context, [
      for (final x in list)
        ViewerPhoto(
          bytes: AiChat.fullImages[str(x['id'])],
          load: () => AiPhotoStore.full(x),
          preview: AiPhotoStore.thumbOf(x),
          title: str(x['name']),
        ),
    ], start: at < 0 ? 0 : at);
  }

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
    Uint8List? tiny;
    if (full == null && th.startsWith('data:')) {
      try {
        tiny = base64Decode(th.substring(th.indexOf(',') + 1));
      } catch (_) {}
    }
    final img = full ?? tiny;
    final w = small ? (isPhone(context) ? 96.0 : 120.0) : (isPhone(context) ? 210.0 : 260.0);
    return Tooltip(
      message: 'Open the photo',
      child: InkWell(mouseCursor: kClick, 
        borderRadius: BorderRadius.circular(10),
        onTap: img == null && str(a['key']).isEmpty ? null : () => _open(context),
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

/// round 144: the full photos of AI Assistant messages. Each photo sent is kept on this device (app files, ai_photos/,
/// the newest 300 / 60 days) and, when the shop keeps AI files in Wasabi, on the server – so a saved chat opened again
/// shows the photo at its own quality, not the 320-pixel preview kept in the chat.
class AiPhotoStore {
  static Directory? _d;
  static Future<Directory> _dir() async {
    if (_d != null) return _d!;
    final d = Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}ai_photos');
    if (!await d.exists()) await d.create(recursive: true);
    return _d = d;
  }

  static String _name(String id) => id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  static Future<void> save(String id, Uint8List b) async {
    try {
      final d = await _dir();
      await File('${d.path}${Platform.pathSeparator}${_name(id)}').writeAsBytes(b, flush: true);
      _prune(d);
    } catch (_) {}
  }

  static Future<void> _prune(Directory d) async {
    try {
      final files = (await d.list().toList()).whereType<File>().toList();
      if (files.length <= 300) return;
      final dated = [for (final f in files) (f, (await f.stat()).modified)]..sort((a, b) => b.$2.compareTo(a.$2));
      final cut = DateTime.now().subtract(const Duration(days: 60));
      for (var i = 0; i < dated.length; i++) {
        if (i >= 300 || dated[i].$2.isBefore(cut)) await dated[i].$1.delete().catchError((_) => dated[i].$1);
      }
    } catch (_) {}
  }

  static Future<Uint8List?> read(String id) async {
    try {
      final f = File('${(await _dir()).path}${Platform.pathSeparator}${_name(id)}');
      if (await f.exists()) return await f.readAsBytes();
    } catch (_) {}
    return null;
  }

  static Uint8List? thumbOf(M a) {
    final th = str(a['thumb']);
    if (!th.startsWith('data:')) return null;
    try {
      return base64Decode(th.substring(th.indexOf(',') + 1));
    } catch (_) {
      return null;
    }
  }

  /// the full photo of an attachment: memory → this device → the server; null when none is kept
  static Future<Uint8List?> full(M a) async {
    final id = str(a['id']);
    final m = AiChat.fullImages[id];
    if (m != null) return m;
    final disk = await read(id);
    if (disk != null) return AiChat.fullImages[id] = disk;
    final k = str(a['key']);
    if (k.isNotEmpty) {
      try {
        final r = await http.get(Uri.parse('${Api.base}/ai/file').replace(queryParameters: {'key': k}), headers: {if (Api.getToken() != null) 'Authorization': 'Bearer ${Api.getToken()}'}).timeout(const Duration(seconds: 60));
        if (r.statusCode == 200 && r.bodyBytes.length > 64) {
          save(id, r.bodyBytes);
          return AiChat.fullImages[id] = r.bodyBytes;
        }
      } catch (_) {}
    }
    return null;
  }
}

/// round 37: a photo in a large view. Round 144: the one full-screen viewer of the app (ui/photo_viewer.dart) – the whole
/// photo at its own quality, pinch / wheel / double tap / buttons to zoom, closes only with ✕, Back or Esc.
Future<void> showImagePreview(BuildContext context, {required Uint8List bytes, String title = '', String caption = ''}) =>
    showPhotoViewer(context, bytes: bytes, title: title, caption: caption);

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

  @override
  void initState() {
    super.initState();
    if (widget.form['module'] == 'Challan') PartyRates.load(); // round 156: the party-wise rates (for a product picked here)
  }

  // round 41: the products of a challan / quotation / purchase as separate rows: Product, Qty, Rate (one input each)
  late final List<Map<String, String>> lines = () {
    final saved = widget.form['_lines'];
    if (saved is List) return [for (final x in saved) if (x is Map) x.map((k, y) => MapEntry(str(k), str(y)))];
    final f = fields.where((f) => str(f['type']) == 'items').firstOrNull;
    if (f == null) return <Map<String, String>>[];
    final given = asList(f['lines']);
    final l = given.isNotEmpty
        ? [
            for (final x in given)
              if (x is Map)
                {
                  'product': str(x['product']),
                  // round 105: pieces worked out from sq.ft are shown whole when they are that close (0.99968 → 1)
                  'qty': n0(x['sq']) > 0 && str(x['qty']).isNotEmpty ? aiNearWhole(n0(x['qty']).toDouble()) : str(x['qty']),
                  'rate': str(x['rate']),
                  'gst': str(x['gst']),
                  'unit': str(x['unit']),
                  'saved': str(x['saved']),
                  if (n0(x['sq']) > 0) 'sq': numRaw(n0(x['sq'])), // round 107: full sq.ft per piece (12.0038 was shown and used as 12)
                  // round 105: the unit the user picked for a Sq.Ft product (pcs / sqft) and its sq.ft per piece
                  if (str(x['qu']).isNotEmpty) 'qu': str(x['qu']),
                  if (str(x['pu']).isNotEmpty) 'pu': str(x['pu']),
                  if (n0(x['sq']) > 0 || n0(x['per']) > 0) 'per': (n0(x['sq']) > 0 ? n0(x['sq']) : n0(x['per'])).toString(),
                }
          ]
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
    final pair = _lc[i];
    if (i < lines.length) {
      final q = str(lines[i]['qty']), r = str(lines[i]['rate']);
      if (pair.$1.text != q && q.isNotEmpty) pair.$1.text = q;
      if (pair.$2.text != r && r.isNotEmpty) pair.$2.text = r;
    }
    return pair;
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

  /// round 64: a field sent with [when] (General Entry: To party / Expense category / Income category) shows only while
  /// that other field has one of the listed values (Entry type = Party / Expense / Income)
  bool _vis(M f) {
    final w = f['when'];
    if (w is! Map) return true;
    final cur = (v[str(w['key'])] ?? '').trim().toLowerCase();
    return (w['values'] is List ? (w['values'] as List) : const []).any((x) => str(x).toLowerCase() == cur);
  }

  List<M> get missing => fields.where((f) => _vis(f) && f['req'] == true && f['type'] != 'items' && (v[str(f['key'])] ?? '').trim().isEmpty).toList();

  // ── round 59: the final form (any module): Qty, Rate, Amount per line, Total Qty and Total; Confirm saves ──
  bool get fin => widget.form['final'] == true;
  bool get hi => widget.form['hi'] == true;
  String tt(String h, String e) => hi ? h : e;
  bool get rateOptional => widget.form['rateOptional'] == true;
  bool get gstBill {
    final b = (v['bill'] ?? '').toUpperCase();
    return b.isEmpty ? widget.form['gstBill'] == true : b.contains('GST') || b.contains('TAX');
  }

  List<Map<String, String>> get filled => lines.where((l) => str(l['product']).trim().isNotEmpty).toList();
  double get totalQty => filled.fold(0.0, (a, l) => a + n0(l['qty']));

  // ── round 63: GST Inclusive by default on a sale / challan / quotation (the shop's rates include GST), with the
  // Inclusive / Exclusive switch of the manual form, and the automatic round off of a challan / sale. The totals are
  // worked out with the same calc() as the manual Challan form, so both always show the same Total.
  bool get incSwitch => widget.form['incSwitch'] == true;
  bool get roOn => widget.form['ro'] == true;
  late bool inc = widget.form['_inc'] is bool ? widget.form['_inc'] as bool : widget.form['inc'] != false;
  bool get incOn => gstBill && incSwitch && inc;
  // round 72: a purchase's Other expenses box – part of the taxable value, GST on it at the highest GST % of the products
  double get otherExp => fields.any((f) => str(f['key']) == 'otherExp') ? n0((v['otherExp'] ?? '').replaceAll(',', '')) : 0;
  // round 73: the Claim discount box (purchase) / Discount / Claim box (challan) – ₹ amount or a %, as the manual forms
  String get _discRaw => fields.any((f) => str(f['key']) == 'disc') ? (v['disc'] ?? '').replaceAll(RegExp(r'[₹,\s]'), '') : '';
  double get discPct => _discRaw.endsWith('%') ? n0(_discRaw.substring(0, _discRaw.length - 1)) : 0;
  double get discAmt => _discRaw.endsWith('%') ? 0 : n0(_discRaw);
  bool get discOn => discPct > 0 || discAmt > 0;
  bool get claimOn => str(v['discType']).toLowerCase().startsWith('claim');
  double get cashForParty => fields.any((f) => str(f['key']) == 'stp') ? n0((v['stp'] ?? '').replaceAll(',', '')) : 0;
  Calc get k => calc({
        'bill': gstBill ? 'GST' : 'CASH',
        if (otherExp > 0) 'dlv': otherExp,
        if (otherExp > 0 && gstBill) 'dlvGst': filled.fold(0.0, (a, l) => n0(l['gst']) > a ? n0(l['gst']) : a),
        if (incOn) 'inc': true,
        if (roOn) 'ro': true,
        if (discPct > 0) 'discPct': discPct else if (discAmt > 0) 'disc': discAmt,
        if (discOn && claimOn) 'claim': true,
        'items': [
          for (final l in filled) {'qty': n0(l['qty']) * _sqOf(l), 'rate': incOn ? n0(l['rate']) / (1 + n0(l['gst']) / 100) : n0(l['rate']), 'gst': gstBill ? n0(l['gst']) : 0},
        ],
      });
  /// round 100: a Sq.Ft product – the qty box is pieces; sq.ft = pieces × sq (the amount is sq.ft × rate per sq.ft)
  static double _sqOf(Map l) => n0(l['sq']) > 0 ? n0(l['sq']).toDouble() : 1;

  String get qtyUnit {
    final u = filled.map((l) => str(l['unit'])).where((x) => x.isNotEmpty).toSet();
    return u.length == 1 ? ' ${u.first}' : '';
  }

  /// what still stops the Confirm (the server checks everything again anyway)
  List<String> get problems => [
        for (final f in missing) tt('${str(f['label'])} bharna zaroori hai', '${str(f['label'])} is required'),
        if (fields.any((f) => str(f['type']) == 'items') && filled.isEmpty) tt('Kam se kam ek product jodiye', 'Add at least one product'),
        for (var i = 0; i < lines.length; i++)
          if (str(lines[i]['product']).trim().isNotEmpty && !(n0(lines[i]['qty']) > 0)) tt('Line ${i + 1}: qty daaliye', 'Line ${i + 1}: enter the qty'),
        if (!rateOptional)
          for (var i = 0; i < lines.length; i++)
            if (str(lines[i]['product']).trim().isNotEmpty && !(n0(lines[i]['rate']) > 0)) tt('Line ${i + 1}: rate 0 se zyada hona chahiye', 'Line ${i + 1}: the rate must be more than 0'),
      ];

  void _confirmFinal() {
    if (!widget.active || done || problems.isNotEmpty) return;
    setState(() => done = true);
    widget.form['_done'] = true;
    updateKeepAlive();
    AiChat.of(context).confirmForm(widget.form, {
      'fields': {for (final f in fields) if (str(f['type']) != 'items') str(f['key']): _vis(f) ? (v[str(f['key'])] ?? '').trim() : ''},
      'lines': [
        for (final l in filled)
          {'product': str(l['product']).trim(), 'qty': str(l['qty']).trim(), 'rate': str(l['rate']).trim(), 'gst': str(l['gst']).trim(), if (str(l['qu']).isNotEmpty) 'qu': str(l['qu'])}
      ],
      if (incSwitch) 'inc': inc, // round 63
    });
  }

  void _cancelFinal() {
    if (!widget.active || done || widget.onSend == null) return;
    setState(() => done = true);
    widget.form['_done'] = true;
    widget.form['_cancelled'] = true;
    updateKeepAlive();
    widget.onSend!('Cancel Changes');
  }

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

  /// round 73: General Entry – the manual Credit / Debit form itself, filled in from the chat
  Widget _journal(M j, bool dis) => Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: dis ? C.mutedBg : C.card, border: Border.all(color: dis ? C.bd : C.ac.withValues(alpha: .45)), borderRadius: BorderRadius.circular(10)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(str(widget.form['title']), style: ts(size: 14.5, w: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(tt('Sab kuch check kijiye, badal sakte hain, phir Save entry dabaiye.', 'Check everything (you can change any line), then press Save entry.'), style: ts(size: 12, color: C.mu)),
          const SizedBox(height: 8),
          if (done || widget.form['_done'] == true)
            Text(widget.form['_cancelled'] == true ? tt('Cancel kiya – kuch save nahi hua.', 'Cancelled – nothing was saved.') : tt('✓ Save ho gaya', '✓ Saved'), style: ts(size: 13, w: FontWeight.w600, color: widget.form['_cancelled'] == true ? C.mu : C.ok))
          // round 80: a form that is no longer the open one shows its lines only – never the Save / Cancel buttons
          else if (dis)
            _journalLines(j)
          else
            IgnorePointer(
              ignoring: dis,
              child: JournalEntryForm(
                autoFocus: false,
                init: {'date': str(j['date']), 'nar': str(j['nar']), 'cr': asList(j['cr']), 'dr': asList(j['dr'])},
                onSaved: (r) {
                  final m = asMap(r), no = str(m['base']).ifEmpty(str(m['no']));
                  setState(() => done = true);
                  widget.form['_done'] = true;
                  updateKeepAlive();
                  AiChat.of(context).savedByForm(m['pending'] == true
                      ? tt('✅ General entry approval ke liye bhej di (Pending).', '✅ General entry sent for approval (Pending).')
                      : tt('✅ General entry $no save ho gayi.', '✅ General entry $no saved.'));
                },
                onCancel: _cancelFinal,
              ),
            ),
        ]),
      );

  Widget _journalLines(M j) {
    final db = store.db ?? {};
    String nm(M l) {
      final k = str(l['kind']);
      if (k == 'party') return '${pname(db, l['to'])} (${str(l['bill']).toUpperCase() == 'GST' ? 'GST' : 'STP'})';
      if (k == 'bank') return acc(db, l['acct']);
      return '${str(l['head'])} ($k)';
    }

    Widget side(String label, List<M> ls) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: ts(size: 12, w: FontWeight.w700, color: C.mu)),
            for (final l in ls) Text('${nm(l)} · ${money(l['amt'])}', style: ts(size: 13)),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      side('Credit (Cr.)', maps(j['cr'])),
      side('Debit (Dr.)', maps(j['dr'])),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final dis = !widget.active || done || widget.onSend == null;
    if (fin && widget.form['journal'] is Map) return _journal(asMap(widget.form['journal']), dis);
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
                if (!dis && miss > 0 && !fin) Text('$miss required field${miss > 1 ? 's' : ''} left', style: ts(size: 12, color: C.mu)),
              ],
            ),
            const SizedBox(height: 8),
            for (final f in fields.where(_vis))
              if (str(f['type']) == 'items') _itemsEditor(f, products, dis, changed.contains('items')) else _field(f, dis, changed.contains(str(f['key']))),
            if (!dis && fin) ...[
              if (fields.any((f) => str(f['type']) == 'items')) _totals(),
              if (problems.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(problems.first, style: ts(size: 12, color: C.bad))),
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  Btn('Cancel Changes', icon: 'X', onTap: _cancelFinal),
                  const SizedBox(width: 8),
                  Btn('Confirm', icon: 'Check', kind: BtnKind.primary, onTap: problems.isEmpty ? _confirmFinal : null),
                ]),
              ),
            ],
            if (!dis && !fin)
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
                child: Text(fin ? (widget.form['_cancelled'] == true ? tt('Cancel kiya ✓', 'Cancelled ✓') : tt('Confirm kiya ✓', 'Confirmed ✓')) : 'Sent ✓', style: ts(size: 12, color: C.mu)),
              ),
          ],
        ),
      ),
    );
  }

  bool _areaAsked = false; // round 153: the category list asked for once
  Widget _field(M f, bool dis, bool chg) {
    final k = str(f['key']), type = str(f['type']);
    final rawVal = v[k] ?? '';
    final opts = asList(f['options']).map((o) => o is List ? [str(o.isNotEmpty ? o[0] : ''), str(o.length > 1 ? o[1] : o[0])] : [str(o), str(o)]).toList();
    String val = rawVal;
    if (type == 'select' && rawVal.isNotEmpty && !opts.any((o) => o[0] == rawVal)) {
      final ci = opts.where((o) => o[0].toLowerCase() == rawVal.toLowerCase()).firstOrNull;
      if (ci != null) {
        val = ci[0];
      } else {
        opts.insert(0, [rawVal, rawVal]);
      }
    }
    // round 131: a list that also takes a new value (the party's Area / Category): the existing ones, then
    // "+ Create new …" which asks for the name – nothing is made up from a typo
    final allowNew = type == 'select' && f['allowNew'] == true;
    const newKey = '__new__';
    // round 153: the Area / Category – the categories waiting for the Admin show (marked) and cannot be picked; Create
    // New sends a new one to the Admin (the Admin's own is made at once)
    final areaField = allowNew && k == 'group';
    if (areaField) {
      if (AreaList.last == null && !_areaAsked) {
        _areaAsked = true;
        AreaList.load().then((_) {
          if (mounted) setState(() {});
        });
      }
      for (final o in areaOptions().where((o) => isPendingOption(o[0]))) {
        if (!opts.any((x) => x[0].toLowerCase() == o[1].split(' · ').first.toLowerCase())) opts.add(o);
      }
    }
    if (allowNew) opts.add([newKey, '➕ Create new ${str(f['label']).toLowerCase()}…']);
    final showErr = str(f['error']).isNotEmpty && val.trim().isNotEmpty && val.trim() == (init[k] ?? '').trim();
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
        ph: val.trim().isNotEmpty ? '' : (type == 'select' ? 'Select ${label.toLowerCase()}' : str(f['hint'])), // no placeholder when value exists
        e: showErr ? str(f['error']) : null,
        hint: !showErr && type == 'select' && str(f['hint']).isNotEmpty ? str(f['hint']) : (allowNew ? 'Pick an existing one, or Create new' : null),
        c: (x) async {
          if (areaField && isPendingOption(x)) {
            notify(pendingAreaMsg, 'warn');
            return setState(() {});
          }
          if (areaField && x == newKey) {
            final admin = isAdmin(ctl.me);
            final n = (await askPrompt(admin ? 'Type the name of the new category. It is sent to Approvals › New Area / Category; approve it there, then pick it.' : 'Type the name of the new category. It is sent to the Admin for approval and can be picked once the Admin approves it.', title: 'New ${label.toLowerCase()}', placeholder: label, okText: 'Create'))?.trim() ?? '';
            if (n.isEmpty || !mounted) return setState(() {});
            final same = opts.where((o) => o[0] != newKey && !isPendingOption(o[0]) && o[0].toLowerCase().replaceAll(RegExp(r'\s+'), ' ') == n.toLowerCase().replaceAll(RegExp(r'\s+'), ' ')).firstOrNull;
            if (same != null) return setState(() => v[k] = same[0]);
            if (AreaList.isPending(n)) {
              notify(pendingAreaMsg, 'warn');
              return setState(() {});
            }
            try {
              final (use, m) = await AreaList.create(n);
              notify(m, use.isNotEmpty ? 'ok' : 'info');
              if (!mounted) return;
              return setState(() {
                if (use.isNotEmpty) v[k] = use;
              });
            } catch (e) {
              notify(e is ApiError ? e.message : 'Could not send the category');
              return setState(() {});
            }
          }
          if (allowNew && x == newKey) {
            final n = (await askPrompt('Type the name of the new ${label.toLowerCase()}. It is made only when this form is confirmed.', title: 'New ${label.toLowerCase()}', placeholder: label, okText: 'Use'))?.trim() ?? '';
            if (n.isEmpty || !mounted) return setState(() {});
            // the same name in another case / spacing is the existing one
            final same = opts.where((o) => o[0] != newKey && o[0].toLowerCase().replaceAll(RegExp(r'\s+'), ' ') == n.toLowerCase().replaceAll(RegExp(r'\s+'), ' ')).firstOrNull;
            return setState(() => v[k] = same?[0] ?? n);
          }
          setState(() => v[k] = x);
        },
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
              child: Row(children: [Expanded(child: head('Product name')), const SizedBox(width: 6), head('Qty', w: _wQty), const SizedBox(width: 6), head(gstBill && incSwitch ? (inc ? 'Rate (incl. GST)' : 'Rate (excl. GST)') : str(widget.form['rateLabel']).ifEmpty('Rate (₹)'), w: _wRate), if (fin) ...[const SizedBox(width: 6), head('Amount', w: _wAmt)], const SizedBox(width: 34)]),
            ),
          for (var i = 0; i < lines.length; i++) _itemRow(i, products, dis, narrow),
          if (!dis)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(padding: const EdgeInsets.only(top: 2), child: Btn('Add More Product', icon: 'Plus', sm: true, onTap: _addLine, tip: 'Add another product line')),
            ),
          // round 63: Inclusive (default) / Exclusive GST, like the manual Challan form
          // round 64: under all the products, just above the totals (it used to be above the products)
          if (fin && gstBill && incSwitch)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: IgnorePointer(
                ignoring: dis,
                child: gstIncChoice(inc, (x) => setState(() {
                      inc = x;
                      widget.form['_inc'] = x;
                    })),
              ),
            ),
          if (showErr) Padding(padding: const EdgeInsets.only(top: 4), child: Text(err, style: ts(size: 12, color: C.bad))),
        ]);
      }),
    );
  }

  Widget _totals() {
    Widget row(String a, String b, {bool bold = false}) => Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Row(children: [Expanded(child: Text(a, style: ts(size: 12.5, color: bold ? C.tx : C.tx2, w: bold ? FontWeight.w700 : FontWeight.w500))), Text(b, style: ts(size: 13, w: bold ? FontWeight.w700 : FontWeight.w600))]),
        );
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      decoration: BoxDecoration(color: C.card, border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(8)),
      child: Column(children: [
        row(tt('Total Qty', 'Total Qty'), '${numStr(totalQty)}$qtyUnit'),
        if (discOn && k.disc.abs() > 0.004) row(claimOn ? tt('Claim', 'Claim') : (str(widget.form['module']) == 'Purchase' ? tt('Claim discount', 'Claim discount') : tt('Discount', 'Discount')), '${claimOn ? '+' : '−'} ${money(k.disc.abs())}'),
        if (otherExp > 0) row(tt('Other expenses', 'Other expenses'), money(otherExp)),
        row(gstBill ? tt('Taxable amount', 'Taxable amount') : tt('Amount', 'Amount'), money(k.taxable)),
        if (gstBill && k.tax > 0) row(incOn ? 'GST (incl.)' : 'GST', money(k.tax)),
        if (k.ro.abs() > 0.004) row(tt('Round off', 'Round off'), '${k.ro > 0 ? '+' : '−'} ${money(k.ro.abs())}'),
        row(tt('Total', 'Total'), money(k.total), bold: true),
        if (cashForParty > 0) row(tt('STP for party (bill me nahi)', 'STP for party (not part of the bill)'), money(cashForParty)),
        if (rateOptional && filled.any((l) => str(l['rate']).trim().isEmpty))
          Padding(padding: const EdgeInsets.only(top: 4), child: Text(tt('Khali rate approval ke time daala jayega (approval rate 0 par nahi hoga).', 'A blank rate is added at approval (a challan is never approved at rate 0).'), style: ts(size: 11.5, color: C.mu))),
      ]),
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
        // round 59: a product picked in the form brings its unit, GST % and saved rate (the rate box is filled if empty)
        final db = store.db;
        final pr = db == null ? null : productsOf(db).where((q) => str(q['name']) == x).firstOrNull;
        if (pr != null) {
          // round 100: a Sq.Ft product – qty in pieces, rate per sq.ft. Round 104: not on a Purchase – its qty is in the
          // product's own unit (Pcs or Sq.Ft) like the manual Purchase form
          final per = widget.form['module'] == 'Purchase' ? 0.0 : aiSqPer(pr);
          l['unit'] = per > 0 ? aiPieceUnit(pr) : str(pr['unit']);
          if (per > 0) {
            l['sq'] = numRaw(per); // round 107
            l['per'] = per.toString();
            l['pu'] = aiPieceUnit(pr);
            l['qu'] = 'pcs'; // round 105: a product picked on the form starts in pieces (the PCS / SQFT switch changes it)
          } else {
            l.remove('sq');
            l.remove('per');
            l.remove('qu');
          }
          l['gst'] = str(pr['gst']);
          // round 156: a Challan takes the party's own rate of the product (Party-Wise Product Rates) before the selling price
          final prt = widget.form['module'] == 'Challan' ? PartyRates.rateOfNamed(partiesOf(store.db ?? const {}), v['customer'] ?? '', pr['id']) : null;
          final sv = widget.form['module'] == 'Purchase' ? 0.0 : (prt ?? n0(pr['sell']).toDouble());
          l['saved'] = sv > 0 ? numStr(sv) : '';
          if (str(l['rate']).trim().isEmpty && sv > 0) {
            l['rate'] = numStr(sv);
            _ctl(i).$2.text = l['rate']!;
          }
        }
        _syncItems();
      }),
      o: [
        if (p.isNotEmpty && !products.contains(p)) [p, p],
        for (final n in products) [n, n],
      ],
      ph: 'Product name',
    );
    // round 105: on a wide form the column heads say Qty / Rate, so the boxes show only the number (the "Qty" / "Rate ₹"
    // inside the box hid the value: "Qty 1(" for 10)
    final qty = _mini('Qty', qC, dis, (x) {
      l['qty'] = x;
      _syncItems();
    }, label: narrow);
    final rate = _mini('Rate', rC, dis, (x) {
      l['rate'] = x;
      _syncItems();
    }, hint: fin && rateOptional ? tt('approval par', 'at approval') : null, label: narrow);
    final amt = n0(l['qty']) * _sqOf(l) * n0(l['rate']);
    final amount = SizedBox(width: narrow ? null : _wAmt, child: Text(str(l['product']).isEmpty ? '' : money(amt), textAlign: TextAlign.right, style: ts(size: 13, w: FontWeight.w600)));
    final saved = str(l['saved']), unit = str(l['unit']);
    // round 105: a Sq.Ft product with a piece size – its qty is in PCS or in SQFT, as the user said; the switch changes it
    final per = n0(l['per']) > 0 ? n0(l['per']).toDouble() : (n0(l['sq']) > 0 ? n0(l['sq']).toDouble() : 0.0);
    final sqftMode = str(l['qu']) == 'sqft';
    final hint = fin && p.isNotEmpty
        ? Padding(
            padding: const EdgeInsets.only(top: 2, left: 2),
            child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 2, children: [
              if (per > 0 && widget.form['module'] != 'Purchase' && !dis) _unitSwitch(i, per, sqftMode),
              Text(
                [
                  if (sqftMode && per > 0) '${numStr(n0(l['qty']))} sq.ft = ${aiNearWhole(n0(l['qty']) / per)} ${aiPieceUnitOf(l)} · rate per sq.ft'
                  else if (n0(l['sq']) > 0) '${numStr(n0(l['qty']))} $unit = ${numStr(r2(n0(l['qty']) * _sqOf(l)))} sq.ft · rate per sq.ft'
                  else if (unit.isNotEmpty) '${tt('Unit', 'Unit')}: $unit',
                  if (saved.isNotEmpty && str(l['rate']).trim() != saved) '${tt('Saved rate', 'Saved rate')}: ₹$saved',
                  if (gstBill && str(l['gst']).isNotEmpty) 'GST ${l['gst']}%'
                ].join(' · '),
                style: ts(size: 11.5, color: C.mu),
              ),
            ]),
          )
        : null;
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
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        narrow
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                prod,
                const SizedBox(height: 4),
                Row(children: [Expanded(child: qty), const SizedBox(width: 6), Expanded(child: rate), del]),
                if (fin && p.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3, right: 34), child: Row(children: [Expanded(child: Text(tt('Amount', 'Amount'), style: ts(size: 12, color: C.mu))), amount])),
              ])
            : Row(children: [Expanded(child: prod), const SizedBox(width: 6), SizedBox(width: _wQty, child: qty), const SizedBox(width: 6), SizedBox(width: _wRate, child: rate), if (fin) ...[const SizedBox(width: 6), amount], del]),
        ?hint,
      ]),
    );
  }

  // round 37: one controller per box for the life of the card (a new one on every redraw lost the cursor and, on
  // phones, the letters being typed)
  // round 105: wider Qty / Rate / Amount columns, so a qty such as 10 or 0.5 and a rate such as ₹1,050.75 show in full
  static const double _wQty = 104, _wRate = 124, _wAmt = 96;

  /// round 105: PCS / SQFT for a line of a Sq.Ft product: the qty is turned into the other unit (12 Pcs × 32 = 384 sq.ft;
  /// 384 sq.ft ÷ 32 = 12 Pcs, a near-whole count shown whole); the rate stays per sq.ft, so the amount does not change
  Widget _unitSwitch(int i, double per, bool sqft) {
    final l = lines[i];
    void to(bool toSq) {
      if (toSq == sqft) return;
      setState(() {
        final q = n0(l['qty']).toDouble();
        if (toSq) {
          l['qu'] = 'sqft';
          l['unit'] = 'Sq.ft';
          l.remove('sq');
          if (q > 0) l['qty'] = numStr(r2(q * per));
        } else {
          l['qu'] = 'pcs';
          l['unit'] = aiPieceUnitOf(l);
          l['sq'] = numRaw(per); // round 107
          if (q > 0) l['qty'] = aiNearWhole(q / per);
        }
        _ctl(i).$1.text = str(l['qty']);
        _syncItems();
      });
    }

    Widget chip(String t, bool on, VoidCallback tap) => InkWell(mouseCursor: kClick, 
          onTap: tap,
          borderRadius: BorderRadius.circular(6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(color: on ? C.acSoft : C.card, border: Border.all(color: on ? C.ac : C.bd), borderRadius: BorderRadius.circular(6)),
            child: Text(t, style: ts(size: 11, w: on ? FontWeight.w700 : FontWeight.w500, color: on ? C.acTx : C.mu)),
          ),
        );
    return Row(mainAxisSize: MainAxisSize.min, children: [
      chip(aiPieceUnitOf(l).toUpperCase(), !sqft, () => to(false)),
      const SizedBox(width: 4),
      chip('SQFT', sqft, () => to(true)),
    ]);
  }

  Widget _mini(String ph, TextEditingController c, bool dis, void Function(String) set, {String? hint, bool label = true}) => TextField(
    controller: c,
    enabled: !dis,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    style: ts(size: 13.5),
    decoration: InputDecoration(
      isDense: true,
      hintText: c.text.trim().isNotEmpty ? '' : (hint ?? ph),
      hintStyle: ts(size: 13, color: C.ph),
      // the label stays in sight after a number is typed
      prefixText: !label ? (ph == 'Rate' ? '₹ ' : null) : ph == 'Rate' ? 'Rate ₹ ' : '$ph ',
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
      contentPadding: EdgeInsets.symmetric(horizontal: label ? 10 : 8, vertical: 11),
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
    final chat = AiChat.of(context);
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
    final chat = AiChat.of(context);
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

// ───────────────────────── round 57: the challan form at the end of the AI's questions ─────────────────────────
// Everything the AI found, ready to change: bill type, party, date, products (qty, rate), vehicle, driver (round 58: no project).
// "Cancel Changes" drops it (nothing saved); "Confirm" sends it to the server, which checks it again and saves it.
// What is typed is kept on the message itself, so it survives scrolling and other pages being opened.
/// the form map kept on the message itself (not a copy), so what is typed stays when the card is scrolled away
Map<String, dynamic> _live(M m) {
  final x = m['cform'];
  if (x is Map<String, dynamic>) return x;
  final c = asMap(x);
  m['cform'] = c;
  return c;
}

class ChallanFormCard extends StatefulWidget {
  final M form;
  final bool active;
  final VoidCallback onCancel;
  final void Function(M data) onConfirm;
  const ChallanFormCard({super.key, required this.form, required this.active, required this.onCancel, required this.onConfirm});
  @override
  State<ChallanFormCard> createState() => _ChallanFormCardState();
}

class _ChallanFormCardState extends State<ChallanFormCard> with AutomaticKeepAliveClientMixin {
  M get f => widget.form;
  bool get hi => f['hi'] == true;
  String t(String h, String e) => hi ? h : e;
  late final M v = () {
    final saved = f['_v'];
    if (saved is Map) return asMap(saved);
    final m = <String, dynamic>{
      'bill': str(f['bill']),
      'party': str(f['party']),
      'partyNew': f['partyNew'] == true,
      'date': str(f['date']),
      'vehicle': str(f['vehicle']),
      'driver': str(f['driver']),
      'items': [
        for (final x in maps(f['items'])) {'product': str(x['product']), 'isNew': x['isNew'] == true, 'cat': str(x['cat']), 'qty': str(x['qty']), 'rate': str(x['rate']), 'saved': str(x['saved']), 'written': str(x['written'])},
      ],
    };
    f['_v'] = m;
    return m;
  }();
  List<M> get items => (v['items'] as List).cast<M>();
  late bool done = f['_done'] == true;
  late final List<String> customers = asList(f['customers']).map(str).toList();
  late final List<String> products = asList(f['products']).map(str).toList();
  late final List<String> cats = asList(f['categories']).map(str).toList();
  final List<(TextEditingController, TextEditingController)> _lc = [];
  (TextEditingController, TextEditingController) _ctl(int i) {
    while (_lc.length <= i) {
      final n = _lc.length;
      _lc.add((TextEditingController(text: n < items.length ? str(items[n]['qty']) : ''), TextEditingController(text: n < items.length ? str(items[n]['rate']) : '')));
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

  M? _prodOf(String name) => store.db == null ? null : productsOf(store.db!).where((q) => str(q['name']) == name).firstOrNull;
  double _sqLine(String name) => aiSqPer(_prodOf(name)); // round 100

  List<String> get problems => [
        if (str(v['bill']).isEmpty) t('Bill type chuniye', 'Pick the bill type'),
        if (str(v['party']).trim().isEmpty) t('Party chuniye', 'Pick the party'),
        if (str(v['date']).isEmpty) t('Date chuniye', 'Pick the date'),
        if (!items.any((l) => str(l['product']).trim().isNotEmpty)) t('Kam se kam ek product', 'Add at least one product'),
        for (var i = 0; i < items.length; i++)
          if (str(items[i]['product']).trim().isNotEmpty && !(n0(items[i]['qty']) > 0)) t('Line ${i + 1}: qty daaliye', 'Line ${i + 1}: enter the qty'),
      ];

  void _confirm() {
    if (!widget.active || done || problems.isNotEmpty) return;
    setState(() => done = true);
    f['_done'] = true;
    updateKeepAlive();
    widget.onConfirm({
      'bill': v['bill'],
      'party': str(v['party']).trim(),
      'partyNew': v['partyNew'] == true && !customers.contains(str(v['party']).trim()),
      'date': v['date'],
      'vehicle': str(v['vehicle']).trim(),
      'driver': str(v['driver']).trim(),
      'hi': hi,
      'items': [
        for (final l in items)
          if (str(l['product']).trim().isNotEmpty) {'product': str(l['product']).trim(), 'isNew': l['isNew'] == true && !products.contains(str(l['product']).trim()), 'cat': str(l['cat']), 'qty': str(l['qty']).trim(), 'rate': str(l['rate']).trim()},
      ],
    });
  }

  void _cancel() {
    if (!widget.active || done) return;
    setState(() => done = true);
    f['_done'] = true;
    f['_cancelled'] = true;
    updateKeepAlive();
    widget.onCancel();
  }

  Widget _label(String s) => Padding(padding: const EdgeInsets.only(bottom: 4, top: 6), child: Text(s, style: ts(size: Z.fsSm, w: FontWeight.w600, color: C.tx2)));
  Widget _newTag() => Container(
        margin: const EdgeInsets.only(left: 6),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(color: C.warnBg, borderRadius: BorderRadius.circular(6)),
        child: Text(t('Naya', 'New'), style: ts(size: 11, w: FontWeight.w700, color: C.warn)),
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final dis = !widget.active || done;
    final narrow = MediaQuery.sizeOf(context).width < 560;
    final rateLater = f['rateLater'] == true;
    final pNew = v['partyNew'] == true && !customers.contains(str(v['party']).trim());
    final probs = problems;
    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: dis ? C.mutedBg : C.card, border: Border.all(color: dis ? C.bd : C.ac.withValues(alpha: .45)), borderRadius: BorderRadius.circular(10)),
      child: Opacity(
        opacity: dis && !done ? .7 : 1,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(t('🧾 Naya Challan', '🧾 New Challan'), style: ts(size: 14.5, w: FontWeight.w700)),
          _label(t('Bill type *', 'Bill type *')),
          Align(
            alignment: Alignment.centerLeft,
            child: IgnorePointer(
              ignoring: dis,
              child: Seg(v: str(v['bill']), c: (x) => setState(() => v['bill'] = x), o: billOpts(const [['GST', 'Tax Challan'], ['CASH', 'STP Challan']], str(v['bill']))),
            ),
          ),
          _label(t('Party *', 'Party *')),
          Row(children: [
            Expanded(
              child: Combo(
                key: ValueKey('cf-party-${identityHashCode(f)}'),
                v: str(v['party']),
                dis: dis,
                ns: true,
                c: (x) => setState(() {
                  v['party'] = x;
                  v['partyNew'] = !customers.contains(x);
                }),
                o: [
                  if (str(v['party']).isNotEmpty && !customers.contains(str(v['party']))) [str(v['party']), '${v['party']} (${t('naya', 'new')})'],
                  for (final n in customers) [n, n],
                ],
                ph: t('Party chuniye', 'Select party'),
              ),
            ),
            if (pNew) _newTag(),
          ]),
          if (pNew) Padding(padding: const EdgeInsets.only(top: 3), child: Text(t('Confirm par ye nayi party ban jayegi.', 'This party will be added on Confirm.'), style: ts(size: 11.5, color: C.mu))),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 260),
                child: Fld(key: ValueKey('cf-date-${identityHashCode(f)}'), l: t('Date *', 'Date *'), v: str(v['date']), t: 'date', minDate: Api.entryMinDate, dis: dis, ns: true, noCheck: true, c: (x) => setState(() => v['date'] = x)),
              ),
            ),
          ),
          _label('${t('Products', 'Products')} *'),
          if (rateLater) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(t('Rate khali chhoda hai, approval ke time daala jayega.', 'Rates are left blank: they are entered at approval.'), style: ts(size: 11.5, color: C.mu))),
          for (var i = 0; i < items.length; i++) _row(i, dis, narrow, rateLater),
          if (!dis)
            Align(
              alignment: Alignment.centerLeft,
              child: Btn(t('Product jodo', 'Add product'), icon: 'Plus', sm: true, onTap: () => setState(() => items.add({'product': '', 'isNew': false, 'cat': '', 'qty': '', 'rate': ''}))),
            ),
          LayoutBuilder(builder: (ctx, bc) {
            final veh = Fld(key: ValueKey('cf-veh-${identityHashCode(f)}'), l: 'Vehicle no', v: str(v['vehicle']), dis: dis, ns: true, noCheck: true, ph: t('optional', 'optional'), c: (x) => setState(() => v['vehicle'] = x));
            final drv = Fld(key: ValueKey('cf-drv-${identityHashCode(f)}'), l: t('Driver', 'Driver name'), v: str(v['driver']), dis: dis, ns: true, noCheck: true, ph: t('optional', 'optional'), c: (x) => setState(() => v['driver'] = x));
            return Padding(
              padding: const EdgeInsets.only(top: 8),
              child: bc.maxWidth < 430 ? Column(children: [veh, drv]) : Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: veh), const SizedBox(width: 10), Expanded(child: drv)]),
            );
          }),
          if (!dis && probs.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(probs.first, style: ts(size: 12, color: C.bad))),
          if (!dis)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                Btn(t('Cancel Changes', 'Cancel Changes'), icon: 'X', onTap: _cancel),
                const SizedBox(width: 8),
                Btn(t('Confirm', 'Confirm'), icon: 'Check', kind: BtnKind.primary, onTap: probs.isEmpty ? _confirm : null),
              ]),
            ),
          if (done) Padding(padding: const EdgeInsets.only(top: 6), child: Text(f['_cancelled'] == true ? t('Cancel kiya ✓', 'Cancelled ✓') : t('Confirm kiya ✓', 'Confirmed ✓'), style: ts(size: 12, color: C.mu))),
        ]),
      ),
    );
  }

  Widget _row(int i, bool dis, bool narrow, bool rateLater) {
    final l = items[i];
    final (qC, rC) = _ctl(i);
    final p = str(l['product']);
    final isNew = l['isNew'] == true && !products.contains(p);
    final prod = Row(children: [
      Expanded(
        child: Combo(
          key: ValueKey('cf-line-$i-${identityHashCode(f)}'),
          v: p,
          dis: dis,
          ns: true,
          c: (x) => setState(() {
            l['product'] = x;
            l['isNew'] = !products.contains(x);
          }),
          o: [
            if (p.isNotEmpty && !products.contains(p)) [p, '$p (${t('naya', 'new')})'],
            for (final n in products) [n, n],
          ],
          ph: t('Product', 'Product name'),
        ),
      ),
      if (isNew) _newTag(),
    ]);
    Widget box(String ph, TextEditingController c, String key) => TextField(
          controller: c,
          enabled: !dis,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: ts(size: 13.5),
          decoration: InputDecoration(
            isDense: true,
            hintText: key == 'rate' && rateLater ? t('approval par', 'at approval') : ph,
            hintStyle: ts(size: 13, color: C.ph),
            prefixText: key == 'rate' ? '₹ ' : '${t('Qty', 'Qty')} ',
            prefixStyle: ts(size: 12.5, color: C.mu),
            filled: true,
            fillColor: C.card,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: C.bdIn)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: C.bdIn)),
          ),
          onChanged: (x) => setState(() => l[key] = x),
        );
    final qty = box(t('Qty', 'Qty'), qC, 'qty');
    final rate = box(t('Rate', 'Rate'), rC, 'rate');
    final del = SizedBox(
      width: 34,
      child: dis
          ? null
          : IconButton(
              tooltip: t('Ye line hatao', 'Remove this line'),
              padding: EdgeInsets.zero,
              visualDensity: VisualDensity.compact,
              icon: Ic('Trash', size: 16, color: C.mu),
              onPressed: () => setState(() {
                items.removeAt(i);
                if (i < _lc.length) {
                  final (a, b) = _lc.removeAt(i);
                  a.dispose();
                  b.dispose();
                }
              }),
            ),
    );
    final written = str(l['written']);
    final catSel = isNew
        ? Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Combo(
              key: ValueKey('cf-cat-$i-${identityHashCode(f)}'),
              v: str(l['cat']),
              dis: dis,
              ns: true,
              c: (x) => setState(() => l['cat'] = x),
              o: [for (final c in cats) [c, c]],
              ph: t('Naye product ki category', 'Category for the new product'),
            ),
          )
        : null;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(8, 8, 4, 6),
      decoration: BoxDecoration(color: C.mutedBg.withValues(alpha: .5), border: Border.all(color: C.bd), borderRadius: BorderRadius.circular(8)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (narrow) ...[
          prod,
          const SizedBox(height: 4),
          Row(children: [Expanded(child: qty), const SizedBox(width: 6), Expanded(child: rate), del]),
        ] else
          Row(children: [Expanded(child: prod), const SizedBox(width: 6), SizedBox(width: 96, child: qty), const SizedBox(width: 6), SizedBox(width: 110, child: rate), del]),
        ?catSel,
        if (!rateLater && str(l['saved']).isNotEmpty && str(l['rate']).trim() != str(l['saved']))
          Padding(padding: const EdgeInsets.only(top: 3), child: Text('${t('Saved rate', 'Saved rate')}: ₹${l['saved']}', style: ts(size: 11.5, color: C.mu))),
        if (written.isNotEmpty && written.toLowerCase() != p.toLowerCase()) Padding(padding: const EdgeInsets.only(top: 3), child: Text('${t('Photo me', 'On the photo')}: $written', style: ts(size: 11.5, color: C.mu))),
        // round 100: a Sq.Ft product – the qty is pieces; the challan takes pieces × sq.ft per piece, rate per sq.ft
        if (_sqLine(p) > 0 && n0(l['qty']) > 0)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              '${numStr(n0(l['qty']))} ${aiPieceUnit(_prodOf(p))} = ${numStr(r2(n0(l['qty']) * _sqLine(p)))} sq.ft${n0(l['rate']) > 0 ? ' × ₹${numStr(n0(l['rate']))}/sq.ft = ${money(r2(n0(l['qty']) * _sqLine(p) * n0(l['rate'])))}' : ''}',
              style: ts(size: 11.5, color: C.mu),
            ),
          ),
      ]),
    );
  }
}


// ───────────────────────── round 58: search every party / product inside the chat ─────────────────────────
// Shown under the AI's question "which party / product?". The names come from the book already in the app (nothing
// extra is downloaded). Type, or tap the mic and say the name: the list narrows to the names that have every word.
// A tap sends the exact name to the AI, which takes it as the answer.
class PickList extends StatefulWidget {
  // round 59: 'party' = every party (Debtors and Creditors), 'customer', 'supplier', 'product', 'category', or 'list'
  // (the names come from the server, e.g. accounts)
  final String kind;
  final bool open, hi;
  final void Function(String name) onPick;
  final List<String>? names; // the list to show (tests, or kind 'list'); else the app's own records
  final bool grouped; // round 86 (AI thread of the order chats): parties split into All / Debtors / Creditors tabs
  const PickList({super.key, required this.kind, required this.open, required this.onPick, this.hi = true, this.names, this.grouped = false});
  static const page = 30; // round 59: 30 rows at a time, "Load more" / scrolling to the end brings the next 30
  @override
  State<PickList> createState() => _PickListState();
}

class _PickListState extends State<PickList> {
  final q = TextEditingController();
  late bool open = widget.open;
  late final Map<String, String> tag = {};
  late final List<String> all = () {
    final db = store.db;
    final k = widget.kind;
    // round 99: the Debtor / Creditor label also for a party list the server sends (names only)
    if (db != null && k == 'party') for (final p in partiesOf(db)) tag[str(p['name'])] = p['type'] == 'Supplier' ? 'Creditor' : 'Debtor';
    if (widget.names != null) return widget.names!;
    if (db == null) return <String>[];
    final List<String> out;
    if (k == 'party' || k == 'customer' || k == 'supplier') {
      out = [
        for (final p in partiesOf(db))
          if (str(p['name']).isNotEmpty && (k == 'party' || (k == 'supplier') == (p['type'] == 'Supplier'))) str(p['name']),
      ];
    } else if (k == 'category') {
      out = [for (final c in maps(db['cats'])) if (str(c['name']).isNotEmpty) str(c['name'])];
    } else {
      out = [for (final p in productsOf(db)) if (str(p['name']).isNotEmpty) str(p['name'])];
    }
    out.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return out.toSet().toList();
  }();
  int shownN = PickList.page;
  final sc = ScrollController();
  String t(String h, String e) => widget.hi ? h : e;

  @override
  void initState() {
    super.initState();
    // scrolling to the end of the list brings the next 30
    sc.addListener(() {
      if (sc.hasClients && sc.position.pixels >= sc.position.maxScrollExtent - 40 && shownN < shown.length) setState(() => shownN += PickList.page);
    });
  }

  @override
  void dispose() {
    q.dispose();
    sc.dispose();
    super.dispose();
  }

  String seg = ''; // round 86: '' all, 'Debtor', 'Creditor' (grouped party list only)
  List<String> get base => seg.isEmpty ? all : all.where((n) => tag[n] == seg).toList();

  List<String> get shown {
    final all = base;
    final words = q.text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9.\u0900-\u097f]+'), ' ').trim().split(' ').where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return all;
    // round 77: spaces and case do not matter – "ved416", "VED 416", "ved 416" all find "VED 416"
    final sq = words.join();
    final hit = all.where((n) {
      final l = n.toLowerCase();
      return words.every(l.contains) || l.replaceAll(RegExp(r'[^a-z0-9.\u0900-\u097f]+'), '').contains(sq);
    }).toList();
    hit.sort((a, b) {
      final sa = a.toLowerCase().startsWith(words.first) ? 0 : 1, sb = b.toLowerCase().startsWith(words.first) ? 0 : 1;
      return sa != sb ? sa - sb : a.length - b.length;
    });
    // round 131: then the similar names (spelling differences, sound-alike spellings: "Shree"/"Shri", "Agrawal"/
    // "Aggarwal"), best first – so a Debtor or Creditor typed a little differently is still offered
    final got = hit.toSet();
    final near = <(String, double)>[
      for (final n in all)
        // every word typed must be close to the name (a different party that shares one word is not offered)
        if (!got.contains(n) && words.every((w) => similarScore(w, n) > 0)) (n, similarScore(q.text, n)),
    ].where((e) => e.$2 > 0).toList()
      ..sort((a, b) => b.$2 != a.$2 ? b.$2.compareTo(a.$2) : a.$1.length - b.$1.length);
    return [...hit, ...near.take(30).map((e) => e.$1)];
  }

  String hi2(String what) => widget.hi ? '${what.isEmpty ? 'Search' : '$what search'} karein (${all.length})…' : 'Search $what (${all.length})…';

  @override
  Widget build(BuildContext context) {
    final party = widget.kind == 'party' || widget.kind == 'customer' || widget.kind == 'supplier';
    final what = switch (widget.kind) { 'party' => t('Party', 'parties'), 'customer' => t('Customer', 'customers'), 'supplier' => t('Supplier', 'suppliers'), 'category' => t('Category', 'categories'), 'list' => t('', 'options'), _ => t('Product', 'products') };
    final list = shown;
    final show = open || q.text.trim().isNotEmpty;
    final mic = micBtn((said) => setState(() {
          q.text = voiceSentence(said);
          open = true;
        }), prompt: party ? 'Party name' : 'Product name', size: 17);
    return Container(
      margin: const EdgeInsets.only(top: 2, bottom: 10),
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
      decoration: BoxDecoration(color: C.card, border: Border.all(color: C.ac.withValues(alpha: .35)), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Ic('Search', size: 16, color: C.mu),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              key: const ValueKey('pick-search'),
              controller: q,
              style: ts(size: 14),
              onChanged: (_) => setState(() => shownN = PickList.page),
              onSubmitted: (_) {
                if (list.length == 1) widget.onPick(list.first);
              },
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: hi2(what),
                hintStyle: ts(size: 13.5, color: C.ph),
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
              ),
            ),
          ),
          if (q.text.isNotEmpty) IconBtn('X', tip: t('Saaf karein', 'Clear'), onTap: () => setState(() => q.clear())),
          ?mic,
          const SizedBox(width: 4),
          InkWell(mouseCursor: kClick, 
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => open = !open),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(show ? t('Band', 'Hide') : t('Sab dekhein', 'Show all'), style: ts(size: 12.5, w: FontWeight.w600, color: C.acTx)),
                Ic(show ? 'ChevronUp' : 'ChevronDown', size: 15, color: C.acTx),
              ]),
            ),
          ),
        ]),
        // round 98: no All / Debtors / Creditors labels above the party list – only the party names are shown
        if (show) ...[
          Divider(height: 8, color: C.bd),
          if (list.isEmpty)
            Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(t('Is naam se kuch nahi mila. Doosre shabd likhiye.', 'Nothing with these words. Try other words.'), style: ts(size: 13, color: C.mu)))
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: ListView.builder(
                controller: sc,
                shrinkWrap: true,
                itemCount: list.length > shownN ? shownN : list.length,
                itemBuilder: (_, i) => InkWell(mouseCursor: kClick, 
                  onTap: () => widget.onPick(list[i]),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
                    child: Row(children: [
                      Expanded(child: Text(list[i], style: ts(size: 14))),
                      // round 99: the Debtor / Creditor label is back on the right of each party name (AI thread party list,
                      // as before round 98); picking a party works the same. The All / Debtors / Creditors chips stay off.
                      if (widget.grouped && tag[list[i]] != null)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Text(tag[list[i]]!, key: ValueKey('r99-tag-${list[i]}'), style: ts(size: 11.5, w: FontWeight.w600, color: tag[list[i]] == 'Creditor' ? C.warn : C.mu)),
                        ),
                    ]),
                  ),
                ),
              ),
            ),
          if (list.length > shownN)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(children: [
                Expanded(child: Text(t('${list.length} me se $shownN dikh rahe hain', 'Showing $shownN of ${list.length}'), style: ts(size: 12, color: C.mu))),
                Btn(t('Aur dikhao', 'Load more'), sm: true, onTap: () => setState(() => shownN += PickList.page)),
              ]),
            ),
        ],
      ]),
    );
  }
}

/// round 99: the same with a size and quality of its own: [bytes, max px, JPEG quality]
Uint8List? _shrinkJpegTo(List<Object> a) {
  final bytes = a[0] as Uint8List, max = a[1] as int, q = a[2] as int;
  final src = img.decodeImage(bytes);
  if (src == null) return null;
  var im = img.bakeOrientation(src);
  final long = im.width > im.height ? im.width : im.height;
  if (long > max) im = im.width >= im.height ? img.copyResize(im, width: max, interpolation: img.Interpolation.average) : img.copyResize(im, height: max, interpolation: img.Interpolation.average);
  return Uint8List.fromList(img.encodeJpg(im, quality: q));
}

/// round 74: decode → turn upright → at most 1600 px → JPEG 80 (runs in an isolate)
Uint8List? _shrinkJpeg(Uint8List bytes) {
  final src = img.decodeImage(bytes);
  if (src == null) return null;
  var im = img.bakeOrientation(src);
  final long = im.width > im.height ? im.width : im.height;
  if (long > 1600) im = im.width >= im.height ? img.copyResize(im, width: 1600) : img.copyResize(im, height: 1600);
  return Uint8List.fromList(img.encodeJpg(im, quality: 80));
}


/// round 105: pieces worked out from sq.ft → the whole number when that close (0.99968 → "1", 2.9996 → "3"); a real
/// fraction is kept (0.5, 1.25, 2.9). The same rule as the server (lib/sqUnit.js nearWhole).
String aiNearWhole(double n) {
  if (!(n > 0)) return numStr(n);
  final w = n.roundToDouble();
  if (w >= 1 && (n - w).abs() <= 0.01 + w * 0.001) return w.toInt().toString();
  final r = (n * 10000).roundToDouble() / 10000;
  return r == r.roundToDouble() ? r.toInt().toString() : r.toString();
}

/// the piece unit of a form line ("Pcs" unless the server sent another, e.g. "Sheet")
String aiPieceUnitOf(Map<String, String> l) {
  final u = str(l['pu']).isNotEmpty ? str(l['pu']) : str(l['unit']);
  return u.isEmpty || RegExp(r'^sq', caseSensitive: false).hasMatch(u) ? 'Pcs' : u;
}

/// round 132: the crop step of a camera photo (AI Assistant, Pending Challan, SPH Orders). The cropped picture is made
/// a JPEG again (smaller to send). Answers (bytes, mime), or null when the user cancelled.
Future<(Uint8List, String)?> cropForAi(Uint8List photo, {int max = 1600, int quality = 80}) async {
  final c = await cropPhoto(photo, title: 'Crop photo', hint: 'Drag the corners to keep only the bill / order, then tap Crop. Use full photo sends it as taken.');
  if (c == null) return null;
  if (identical(c, photo)) return (photo, 'image/jpeg');
  final j = await AiChat.shrinkPhoto(c, max: max, quality: quality);
  if (j != null) return (j, 'image/jpeg');
  final png = c.length > 8 && c[0] == 0x89 && c[1] == 0x50;
  return (c, png ? 'image/png' : 'image/jpeg');
}
