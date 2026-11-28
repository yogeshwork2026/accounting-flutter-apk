// Round 81: Pending Orders / SPH Orders – who sees them, what goes to the AI on Dispatch, one-line previews
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/app/ctl.dart';
import 'package:plywood_accounts/core/logic.dart';
import 'package:plywood_accounts/pages/assistant.dart';
import 'package:plywood_accounts/pages/order_chat.dart';

void main() {
  test('both order chats open for the admin and for every manager', () {
    for (final u in [
      {'role': 'admin'},
      {'role': 'manager', 'perms': ['r45']},
      {'role': 'manager', 'perms': ['r45', 'v.challan']},
    ]) {
      final p = pagesOf(u, {'settings': [{}]});
      expect(p, containsAll(['Pending Orders', 'SPH Orders']), reason: '$u');
    }
    // not in the sidebar groups (they are opened from the Dashboard cards and notifications)
    for (final g in GROUPS) {
      expect((g[1] as List).contains('Pending Orders'), false);
    }
  });

  test('Dispatch sends the message to the AI Assistant challan flow', () {
    expect(dispatchPrompt({'kind': 'text', 'text': 'Ramesh ko 10 sheet BWP 18mm'}, 'pending'), 'Challan banao: Ramesh ko 10 sheet BWP 18mm');
    expect(dispatchPrompt({'kind': 'text', 'text': '5 HDHMR 12mm'}, 'sph', party: 'SPH 31/10/2026'), 'Challan banao (SPH 31/10/2026 ke liye): 5 HDHMR 12mm');
    final img = dispatchPrompt({'kind': 'image', 'text': 'urgent', 'file': {'name': 'a.jpg', 'mime': 'image/jpeg'}}, 'pending');
    expect(img, startsWith('Is document se challan banao'));
    // the AI Assistant reads that as "a challan from the attached document"
    expect(AiChat.docAsk(img.split('\n').first), 'challan');
    final pdf = dispatchPrompt({'kind': 'doc', 'text': '', 'file': {'name': 'po.pdf', 'mime': 'application/pdf'}}, 'sph', party: 'SPH 31/10/2026');
    expect(AiChat.docAsk(pdf), 'challan');
    // a Word file cannot be read by the AI: its name goes as text and the AI asks the details
    expect(dispatchPrompt({'kind': 'doc', 'text': '', 'file': {'name': 'order.docx', 'mime': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'}}, 'pending'), 'Challan banao: order.docx');
  });

  test('one-line preview of a message (toast / bell)', () {
    expect(orderPreview({'kind': 'text', 'text': 'hello\n  there'}), 'hello there');
    expect(orderPreview({'kind': 'image', 'text': 'see', 'file': {'name': 'x.jpg'}}), '📷 Photo: see');
    expect(orderPreview({'kind': 'doc', 'text': '', 'file': {'name': 'po.pdf'}}), '📄 po.pdf');
    expect(orderPreview({'kind': 'text', 'text': 'x' * 300}).length, lessThanOrEqualTo(120));
  });

  test('a Dispatch chat is separate from the main AI Assistant chat', () {
    final d = AiChat.forDispatch({'msgId': 'm1'});
    expect(identical(d, AiChat.i), false);
    expect(d.dispatch, {'msgId': 'm1'});
    expect(AiChat.i.dispatch, isNull);
  });

  test('file helpers', () {
    expect(mimeOf('Order.PDF'), 'application/pdf');
    expect(mimeOf('a.jpeg'), 'image/jpeg');
    expect(sizeOf(2048), '2 KB');
    expect(sizeOf(3 * 1024 * 1024), '3.0 MB');
  });
}
