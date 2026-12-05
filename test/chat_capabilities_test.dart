// The plan object the server sends at handshake (chat-service capabilities/).
import 'package:flutter_test/flutter_test.dart';
import 'package:vs_chat_flutter/chat/config/chat_capabilities.dart';

void main() {
  tearDown(() => ChatCapabilities.current.value = ChatCapabilities.legacy);

  test('no object (old server): legacy, everything on', () {
    final c = ChatCapabilities.fromJson(null);
    expect(c, ChatCapabilities.legacy);
    expect(c.attachments && c.voiceMessages && c.editDelete && c.topics, isTrue);
  });

  test('lite: text only', () {
    final c = ChatCapabilities.fromJson({
      'v': 1,
      'plan': 'lite',
      'features': {'attachments': false, 'topics': false},
      'limits': {'message_max_len': 1000, 'max_respondents': 1},
    });
    expect(c.plan, 'lite');
    expect(c.anyAttachmentKind, isFalse);
    expect(c.voiceMessages, isFalse);
    expect(c.editDelete, isFalse);
    expect(c.messageMaxLen, 1000);
  });

  test('an object that omits a key means OFF (not legacy-on)', () {
    final c = ChatCapabilities.fromJson({'features': {'reactions': true}});
    expect(c.reactions, isTrue);
    expect(c.attachments, isFalse);
    expect(c.membersTab, isFalse);
  });

  test('mistyped and unknown keys are ignored', () {
    final c = ChatCapabilities.fromJson({
      'features': {'pin': 'yes', 'hologram': true},
      'limits': {'file_max_mb': -3, 'rate_per_min': 'fast'},
    });
    expect(c.pin, isFalse);
    expect(c.fileMaxMb, 0);
    expect(c.ratePerMin, 0);
  });

  test('apply() updates the shared notifier and notifies once per change', () {
    var n = 0;
    ChatCapabilities.current.addListener(() => n++);
    ChatCapabilities.apply({'plan': 'premium', 'features': {'attachments': true}});
    ChatCapabilities.apply({'plan': 'premium', 'features': {'attachments': true}});
    expect(n, 1);
    expect(ChatCapabilities.current.value.attachments, isTrue);
  });
}
