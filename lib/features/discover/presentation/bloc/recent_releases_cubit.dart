import 'package:flutter_bloc/flutter_bloc.dart';

import '/features/browse/domain/entities/catalog_item.dart';
import '/features/browse/domain/usecases/get_new_releases_usecase.dart';
import 'recent_releases_state.dart';

/// Recent releases: movies and series from Cinemeta's `year` ("New")
/// catalogue for the current year (and the previous one when needed), merged
/// and shown newest first by their exact release date. "Load more" reads the
/// next page of every open catalogue.
class RecentReleasesCubit extends Cubit<RecentReleasesState> {
  RecentReleasesCubit(this._getNewReleases) : super(const RecentReleasesState());

  final GetNewReleasesUseCase _getNewReleases;

  static const _types = ['movie', 'series'];

  /// Fewer visible titles than this after the first page (early in the year
  /// the current year is mostly announced, unreleased titles) also opens the
  /// previous year right away.
  static const _minFirstScreen = 20;

  Future<void> load() async {
    final year = DateTime.now().year;
    emit(
      RecentReleasesState(
        cursors: {
          for (final t in _types) ReleaseCursor.keyOf(t, year): ReleaseCursor(type: t, year: year),
        },
      ),
    );
    await _fetch(reset: true);
    if (!isClosed &&
        state.status == RecentReleasesStatus.success &&
        state.visibleItems.length < _minFirstScreen) {
      await _openPreviousYear();
    }
  }

  Future<void> loadMore() async {
    if (state.loadingMore || !state.hasMore || state.status != RecentReleasesStatus.success) {
      return;
    }
    emit(state.copyWith(loadingMore: true));
    await _fetch(reset: false);
  }

  /// Adds the previous year's catalogues (if not open yet) and reads their
  /// first page.
  Future<void> _openPreviousYear() async {
    final year = DateTime.now().year - 1;
    final cursors = {...state.cursors};
    var added = false;
    for (final t in _types) {
      final key = ReleaseCursor.keyOf(t, year);
      if (cursors.containsKey(key)) continue;
      cursors[key] = ReleaseCursor(type: t, year: year);
      added = true;
    }
    if (!added) return;
    emit(state.copyWith(cursors: cursors, loadingMore: true));
    await _fetch(reset: false, onlyYear: year);
  }

  Future<void> _fetch({required bool reset, int? onlyYear}) async {
    final open = state.cursors.values
        .where((c) => !c.done && (onlyYear == null || c.year == onlyYear))
        .toList();
    final pages = await Future.wait(open.map(_page));
    if (isClosed) return;
    if (pages.isEmpty) {
      emit(state.copyWith(loadingMore: false));
      return;
    }

    final ok = pages.any((p) => p.errorKey == null);
    if (!ok) {
      emit(
        reset
            ? state.copyWith(status: RecentReleasesStatus.failure, errorKey: pages.first.errorKey)
            : state.copyWith(loadingMore: false),
      );
      return;
    }

    final cursors = {...state.cursors};
    final seen = state.items.map((i) => '${i.type}:${i.id}').toSet();
    final items = [...state.items];
    for (final p in pages) {
      cursors[p.cursor.key] = p.cursor;
      for (final item in p.items) {
        if (seen.add('${item.type}:${item.id}')) items.add(item);
      }
    }
    emit(
      state.copyWith(
        status: RecentReleasesStatus.success,
        items: items,
        cursors: cursors,
        loadingMore: false,
      ),
    );

    // The current year ran out: carry on with the previous one.
    final year = DateTime.now().year;
    final currentDone = cursors.values.where((c) => c.year == year).every((c) => c.done);
    if (onlyYear == null && currentDone) await _openPreviousYear();
  }

  /// The next page of [cursor]. An empty page marks it done; a failure keeps
  /// it so "Load more" retries.
  Future<({List<CatalogItem> items, ReleaseCursor cursor, String? errorKey})> _page(
    ReleaseCursor cursor,
  ) async {
    final result = await _getNewReleases(
      NewReleasesParams(type: cursor.type, year: cursor.year, skip: cursor.skip),
    );
    return result.fold(
      (f) => (items: const <CatalogItem>[], cursor: cursor, errorKey: f.message),
      (list) => (
        items: list,
        cursor: list.isEmpty
            ? cursor.copyWith(done: true)
            : cursor.copyWith(skip: cursor.skip + list.length),
        errorKey: null,
      ),
    );
  }
}
