// Which file extension a downloaded attachment gets, and which type it is
// handed to the system with.
import 'package:flutter_test/flutter_test.dart';
import 'package:vs_chat_flutter/chat/config/chat_mime.dart';

void main() {
  group('extensionForMimeType', () {
    test('a browser voice note is webm, not bin', () {
      // MediaRecorder labels the same payload both ways.
      expect(extensionForMimeType('audio/webm'), 'webm');
      expect(extensionForMimeType('audio/webm;codecs=opus'), 'webm');
      expect(extensionForMimeType('AUDIO/WEBM ; codecs=opus'), 'webm');
    });

    test('known types keep their extension', () {
      expect(extensionForMimeType('audio/ogg'), 'ogg');
      expect(extensionForMimeType('audio/mpeg'), 'mp3');
      expect(extensionForMimeType('video/mp4'), 'mp4');
      expect(extensionForMimeType('image/jpeg'), 'jpg');
      expect(extensionForMimeType('application/pdf'), 'pdf');
      expect(
        extensionForMimeType(
          'application/vnd.openxmlformats-officedocument'
          '.wordprocessingml.document',
        ),
        'docx',
      );
    });

    test('aliases the senders spell differently', () {
      expect(extensionForMimeType('audio/x-wav'), 'wav');
      expect(extensionForMimeType('audio/x-m4a'), 'm4a');
      expect(extensionForMimeType('audio/x-flac'), 'flac');
    });

    test('unknown subtypes fall back to the subtype itself', () {
      expect(extensionForMimeType('audio/opus'), 'opus');
      expect(extensionForMimeType('audio/3gpp'), '3gpp');
      expect(extensionForMimeType('image/svg+xml'), 'svg');
      expect(extensionForMimeType('audio/x-ms-wma'), 'wma');
    });

    test('nothing useful is bin', () {
      expect(extensionForMimeType(null), 'bin');
      expect(extensionForMimeType(''), 'bin');
      expect(extensionForMimeType('nonsense'), 'bin');
      expect(extensionForMimeType('application/octet-stream'), 'bin');
      expect(extensionForMimeType('audio/wav-with-a-very-long-name'), 'bin');
    });
  });

  group('openTypeForMimeType', () {
    test('keeps a real type, parameters dropped', () {
      expect(openTypeForMimeType('audio/webm;codecs=opus'), 'audio/webm');
      expect(openTypeForMimeType('audio/ogg'), 'audio/ogg');
    });

    test('drops the type when it says nothing', () {
      // So the system reads the extension instead.
      expect(openTypeForMimeType('application/octet-stream'), isNull);
      expect(openTypeForMimeType(null), isNull);
      expect(openTypeForMimeType(''), isNull);
    });
  });
}
