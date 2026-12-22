import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '/core/constants/categories.dart';
import '../../../domain/entities/room_type.dart';
import 'create_room_form_state.dart';

/// Fallback pre-selection, used only when the reaction catalogue marks nothing
/// as a default (an admin unticked them all, or the catalogue failed to load
/// *and* the bundled copy was somehow empty). The real defaults come from the
/// server — see [CreateRoomFormCubit.new]'s `defaultReactions` parameter.
const fallbackReactions = <String>['👍', '👎', '😂', '❤️', '🔥', '😮', '😢', '😑'];

const maxReactions = 8;

/// Owns the local UI state of the create-room form: the source type, the picked
/// upload video, the optional category, and the chosen reactions. A cubit is
/// stable across rebuilds, so the [TextEditingController]s and the form key live
/// here too (disposed in [close]). The async submit/upload/download still lives
/// in the separate [CreateRoomCubit].
class CreateRoomFormCubit extends Cubit<CreateRoomFormState> {
  CreateRoomFormCubit({
    String? initialName,
    String? initialMagnet,
    String? initialVideoUrl,
    String? initialYoutubeUrl,
    String? initialCategory,
    String? initialType,
    List<String> defaultReactions = const <String>[],
    int? initialGroupId,
    int? lastGroupId,
    List<int> myGroupIds = const <int>[],
  }) : super(const CreateRoomFormState()) {
    var type = RoomType.torrent;
    String? category;

    if (initialName != null) name.text = initialName;
    if (initialMagnet != null) {
      magnet.text = initialMagnet;
      type = RoomType.torrent;
    }
    if (initialVideoUrl != null) {
      videoUrl.text = initialVideoUrl;
      type = RoomType.download;
    }
    // The YouTube search flow hands a watch URL straight to the YouTube tab,
    // where it's resolved to direct download links on submit.
    if (initialYoutubeUrl != null) {
      youtubeUrl.text = initialYoutubeUrl;
      type = RoomType.youtube;
    }
    // `stream`: the link goes in the stream field; `empty`: no video at all.
    if (initialType == 'stream') {
      streamUrl.text = initialVideoUrl ?? '';
      videoUrl.clear();
      type = RoomType.stream;
    } else if (initialType == 'empty') {
      type = RoomType.empty;
    }
    if (initialCategory != null && kCategories.contains(initialCategory)) {
      category = initialCategory;
    }

    // The admin's "default" emojis, capped at what the picker allows. Falls back
    // to the built-in set only when the catalogue offers none.
    final picked = defaultReactions.isEmpty ? fallbackReactions : defaultReactions;

    // Group preselection: the group the form was opened from, else the last
    // one used, else the only group. Only ids the user still belongs to count.
    int? group;
    for (final candidate in [initialGroupId, lastGroupId]) {
      if (candidate != null && myGroupIds.contains(candidate)) {
        group = candidate;
        break;
      }
    }
    if (group == null && myGroupIds.length == 1) group = myGroupIds.first;

    emit(
      state.copyWith(
        type: type,
        groupId: group,
        category: category,
        reactions: picked.take(maxReactions).toList(),
      ),
    );
  }

  final formKey = GlobalKey<FormState>();
  final name = TextEditingController();
  final externalUrl = TextEditingController();
  final videoUrl = TextEditingController();
  final magnet = TextEditingController();
  final youtubeUrl = TextEditingController();
  final telegramUrl = TextEditingController();
  final streamUrl = TextEditingController();
  final password = TextEditingController();

  /// Empty rooms: `stream` or `download` (same choice as when a video is picked).
  String videoMode = 'download';

  void setType(RoomType type) => emit(state.copyWith(type: type));

  void setGroup(int groupId) => emit(state.copyWith(groupId: groupId));

  void toggleReactionsExpanded() =>
      emit(state.copyWith(reactionsExpanded: !state.reactionsExpanded));

  void setVideo(String path, String videoName) =>
      emit(state.copyWith(videoPath: path, videoName: videoName));

  /// For a `local` room: toggle whether the picked file is also uploaded to the
  /// server (online fallback for viewers who don't have their own copy).
  void setUploadToServer(bool value) =>
      emit(state.copyWith(uploadToServer: value));

  /// Single-select category. Passing the already-active category clears it
  /// (category is optional).
  void setCategory(String category) => emit(
    state.category == category
        ? state.copyWith(clearCategory: true)
        : state.copyWith(category: category),
  );

  void removeReaction(String emoji) {
    if (!state.reactions.contains(emoji)) return;
    emit(
      state.copyWith(
        reactions: state.reactions.where((e) => e != emoji).toList(),
      ),
    );
  }

  /// Toggles an emoji in the selection. Returns false when the selection is full
  /// (so the widget can show the limit snack); true otherwise.
  bool toggleReaction(String emoji) {
    if (state.reactions.contains(emoji)) {
      emit(
        state.copyWith(
          reactions: state.reactions.where((e) => e != emoji).toList(),
        ),
      );
      return true;
    } else if (state.reactions.length < maxReactions) {
      emit(state.copyWith(reactions: [...state.reactions, emoji]));
      return true;
    }
    return false;
  }

  @override
  Future<void> close() {
    name.dispose();
    externalUrl.dispose();
    videoUrl.dispose();
    magnet.dispose();
    youtubeUrl.dispose();
    telegramUrl.dispose();
    streamUrl.dispose();
    password.dispose();
    return super.close();
  }
}
