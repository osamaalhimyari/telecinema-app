// Default places of the two floating fullscreen buttons (emoji + controls).

import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:watch_aprty_app/features/watch/presentation/pages/fullscreen_player_page.dart';

const _s = fullscreenToggleSize;
const _m = fullscreenToggleMargin;

Rect _button(Size area, {required bool rtl, required int slot}) =>
    fullscreenToggleDefault(area, rtl: rtl, slot: slot) & const Size(_s, _s);

void main() {
  const area = Size(800, 360);

  for (final rtl in [false, true]) {
    final side = rtl ? 'Arabic' : 'English';

    test('$side: emoji in the top corner at the edge, controls beside it', () {
      final emoji = _button(area, rtl: rtl, slot: 0);
      final controls = _button(area, rtl: rtl, slot: 1);

      expect(emoji.top, _m);
      expect(controls.top, emoji.top);
      if (rtl) {
        expect(emoji.right, area.width - _m);
        expect(controls.right, emoji.left - _m);
      } else {
        expect(emoji.left, _m);
        expect(controls.left, emoji.right + _m);
      }
      expect(emoji.overlaps(controls), isFalse);
      expect((Offset.zero & area).contains(emoji.topLeft), isTrue);
      expect((Offset.zero & area).contains(controls.bottomRight), isTrue);
    });

    test('$side: the open emoji column and controls row do not meet', () {
      final emoji = _button(area, rtl: rtl, slot: 0);
      final controls = _button(area, rtl: rtl, slot: 1);

      // The column hangs under the emoji button, as tall as the screen allows.
      // It may be a little wider than the button, so take the whole corner
      // strip up to the far side of the controls button.
      final column = rtl
          ? Rect.fromLTRB(controls.left, emoji.bottom, area.width, area.height)
          : Rect.fromLTRB(0, emoji.bottom, controls.right, area.height);
      // The row runs from the controls button away from the corner.
      final row = rtl
          ? Rect.fromLTRB(0, controls.top, controls.right, controls.bottom)
          : Rect.fromLTRB(controls.left, controls.top, area.width, controls.bottom);

      expect(row.overlaps(column), isFalse);
      expect(row.overlaps(emoji), isFalse);
      expect(column.overlaps(controls), isFalse);
    });
  }

  test('English and Arabic are mirror images', () {
    for (final slot in [0, 1]) {
      final ltr = _button(area, rtl: false, slot: slot);
      final rtl = _button(area, rtl: true, slot: slot);
      expect(rtl.left, area.width - ltr.right);
      expect(rtl.top, ltr.top);
    }
  });

  test('a very narrow area keeps both buttons inside', () {
    const narrow = Size(70, 200);
    for (final rtl in [false, true]) {
      for (final slot in [0, 1]) {
        final b = _button(narrow, rtl: rtl, slot: slot);
        expect(b.left, greaterThanOrEqualTo(_m));
        expect(b.right, lessThanOrEqualTo(narrow.width - _m));
      }
    }
  });
}
