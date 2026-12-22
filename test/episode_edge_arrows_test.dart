// The next / previous episode arrows at the edges of the video.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_aprty_app/core/localization/app_localizations.dart';
import 'package:watch_aprty_app/features/rooms/domain/entities/room.dart';
import 'package:watch_aprty_app/features/rooms/domain/entities/room_type.dart';
import 'package:watch_aprty_app/features/watch/domain/entities/room_extras.dart';
import 'package:watch_aprty_app/features/watch/presentation/bloc/watch_cubit.dart';
import 'package:watch_aprty_app/features/watch/presentation/bloc/watch_state.dart';
import 'package:watch_aprty_app/features/watch/presentation/widgets/episode_nav_buttons.dart';

class _FakeWatch extends Fake implements WatchCubit {
  _FakeWatch(this.state);

  @override
  final WatchState state;
  final List<String> calls = [];

  @override
  Stream<WatchState> get stream => const Stream.empty();
  @override
  bool get isClosed => false;
  @override
  Future<void> close() async {}
  @override
  Future<String?> playNextEpisode() async {
    calls.add('next');
    return null;
  }

  @override
  Future<String?> playPreviousEpisode() async {
    calls.add('prev');
    return null;
  }
}

WatchState _state({
  required int? current,
  int count = 3,
  bool hostOnly = false,
  bool linked = false,
  bool creator = false,
}) => WatchState(
  myUserId: creator ? 7 : 8,
  room: Room(
    id: 1,
    name: 'Show',
    slug: 'show',
    roomType: RoomType.upload,
    hasPassword: false,
    isUserCreated: true,
    viewCount: 0,
    viewerCount: 1,
    reactions: const [],
    hostOnly: hostOnly,
    currentEpisodeId: current,
    imdbId: linked ? 'tt0903747' : null,
    category: linked ? 'series' : null,
    createdBy: 7,
  ),
  episodes: [
    for (var n = 1; n <= count; n++) Episode(id: n, position: n, title: 'S01E0$n', isCurrent: n == current),
  ],
);

Future<_FakeWatch> _pump(WidgetTester tester, WatchState state) async {
  final cubit = _FakeWatch(state);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [AppLocalizations.delegate],
      home: BlocProvider<WatchCubit>.value(
        value: cubit,
        child: const Scaffold(body: SizedBox(width: 400, height: 225, child: EpisodeEdgeArrows())),
      ),
    ),
  );
  await tester.pump();
  return cubit;
}

void main() {
  final prev = find.byIcon(Icons.skip_previous_rounded);
  final next = find.byIcon(Icons.skip_next_rounded);

  testWidgets('middle episode: both arrows, at the two edges, each switches', (tester) async {
    final cubit = await _pump(tester, _state(current: 2));
    expect(prev, findsOneWidget);
    expect(next, findsOneWidget);
    expect(tester.getCenter(prev).dx, lessThan(60));
    expect(tester.getCenter(next).dx, greaterThan(340));
    await tester.tap(next);
    await tester.tap(prev);
    expect(cubit.calls, ['next', 'prev']);
  });

  testWidgets('first episode: only next; last episode: only previous', (tester) async {
    await _pump(tester, _state(current: 1));
    expect(prev, findsNothing);
    expect(next, findsOneWidget);
    expect(tester.getCenter(next).dx, greaterThan(340));
    await _pump(tester, _state(current: 3));
    expect(prev, findsOneWidget);
    expect(next, findsNothing);
  });

  testWidgets('no arrows: not a series, one episode, or host-only for a guest', (tester) async {
    await _pump(tester, _state(current: null));
    expect(prev, findsNothing);
    expect(next, findsNothing);
    await _pump(tester, _state(current: 1, count: 1));
    expect(next, findsNothing);
    await _pump(tester, _state(current: 2, hostOnly: true));
    expect(prev, findsNothing);
    expect(next, findsNothing);
  });

  testWidgets('last episode of a linked series: next adds the next episode for who may add', (tester) async {
    // The room's creator may add: next stays on the last video.
    await _pump(tester, _state(current: 3, linked: true, creator: true));
    expect(prev, findsOneWidget);
    expect(next, findsOneWidget);
    // One video only: next still shows (prev doesn't).
    await _pump(tester, _state(current: 1, count: 1, linked: true, creator: true));
    expect(prev, findsNothing);
    expect(next, findsOneWidget);
    // A member without the add privilege: no next on the last video.
    await _pump(tester, _state(current: 3, linked: true));
    expect(next, findsNothing);
    // Not linked to a show: nothing to look up.
    await _pump(tester, _state(current: 3, creator: true));
    expect(next, findsNothing);
  });
}
