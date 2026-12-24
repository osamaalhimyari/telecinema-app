import 'dart:async';

import '/core/localization/translation_keys.dart';
import '/core/utils/episode_naming.dart';
import '/features/topcinema/data/topcinema_next_episode.dart';
import '../../domain/entities/episode_number.dart';
import '../../domain/entities/room_extras.dart';
import '../widgets/add_next_episode.dart' show canAddNextEpisode, latestEpisodeFor;
import 'watch_state.dart';

/// Finds the episode after the given one on "Direct download".
typedef FindNextEpisode =
    Future<NextEpisodeFound> Function({
      required String imdbId,
      required List<String> showNames,
      required int? season,
      required int episode,
    });

/// Auto next episode, done in Moby's name. Two steps, both without a tap:
///
///  1. Prepare: near the end of the last video of a series room, when this
///     phone has a quality remembered for the show and the "add" privilege,
///     it asks the server to download the next episode in that quality.
///  2. Switch: when the video ends and the room has a next video, a short
///     countdown (it can be cancelled) moves the whole room to it.
///
/// Every phone in the room runs this, so nothing here may assume it is alone:
/// the server takes only one download per room and never an episode the room
/// already has, and a switch names the exact episode, which the server ignores
/// when the room is already there. A phone whose request was not the one
/// taken stays silent, so Moby speaks once.
class AutoNextEpisode {
  AutoNextEpisode({
    required this.read,
    required this.find,
    required this.episodeName,
    required this.savedQuality,
    required this.addLink,
    required this.play,
    required this.showCountdown,
    required this.say,
    required this.tr,
    this.countdownSeconds = 10,
    this.tick = const Duration(seconds: 1),
  });

  final WatchState Function() read;
  final FindNextEpisode find;

  /// IMDb's name of an episode (`Pilot`), or null.
  final Future<String?> Function(String imdbId, int? season, int episode) episodeName;

  /// The quality remembered for a show on this phone (`x`, `h`, `n`, `l`).
  final String? Function(String imdbId) savedQuality;

  /// Starts the server download; null when it was taken, else an error key.
  final Future<String?> Function(String url, {required String title}) addLink;
  final Future<String?> Function(Episode episode) play;

  /// Seconds left before the switch, or null to hide the countdown.
  final void Function(int? seconds) showCountdown;

  /// Posts a line in the room chat as Moby.
  final void Function(String text) say;
  final String Function(String key) tr;

  final int countdownSeconds;
  final Duration tick;

  /// How close to the end the next episode is asked for.
  static const prepareWindow = Duration(minutes: 10);

  /// Shorter videos (clips, trailers) never start anything.
  static const minLength = Duration(minutes: 3);

  /// The video this phone already tried to prepare the next one for.
  String? _preparedFor;

  /// The episode that ended and still waits for its switch.
  int? _endedId;
  Timer? _timer;
  bool _disposed = false;

  /// One video of one room; changes when the room moves to another episode.
  static String? _videoKey(WatchState s) {
    final room = s.room;
    if (room == null) return null;
    return '${room.slug}#${room.currentEpisodeId ?? 0}#${s.episodes.length}';
  }

  /// Called with every playback position.
  void onPosition(Duration position) {
    if (_disposed) return;
    final s = read();
    final length = s.duration;
    if (length < minLength) return;
    // Moved away from the end (someone seeked back): no switch. A position of
    // zero is not a seek: some players report it once the video has ended.
    if (_endedId != null && position > const Duration(seconds: 1) && length - position > const Duration(seconds: 5)) {
      _cancelSwitch();
    }
    final left = length - position;
    final window = length < prepareWindow * 2 ? length ~/ 2 : prepareWindow;
    if (left > window || position < const Duration(minutes: 1)) return;
    final key = _videoKey(s);
    if (key == null || key == _preparedFor) return;
    if (s.nextEpisode != null || !canAddNextEpisode(s)) return;
    final imdbId = s.room?.imdbId ?? '';
    final quality = savedQuality(imdbId);
    if (quality == null) return;
    _preparedFor = key;
    unawaited(_prepare(s, imdbId, quality));
  }

  Future<void> _prepare(WatchState s, String imdbId, String quality) async {
    final room = s.room;
    final after = latestEpisodeFor(s);
    if (room == null || after == null) return;
    try {
      final found = await find(
        imdbId: imdbId,
        showNames: [after.showName, EpisodeNumber.parse(room.name)?.showName ?? room.name],
        season: after.season,
        episode: after.episode,
      );
      // Only the remembered quality: never another size picked silently.
      final source = found.sources.where((x) => x.quality == quality).firstOrNull;
      if (source == null || _disposed) return;
      final name = await episodeName(imdbId, found.season ?? after.season, found.episode).catchError((_) => null);
      if (_disposed) return;
      final title = episodeTitle(found.season ?? after.season, found.episode, name);
      final error = await addLink(source.url, title: title);
      // Refused (another phone was first, or the room has it): stay silent.
      if (error != null || _disposed) return;
      say(
        tr(TranslationKeys.mobyDownloadingNext)
            .replaceAll('{episode}', title)
            .replaceAll('{quality}', TopcinemaNextEpisode.qualityNames[quality] ?? quality),
      );
    } catch (_) {
      // No newer episode yet, or the site did not answer: nothing to do.
    }
  }

  /// The video played to its end.
  void onEnded() {
    if (_disposed) return;
    final s = read();
    if (s.room == null || s.duration < minLength) return;
    // 0: a room with one video, which has no episode list yet.
    _endedId = s.currentEpisode?.id ?? 0;
    _maybeCountdown(s);
  }

  /// Called when the room's state changed: the next video may have arrived
  /// while everyone waits at the end, or the room may have moved on.
  void onState(WatchState s) {
    if (_disposed || _endedId == null) return;
    // The second video arrived in a one-video room: its own video is now #1.
    if (_endedId == 0 && s.currentEpisode?.position == 1) _endedId = s.currentEpisode!.id;
    if ((s.room?.currentEpisodeId ?? 0) != _endedId) return _cancelSwitch();
    _maybeCountdown(s);
  }

  void _maybeCountdown(WatchState s) {
    if (_timer != null || !s.canControl) return;
    final next = s.nextEpisode;
    if (next == null) return;
    var left = countdownSeconds;
    showCountdown(left);
    _timer = Timer.periodic(tick, (_) {
      left--;
      if (left > 0) return showCountdown(left);
      final endedId = _endedId;
      _cancelSwitch();
      // The room may have moved on meanwhile (another phone was first).
      final now = read();
      if (endedId == null || (now.room?.currentEpisodeId ?? 0) != endedId) return;
      unawaited(play(next).catchError((_) => null));
    });
  }

  /// The user pressed Cancel on the countdown (this phone only).
  void cancel() => _cancelSwitch();

  void _cancelSwitch() {
    _timer?.cancel();
    _timer = null;
    if (_endedId != null) showCountdown(null);
    _endedId = null;
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }
}
