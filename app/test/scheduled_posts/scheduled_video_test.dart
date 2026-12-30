import 'dart:async';
import 'dart:typed_data';

import 'package:craftsky_app/feed/providers/composer_video_controller.dart';
import 'package:craftsky_app/scheduled_posts/services/scheduled_video.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final stalled in ['part', 'cover']) {
    testWidgets(
      'cancels stalled $stalled and retries only unfinished uploads',
      (tester) async {
        final editor = ScheduledVideo();
        final source = LocalVideoSelection(
          displayName: 'clip.mp4',
          mimeType: 'video/mp4',
          byteLength: 6000012,
          duration: null,
          headerBytes: Uint8List(12),
          openRead: () => Stream.value(Uint8List(6000012)),
          thumbnail: Uint8List(42),
        );
        final completed = <String>[];
        CancelToken? token;
        var retry = false;
        Future<void> upload({
          required String id,
          required List<int> bytes,
          required String mimeType,
          CancelToken? cancelToken,
        }) {
          if (!retry && bytes.length == (stalled == 'part' ? 12 : 42)) {
            token = cancelToken;
            return Completer<void>().future;
          }
          completed.add(id);
          return Future<void>.value();
        }

        final failure = expectLater(
          editor.stage(source, upload),
          throwsA(isA<TimeoutException>()),
        );
        await tester.pump();
        expect(token, isNotNull);
        await tester.pump(const Duration(minutes: 1));
        await failure;
        expect(token!.isCancelled, isTrue);
        retry = true;
        final saved = await editor.stage(source, upload);
        expect(completed, hasLength(3));
        expect(saved['parts'], completed.take(2).toList());
        expect(saved['thumbMediaId'], completed.last);
      },
    );
  }

  test('retry keeps the same generated cover and private part IDs', () async {
    const channel = MethodChannel('social.craftsky/local_video');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var captures = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      captures++;
      return Uint8List.fromList([1, 2, 3]);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final source = LocalVideoSelection(
      displayName: 'video.mp4',
      mimeType: 'video/mp4',
      byteLength: 12,
      duration: const Duration(seconds: 12),
      headerBytes: Uint8List(12),
      localUri: Uri.file('/video.mp4'),
      openRead: () => Stream.value(Uint8List(12)),
    );
    final editor = ScheduledVideo();
    var calls = 0;
    Future<void> upload({
      required String id,
      required List<int> bytes,
      required String mimeType,
      CancelToken? cancelToken,
    }) async {
      calls++;
    }

    final payload = await editor.stage(source, upload);
    expect(payload['thumbMediaId'], isNotNull);
    expect(await editor.stage(source, upload), payload);
    expect(calls, 2);
    expect(captures, 1);
  });

  test(
    'editing alt text without a cover leaves private parts untouched',
    () async {
      final editor = ScheduledVideo();
      final restored = await editor.restore({
        'parts': ['part'],
        'mimeType': 'video/mp4',
        'sizeBytes': 12,
        'durationMs': 1000,
      }, (_) async => fail('unexpected download'));
      final updated = await editor.stage(
        restored.withAltText('Sleeves'),
        ({
          required id,
          required bytes,
          required mimeType,
          cancelToken,
        }) async => fail('unexpected upload'),
      );
      expect(updated['alt'], 'Sleeves');
      expect(updated['parts'], ['part']);
      expect(updated.containsKey('thumbMediaId'), isFalse);
    },
  );

  test('resumes a private upload and reuses its parts after editing', () async {
    final source = LocalVideoSelection(
      displayName: 'short.mov',
      mimeType: 'video/quicktime',
      byteLength: 6000012,
      duration: const Duration(seconds: 12),
      headerBytes: Uint8List(12),
      openRead: () =>
          Stream.fromIterable([Uint8List(4999999), Uint8List(1000013)]),
      thumbnail: Uint8List(42),
    );
    final editor = ScheduledVideo();
    final saved = <String, Uint8List>{};
    var fail = true;
    Future<void> upload({
      required String id,
      required List<int> bytes,
      required String mimeType,
      CancelToken? cancelToken,
    }) async {
      if (saved.isNotEmpty && fail) {
        fail = false;
        throw const FormatException('interrupted');
      }
      saved[id] = Uint8List.fromList(bytes);
    }

    await expectLater(editor.stage(source, upload), throwsFormatException);
    final payload = await editor.stage(source.withAltText('Sleeves'), upload);
    expect(saved.values.map((v) => v.length), [6000000, 12, 42]);
    expect(payload['alt'], 'Sleeves');
    expect(payload['durationMs'], 12000);
    final edit = ScheduledVideo();
    final restored = await edit.restore(payload, (id) async => saved[id]!);
    expect(await restored.openRead().map((v) => v.length).toList(), [
      6000000,
      12,
    ]);
    expect(await edit.stage(restored, upload), payload);
    expect(saved, hasLength(3));
  });
}
