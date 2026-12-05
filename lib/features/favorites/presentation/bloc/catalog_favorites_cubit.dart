import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/errors/exceptions.dart';
import '../../../browse/domain/entities/catalog_item.dart';
import '../../data/datasources/favorites_remote_datasource.dart';
import '../../domain/entities/favorite_entry.dart';
import 'catalog_favorites_state.dart';

/// Drives the server-backed favorites of every group the user belongs to.
/// Registered as an app-global singleton so the Browse poster hearts, the
/// Favorites tab and each group's Favorites tab share one source of truth.
///
/// Toggling is optimistic: the UI updates immediately and the change is sent to
/// the server in the background; a failed call is rolled back so the heart
/// never lies about what is actually saved.
class CatalogFavoritesCubit extends Cubit<CatalogFavoritesState> {
  CatalogFavoritesCubit(this._remote) : super(const CatalogFavoritesState());

  final FavoritesRemoteDataSource _remote;

  /// Loads the saved list from the server. Called on sign-in and on
  /// pull-to-refresh.
  Future<void> load() async {
    emit(state.copyWith(status: CatalogFavoritesStatus.loading, clearError: true));
    try {
      final entries = await _remote.list();
      emit(
        state.copyWith(
          status: CatalogFavoritesStatus.success,
          entries: entries,
          clearError: true,
        ),
      );
    } on ServerException catch (e) {
      emit(state.copyWith(status: CatalogFavoritesStatus.failure, errorKey: e.message));
    } catch (_) {
      emit(state.copyWith(status: CatalogFavoritesStatus.failure, errorKey: 'error_unknown'));
    }
  }

  bool isFavorite(String id) => state.isFavorite(id);

  /// Sign-out: drop the previous account's list.
  void reset() => emit(const CatalogFavoritesState());

  /// Saves or removes [item] in one group, optimistically; on failure the
  /// local change is reverted and the error rethrown.
  Future<void> toggle(CatalogItem item, int groupId) =>
      setInGroup(item, groupId, !state.isFavoriteIn(item.id, groupId));

  Future<void> setInGroup(CatalogItem item, int groupId, bool saved) async {
    if (item.id.isEmpty) return;
    if (state.isFavoriteIn(item.id, groupId) == saved) return;
    final previous = state.entries;

    final next = saved
        ? [FavoriteEntry(item: item, groupId: groupId), ...previous]
        : previous.where((e) => !(e.item.id == item.id && e.groupId == groupId)).toList();
    emit(state.copyWith(status: CatalogFavoritesStatus.success, entries: next));

    try {
      if (saved) {
        await _remote.add(item, groupId);
      } else {
        await _remote.remove(item.id, groupId);
      }
    } catch (_) {
      // Roll back to what the server still holds.
      emit(state.copyWith(entries: previous));
      rethrow;
    }
  }
}
