import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:watch_aprty_app/features/ai/presentation/moby_face.dart';

void main() {
  test('the eyes blink twice in a loop and are open the rest of the time', () {
    expect(MobyFacePainter.eyeOpen(0.2), 1);
    expect(MobyFacePainter.eyeOpen(0.46), 0);
    expect(MobyFacePainter.eyeOpen(0.93), 0);
    expect(MobyFacePainter.eyeOpen(0.7), 1);
  });

  testWidgets('every mood paints without an error', (tester) async {
    for (final mood in MobyMood.values) {
      await tester.pumpWidget(MaterialApp(home: Center(child: MobyFace(mood: mood, size: 48))));
      await tester.pump(const Duration(milliseconds: 1900));
      expect(tester.takeException(), isNull, reason: '$mood');
    }
  });

  testWidgets('the floating button listens while its sheet is open and ignores a second tap', (tester) async {
    var opened = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: MobyButton(
              tooltip: 'Ask Moby',
              onPressed: () {
                opened++;
                final done = Future<void>.delayed(const Duration(seconds: 30));
                return done;
              },
            ),
          ),
        ),
      ),
    );
    expect(tester.widget<MobyFace>(find.byType(MobyFace)).mood, MobyMood.idle);
    await tester.tap(find.byType(MobyButton));
    await tester.pump();
    expect(tester.widget<MobyFace>(find.byType(MobyFace)).mood, MobyMood.listening);
    await tester.tap(find.byType(MobyButton));
    await tester.pump();
    expect(opened, 1);
    await tester.pump(const Duration(seconds: 31));
    expect(tester.widget<MobyFace>(find.byType(MobyFace)).mood, MobyMood.idle);
  });
}
