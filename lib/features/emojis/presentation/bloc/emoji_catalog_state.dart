import 'package:equatable/equatable.dart';

import '../../domain/entities/emoji_catalog.dart';

/// Where the catalogue currently in [EmojiCatalogState.catalog] came from.
enum EmojiCatalogSource {
  /// Compiled into the app — nothing cached, server never reached.
  bundled,

  /// Read from disk on launch; not yet confirmed against the server.
  cache,

  /// Confirmed current by the server this session.
  server,
}

/// The catalogue is never absent — the app always has *a* palette to draw, and
/// [source] says how much to trust it. [isRefreshing] and [errorKey] describe
/// the last fetch attempt, not the palette itself.
class EmojiCatalogState extends Equatable {
  const EmojiCatalogState({
    required this.catalog,
    this.source = EmojiCatalogSource.bundled,
    this.isRefreshing = false,
    this.errorKey,
  });

  final EmojiCatalog catalog;
  final EmojiCatalogSource source;
  final bool isRefreshing;

  /// Translation key of the last failed fetch, or null when the last attempt
  /// succeeded. Nothing in the UI blocks on this — it only decides whether
  /// entering a room should retry.
  final String? errorKey;

  /// True until the server has confirmed the catalogue this session. Entering a
  /// room retries while this holds, which is how a launch with no connectivity
  /// eventually picks the catalogue up.
  bool get isStale => source != EmojiCatalogSource.server;

  EmojiCatalogState copyWith({
    EmojiCatalog? catalog,
    EmojiCatalogSource? source,
    bool? isRefreshing,
    String? errorKey,
    bool clearError = false,
  }) => EmojiCatalogState(
    catalog: catalog ?? this.catalog,
    source: source ?? this.source,
    isRefreshing: isRefreshing ?? this.isRefreshing,
    errorKey: clearError ? null : (errorKey ?? this.errorKey),
  );

  @override
  List<Object?> get props => [catalog, source, isRefreshing, errorKey];
}
