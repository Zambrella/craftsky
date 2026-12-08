import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/providers/composer_video_controller.dart';
import 'package:craftsky_app/feed/widgets/caption_uri_resource.dart';
import 'package:craftsky_app/feed/widgets/native_video_controller.dart';
import 'package:craftsky_app/feed/widgets/native_video_player.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/shared/image/image_cache_providers.dart';
import 'package:craftsky_app/shared/observability/diagnostic_emitter.dart';
import 'package:craftsky_app/shared/observability/sentry_error_reporter.dart';
import 'package:flutter/services.dart' show SystemChannels;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:video_player/video_player.dart';
// The public video_player library does not export the test platform seam.
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../../fakes/image_cache_fakes.dart';
import '../../test_support/recording_error_reporter.dart';
import '../../test_support/serialized_sentry_transport.dart';

void main() {
  testWidgets('rebuilding a video view keeps the same texture controller', (
    tester,
  ) async {
    await tester.pumpWidget(const SizedBox());
    final context = tester.element(find.byType(SizedBox));
    final adapter = MediaKitNativeVideoAdapter(player: _UninitializedPlayer());

    Video buildView() {
      final view = adapter.buildView(aspectRatio: 16 / 9) as Builder;
      return view.builder(context) as Video;
    }

    expect(buildView().controller, same(buildView().controller));
  });

  testWidgets(
    'local inspection opens the selected file with sound and disposes playback',
    (tester) async {
      final visibilityController = VisibilityDetectorController.instance;
      final previousInterval = visibilityController.updateInterval;
      visibilityController.updateInterval = Duration.zero;
      addTearDown(() => visibilityController.updateInterval = previousInterval);
      final adapter = _FakeViewAdapter();
      final source = Uri.file('/tmp/local-preview.mov');
      final selection = LocalVideoSelection(
        displayName: 'local.mov',
        mimeType: 'video/quicktime',
        byteLength: 12,
        duration: null,
        headerBytes: Uint8List(0),
        openRead: () => const Stream.empty(),
        localUri: source,
      );
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: NativeVideoPlayer.local(
                localSelection: selection,
                localSource: source,
                createAdapter: () => adapter,
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('native-video-thumbnail-play')));
      await tester.pump();
      expect(adapter.openedUri, source);
      expect(adapter.playOnOpen, isTrue);
      expect(adapter.mutedBeforeOpen, isFalse);
      adapter.ready.add(true);
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(adapter.disposed, isTrue);
    },
  );

  testWidgets(
    'published Android video starts at zero after its view replaces the poster'
    ' and supports caption selection',
    (tester) async {
      final originalPlatform = VideoPlayerPlatform.instance;
      final platform = _FakeVideoPlayerPlatform();
      VideoPlayerPlatform.instance = platform;
      addTearDown(() => VideoPlayerPlatform.instance = originalPlatform);
      addTearDown(platform.events.close);
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (_) async => null,
      );
      final visibility = VisibilityDetectorController.instance;
      final previousInterval = visibility.updateInterval;
      visibility.updateInterval = Duration.zero;
      addTearDown(() => visibility.updateInterval = previousInterval);
      final directory = Directory.systemTemp.createTempSync('video-captions-');
      addTearDown(() => directory.deleteSync(recursive: true));
      var nextFile = 0;
      const source = 'https://video.example/short/playlist.m3u8';
      final poster = find.byKey(const Key('native-video-thumbnail'));
      final videoOutput = find.byKey(const Key('fake-video-output'));
      final captionMenu = find.byKey(const Key('native-video-caption-menu'));

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: NativeVideoPlayer(
              video: PostVideo(
                cid: 'bafyvideo',
                mime: 'video/mp4',
                size: 10,
                playlist: source,
                captions: const [
                  PostVideoCaption(lang: 'en', name: 'English', uri: 'en'),
                  PostVideoCaption(lang: 'es', name: 'Español', uri: 'es'),
                ],
              ),
              loadCaption: (route) async =>
                  'WEBVTT\n\n00:00.000 --> 00:01.000\n'
                  '${route == 'en' ? 'First caption' : 'Segundo subtítulo'}\n',
              createCaptionResource: (data) async {
                final file = File('${directory.path}/track-${nextFile++}.vtt')
                  ..writeAsStringSync(data);
                return _FakeCaptionResource(file.uri);
              },
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('native-video-thumbnail-play')));
      await tester.pump();
      expect(platform.source?.uri, source);
      expect(platform.source?.sourceType, DataSourceType.network);
      expect(platform.playPositions, isEmpty);
      expect(poster, findsOneWidget);
      expect(videoOutput, findsNothing);

      platform.onPlay = () {
        expect(poster, findsNothing);
        expect(videoOutput, findsOneWidget);
      };
      platform.events.add(
        VideoEvent(
          eventType: VideoEventType.initialized,
          duration: const Duration(seconds: 5),
          size: const Size(640, 360),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(platform.playPositions, [Duration.zero]);

      final controller = tester
          .widget<VideoPlayer>(find.byType(VideoPlayer))
          .controller;
      final select = tester
          .widget<PopupMenuButton<int>>(captionMenu)
          .onSelected!;

      Future<void> selectCaption(int index, String expected) async {
        await tester.runAsync(() async {
          final updated = Completer<void>();
          void onChange() {
            if (controller.value.caption.text == expected &&
                !updated.isCompleted) {
              updated.complete();
            }
          }

          controller.addListener(onChange);
          try {
            select(index);
            await updated.future.timeout(const Duration(seconds: 2));
          } finally {
            controller.removeListener(onChange);
          }
        });
        await tester.pump();
      }

      await selectCaption(0, 'First caption');
      expect(find.text('First caption'), findsOneWidget);
      await selectCaption(1, 'Segundo subtítulo');
      expect(find.text('First caption'), findsNothing);
      expect(find.text('Segundo subtítulo'), findsOneWidget);

      await tester.tap(find.byTooltip('Enter full screen'));
      await tester.pumpAndSettle();
      expect(find.text('Segundo subtítulo'), findsOneWidget);
      expect(controller.value.isPlaying, isTrue);
      await tester.tap(find.byTooltip('Exit full screen'));
      await tester.pumpAndSettle();

      await selectCaption(-1, '');
      expect(find.text('Segundo subtítulo'), findsNothing);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(controller.value.isPlaying, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(platform.playPositions, [Duration.zero]);

      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets(
    'IT-015 player uses adapter lifecycle, captions, and soft errors',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final visibilityController = VisibilityDetectorController.instance;
      final previousInterval = visibilityController.updateInterval;
      visibilityController.updateInterval = Duration.zero;
      addTearDown(() => visibilityController.updateInterval = previousInterval);
      final adapter = _FakeViewAdapter();
      final resources = <_FakeCaptionResource>[];
      var adapterCreateCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: NativeVideoPlayer(
                video: PostVideo(
                  cid: 'bafyvideo',
                  mime: 'video/mp4',
                  size: 10,
                  playlist: 'https://video.example/playlist.m3u8',
                  aspectRatio: const PostImageAspectRatio(
                    width: 720,
                    height: 1280,
                  ),
                  captions: const [
                    PostVideoCaption(
                      lang: 'en',
                      name: 'English',
                      uri:
                          '/v1/posts/did:plc:alice/post/video-captions/bafycap',
                    ),
                    PostVideoCaption(
                      lang: 'es',
                      name: 'Español',
                      uri: '/v1/posts/did:plc:alice/post/video-captions/bafycap2',
                    ),
                  ],
                ),
                createAdapter: () {
                  adapterCreateCount++;
                  return adapter;
                },
                loadCaption: (_) async =>
                    'WEBVTT\n\n00:00.000 --> 00:01.000\nHello',
                createCaptionResource: (data) async {
                  final resource = _FakeCaptionResource(
                    Uri.parse('blob:https://app.example/${resources.length}'),
                  );
                  resources.add(resource);
                  return resource;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const ValueKey('fake-video-view')), findsNothing);
      expect(
        find.byKey(const Key('native-video-thumbnail-play')),
        findsOneWidget,
      );
      expect(adapterCreateCount, 0);
      expect(adapter.playOnOpen, isNull);
      expect(resources, isEmpty);

      await tester.tap(find.byKey(const Key('native-video-thumbnail-play')));
      await tester.pump();

      expect(find.byKey(const ValueKey('fake-video-view')), findsOneWidget);
      expect(adapterCreateCount, 1);
      expect(adapter.playOnOpen, isTrue);
      expect(adapter.mutedBeforeOpen, isFalse);
      expect(adapter.viewAspectRatio, 9 / 16);
      expect(
        find.byKey(const Key('native-video-caption-menu')),
        findsOneWidget,
      );
      tester
          .widget<PopupMenuButton<int>>(
            find.byKey(const Key('native-video-caption-menu')),
          )
          .onSelected!(1);
      await tester.pump();
      expect(adapter.selectedCaption?.language, 'es');
      expect(adapter.selectedCaption?.uri.scheme, 'blob');

      adapter.errors.add(StateError('HLS failed'));
      await tester.pump();
      expect(find.byKey(const ValueKey('fake-video-view')), findsOneWidget);
      adapter.ready.add(true);
      await tester.pump(const Duration(seconds: 2));
      expect(
        find.text('Video is unavailable. Try again later.'),
        findsNothing,
      );

      adapter.errors.add(StateError('HLS failed after startup'));
      await tester.pump();
      expect(
        find.text('Video is unavailable. Try again later.'),
        findsOneWidget,
      );

      final pausesBeforeBackground = adapter.pauseCount;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(adapter.pauseCount, pausesBeforeBackground + 1);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpWidget(const SizedBox());
      expect(adapter.disposed, isTrue);
      expect(resources.every((resource) => resource.disposed), isTrue);
      await adapter.close();
    },
  );

  testWidgets(
    'IT-010 unavailable caption retains cause without stopping playback',
    (tester) async {
      final visibility = VisibilityDetectorController.instance;
      final previousInterval = visibility.updateInterval;
      visibility.updateInterval = Duration.zero;
      addTearDown(() => visibility.updateInterval = previousInterval);
      final records = <LogRecord>[];
      final logs = Logger.root.onRecord.listen(records.add);
      addTearDown(logs.cancel);
      final adapter = _FakeViewAdapter();
      final failure = StateError('private caption payload canary');
      final reporter = RecordingErrorReporter();
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: NativeVideoPlayer(
              video: PostVideo(
                cid: 'bafyvideo',
                mime: 'video/mp4',
                size: 10,
                playlist: 'https://video.example/playlist.m3u8',
                captions: const [
                  PostVideoCaption(
                    lang: 'en',
                    name: 'private label',
                    uri: '/v1/posts/did:plc:alice/post/video-captions/bafycap',
                  ),
                ],
              ),
              createAdapter: () => adapter,
              loadCaption: (_) async => throw failure,
              reporter: reporter,
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('native-video-thumbnail-play')));
      await tester.pump();
      expect(find.byKey(const ValueKey('fake-video-view')), findsOneWidget);
      expect(find.text('Video is unavailable. Try again later.'), findsNothing);
      final diagnostic = selectDiagnosticRecord(
        records.singleWhere((record) => record.error == failure),
      );
      expect(reporter.errors, [failure]);
      expect(diagnostic['failureStage'], 'caption_fetch');
      expect(diagnostic['cause'].toString(), contains('StateError'));
      expect(diagnostic['stack'], isNotEmpty);
      expect(diagnostic.toString(), isNot(contains('private caption')));
      expect(diagnostic.toString(), isNot(contains('private label')));
      await tester.pumpWidget(const SizedBox());
      await adapter.close();
    },
  );

  testWidgets('IT-010 playback open failure retains original cause and stack', (
    tester,
  ) async {
    final visibility = VisibilityDetectorController.instance;
    final previousInterval = visibility.updateInterval;
    visibility.updateInterval = Duration.zero;
    addTearDown(() => visibility.updateInterval = previousInterval);
    final records = <LogRecord>[];
    final logs = Logger.root.onRecord.listen(records.add);
    addTearDown(logs.cancel);
    final adapter = _FakeViewAdapter();
    final failure = StateError('private playback payload canary');
    adapter.openFailure = failure;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: NativeVideoPlayer(
            video: PostVideo(
              cid: 'bafyvideo',
              mime: 'video/mp4',
              size: 10,
              playlist: 'https://video.example/playlist.m3u8',
            ),
            createAdapter: () => adapter,
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('native-video-thumbnail-play')));
    await tester.pump();
    expect(find.text('Video is unavailable. Try again later.'), findsOneWidget);

    final diagnostic = selectDiagnosticRecord(
      records.singleWhere((record) => record.error == failure),
    );
    expect(diagnostic['failureStage'], 'playback_open');
    expect(diagnostic['cause'].toString(), contains('StateError'));
    expect(diagnostic['stack'], isNotEmpty);
    expect(diagnostic.toString(), isNot(contains('private playback')));
    expect(diagnostic.toString(), isNot(contains('private label')));
    await tester.pumpWidget(const SizedBox());
    await adapter.close();
  });

  testWidgets(
    'IT-010 playback error stream retains cause without invented stack',
    (tester) async {
      final visibility = VisibilityDetectorController.instance;
      final previousInterval = visibility.updateInterval;
      visibility.updateInterval = Duration.zero;
      addTearDown(() => visibility.updateInterval = previousInterval);
      final records = <LogRecord>[];
      final logs = Logger.root.onRecord.listen(records.add);
      addTearDown(logs.cancel);
      final adapter = _FakeViewAdapter();
      final reporter = RecordingErrorReporter();
      const failure = 'private playback payload canary';

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: NativeVideoPlayer(
              video: PostVideo(
                cid: 'bafyvideo',
                mime: 'video/mp4',
                size: 10,
                playlist: 'https://video.example/private-playlist-canary.m3u8',
              ),
              reporter: reporter,
              createAdapter: () => adapter,
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('native-video-thumbnail-play')));
      await tester.pump();
      adapter.ready.add(true);
      await tester.pump();
      adapter.isFullscreen = true;
      adapter.errors.add(failure);
      await tester.pump();
      expect(
        find.text('Video is unavailable. Try again later.'),
        findsOneWidget,
      );

      final diagnostic = selectDiagnosticRecord(
        records.singleWhere((record) => record.error == failure),
      );
      expect(diagnostic['failureStage'], 'playback_stream');
      expect(diagnostic['playbackSource'], 'published');
      expect(diagnostic['playbackFullscreen'], isTrue);
      expect(diagnostic['cause'].toString(), contains('String'));
      expect(diagnostic.containsKey('stack'), isFalse);
      expect(diagnostic.toString(), isNot(contains('private playback')));
      expect(diagnostic.toString(), isNot(contains('private-playlist-canary')));

      final transport = SerializedTransport();
      await tester.runAsync(() async {
        await Sentry.init((options) {
          options
            ..dsn = 'https://public@example.invalid/1'
            ..transport = transport;
          configureDiagnosticOptions(options);
        });
        try {
          await const SentryErrorReporter().captureException(
            reporter.errors.single,
            context: reporter.contexts.single,
          );
        } finally {
          await Sentry.close();
        }
      });
      final payload = transport.payloads.join();
      expect(payload, contains('"playbackSource":"published"'));
      expect(payload, contains('"playbackFullscreen":true'));
      expect(payload, contains('playback_stream'));
      expect(payload, isNot(contains('private playback')));
      expect(payload, isNot(contains('private-playlist-canary')));

      await tester.pumpWidget(const SizedBox());
      await adapter.close();
    },
  );

  test('AT-008 production view uses shared themed controls', () {
    expect(nativeVideoControls, isNot(same(AdaptiveVideoControls)));
  });

  testWidgets('missing thumbnail keeps the neutral playable surface', (
    tester,
  ) async {
    final cache = FakeBaseCacheManager()..nextStream = (_) => erroringStream();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          feedImageCacheManagerProvider.overrideWithValue(cache),
        ],
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: NativeVideoPlayer(
              video: PostVideo(
                cid: 'bafyvideo',
                mime: 'video/mp4',
                size: 10,
                playlist: 'https://video.example/playlist.m3u8',
                thumbnail: 'https://video.example/missing.jpg',
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(
      find.byKey(const Key('native-video-thumbnail-fallback')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('native-video-thumbnail-play')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}

final class _FakeVideoPlayerPlatform extends VideoPlayerPlatform {
  final events = StreamController<VideoEvent>.broadcast();
  final playPositions = <Duration>[];
  DataSource? source;
  Duration position = Duration.zero;
  VoidCallback? onPlay;

  @override
  Future<void> init() async {}

  @override
  Future<int> createWithOptions(VideoCreationOptions options) async {
    source = options.dataSource;
    return 1;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => events.stream;

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const SizedBox(key: Key('fake-video-output'));

  @override
  Future<void> play(int playerId) async {
    playPositions.add(position);
    onPlay?.call();
  }

  @override
  Future<Duration> getPosition(int playerId) async => position;

  @override
  Future<void> seekTo(int playerId, Duration position) async {
    this.position = position;
  }

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<void> pause(int playerId) async {}

  @override
  Future<void> dispose(int playerId) async {}
}

final class _FakeViewAdapter
    implements NativeVideoViewAdapter, NativeVideoFullscreenAdapter {
  final errors = StreamController<Object>.broadcast(sync: true);
  final ready = StreamController<bool>.broadcast(sync: true);
  Object? openFailure;
  Uri? openedUri;
  bool? playOnOpen;
  NativeVideoCaptionTrack? selectedCaption;
  int pauseCount = 0;
  bool disposed = false;
  @override
  bool isFullscreen = false;
  bool mutedBeforeOpen = false;
  double? viewAspectRatio;
  bool _muted = true;

  @override
  Stream<Object> get playbackErrors => errors.stream;

  @override
  Stream<bool> get playbackReadyChanges => ready.stream;

  @override
  Stream<bool> get playingChanges => const Stream.empty();

  @override
  Widget buildView({required double aspectRatio}) {
    viewAspectRatio = aspectRatio;
    return const SizedBox(key: ValueKey('fake-video-view'));
  }

  @override
  Future<void> open(Uri playlist, {required bool play}) async {
    if (openFailure case final Exception cause) throw cause;
    if (openFailure case final Error cause) throw cause;
    openedUri = playlist;
    playOnOpen = play;
    mutedBeforeOpen = _muted;
  }

  @override
  Future<void> pause() async => pauseCount++;

  @override
  Future<void> setMuted({required bool muted}) async => _muted = muted;

  @override
  Future<void> selectCaption(NativeVideoCaptionTrack? track) async =>
      selectedCaption = track;

  @override
  Future<void> dispose() async => disposed = true;

  Future<void> close() async {
    await errors.close();
    await ready.close();
  }
}

final class _FakeCaptionResource implements CaptionUriResource {
  new(this.uri);

  @override
  final Uri uri;

  bool disposed = false;

  @override
  Future<void> dispose() async => disposed = true;
}

final class _UninitializedPlayer extends Fake implements Player {
  @override
  PlatformPlayer? get platform => null;

  // The test only needs controller identity, so skip texture setup.
  @override
  Future<int> get handle => Completer<int>().future;
}
