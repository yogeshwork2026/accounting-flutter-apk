// Round 67: a photo / PDF sent with words about a receipt, payment or transfer goes to that entry's questions
import 'package:flutter_test/flutter_test.dart';
import 'package:plywood_accounts/pages/assistant.dart';

void main() {
  test('money slips go to their own entry', () {
    expect(AiChat.docIntent('iski receipt bana do', justAttached: true), 'receipt');
    expect(AiChat.docIntent('payment entry karo', justAttached: true), 'payment');
    expect(AiChat.docIntent('ye transfer hai', justAttached: true), 'transfer');
    expect(AiChat.docIntent('cash deposit slip', justAttached: true), 'transfer');
    // unchanged
    expect(AiChat.docIntent('stock add karna hai', justAttached: true), 'purchase');
    expect(AiChat.docIntent('Maine image diya na', justAttached: true), 'ask');
    expect(AiChat.docIntent('Anil Patel ka challan bana do', justAttached: true), 'challan');
  });
}
