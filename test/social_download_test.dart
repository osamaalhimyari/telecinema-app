import 'package:flutter_test/flutter_test.dart';
import 'package:watch_aprty_app/core/localization/translation_keys.dart';
import 'package:watch_aprty_app/features/social_download/data/downloads_store.dart';
import 'package:watch_aprty_app/features/social_download/data/social_dl_channel.dart';

void main() {
  test('qualities from Android keep their order: audio first, then video', () {
    final info = SocialInfo.fromJson('https://x', {
      'title': 'Clip',
      'extractor_key': 'Youtube',
      'qualities': [
        {'kind': 'audio', 'mode': 'mp3', 'format': 'ba/b', 'mp3': true, 'bytes': 100},
        {'kind': 'audio', 'mode': 'plain', 'format': '140', 'ext': 'm4a', 'abr': 129, 'bytes': 0},
        {'kind': 'video', 'mode': 'plain', 'format': '137+140', 'height': 1080, 'bytes': 5000},
      ],
    });
    expect(info.qualities.map((q) => q.kind).toList(), [SocialKind.audio, SocialKind.audio, SocialKind.video]);
    expect(info.qualities.first.mp3, isTrue);
    expect(info.qualities[1].abr, 129);
    expect(info.qualities[1].bytes, isNull); // 0 = unknown
    expect(info.qualities.last.height, 1080);
    expect(info.url, 'https://x');
  });

  test('a finished download takes its kind from the file, not the row picked', () {
    final item = SocialItem.done({
      'id': 'a1',
      'title': 'Song',
      'kind': 'audio',
      'path': '/x/dl-a1.m4a',
      'size': 42,
      'quality': {'kind': 'video', 'height': 0},
    });
    expect(item.kind, SocialKind.audio);
    expect(item.status, SocialStatus.done);
    expect(item.size, 42);
  });

  test('a download event carries its job / item as JSON text', () {
    final e = SocialDlEvent.fromMap({'id': 'a1', 'started': true, 'job': '{"id":"a1","title":"T"}'});
    expect(e.started, isTrue);
    expect(e.job?['title'], 'T');
  });

  test('linkIn finds the link inside shared text', () {
    expect(linkIn('Look at this! https://youtu.be/abc?si=x.'), 'https://youtu.be/abc?si=x');
    expect(linkIn('no link here'), isNull);
  });

  test('yt-dlp errors map to friendly messages', () {
    expect(socialErrorKey('ERROR: Unsupported URL: https://x'), TranslationKeys.socialDlUnsupported);
    expect(
      socialErrorKey('ERROR: [Instagram] abc: Requested content is not available, rate-limit reached or login required'),
      TranslationKeys.socialDlPrivate,
    );
    expect(socialErrorKey('ERROR: Video unavailable'), TranslationKeys.socialDlUnavailable);
    expect(socialErrorKey('[Errno 7] No address associated with hostname'), TranslationKeys.socialDlNetwork);
    expect(socialErrorKey('something odd'), TranslationKeys.socialDlFailed);
  });
}
