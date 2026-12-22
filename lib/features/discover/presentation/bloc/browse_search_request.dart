import 'package:flutter/foundation.dart';

/// A title to search for in the Browse tab, handed over from elsewhere in the
/// app (Moby's "search Browse" action). The Browse tab takes it when it
/// opens, or at once when it is already open.
class BrowseSearchRequest extends ValueNotifier<String?> {
  BrowseSearchRequest() : super(null);

  /// The waiting title, cleared so it is searched once.
  String? take() {
    final title = value;
    value = null;
    return title;
  }
}
