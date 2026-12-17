/// The name an attachment is known by: what a bubble shows under, what the
/// long-press menu is titled with, and what the file is saved as.
///
/// Senders disagree about where that name lives. The app's own uploads put it
/// in `title`, images put it in `fallback`, and a voice note recorded in the
/// browser arrives as `{name: voice.webm, type: audio, asset_url: …}` with no
/// `title` at all. Reading `title` alone silently fell through to an invented
/// default - which is how a `voice.webm` message came out labelled "audio.ogg".
library;

/// The name to show or save [attachment] under.
///
/// [fallback] is the caller's generic name for the attachment's kind (an audio
/// clip, a video, a file), used when the attachment names itself nowhere. The
/// URL is deliberately NOT consulted: its last segment is usually an id, and
/// guessing a name from it produces something worse than a plain default.
String attachmentName(
  Map<String, dynamic> attachment, {
  String fallback = 'File',
}) {
  for (final key in const ['title', 'name', 'fallback']) {
    final value = attachment[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
  }

  return fallback;
}
