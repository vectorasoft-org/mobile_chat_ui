/// One place that turns an attachment's MIME type into the file extension it is
/// saved with, and into the type handed to the system when it is opened.
///
/// Senders do not agree on their MIME spelling. A browser voice note arrives as
/// `audio/webm;codecs=opus`, another client labels the same payload
/// `audio/x-m4a`, and a generic upload carries `application/octet-stream`.
/// Matching the raw string against a fixed table - the old behaviour - quietly
/// saved every one of those as `.bin`, and a `.bin` file opens in nothing.
library;

/// Extensions for the types whose spelling is not simply their subtype.
const Map<String, String> _knownExtensions = {
  // Images
  'image/jpeg': 'jpg',
  'image/jpg': 'jpg',
  'image/png': 'png',
  'image/gif': 'gif',
  'image/webp': 'webp',
  'image/bmp': 'bmp',
  'image/tiff': 'tiff',
  'image/svg+xml': 'svg',
  // Videos
  'video/mp4': 'mp4',
  'video/mpeg': 'mpeg',
  'video/quicktime': 'mov',
  'video/x-msvideo': 'avi',
  'video/x-matroska': 'mkv',
  // Audio
  'audio/mpeg': 'mp3',
  'audio/mp3': 'mp3',
  'audio/x-mpeg': 'mp3',
  'audio/mp4': 'm4a',
  'audio/x-m4a': 'm4a',
  'audio/ogg': 'ogg',
  'audio/wav': 'wav',
  'audio/wave': 'wav',
  'audio/x-wav': 'wav',
  'audio/vnd.wave': 'wav',
  'audio/aac': 'aac',
  'audio/x-aac': 'aac',
  'audio/flac': 'flac',
  'audio/x-flac': 'flac',
  // Documents
  'application/pdf': 'pdf',
  'application/msword': 'doc',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document':
      'docx',
  'application/vnd.ms-excel': 'xls',
  'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet': 'xlsx',
  'application/vnd.ms-powerpoint': 'ppt',
  'application/vnd.openxmlformats-officedocument.presentationml.presentation':
      'pptx',
  'text/plain': 'txt',
  'text/csv': 'csv',
  'application/json': 'json',
  'application/zip': 'zip',
  'application/x-rar-compressed': 'rar',
  // Says nothing about the content - keep it `bin` rather than derive a
  // meaningless `stream` from the subtype.
  'application/octet-stream': 'bin',
};

/// A plausible file extension: short, alphanumeric, no separators.
final RegExp _extensionShape = RegExp(r'^[a-z0-9]{1,5}$');

/// The base type of [mimeType]: lower-cased, with any parameters dropped.
///
/// `audio/webm;codecs=opus` becomes `audio/webm`. Returns null when nothing
/// usable is left.
String? baseMimeType(String? mimeType) {
  if (mimeType == null) return null;
  final base = mimeType.split(';').first.trim().toLowerCase();
  return base.isEmpty ? null : base;
}

/// The MIME type to hand the system when opening a file, or null to let it read
/// the type from the file extension.
///
/// `application/octet-stream` says nothing about the content and would hide a
/// real extension the file name already carries, so it is dropped.
String? openTypeForMimeType(String? mimeType) {
  final base = baseMimeType(mimeType);
  return base == null || base == 'application/octet-stream' ? null : base;
}

/// The file extension for [mimeType], without the dot - `bin` when the type
/// says nothing useful.
String extensionForMimeType(String? mimeType) {
  final base = baseMimeType(mimeType);
  if (base == null) return 'bin';

  final known = _knownExtensions[base];
  if (known != null) return known;

  final slash = base.indexOf('/');
  if (slash < 0) return 'bin';

  // Fall back to the subtype itself: `audio/webm` -> `webm`, `image/svg+xml` ->
  // `svg`, `audio/x-wav` -> `wav`, `audio/x-ms-wma` -> `wma`.
  var subtype = base.substring(slash + 1).split('+').first;
  for (final prefix in const ['x-', 'vnd.', 'ms-']) {
    if (subtype.startsWith(prefix)) subtype = subtype.substring(prefix.length);
  }
  final candidate = subtype.split('.').last;
  return _extensionShape.hasMatch(candidate) ? candidate : 'bin';
}
