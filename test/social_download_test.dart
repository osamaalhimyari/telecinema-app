import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:watch_aprty_app/core/localization/app_localizations.dart';
import 'package:watch_aprty_app/features/social_download/presentation/bloc/social_downloads_cubit.dart';
import 'package:watch_aprty_app/features/social_download/presentation/widgets/playlist_sheet.dart';
import 'package:watch_aprty_app/features/social_download/presentation/widgets/quality_sheet.dart';
import 'package:watch_aprty_app/features/social_download/presentation/widgets/storage_sheet.dart';
import 'package:watch_aprty_app/core/localization/translation_keys.dart';
import 'package:watch_aprty_app/features/social_download/data/downloads_store.dart';
import 'package:watch_aprty_app/features/social_download/data/social_dl_channel.dart';

/// Android's side, in memory: what was started, what is stored, the limit.
class FakeChannel extends SocialDlChannel {
  final started = <Map<String, dynamic>>[];
  final deleted = <String>[];
  List<Map<String, dynamic>> stored = [];
  List<Map<String, dynamic>> running = [];
  int used = 0;
  int limit = 0;
  final controller = StreamController<SocialDlEvent>.broadcast();

  @override
  bool get supported => true;

  @override
  Stream<SocialDlEvent> get events => controller.stream;

  @override
  Future<void> start(List<Map<String, dynamic>> jobs) async {
    if (limit > 0 && used >= limit) {
      throw PlatformException(code: 'limit', message: socialLimitError);
    }
    started.addAll(jobs);
  }

  @override
  Future<void> delete(String id) async => deleted.add(id);

  @override
  Future<List<Map<String, dynamic>>> list() async => stored;

  @override
  Future<List<Map<String, dynamic>>> active() async => running;

  @override
  Future<({int used, int limit})> storage() async => (used: used, limit: limit);

  @override
  Future<void> setLimit(int bytes) async => limit = bytes;
}

const _playlist = {
  'playlist': true,
  'title': 'My list',
  'extractor_key': 'YoutubeTab',
  'webpage_url': 'https://www.youtube.com/playlist?list=PL1',
  'entries': [
    {'url': 'https://www.youtube.com/watch?v=a', 'title': 'First', 'duration': 187, 'site': 'Youtube'},
    {'url': 'https://www.youtube.com/watch?v=b', 'title': 'Second', 'duration': 3765},
    {'url': 'https://www.youtube.com/watch?v=c', 'title': ''},
  ],
  'qualities': [
    {'kind': 'audio', 'mode': 'auto', 'format': '', 'bytes': 0},
    {'kind': 'video', 'mode': 'auto', 'format': '', 'bytes': 0, 'height': 0},
    {'kind': 'video', 'mode': 'auto', 'format': '', 'bytes': 0, 'height': 720},
  ],
};

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: const [AppLocalizations.delegate, DefaultMaterialLocalizations.delegate],
  home: Scaffold(body: child),
);

void main() {
  test('a playlist link holds its videos and the "for all" qualities', () {
    final info = SocialInfo.fromJson('https://x', _playlist);
    expect(info.isPlaylist, isTrue);
    expect(info.entries.map((e) => e.title).toList(), ['First', 'Second', 'https://www.youtube.com/watch?v=c']);
    expect(info.entries.map((e) => e.duration).toList(), ['3:07', '1:02:45', '']);
    expect(info.qualities.every((q) => q.auto), isTrue);
    expect(info.qualities.last.height, 720);
    // One video is not a playlist.
    expect(SocialInfo.fromJson('https://x', {'title': 'Clip', 'qualities': []}).isPlaylist, isFalse);
  });

  test('a playlist queues one job per picked video, same quality, unique ids, in order', () async {
    final channel = FakeChannel();
    final cubit = SocialDownloadsCubit(channel);
    final info = SocialInfo.fromJson('https://x', _playlist);
    final refused = await cubit.startAll(info, info.entries.sublist(0, 2), info.qualities.last);
    expect(refused, isNull);
    expect(channel.started.map((j) => j['url']).toList(), [
      'https://www.youtube.com/watch?v=a',
      'https://www.youtube.com/watch?v=b',
    ]);
    expect(channel.started.map((j) => j['id']).toSet().length, 2);
    expect(channel.started.map((j) => j['site']).toList(), ['Youtube', '']);
    expect(channel.started.every((j) => (j['quality'] as Map)['mode'] == 'auto' && (j['quality'] as Map)['height'] == 720), isTrue);
    expect(channel.started[0]['createdAt'] as int, greaterThan(channel.started[1]['createdAt'] as int));
    await cubit.close();
  });

  test('failed downloads come back from Android after a restart and download again as they were', () async {
    final channel = FakeChannel()
      ..stored = [
        {
          'id': 'f1',
          'url': 'https://youtu.be/x',
          'title': 'Cut off',
          'status': 'failed',
          'error': 'interrupted',
          'quality': {'kind': 'video', 'mode': 'plain', 'format': '18', 'height': 360},
        },
        {
          'id': 'g1',
          'url': 'https://youtu.be/y',
          'title': 'Deleted',
          'status': 'failed',
          'error': 'file-gone',
          'quality': {'kind': 'audio', 'mode': 'plain', 'format': '140', 'ext': 'm4a'},
        },
        {'id': 'd1', 'title': 'Fine', 'status': 'done', 'path': '/x/dl-d1.mp4', 'size': 9, 'quality': {'kind': 'video'}},
      ];
    // A new cubit = the app just opened: nothing in memory.
    final cubit = SocialDownloadsCubit(channel);
    await cubit.refresh();
    expect(cubit.state.items.map((i) => i.status).toList(), [SocialStatus.failed, SocialStatus.failed, SocialStatus.done]);
    expect(cubit.state.items[0].errorKey, TranslationKeys.socialDlFailed);
    expect(cubit.state.items[1].errorKey, TranslationKeys.socialDlFileGone);

    expect(await cubit.retry(cubit.state.items[0]), isNull);
    expect(channel.started.single['id'], 'f1');
    expect(channel.started.single['url'], 'https://youtu.be/x');
    expect((channel.started.single['quality'] as Map)['format'], '18');

    // Android reports it started: the row runs again, in its place.
    channel.controller.add(SocialDlEvent.fromMap({'id': 'f1', 'started': true, 'job': '{"id":"f1","title":"Cut off","waiting":true}'}));
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.items.map((i) => i.id).toList(), ['f1', 'g1', 'd1']);
    expect(cubit.state.items.first.status, SocialStatus.downloading);
    expect(cubit.state.items.first.waiting, isTrue);
    channel.controller.add(SocialDlEvent.fromMap({'id': 'f1', 'running': true}));
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.items.first.waiting, isFalse);

    // Deleting a failed row removes its record on Android too.
    await cubit.delete(cubit.state.items[1]);
    expect(channel.deleted, ['g1']);
    expect(cubit.state.items.map((i) => i.id).toList(), ['f1', 'd1']);
    await cubit.close();
  });

  test('the one-time fetch of the downloader shows its size and progress, then goes away', () async {
    final channel = FakeChannel();
    final cubit = SocialDownloadsCubit(channel);
    channel.controller.add(SocialDlEvent.fromMap({'id': '', 'prepare': true, 'done': 3513182.0, 'total': 14052725.0}));
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.prepare, (percent: 25, megabytes: 14));
    // A download event in between keeps it.
    channel.controller.add(SocialDlEvent.fromMap({'id': 'a', 'started': true, 'job': '{"id":"a","title":"T"}'}));
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.prepare?.percent, 25);
    expect(cubit.state.items.single.id, 'a');
    channel.controller.add(SocialDlEvent.fromMap({'id': '', 'prepare': false}));
    await Future<void>.delayed(Duration.zero);
    expect(cubit.state.prepare, isNull);
    expect(cubit.state.items.single.id, 'a');
    await cubit.close();
  });

  test('at the storage limit nothing starts and nothing is deleted', () async {
    final channel = FakeChannel()
      ..used = 2000
      ..limit = 1000;
    final cubit = SocialDownloadsCubit(channel);
    final info = SocialInfo.fromJson('https://x', {
      'title': 'Clip',
      'qualities': [
        {'kind': 'video', 'mode': 'plain', 'format': '18', 'height': 360, 'bytes': 10},
      ],
    });
    expect(await cubit.start(info, info.qualities.first), TranslationKeys.socialDlLimit);
    expect(channel.started, isEmpty);
    expect(channel.deleted, isEmpty);
    expect(cubit.state.items, isEmpty);
    expect(socialErrorKey(socialLimitError), TranslationKeys.socialDlLimit);
    await cubit.close();
  });

  testWidgets('playlist window: tick videos, then one quality for all', (tester) async {
    final info = SocialInfo.fromJson('https://x', _playlist);
    ({List<SocialEntry> entries, SocialQuality quality})? result;
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showPlaylistSheet(context, info),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('My list'), findsOneWidget);
    expect(find.textContaining('Videos: 3'), findsOneWidget);
    expect(find.text('3:07'), findsOneWidget);
    expect(find.text('Download (3)'), findsOneWidget);

    await tester.tap(find.text('Second'));
    await tester.pumpAndSettle();
    expect(find.text('Download (2)'), findsOneWidget);
    // Select all: off → nothing to download; on → all again.
    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    expect(find.text('Download (3)'), findsOneWidget);
    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull);
    await tester.tap(find.text('First'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Download (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Up to 720p'), findsOneWidget);
    expect(find.text('Best'), findsNWidgets(2)); // best audio, best video
    await tester.tap(find.text('Up to 720p'));
    await tester.pumpAndSettle();
    expect(result?.entries.map((e) => e.title).toList(), ['First']);
    expect(result?.quality.height, 720);
  });

  testWidgets('storage window shows the space used and sets the limit', (tester) async {
    final channel = FakeChannel()..used = 3 * 1024 * 1024 * 1024 ~/ 2;
    await tester.pumpWidget(_app(StorageSettings(channel: channel)));
    await tester.pumpAndSettle();
    expect(find.text('1.5 GB'), findsOneWidget);
    for (final label in ['1 GB', '2 GB', '5 GB', '10 GB', 'No limit']) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(find.text('5 GB'));
    await tester.pumpAndSettle();
    expect(channel.limit, 5 * 1024 * 1024 * 1024);
    expect(find.descendant(of: find.widgetWithText(ListTile, '5 GB'), matching: find.byIcon(Icons.check_rounded)), findsOneWidget);
    await tester.tap(find.text('No limit'));
    await tester.pumpAndSettle();
    expect(channel.limit, 0);
  });

  testWidgets('a finished "for all" download shows what the video got', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(_app(Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })));
    await tester.pump();
    expect(qualityLabel(ctx, const SocialQuality({'kind': 'video', 'mode': 'auto', 'height': 720})), 'Up to 720p');
    expect(qualityLabel(ctx, const SocialQuality({'kind': 'video', 'mode': 'auto', 'height': 480, 'exact': true})), '480p');
    expect(qualityLabel(ctx, const SocialQuality({'kind': 'audio', 'mode': 'auto'})), 'Best');
    expect(qualityLabel(ctx, const SocialQuality({'kind': 'audio', 'mode': 'auto', 'exact': true, 'ext': 'webm'})), 'WEBM');
    expect(qualityLabel(ctx, const SocialQuality({'kind': 'audio', 'mode': 'auto', 'mp3': true})), 'MP3');
  });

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
