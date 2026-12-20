import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/localization/translation_keys.dart';
import '../../data/downloads_store.dart';
import '../../data/social_dl_channel.dart';

class SocialDownloadsState extends Equatable {
  const SocialDownloadsState({this.items = const []});

  /// Running and failed downloads first, then the finished ones (newest first).
  final List<SocialItem> items;

  @override
  List<Object?> get props => [items];
}

/// The Downloads page's list. Android runs the downloads (also from the share
/// window, with the app closed) and keeps the finished files; this follows it.
class SocialDownloadsCubit extends Cubit<SocialDownloadsState> {
  SocialDownloadsCubit(this._channel) : super(const SocialDownloadsState()) {
    if (_channel.supported) _sub = _channel.events.listen(_onEvent);
  }

  final SocialDlChannel _channel;
  StreamSubscription<SocialDlEvent>? _sub;

  /// Reloads running + finished downloads (failed rows of this session stay).
  Future<void> refresh() async {
    final running = await _channel.active();
    final done = await _channel.list();
    if (isClosed) return;
    final failed = state.items
        .where((i) => i.status == SocialStatus.failed)
        .toList();
    final runningIds = {for (final r in running) r['id']};
    emit(
      SocialDownloadsState(
        items: [
          for (final r in running) SocialItem.running(r),
          for (final f in failed)
            if (!runningIds.contains(f.id)) f,
          for (final d in done) SocialItem.done(d),
        ],
      ),
    );
  }

  /// Starts downloading [quality] of [info] in the background.
  Future<void> start(SocialInfo info, SocialQuality quality) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return _start({
      'id': '${now.toRadixString(36)}${state.items.length}',
      'url': info.url,
      'title': info.title,
      'site': info.site,
      'thumbnail': info.thumbnail ?? '',
      'quality': quality.raw,
      'createdAt': now,
    });
  }

  /// Tries a failed download again.
  Future<void> retry(SocialItem failed) {
    _remove(failed.id);
    return _start(failed.job);
  }

  Future<void> _start(Map<String, dynamic> job) async {
    try {
      await _channel.start(job);
    } catch (_) {
      final item = SocialItem(
        job: job,
        status: SocialStatus.failed,
        errorKey: TranslationKeys.socialDlFailed,
      );
      if (!isClosed) emit(SocialDownloadsState(items: [item, ...state.items]));
    }
  }

  Future<void> cancel(SocialItem item) => _channel.cancel(item.id);

  /// Removes the row and its file.
  Future<void> delete(SocialItem item) async {
    _remove(item.id);
    if (item.status == SocialStatus.done) await _channel.delete(item.id);
  }

  void _onEvent(SocialDlEvent e) {
    if (isClosed) return;
    if (e.started && e.job != null) {
      _remove(e.id);
      emit(
        SocialDownloadsState(
          items: [SocialItem.running(e.job!), ...state.items],
        ),
      );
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
      _remove(e.id);
      final items = [...state.items];
      final firstDone = items.indexWhere((i) => i.status == SocialStatus.done);
      items.insert(
        firstDone < 0 ? items.length : firstDone,
        SocialItem.done(e.item!),
      );
      emit(SocialDownloadsState(items: items));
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
    if (changed && !isClosed) emit(SocialDownloadsState(items: items));
  }

  void _remove(String id) {
    if (isClosed || !state.items.any((i) => i.id == id)) return;
    emit(
      SocialDownloadsState(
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
