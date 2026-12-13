/// Google Drive share links open a web page, not the file. This turns one
/// into the direct file link, so it can be streamed or downloaded like any
/// other link. Other links are returned unchanged.
library;

final _driveHost = RegExp(r'^(?:drive|docs|drive\.usercontent)\.google\.com$', caseSensitive: false);
final _idInPath = RegExp(r'/file/d/([\w-]{10,})');
final _id = RegExp(r'^[\w-]{10,}$');

/// The Drive file id in [link], or null when it is not a Drive link.
String? driveFileId(String link) {
  final uri = Uri.tryParse(link.trim());
  if (uri == null || !_driveHost.hasMatch(uri.host)) return null;
  final id = _idInPath.firstMatch(uri.path)?.group(1) ?? uri.queryParameters['id'];
  return id != null && _id.hasMatch(id) ? id : null;
}

/// [link], or its direct file link when it is a Google Drive share link.
String directVideoUrl(String link) {
  final id = driveFileId(link);
  return id == null ? link : 'https://drive.usercontent.google.com/download?id=$id&export=download&confirm=t';
}
