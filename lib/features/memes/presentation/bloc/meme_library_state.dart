import 'package:equatable/equatable.dart';

import '../../domain/entities/sound_meme.dart';

/// Where the clip list currently in [MemeLibraryState.library] came from.
enum MemeLibrarySource {
  /// Nothing cached, server never reached — the board is empty.
  none,

  /// Read from disk on launch; not yet confirmed against the server.
  cache,

  /// Confirmed current by the server this session.
  server,
}

class MemeLibraryState extends Equatable {
  const MemeLibraryState({
    this.library = const MemeLibrary.empty(),
    this.source = MemeLibrarySource.none,
    this.isRefreshing = false,
    this.isUploading = false,
    this.downloading = const <int>{},
    this.cachedIds = const <int>{},
    this.errorKey,
  });

  final MemeLibrary library;
  final MemeLibrarySource source;
  final bool isRefreshing;
  final bool isUploading;

  /// Clips whose audio is being fetched right now — the board shows a spinner
  /// on these rather than looking inert.
  final Set<int> downloading;

  /// Clips whose audio is on disk and can fire instantly.
  final Set<int> cachedIds;

  /// Translation key of the last failure, or null. Nothing blocks on this.
  final String? errorKey;

  List<SoundMeme> get memes => library.memes;

  /// True until the server has confirmed the list this session. Entering a room
  /// retries while this holds, so a launch with no connectivity catches up.
  bool get isStale => source != MemeLibrarySource.server;

  MemeLibraryState copyWith({
    MemeLibrary? library,
    MemeLibrarySource? source,
    bool? isRefreshing,
    bool? isUploading,
    Set<int>? downloading,
    Set<int>? cachedIds,
    String? errorKey,
    bool clearError = false,
  }) => MemeLibraryState(
    library: library ?? this.library,
    source: source ?? this.source,
    isRefreshing: isRefreshing ?? this.isRefreshing,
    isUploading: isUploading ?? this.isUploading,
    downloading: downloading ?? this.downloading,
    cachedIds: cachedIds ?? this.cachedIds,
    errorKey: clearError ? null : (errorKey ?? this.errorKey),
  );

  @override
  List<Object?> get props => [
    library,
    source,
    isRefreshing,
    isUploading,
    downloading,
    cachedIds,
    errorKey,
  ];
}
