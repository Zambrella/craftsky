import 'dart:convert';

import 'package:craftsky_app/feed/widgets/video_player_adapter.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/main.dart';
import 'package:craftsky_app/shared/observability/error_reporter.dart';
import 'package:craftsky_app/shared/observability/sentry_error_reporter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
// The public video_player library does not export the test platform seam.
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import '../../test_support/serialized_sentry_transport.dart';

void main() {
  for (final enter in [true, false]) {
    testWidgets(
      'fullscreen ${enter ? 'entry' : 'exit'} reports protected cause',
      (
        tester,
      ) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final previousPlatform = VideoPlayerPlatform.instance;
        VideoPlayerPlatform.instance = _VideoPlayerPlatform();
        addTearDown(() => VideoPlayerPlatform.instance = previousPlatform);
        final failingMode = enter
            ? SystemUiMode.immersiveSticky
            : SystemUiMode.edgeToEdge;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
                if (call.method != 'SystemChrome.setEnabledSystemUIMode' ||
                    call.arguments != failingMode.toString()) {
                  return null;
                }
                throw PlatformException(
                  code: 'fullscreen_failed',
                  message: 'PRIVATE_VIDEO_ERROR',
                  details: {
                    'uri': 'https://private.invalid/?token=PRIVATE_VIDEO_TOKEN',
                  },
                );
              });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        final local = <String>[];
        final previousLevel = Logger.root.level;
        Logger.root.level = Level.ALL;
        final logSubscription = configureRootLogForwarding(
          platformSink: local.add,
        );
        addTearDown(logSubscription.cancel);
        addTearDown(() => Logger.root.level = previousLevel);
        final reporter = _Reporter();
        final adapter = VideoPlayerAdapter(reporter: reporter);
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
            home: Scaffold(
              body: adapter.buildView(aspectRatio: 16 / 9),
            ),
          ),
        );
        await tester.tap(find.byTooltip('Enter full screen'));
        await tester.pumpAndSettle();
        if (!enter) {
          await tester.tap(find.byTooltip('Exit full screen'));
          await tester.pumpAndSettle();
        }
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.runAsync(adapter.dispose);
        debugDefaultTargetPlatformOverride = null;
        expect(reporter.errors, hasLength(1));
        expect(reporter.errors.single, isA<PlatformException>());
        expect(reporter.stacks.single, isNotNull);
        final context = reporter.contexts.single;
        expect(context.operation, 'video.fullscreen');
        expect(
          context.safeDiagnostics['failureStage'],
          enter ? 'fullscreen_enter' : 'fullscreen_exit',
        );

        final transport = SerializedTransport();
        await tester.runAsync(() async {
          await Sentry.init((options) {
            options
              ..dsn = 'https://public@example.invalid/1'
              ..transport = transport;
            configureDiagnosticOptions(options, enableLogs: false);
          });
          try {
            await const SentryErrorReporter().captureException(
              reporter.errors.single,
              stackTrace: reporter.stacks.single,
              context: context,
            );
          } finally {
            await Sentry.close();
          }
        });
        final events = transport.payloads
            .map(jsonDecode)
            .where((event) => (event as Map).containsKey('exception'))
            .toList();
        expect(events, hasLength(1));
        for (final output in [local.join(), jsonEncode(events)]) {
          expect(output, contains('video.fullscreen'));
          expect(output, contains('PlatformException'));
          expect(
            output,
            contains(enter ? 'fullscreen_enter' : 'fullscreen_exit'),
          );
          expect(output, isNot(contains('PRIVATE_VIDEO')));
          expect(output, isNot(contains('private.invalid')));
        }
      },
    );
  }
}

final class _VideoPlayerPlatform extends VideoPlayerPlatform {
  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Future<void> init() async {}

  @override
  Future<int> createWithOptions(VideoCreationOptions options) async => 1;

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => Stream.multi((controller) {
    controller.add(
      VideoEvent(
        eventType: VideoEventType.initialized,
        duration: const Duration(seconds: 5),
        size: const Size(640, 360),
      ),
    );
  });

  @override
  Widget buildViewWithOptions(VideoViewOptions options) =>
      const SizedBox.shrink();

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> pause(int playerId) async {}

  @override
  Future<void> dispose(int playerId) async {}
}

final class _Reporter implements ErrorReporter {
  final errors = <Object>[];
  final stacks = <StackTrace?>[];
  final contexts = <ReportContext>[];

  @override
  bool get enabled => true;

  @override
  Future<String?> captureException(
    Object error, {
    required ReportContext context,
    StackTrace? stackTrace,
  }) async {
    errors.add(error);
    stacks.add(stackTrace);
    contexts.add(context);
    return null;
  }
}
