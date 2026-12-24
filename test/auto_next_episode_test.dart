// Auto next episode: the download near the end and the countdown at the end.

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_aprty_app/features/ai/domain/moby.dart';
import 'package:watch_aprty_app/features/rooms/domain/entities/room.dart';
import 'package:watch_aprty_app/features/rooms/domain/entities/room_type.dart';
import 'package:watch_aprty_app/features/topcinema/data/topcinema_next_episode.dart';
import 'package:watch_aprty_app/features/topcinema/domain/entities/topcinema_source.dart';
import 'package:watch_aprty_app/features/watch/domain/entities/room_extras.dart';
import 'package:watch_aprty_app/features/watch/presentation/bloc/auto_next_episode.dart';
import 'package:watch_aprty_app/features/watch/presentation/bloc/watch_state.dart';
import 'package:watch_aprty_app/features/watch/presentation/widgets/moby_call_button.dart';

const _length = Duration(minutes: 45);

WatchState _state({int current = 2, int count = 2, bool creator = true, bool hostOnly = false, bool linked = true}) =>
    WatchState(
      myUserId: creator ? 7 : 8,
      duration: _length,
      room: Room(
        id: 1,
        name: 'Show',
        slug: 'show',
        roomType: RoomType.upload,
        hasPassword: false,
        isUserCreated: true,
        viewCount: 0,
        viewerCount: 2,
        reactions: const [],
        hostOnly: hostOnly,
        currentEpisodeId: current,
        imdbId: linked ? 'tt0903747' : null,
        category: linked ? 'series' : null,
        createdBy: 7,
      ),
      episodes: [
        for (var n = 1; n <= count; n++) Episode(id: n, position: n, title: 'S1E$n', isCurrent: n == current),
      ],
    );

class _World {
  _World(this.state, {this.quality = 'h', this.addError, this.sources});

  WatchState state;
  String? quality;
  String? addError;
  List<TopcinemaSource>? sources;
  final added = <String>[];
  final said = <String>[];
  final played = <int>[];
  final countdown = <int?>[];
  int finds = 0;

  late final auto = AutoNextEpisode(
    read: () => state,
    find: ({required imdbId, required showNames, required season, required episode}) async {
      finds++;
      return NextEpisodeFound(
        season: season,
        episode: episode + 1,
        sources:
            sources ??
            const [
              TopcinemaSource(quality: 'x', label: '1080p', url: 'https://cdn.test/1080.mp4'),
              TopcinemaSource(quality: 'h', label: '720p', url: 'https://cdn.test/720.mp4'),
            ],
      );
    },
    episodeName: (_, _, _) async => 'The Name',
    savedQuality: (_) => quality,
    addLink: (url, {required title}) async {
      added.add('$title <- $url');
      return addError;
    },
    play: (e) async {
      played.add(e.id);
      return null;
    },
    showCountdown: countdown.add,
    say: said.add,
    tr: (key) => key == 'moby_downloading_next' ? 'Downloading {episode} in {quality}' : key,
    countdownSeconds: 3,
  );
}

void main() {
  group('download near the end', () {
    test('last video, a quality remembered: asked once, in that quality, and Moby says so', () async {
      final w = _World(_state());
      w.auto.onPosition(const Duration(minutes: 20));
      expect(w.finds, 0, reason: 'not near the end yet');
      w.auto.onPosition(const Duration(minutes: 36));
      w.auto.onPosition(const Duration(minutes: 37));
      await Future<void>.delayed(Duration.zero);
      expect(w.finds, 1);
      expect(w.added, ['S1E3 (The Name) <- https://cdn.test/720.mp4']);
      expect(w.said, ['Downloading S1E3 (The Name) in 720p']);
    });

    test('the server refused it (another phone was first): Moby stays silent', () async {
      final w = _World(_state(), addError: 'room_episode_busy');
      w.auto.onPosition(const Duration(minutes: 40));
      await Future<void>.delayed(Duration.zero);
      expect(w.added, hasLength(1));
      expect(w.said, isEmpty);
    });

    test('no quality remembered: nothing is downloaded', () async {
      final w = _World(_state(), quality: null);
      w.auto.onPosition(const Duration(minutes: 40));
      await Future<void>.delayed(Duration.zero);
      expect(w.finds, 0);
      expect(w.added, isEmpty);
    });

    test('the remembered quality is not offered: no other size is picked', () async {
      final w = _World(
        _state(),
        quality: 'n',
      );
      w.auto.onPosition(const Duration(minutes: 40));
      await Future<void>.delayed(Duration.zero);
      expect(w.finds, 1);
      expect(w.added, isEmpty);
      expect(w.said, isEmpty);
    });

    test('not asked: a next video already in the room, no add privilege, a room without a series', () async {
      for (final state in [
        _state(current: 1), // S1E2 is already there
        _state(creator: false), // a member without "add"
        _state(linked: false),
      ]) {
        final w = _World(state);
        w.auto.onPosition(const Duration(minutes: 40));
        await Future<void>.delayed(Duration.zero);
        expect(w.finds, 0);
      }
    });
  });

  group('switch at the end', () {
    test('countdown, then the room moves to the next video', () {
      fakeAsync((clock) {
        final w = _World(_state(current: 1));
        w.auto.onEnded();
        expect(w.countdown, [3]);
        clock.elapse(const Duration(seconds: 2));
        expect(w.countdown, [3, 2, 1]);
        expect(w.played, isEmpty);
        clock.elapse(const Duration(seconds: 1));
        expect(w.played, [2]);
        expect(w.countdown.last, isNull);
      });
    });

    test('Cancel stops it', () {
      fakeAsync((clock) {
        final w = _World(_state(current: 1));
        w.auto.onEnded();
        clock.elapse(const Duration(seconds: 1));
        w.auto.cancel();
        clock.elapse(const Duration(seconds: 10));
        expect(w.played, isEmpty);
        expect(w.countdown.last, isNull);
      });
    });

    test('another phone moved the room first: this one does not switch again', () {
      fakeAsync((clock) {
        final w = _World(_state(current: 1, count: 3));
        w.auto.onEnded();
        clock.elapse(const Duration(seconds: 1));
        w.state = _state(current: 2, count: 3);
        w.auto.onState(w.state);
        clock.elapse(const Duration(seconds: 10));
        expect(w.played, isEmpty);
        expect(w.countdown.last, isNull);
      });
    });

    test('no next video yet: it waits, and counts down when the download arrives', () {
      fakeAsync((clock) {
        final w = _World(_state(current: 2, count: 2));
        w.auto.onEnded();
        expect(w.countdown, isEmpty);
        w.state = _state(current: 2, count: 3);
        w.auto.onState(w.state);
        expect(w.countdown, [3]);
        clock.elapse(const Duration(seconds: 3));
        expect(w.played, [3]);
      });
    });

    test('a room with one video: when its second video arrives after the end, it still counts down', () {
      fakeAsync((clock) {
        final one = _state(current: 2, count: 0);
        final w = _World(
          WatchState(myUserId: 7, duration: _length, room: one.room!.copyWith(currentEpisodeId: null)),
        );
        w.auto.onEnded();
        expect(w.countdown, isEmpty);
        w.state = _state(current: 1, count: 2);
        w.auto.onState(w.state);
        expect(w.countdown, [3]);
        clock.elapse(const Duration(seconds: 3));
        expect(w.played, [2]);
      });
    });

    test('a member who may not control playback does not switch the room', () {
      fakeAsync((clock) {
        final w = _World(_state(current: 1, creator: false, hostOnly: true));
        w.auto.onEnded();
        clock.elapse(const Duration(seconds: 10));
        expect(w.countdown, isEmpty);
        expect(w.played, isEmpty);
      });
    });

    test('a player that reports zero after the end does not cancel it', () {
      fakeAsync((clock) {
        final w = _World(_state(current: 1));
        w.auto.onEnded();
        w.auto.onPosition(Duration.zero);
        clock.elapse(const Duration(seconds: 3));
        expect(w.played, [2]);
      });
    });

    test('seeking back from the end cancels it', () {
      fakeAsync((clock) {
        final w = _World(_state(current: 1));
        w.auto.onEnded();
        w.auto.onPosition(const Duration(minutes: 30));
        clock.elapse(const Duration(seconds: 10));
        expect(w.played, isEmpty);
      });
    });
  });

  group('@moby quality', () {
    test('a quality request is read from the message', () {
      expect(Moby.qualityIn('quality 720')!.quality, 'h');
      expect(Moby.qualityIn('change the quality to 1080p')!.quality, 'x');
      expect(Moby.qualityIn('download the next episodes in 480')!.quality, 'n');
      expect(Moby.qualityIn('الجودة 720')!.quality, 'h');
      expect(Moby.qualityIn('نزل الحلقات بجودة 1080')!.quality, 'x');
      expect(Moby.qualityIn('quality full hd')!.quality, 'x');
      expect(Moby.qualityIn('download next ones in 720p')!.quality, 'h');
      expect(Moby.qualityIn('next episode HD please')!.quality, 'h');
    });
    test('off', () {
      final off = Moby.qualityIn('quality off');
      expect(off, isNotNull);
      expect(off!.quality, isNull);
      expect(Moby.qualityIn('إيقاف الجودة')!.quality, isNull);
    });
    test('ordinary questions are not requests', () {
      expect(Moby.qualityIn('who directed this?'), isNull);
      expect(Moby.qualityIn('is 1080 quality better than 720?'), isNull);
      expect(Moby.qualityIn('what happened in 1080 AD'), isNull);
      expect(Moby.qualityIn('stop spoiling'), isNull);
      expect(Moby.qualityIn('when does episode 240 download'), isNull);
      expect(Moby.qualityIn('download episode 1080'), isNull);
      expect(Moby.qualityIn('is the next episode 720 minutes long'), isNull);
      expect(Moby.qualityIn('quality of episode 17200'), isNull);
      expect(Moby.qualityIn('do not download'), isNull);
    });
  });

  test('the Moby button writes @moby once', () {
    expect(withMobyCall(''), '@moby ');
    expect(withMobyCall('who is this actor'), '@moby who is this actor');
    expect(withMobyCall('@moby hi'), '@moby hi');
    expect(withMobyCall('hey @Moby hi'), 'hey @Moby hi');
  });
}
