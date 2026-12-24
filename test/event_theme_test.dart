import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_aprty_app/core/theme/app_theme.dart';
import 'package:watch_aprty_app/features/ai/presentation/moby_everywhere.dart';
import 'package:watch_aprty_app/features/event_theme/event_effects.dart';
import 'package:watch_aprty_app/features/event_theme/event_theme.dart';
import 'package:watch_aprty_app/features/event_theme/event_theme_service.dart';
import 'package:watch_aprty_app/logic/storage/key_value_storage.dart';

const _svg = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 10"><circle cx="5" cy="5" r="4" fill="#ff0000"/></svg>';

Map<String, dynamic> _file({String motion = 'cross'}) => {
  'format': 1,
  'key': 'test',
  'name': {'en': 'Test'},
  'colors': {
    'dark': {'accent': '#FF8800', 'onAccent': '#000000', 'background': '#101010', 'text': 'red'},
  },
  'particles': [
    {'kind': 'fall', 'glyphs': ['❄', '•'], 'colors': ['#ffffff'], 'count': 20, 'size': [10, 20], 'spin': 30},
    {'kind': 'explode', 'glyphs': ['x'], 'count': 5},
    {'kind': 'twinkle', 'glyphs': ['✦'], 'count': 6},
  ],
  'character': {'svg': _svg, 'width': 30, 'motion': motion, 'every': 20, 'duration': 10},
};

class _Storage implements KeyValueStorage {
  final map = <String, Object>{};
  @override
  String? getString(String key) => map[key] as String?;
  @override
  Future<void> setString(String key, String value) async => map[key] = value;
  @override
  bool? getBool(String key) => map[key] as bool?;
  @override
  Future<void> setBool(String key, bool value) async => map[key] = value;
  @override
  List<String>? getStringList(String key) => map[key] as List<String>?;
  @override
  Future<void> setStringList(String key, List<String> value) async => map[key] = value;
  @override
  Future<void> remove(String key) async => map.remove(key);
  @override
  Set<String> keys() => map.keys.toSet();
}

void main() {
  group('the theme file', () {
    test('known parts are read; a word this app does not know is skipped', () {
      final theme = EventTheme.fromJson(_file())!;
      expect(theme.key, 'test');
      expect(theme.dark!.accent, const Color(0xFFFF8800));
      // Not a colour: left out, the app's own text colour stays.
      expect(theme.dark!.text, isNull);
      expect(theme.light, isNull);
      expect(theme.particles.map((p) => p.kind), [ParticleKind.fall, ParticleKind.twinkle]);
      expect(theme.particles.first.size, (10.0, 20.0));
      expect(theme.character!.motion, CharacterMotion.cross);
      expect(theme.hasEffects, isTrue);
    });

    test('a character with an unknown move, or no theme at all, is not an error', () {
      expect(EventTheme.fromJson(_file(motion: 'dance'))!.character, isNull);
      expect(EventTheme.fromJson(null), isNull);
      expect(EventTheme.fromJson({'name': 'x'}), isNull);
      expect(EventTheme.decode('not json'), isNull);
      expect(EventTheme.decode(null), isNull);
    });

    test('the four theme files of the site are read, and their pictures are drawn by flutter_svg', () async {
      final dir = Directory('../watch-party/resources/themes');
      if (!dir.existsSync()) return markTestSkipped('the site is not beside the app here');
      final files = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList();
      expect(files, hasLength(4));
      for (final file in files) {
        final theme = EventTheme.decode(file.readAsStringSync());
        expect(theme, isNotNull, reason: file.path);
        expect(theme!.dark, isNotNull, reason: file.path);
        expect(theme.light, isNotNull, reason: file.path);
        expect(theme.particles, isNotEmpty, reason: file.path);
        // Every particle is a drawn picture (no symbols), and the character moves.
        expect(theme.particles.every((g) => g.pictures.isNotEmpty && g.glyphs.isEmpty), isTrue, reason: file.path);
        expect(theme.character!.frames.length, greaterThan(3), reason: file.path);
        final pictures = [...theme.character!.frames, for (final g in theme.particles) ...g.pictures];
        final sizes = <Size>[];
        for (final svg in pictures) {
          final info = await vg.loadPicture(SvgStringLoader(svg), null);
          expect(info.size.width, greaterThan(0), reason: file.path);
          sizes.add(info.size);
          info.picture.dispose();
        }
        // The frames share one size, so the character does not jump.
        expect(sizes.take(theme.character!.frames.length).toSet(), hasLength(1), reason: file.path);
      }
    });

    test('pictures instead of glyphs, and frames instead of one picture', () {
      final theme = EventTheme.fromJson({
        'key': 't',
        'particles': [
          {'kind': 'fall', 'pictures': [_svg, 'not a picture', 7], 'glyphs': ['x'], 'count': 5, 'size': [2, 90]},
          {'kind': 'fall', 'pictures': [], 'glyphs': ['x'], 'count': 5},
          {'kind': 'fall', 'pictures': ['nope'], 'count': 5},
        ],
        'character': {'frames': [_svg, _svg, 'x'], 'fps': 99, 'width': 92, 'motion': 'cross'},
      })!;
      expect(theme.particles, hasLength(2));
      expect(theme.particles[0].pictures, [_svg]);
      expect(theme.particles[0].glyphs, isEmpty);
      expect(theme.particles[0].size, (2.0, 90.0));
      expect(theme.particles[1].glyphs, ['x']);
      expect(theme.character!.frames, [_svg, _svg]);
      expect(theme.character!.fps, 20);
      expect(theme.character!.width, 92);
      // The old single picture still works.
      final old = EventCharacter.fromJson({'svg': _svg, 'motion': 'float'})!;
      expect(old.frames, [_svg]);
      expect(old.fps, 8);
    });
  });

  group('the theme on the phone', () {
    test('fetched once per name, kept for the next launch, removed when switched off', () async {
      final storage = _Storage();
      var fetched = 0;
      Map<String, dynamic>? answer = {'revision': 'test.1', 'theme': _file()};
      EventThemeService service() => EventThemeService(storage, fetch: () async {
        fetched++;
        return answer;
      });
      var s = service();
      var changes = 0;
      s.addListener(() => changes++);
      expect(s.theme, isNull);

      // An older server says nothing about themes: nothing happens.
      await s.onLaunchCheck({'onDeviceAi': false});
      await s.onLaunchCheck(null);
      expect(fetched, 0);

      await s.onLaunchCheck({'theme': 'test.1'});
      expect(s.theme!.key, 'test');
      expect((fetched, changes), (1, 1));
      // The same name again: no request.
      await s.onLaunchCheck({'theme': 'test.1'});
      expect(fetched, 1);

      // The next launch shows it at once, before any request.
      s = service();
      expect(s.theme!.key, 'test');
      await s.onLaunchCheck({'theme': 'test.1'});
      expect(fetched, 1);

      // A changed theme is fetched again.
      answer = {'revision': 'test.2', 'theme': {..._file(), 'key': 'test2'}};
      await s.onLaunchCheck({'theme': 'test.2'});
      expect(s.theme!.key, 'test2');
      expect(fetched, 2);

      // The server fails: what is shown stays.
      answer = null;
      await s.onLaunchCheck({'theme': 'test.3'});
      expect(s.theme!.key, 'test2');

      // Switched off in Admin.
      await s.onLaunchCheck({'theme': null});
      expect(s.theme, isNull);
      expect(storage.map, isEmpty);
      expect(service().theme, isNull);
    });

    test('a failing request never throws', () async {
      final s = EventThemeService(_Storage(), fetch: () async => throw Exception('offline'));
      await s.onLaunchCheck({'theme': 'x.1'});
      expect(s.theme, isNull);
    });
  });

  group('colours', () {
    test('the theme colours go on top of the app palette; missing ones stay', () {
      final plain = AppTheme.build(true);
      final themed = AppTheme.build(true, event: EventTheme.fromJson(_file())!.palette(true));
      expect(themed.colorScheme.primary, const Color(0xFFFF8800));
      expect(themed.colorScheme.onPrimary, const Color(0xFF000000));
      expect(themed.scaffoldBackgroundColor, const Color(0xFF101010));
      expect(themed.colorScheme.onSurface, plain.colorScheme.onSurface);
      expect(themed.colorScheme.error, plain.colorScheme.error);
      // No light colours in this theme: the light look is untouched.
      final light = AppTheme.build(false, event: EventTheme.fromJson(_file())!.palette(false));
      expect(light.colorScheme.primary, AppTheme.build(false).colorScheme.primary);
    });
  });

  group('the character', () {
    const screen = Size(400, 800);
    EventCharacter hero(String motion) => EventTheme.fromJson(_file(motion: motion))!.character!;

    test('away at first, shown from second 3 for its time, then away until the next turn', () {
      final c = hero('cross');
      expect(EffectsEngine.heroAt(c, 0, screen, 0.5), isNull);
      expect(EffectsEngine.heroAt(c, 2.9, screen, 0.5), isNull);
      expect(EffectsEngine.heroAt(c, 3.1, screen, 0.5), isNotNull);
      expect(EffectsEngine.heroAt(c, 12.9, screen, 0.5), isNotNull);
      expect(EffectsEngine.heroAt(c, 13.5, screen, 0.5), isNull);
      expect(EffectsEngine.heroAt(c, 32.9, screen, 0.5), isNull);
      expect(EffectsEngine.heroAt(c, 33.5, screen, 0.5), isNotNull);
    });

    test('cross: enters from one side, leaves on the other, and comes back the other way', () {
      final c = hero('cross');
      final start = EffectsEngine.heroAt(c, 3.01, screen, 0.5)!;
      final end = EffectsEngine.heroAt(c, 12.99, screen, 0.5)!;
      expect(start.rect.right, lessThan(5));
      expect(end.rect.left, greaterThan(395));
      expect(start.flip, isFalse);
      // 30% of the shorter side.
      expect(start.rect.width, 120);
      expect(start.rect.height, 60);
      final back = EffectsEngine.heroAt(c, 33.01, screen, 0.5)!;
      expect(back.flip, isTrue);
      expect(back.rect.left, greaterThan(395));
    });

    test('float rises from below to above; swing hangs from the top; peek stays at the bottom', () {
      final f = hero('float');
      expect(EffectsEngine.heroAt(f, 3.01, screen, 2)!.rect.top, greaterThan(790));
      expect(EffectsEngine.heroAt(f, 12.99, screen, 2)!.rect.bottom, lessThan(10));

      final s = hero('swing');
      final hidden = EffectsEngine.heroAt(s, 3.001, screen, 2)!;
      expect(hidden.rect.bottom, lessThan(2));
      final hanging = EffectsEngine.heroAt(s, 8, screen, 2)!;
      expect(hanging.rect.top, 0);
      expect(hanging.pivotTop, isTrue);
      expect(hanging.rect.left, inInclusiveRange(0, 400 - hanging.rect.width));

      final p = hero('peek');
      final up = EffectsEngine.heroAt(p, 8, screen, 1)!;
      expect(up.rect.top, closeTo(800 - 120 * 0.85, 0.01));
    });
  });

  group('where the effects show', () {
    test('fewer particles on a phone screen than on a wide one', () {
      expect(EffectsEngine.countFor(30, const Size(1280, 720)), 30);
      expect(EffectsEngine.countFor(30, const Size(400, 850)), 17);
      expect(EffectsEngine.countFor(1, const Size(100, 100)), 1);
    });

    test('off on the fullscreen video and on pages opened as a player; on elsewhere', () {
      Route<void> pushed(String? name) =>
          MaterialPageRoute<void>(builder: (_) => const SizedBox(), settings: RouteSettings(name: name));
      expect(effectsHiddenOn(null), isFalse);
      expect(effectsHiddenOn(pushed(mobyFullscreenRoute)), isTrue);
      expect(effectsHiddenOn(pushed(null)), isTrue);
      expect(effectsHiddenOn(pushed('live-tv')), isFalse);
    });

    testWidgets('drawn over a page without taking touches; the video area is reported as off-limits', (tester) async {
      final storage = _Storage()..map[EventThemeService.themeKey] = jsonEncode(_file());
      final service = EventThemeService(storage);
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => EventEffects(service: service, child: child!),
          home: Scaffold(
            body: Column(
              children: [
                const NoEffectsZone(child: SizedBox(width: 300, height: 200, child: ColoredBox(color: Colors.black))),
                ElevatedButton(onPressed: () => taps++, child: const Text('tap me')),
              ],
            ),
          ),
        ),
      );
      // A few frames: particles move, sprites are made, nothing throws.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(tester.takeException(), isNull);
      expect(find.byKey(EventEffects.layerKey), findsOneWidget);
      await tester.tap(find.text('tap me'));
      expect(taps, 1);
      final zone = tester.getRect(find.byType(NoEffectsZone));
      expect(NoEffectsZone.rects(null), [zone.inflate(1)]);

      // The theme is switched off: the layer goes away.
      await service.onLaunchCheck({'theme': null});
      await tester.pump();
      expect(find.byKey(EventEffects.layerKey), findsNothing);
      await tester.pumpWidget(const SizedBox());
      expect(NoEffectsZone.rects(null), isEmpty);
    });
  });
}
