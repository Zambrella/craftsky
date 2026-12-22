import 'dart:async';
import 'dart:io';

import 'package:craftsky_app/feed/widgets/native_video_controller.dart';
import 'package:craftsky_app/feed/widgets/video_player_adapter.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/shared/observability/error_reporter.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
// The public video_player library does not export the platform test seam.
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

const _duration = Duration(seconds: 5);

void main() {
  for (final (spacing, timing) in [
    ('tabs and cue settings', '00:00.000\t-->\t00:01.000\talign:start'),
    ('multiple spaces', '00:00.000  -->   00:01.000'),
    ('mixed spaces and tabs', '00:00.000 \t-->\t 00:01.000 \t align:end'),
  ]) {
    testWidgets(
      'renders a WebVTT cue when timing uses $spacing',
      (tester) => _withPlayer(tester, (adapter, _) async {
        await _selectCaptions(tester, adapter, 'WEBVTT\n\n$timing\nWelcome\n');

        expect(find.text('Welcome'), findsOneWidget);
      }),
    );
  }

  testWidgets(
    'shows only the cue active at the final frame',
    (tester) => _withPlayer(tester, (adapter, platform) async {
      await tester.tap(find.byTooltip('Play video').first);
      await tester.pump();
      await _selectCaptions(tester, adapter, '''
WEBVTT

00:04.000 --> 00:04.950
Earlier caption

00:04.975 --> 00:05.100
Final caption
''');

      // Playback ends before the next position poll can update the caption.
      platform.position = const Duration(milliseconds: 4900);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Earlier caption'), findsOneWidget);
      expect(find.text('Final caption'), findsNothing);

      platform.position = _duration;
      await tester.runAsync(() async {
        platform.events.add(VideoEvent(eventType: VideoEventType.completed));
        await Future<void>.delayed(Duration.zero);
      });
      await tester.pump();

      expect(find.byTooltip('Replay video'), findsWidgets);
      expect(find.text('Earlier caption'), findsNothing);
      expect(find.text('Final caption'), findsOneWidget);
    }),
  );
}

Future<void> _withPlayer(
  WidgetTester tester,
  Future<void> Function(VideoPlayerAdapter, _VideoPlatform) verify,
) async {
  final original = VideoPlayerPlatform.instance;
  final platform = _VideoPlatform();
  VideoPlayerPlatform.instance = platform;
  addTearDown(() => VideoPlayerPlatform.instance = original);
  final adapter = VideoPlayerAdapter(reporter: const NoopErrorReporter());

  try {
    await tester.runAsync(
      () => adapter.open(
        Uri.parse('https://video.example/playlist.m3u8'),
        play: false,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: adapter.buildView(aspectRatio: 16 / 9)),
      ),
    );
    await verify(adapter, platform);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.runAsync(() async {
      await adapter.dispose();
      await platform.events.close();
    });
  }
}

Future<void> _selectCaptions(
  WidgetTester tester,
  VideoPlayerAdapter adapter,
  String data,
) async {
  final directory = Directory.systemTemp.createTempSync('video-captions-');
  addTearDown(() => directory.deleteSync(recursive: true));
  final file = File('${directory.path}/captions.vtt')..writeAsStringSync(data);

  await tester.runAsync(
    () => adapter.selectCaption(
      NativeVideoCaptionTrack(language: 'en', label: 'English', uri: file.uri),
    ),
  );
  await tester.pump();
}

final class _VideoPlatform extends VideoPlayerPlatform {
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  late final StreamController<VideoEvent> events = StreamController.broadcast(
    onListen: () => events.add(
      VideoEvent(
        eventType: VideoEventType.initialized,
        duration: _duration,
        size: const Size(640, 360),
      ),
    ),
  );
  Duration position = Duration.zero;

  @override
  Future<void> init() async {}

  @override
  Future<int> createWithOptions(VideoCreationOptions options) async => 1;

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => events.stream;

  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<void> play(int playerId) async {}

  @override
  Future<void> pause(int playerId) async {}

  @override
  Future<void> seekTo(int playerId, Duration position) async {
    this.position = position;
  }

  @override
  Future<Duration> getPosition(int playerId) async => position;

  @override
  Future<void> dispose(int playerId) async {}
}
