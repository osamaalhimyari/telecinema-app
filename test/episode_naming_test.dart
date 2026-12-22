import 'package:flutter_test/flutter_test.dart';
import 'package:watch_aprty_app/core/utils/episode_naming.dart';
import 'package:watch_aprty_app/features/watch/domain/entities/episode_number.dart';

void main() {
  test('an episode is titled by its number and IMDb name', () {
    expect(episodeTitle(1, 1, 'Pilot'), 'S1E1 (Pilot)');
    expect(episodeTitle(null, 5, 'Name'), 'E5 (Name)');
    expect(episodeTitle(0, 5), 'E5');
    expect(episodeTitle(2, 3, '  '), 'S2E3');
  });

  test("IMDb's placeholder name is not used", () {
    expect(episodeTitle(1, 3, 'Episode #1.3'), 'S1E3');
    expect(episodeTitle(1, 3, 'Episode 3'), 'S1E3');
  });

  test('the room name is the show, a dash and the episode title', () {
    expect(roomNameForEpisode('Breaking Bad', 'S1E1 (Pilot)'), 'Breaking Bad — S1E1 (Pilot)');
  });

  test('a long name is cut, the number is kept, at most 80 characters', () {
    final name = roomNameForEpisode('A Very Long Show Name That Keeps Going', episodeTitle(12, 104, 'x' * 90));
    expect(name.length, lessThanOrEqualTo(80));
    expect(name, startsWith('A Very Long Show Name That Keeps Going — S12E104 ('));
    expect(name, endsWith('…)'));
    final tight = roomNameForEpisode('s' * 70, 'S1E2 (Some Name)');
    expect(tight, '${'s' * 70} — S1E2');
  });

  test('the next-episode search still reads the new titles', () {
    final n = EpisodeNumber.parse('S1E1 (Pilot)');
    expect(n?.season, 1);
    expect(n?.episode, 1);
    // A server that has not been updated keeps the whole name on the room.
    final whole = EpisodeNumber.parse('Breaking Bad — S1E1 (Pilot)');
    expect(whole?.episode, 1);
    expect(whole?.showName, 'Breaking Bad');
    final old = EpisodeNumber.parse('Breaking Bad — S01E02');
    expect(old?.episode, 2);
  });
}
