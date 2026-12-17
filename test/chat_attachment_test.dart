// Where an attachment's name is read from.
import 'package:flutter_test/flutter_test.dart';
import 'package:vs_chat_flutter/chat/config/chat_attachment.dart';

void main() {
  // Exactly what the server sends for a voice note recorded in the browser.
  // There is no `title`, which is why the bubble used to say "audio.ogg".
  final webVoiceNote = <String, dynamic>{
    'name': 'voice.webm',
    'type': 'audio',
    'object': {
      'id': 'upload-64b7f9c8-47c7-4122-ac86-27873b19fee7',
      'full_path':
          '1dc9f8fc4de84ad7a38459cfe4f0a1cc/order_merchant-2888/'
          'upload-64b7f9c8-47c7-4122-ac86-27873b19fee7',
    },
    'asset_url':
        'https://example.com/api/merchant/v2/chat/resource/1dc9f8fc4de84ad7'
        'a38459cfe4f0a1cc/order_merchant-2888/'
        'upload-64b7f9c8-47c7-4122-ac86-27873b19fee7',
    'mime_type': 'audio/webm;codecs=opus',
  };

  test('a web voice note is named by its `name` field', () {
    expect(attachmentName(webVoiceNote, fallback: 'audio.ogg'), 'voice.webm');
  });

  test('the app\'s own uploads are named by `title`', () {
    expect(
      attachmentName({'title': 'report.pdf', 'name': 'ignored.pdf'}),
      'report.pdf',
    );
    expect(attachmentName({'title': 'holiday.mp4'}), 'holiday.mp4');
  });

  test('images are named by `fallback`', () {
    expect(attachmentName({'fallback': 'IMG_0012.jpg'}), 'IMG_0012.jpg');
  });

  test('blank fields are skipped', () {
    expect(
      attachmentName({'title': '   ', 'name': 'voice.webm'}),
      'voice.webm',
    );
  });

  test('the URL is never mined for a name', () {
    // Its last segment is an id, not a file name.
    expect(
      attachmentName({
        'asset_url': 'https://example.com/chat/resource/upload-64b7f9c8',
      }, fallback: 'audio.ogg'),
      'audio.ogg',
    );
    // Even when it does look like one - the server names the file, or there is
    // no name and the caller's default stands.
    expect(
      attachmentName({
        'asset_url': 'https://example.com/files/360_report.pdf',
      }, fallback: 'File'),
      'File',
    );
  });

  test('no name anywhere gives the caller\'s fallback', () {
    expect(attachmentName(const {}, fallback: 'audio.ogg'), 'audio.ogg');
    expect(attachmentName(const {}), 'File');
  });
}
