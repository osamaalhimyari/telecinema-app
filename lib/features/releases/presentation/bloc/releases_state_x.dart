import 'package:flutter/widgets.dart';

import '/core/extensions/context_extensions.dart';
import '/core/localization/translation_keys.dart';
import '../../data/release_alert.dart';

extension ReleaseAlertText on ReleaseAlert {
  /// "S01E05 — Name" for an episode; "In cinemas" / "Out on digital" for a movie.
  String alertLine(BuildContext context) {
    if (isSeries) return itemName == null || itemName!.isEmpty ? itemKey : '$itemKey — $itemName';
    return context.tr(itemKey == 'digital' ? TranslationKeys.releasesDigital : TranslationKeys.releasesCinema);
  }
}
