// The room and episode title shown in horizontal view.

import 'package:flutter_test/flutter_test.dart';
import 'package:watch_aprty_app/features/watch/presentation/widgets/fullscreen_controls.dart';

void main() {
  test('room, episode number and IMDb name', () {
    expect(fullscreenTitle('Breaking Bad', 'S1E1 (Pilot)'), 'Breaking Bad · S1E1 · (Pilot)');
    expect(fullscreenTitle('Show', 'E3 (The End)'), 'Show · E3 · (The End)');
  });
  test('episode without an IMDb name, or with another kind of title', () {
    expect(fullscreenTitle('Breaking Bad', 'S1E2'), 'Breaking Bad · S1E2');
    expect(fullscreenTitle('Movie night', 'part two.mp4'), 'Movie night · part two.mp4');
  });
  test('no episode: only the room', () {
    expect(fullscreenTitle('Movie night', null), 'Movie night');
    expect(fullscreenTitle('Movie night', ' '), 'Movie night');
    expect(fullscreenTitle('Movie night', 'Movie night'), 'Movie night');
  });
}
