import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/localization/translation_keys.dart';
import '../../data/downloads_store.dart';
import '../../data/social_dl_channel.dart';

/// The downloader itself being fetched, the first time on this phone.
typedef SocialPrepare = ({int percent, int megabytes});

class SocialDownloadsState extends Equatable {
  const SocialDownloadsState({this.items = const [], this.prepare});

  /// Waiting and running downloads first, then the finished and failed ones
  /// (newest first).
  final List<SocialItem> items;

  /// Not null while Android fetches the downloader (one time, some MB).
  final SocialPrepare? prepare;

  @override
  List<Object?> get props => [items, prepare];
}

/// The Downloads page's list. Android runs the downloads (also from the share
/// window, with the app closed) and keeps the finished files; this follows it.
class SocialDownloadsCubit extends Cubit<SocialDownloadsState> {
  SocialDownloadsCubit(this._channel) : super(const SocialDownloadsState()) {
    if (_channel.supported) _sub = _channel.events.listen(_onEvent);
  }

  final SocialDlChannel _channel;
  StreamSubscription<SocialDlEvent>? _sub;

  /// Reloads the list from Android: waiting / running downloads, then the
  /// finished and failed ones (Android keeps the failed ones too, so they
  /// can be downloaded again after the app was closed).
  Future<void> refresh() async {
    final running = await _channel.active();
    final stored = await _channel.list();
    if (isClosed) return;
    final runningIds = {for (final r in running) r['id']?.toString()};
    emit(
      SocialDownloadsState(
        prepare: state.prepare,
        items: [
          for (final r in running) SocialItem.running(r),
          for (final s in stored)
            if (!runningIds.contains(s['id']?.toString())) SocialItem.stored(s),
        ],
      ),
    );
  }

  /// Starts downloading [quality] of [info] in the background. Returns the
  /// message to show when nothing started (a translation key), else null.
  Future<String?> start(SocialInfo info, SocialQuality quality) => _start([
    _job(info.url, info.title, info.site, info.thumbnail, quality, _now(), 0),
  ]);

  /// Queues [entries] of a playlist, all with the one [quality] picked for
  /// them (Android settles it per video).
  Future<String?> startAll(
    SocialInfo info,
    List<SocialEntry> entries,
    SocialQuality quality,
  ) {
    final now = _now();
    return _start([
      for (final (i, e) in entries.indexed)
        _job(e.url, e.title, e.site, e.thumbnail, quality, now, i),
    ]);
  }

  int _now() => DateTime.now().millisecondsSinceEpoch;

  int _seq = 0;

  Map<String, dynamic> _job(
    String url,
    String title,
    String site,
    String? thumbnail,
    SocialQuality quality,
    int now,
    int index,
  ) {
    return {
      // Unique also inside one batch (Android drops an id it already runs).
      'id': '${now.toRadixString(36)}n${_seq++}',
      'url': url,
      'title': title,
      'site': site,
      'thumbnail': thumbnail ?? '',
      'quality': Map<String, dynamic>.from(quality.raw),
      // A playlist keeps its order in the list (newest first).
      'createdAt': now - index,
    };
  }

  /// Downloads a failed download — or one whose file was deleted — again,
  /// with the same link and quality.
  Future<String?> retry(SocialItem failed) => _start([failed.job]);

  Future<String?> _start(List<Map<String, dynamic>> jobs) async {
    if (jobs.isEmpty) return null;
    try {
      await _channel.start(jobs);
      return null;
    } on PlatformException catch (e) {
      // The storage limit: nothing starts and nothing is deleted.
      if (e.code == 'limit') return TranslationKeys.socialDlLimit;
      return _failedToStart(jobs);
    } catch (_) {
      return _failedToStart(jobs);
    }
  }

  String? _failedToStart(List<Map<String, dynamic>> jobs) {
    if (isClosed) return null;
    final ids = {for (final j in jobs) j['id']?.toString()};
    emit(
      SocialDownloadsState(
        prepare: state.prepare,
        items: [
          for (final j in jobs)
            SocialItem(
              job: j,
              status: SocialStatus.failed,
              errorKey: TranslationKeys.socialDlFailed,
            ),
          for (final i in state.items)
            if (!ids.contains(i.id)) i,
        ],
      ),
    );
    return null;
  }

  Future<void> cancel(SocialItem item) => _channel.cancel(item.id);

  /// Removes the row, its file and its record on Android.
  Future<void> delete(SocialItem item) async {
    _remove(item.id);
    try {
      await _channel.delete(item.id);
    } catch (_) {}
  }

  void _onEvent(SocialDlEvent e) {
    if (isClosed) return;
    if (e.prepare != null) {
      final total = e.prepareTotal;
      final SocialPrepare? prepare = e.prepare! && total > 0
          ? (
              percent: (e.prepareDone * 100 ~/ total).clamp(0, 100),
              megabytes: ((total + 500000) ~/ 1000000).clamp(1, 1 << 20),
            )
          : null;
      if (prepare != state.prepare) {
        emit(SocialDownloadsState(items: state.items, prepare: prepare));
      }
      return;
    }
    if (e.started && e.job != null) {
      // Downloading again keeps the row's place; a new one goes on top.
      final item = SocialItem.running(e.job!);
      final at = state.items.indexWhere((i) => i.id == e.id);
      emit(
        SocialDownloadsState(
          prepare: state.prepare,
          items: at < 0
              ? [item, ...state.items]
              : [
                  for (final i in state.items)
                    if (i.id == e.id) item else i,
                ],
        ),
      );
    } else if (e.running) {
      _update(e.id, (i) => i.waiting ? i.copyWith(waiting: false) : i);
    } else if (e.canceled) {
      _remove(e.id);
    } else if (e.error != null) {
      _update(
        e.id,
        (i) => i.copyWith(
          status: SocialStatus.failed,
          errorKey: socialErrorKey(e.error),
        ),
      );
    } else if (e.done && e.item != null) {
      final item = SocialItem.done(e.item!);
      final at = state.items.indexWhere((i) => i.id == e.id);
      emit(
        SocialDownloadsState(
          prepare: state.prepare,
          items: at < 0
              ? [item, ...state.items]
              : [
                  for (final i in state.items)
                    if (i.id == e.id) item else i,
                ],
        ),
      );
    } else if (e.progress != null) {
      // Redraw on whole percents only: yt-dlp reports many times a second.
      _update(
        e.id,
        (i) => i.progress.floor() == e.progress!.floor()
            ? i
            : i.copyWith(progress: e.progress),
      );
    }
  }

  void _update(String id, SocialItem Function(SocialItem) change) {
    var changed = false;
    final items = [
      for (final i in state.items)
        if (i.id == id)
          () {
            final n = change(i);
            changed = changed || !identical(n, i);
            return n;
          }()
        else
          i,
    ];
    if (changed && !isClosed) {
      emit(SocialDownloadsState(items: items, prepare: state.prepare));
    }
  }

  void _remove(String id) {
    if (isClosed || !state.items.any((i) => i.id == id)) return;
    emit(
      SocialDownloadsState(
        prepare: state.prepare,
        items: [
          for (final i in state.items)
            if (i.id != id) i,
        ],
      ),
    );
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    return super.close();
  }
}
