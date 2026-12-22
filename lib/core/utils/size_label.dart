/// How a downloadable link is written in a list: the quality on one line,
/// the size on its own line (`3.4 GB`, `350 MB`), and the download rate as
/// its own widget. Nothing is glued into one sentence, so the lines keep
/// their place when the app is in Arabic.
library;

import 'package:material_ui/material_ui.dart';

String _ltr(String text) => '${String.fromCharCode(0x2066)}$text${String.fromCharCode(0x2069)}';

/// `3.4 GB` / `350 MB` for [bytes] (kept left-to-right); empty when unknown.
String sizeText(num? bytes) {
  if (bytes == null || bytes <= 0) return '';
  const gb = 1024 * 1024 * 1024;
  const mb = 1024 * 1024;
  if (bytes >= gb) {
    final v = (bytes / gb).toStringAsFixed(1);
    return _ltr('${v.endsWith('.0') ? v.substring(0, v.length - 2) : v} GB');
  }
  if (bytes >= mb) return _ltr('${(bytes / mb).round()} MB');
  return _ltr('${(bytes / 1024).round().clamp(1, 1023)} KB');
}

final _sizeInLabel = RegExp(r'\s*[,،·|-]?\s*\(?\d+(?:\.\d+)?\s*(?:GB|MB|KB)\)?', caseSensitive: false);
final _dimensions = RegExp(r'\s*\b\d{3,4}\s*[x×]\s*\d{3,4}\b');

/// Only the quality of a link label: `1080p FHD 1920x1072, 3.4 GB` →
/// `1080p FHD`. Falls back to [quality], then to the label itself.
String qualityText(String label, [String? quality]) {
  final clean = label.replaceAll(_sizeInLabel, '').replaceAll(_dimensions, '').trim();
  if (clean.isNotEmpty) return clean;
  final q = quality?.trim() ?? '';
  return q.isNotEmpty ? q : label.trim();
}

/// The download rate of a link (its seeders), for a list tile's trailing slot:
/// an up arrow over the number.
class RateBadge extends StatelessWidget {
  const RateBadge(this.rate, {super.key});

  final int rate;

  @override
  Widget build(BuildContext context) {
    final color = rate > 0 ? Theme.of(context).colorScheme.primary : Theme.of(context).disabledColor;
    return Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.arrow_upward_rounded, size: 16, color: color),
        Text(
          '$rate',
          textDirection: TextDirection.ltr,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}
