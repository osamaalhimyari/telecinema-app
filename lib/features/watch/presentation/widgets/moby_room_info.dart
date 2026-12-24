import '/features/ai/domain/moby_actions.dart';
import '/features/ai/presentation/moby_screen.dart';
import '../../domain/entities/room_extras.dart';
import '../bloc/watch_cubit.dart';
import '../bloc/watch_state.dart';
import '../pages/room_page.dart';

/// The room privileges as Moby names them.
const _privileges = <RoomAction, String>{
  RoomAction.control: 'play, pause, seek and switch episode',
  RoomAction.add: 'add videos and episodes',
  RoomAction.edit: 'rename and delete videos',
  RoomAction.subtitles: 'change the subtitle for everyone',
  RoomAction.delete: 'delete the room',
  RoomAction.transfer: 'take everyone to another room',
};

/// What Moby is told about the room the user is in: what is playing, how
/// many are watching, and what this user may and may not do here. Names and
/// counts only — no chat and no member names.
List<String> mobyRoomLines(WatchState s) {
  final room = s.room;
  if (room == null) return const [];
  final lines = <String>['Room: ${room.name}'];
  final playing = s.currentEpisode?.title ?? '';
  if (playing.isNotEmpty && playing != room.name) lines.add('Playing now: $playing');
  if (s.episodes.length > 1) lines.add('Videos in this room: ${s.episodes.length}');
  if (s.viewerCount > 0) lines.add('Watching now: ${s.viewerCount}');
  if (s.isHost) {
    lines.add(
      'The user is the CREATOR of this room: they may do everything here (${_privileges.values.join(', ')}) and '
      'choose what the other members may do in the room menu, Privileges.',
    );
  } else {
    final may = [for (final e in _privileges.entries) if (s.can(e.key)) e.value];
    final mayNot = [for (final e in _privileges.entries) if (!s.can(e.key)) e.value];
    lines.add('The user is a member here, not the room\'s creator.');
    if (may.isNotEmpty) lines.add('The user MAY: ${may.join('; ')}.');
    if (mayNot.isNotEmpty) {
      lines.add('The user may NOT: ${mayNot.join('; ')}. Only the room\'s creator can allow these (room menu, Privileges).');
    }
  }
  return lines;
}

/// The room as Moby sees it now, with the room's own actions this user may use.
MobyPageInfo mobyRoomInfo(WatchCubit cubit) {
  final s = cubit.state;
  final room = s.room;
  return MobyPageInfo(
    lines: mobyRoomLines(s),
    actions: {
      if (room != null && room.groupId != null && s.can(RoomAction.transfer))
        MobyActionId.takeEveryone: (context) => transferEveryone(context, cubit),
    },
  );
}
