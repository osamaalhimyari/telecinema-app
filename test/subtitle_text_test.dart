import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:watch_aprty_app/features/subtitles/data/subtitle_text.dart';

void main() {
  test('keeps UTF-8 text and drops the BOM', () {
    expect(decodeSubtitleBytes(utf8.encode('مرحبا hi')), 'مرحبا hi');
    expect(decodeSubtitleBytes([0xEF, 0xBB, 0xBF, ...utf8.encode('1')]), '1');
  });

  test('falls back to Windows-1256 for Arabic files', () {
    expect(decodeSubtitleBytes([0xE3, 0xD1, 0xCD, 0xC8, 0xC7, 0x20, 0x31]), 'مرحبا 1');
  });
}
