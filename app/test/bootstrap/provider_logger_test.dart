import 'dart:async';
import 'dart:convert';

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/account_operation_canceled.dart';
import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/bootstrap.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/errors/app_error_mapper.dart';
import 'package:craftsky_app/shared/observability/diagnostic_details.dart';
import 'package:craftsky_app/shared/observability/diagnostic_emitter.dart';
import 'package:craftsky_app/shared/observability/error_reporter.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderDisposedException;
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';

void main() {
  group('ProviderLogger', () {
    for (final (error, level) in <(Object, Level)>[
      (AccountOperationCanceled(), Level.FINE),
      (const ApiCanceled(), Level.FINE),
      (AppErrorMapper.map(AccountOperationCanceled()), Level.FINE),
      (AppErrorMapper.map(const ApiCanceled()), Level.FINE),
      (
        DioException(
          requestOptions: RequestOptions(path: '/private-path-canary'),
          type: DioExceptionType.cancel,
        ),
        Level.FINE,
      ),
      (
        DioException(
          requestOptions: RequestOptions(path: '/private-path-canary'),
          error: const ApiCanceled(),
        ),
        Level.FINE,
      ),
      (const ApiBadRequest('not_found'), Level.FINE),
      (
        const ApiBadRequest(
          'post_not_found',
          details: ApiFailureDetails(statusCode: 404),
        ),
        Level.WARNING,
      ),
      (const ApiNetworkError('private-offline-canary'), Level.WARNING),
    ]) {
      test('logs ${error.runtimeType} at ${level.name}', () async {
        final reporter = _RecordingReporter();
        final records = <LogRecord>[];
        final previousLevel = Logger.root.level;
        Logger.root.level = Level.ALL;
        final logs = Logger.root.onRecord.listen(records.add);
        addTearDown(() async {
          await logs.cancel();
          Logger.root.level = previousLevel;
        });
        final provider = FutureProvider<int>(
          name: 'accountLoad',
          // Exercise provider failures wrapped in AppError as well.
          // ignore: only_throw_errors
          (ref) => throw error,
        );
        final container = ProviderContainer(
          retry: appProviderRetry,
          observers: [ProviderLogger(reporter: reporter)],
        );
        addTearDown(container.dispose);
        await expectLater(
          container.read(provider.future),
          throwsA(same(error)),
        );

        final failure = records.singleWhere(
          (record) => record.object is DiagnosticMessage,
        );
        expect(failure.level, level);
        expect(failure.error, same(error));
        expect(reporter.errors, isEmpty);

        final normal = <String>[];
        DiagnosticEmitter(platformSink: normal.add).emitLocal(failure);
        expect(normal, level == Level.FINE ? isEmpty : hasLength(1));
        final debug = <String>[];
        DiagnosticEmitter(
          platformSink: debug.add,
          debugLogs: true,
        ).emitLocal(failure);
        final serialized = jsonDecode(debug.single) as Map<String, Object?>;
        expect(serialized['severity'], level.name);
        expect(serialized['feature'], 'accountLoad');
        expect(
          (serialized['cause']! as Map<String, Object?>)['type'],
          error.runtimeType.toString(),
        );
        expect(debug.single, isNot(contains('private-path-canary')));
        expect(debug.single, isNot(contains('private-offline-canary')));
      });
    }

    test('framework disposal during loading remains reportable', () async {
      final reporter = _RecordingReporter();
      final gate = Completer<int>();
      final pending = FutureProvider<int>((ref) => gate.future);
      final loading = FutureProvider.autoDispose<int>(
        (ref) => ref.watch(pending).requireValue,
        name: 'private-provider-canary',
      );
      final consumer = FutureProvider<int>(
        name: 'loadingConsumer',
        (ref) async => await ref.read(loading.future),
      );
      final records = <LogRecord>[];
      final previousLevel = Logger.root.level;
      Logger.root.level = Level.ALL;
      final logs = Logger.root.onRecord.listen(records.add);
      addTearDown(() async {
        await logs.cancel();
        Logger.root.level = previousLevel;
      });
      final container = ProviderContainer(
        retry: appProviderRetry,
        observers: [ProviderLogger(reporter: reporter)],
      );
      addTearDown(container.dispose);
      final result = container.read(consumer.future);
      final expectation = expectLater(
        result,
        throwsA(isA<ProviderDisposedException>()),
      );
      // The read-only async consumer does not keep the loading provider alive.
      await container.pump();
      await expectation;
      expect(reporter.errors, hasLength(1));
      final failures = records.where(
        (record) => record.object is DiagnosticMessage,
      );
      expect(failures, isNotEmpty);
      expect(
        (failures.last.object! as DiagnosticMessage).context.classification,
        'provider.failed',
      );
      // Preserve the native error and stack without exporting provider prose.
      expect(
        (failures.last.error! as ProviderDisposedException).provider,
        same(loading),
      );
      final local = <String>[];
      final emitter = DiagnosticEmitter(platformSink: local.add);
      failures.forEach(emitter.emitLocal);
      final serialized = jsonDecode(local.last) as Map<String, Object?>;
      expect(serialized['feature'], 'loadingConsumer');
      expect(serialized['severity'], 'WARNING');
      expect(serialized['message'], 'provider failed');
      expect(serialized['appErrorKind'], 'backgroundLoadFailed');
      expect(
        (serialized['cause']! as Map<String, Object?>)['type'],
        'ProviderDisposedException',
      );
      expect(local.join(' '), contains('ElementWithFuture.dispose'));
      expect(local.join(' '), isNot(contains('private-provider-canary')));
      gate.complete(1);
    });

    test('reports provider failures classified as reportable', () async {
      final reporter = _RecordingReporter();
      final provider = FutureProvider<int>(
        name: 'failingProvider',
        (ref) => throw StateError('boom'),
      );
      final container = ProviderContainer(
        retry: appProviderRetry,
        observers: [ProviderLogger(reporter: reporter)],
      );
      addTearDown(container.dispose);

      await expectLater(container.read(provider.future), throwsStateError);

      expect(reporter.errors, hasLength(1));
      expect(reporter.contexts.single.feature, 'failingProvider');
      expect(reporter.contexts.single.classification, 'provider.failed');
    });

    test(
      'IT-010 family failure retains initiating lease after account switch',
      () async {
        final reporter = _RecordingReporter();
        final failed = Completer<int>();
        final leaseA = AccountSessionLease(
          account: AccountKey('did:plc:alice'),
          sessionGeneration: 1,
        );
        final leaseB = AccountSessionLease(
          account: AccountKey('did:plc:bob'),
          sessionGeneration: 1,
        );
        final provider = FutureProvider.family<int, AccountSessionLease>(
          (ref, lease) => lease == leaseA ? failed.future : Future.syncValue(2),
          name: 'accountLoad',
        );
        final container = ProviderContainer(
          retry: appProviderRetry,
          observers: [ProviderLogger(reporter: reporter)],
        );
        addTearDown(container.dispose);
        final started = container.read(provider(leaseA).future);
        final expectation = expectLater(started, throwsStateError);
        expect(await container.read(provider(leaseB).future), 2);
        failed.completeError(StateError('private account state token=secret'));
        await expectation;
        expect(
          reporter.contexts.single.workflow?.selectedFields,
          containsPair('operationAccountDid', 'did:plc:alice'),
        );
        expect(
          reporter.contexts.single.safeDiagnostics,
          containsPair('failureStage', 'provider'),
        );
      },
    );

    test('does not report expected provider failures', () async {
      final reporter = _RecordingReporter();
      final provider = FutureProvider<int>(
        name: 'offlineProvider',
        (ref) => throw const ApiNetworkError('offline'),
      );
      final container = ProviderContainer(
        retry: appProviderRetry,
        observers: [ProviderLogger(reporter: reporter)],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(provider.future),
        throwsA(isA<ApiNetworkError>()),
      );

      expect(reporter.errors, isEmpty);
    });

    test(
      'includes safe API diagnostics for reportable provider failures',
      () async {
        final reporter = _RecordingReporter();
        final provider = FutureProvider<int>(
          name: 'timelineProvider',
          (ref) => throw const ApiServerError(
            'http_500',
            details: ApiFailureDetails(
              statusCode: 500,
              appViewError: 'internal_error',
              requestId: '50000000-0000-4000-8000-000000000005',
            ),
          ),
        );
        final container = ProviderContainer(
          retry: appProviderRetry,
          observers: [ProviderLogger(reporter: reporter)],
        );
        addTearDown(container.dispose);

        await expectLater(
          container.read(provider.future),
          throwsA(isA<ApiServerError>()),
        );

        expect(reporter.contexts.single.feature, 'timelineProvider');
        expect(
          reporter.contexts.single.safeDiagnostics,
          containsPair('httpStatus', 500),
        );
        expect(
          reporter.contexts.single.safeDiagnostics,
          containsPair('appViewError', 'internal_error'),
        );
        expect(
          reporter.contexts.single.safeDiagnostics,
          containsPair(
            'appViewRequestId',
            '50000000-0000-4000-8000-000000000005',
          ),
        );
        expect(
          reporter.contexts.single.safeDiagnostics,
          isNot(contains('endpointCategory')),
        );
      },
    );

    test('uses a generic feature for unnamed family providers', () async {
      final reporter = _RecordingReporter();
      final provider = FutureProvider.family<int, String>(
        (ref, handleOrDid) => throw StateError('provider failed'),
      );
      final container = ProviderContainer(
        retry: appProviderRetry,
        observers: [ProviderLogger(reporter: reporter)],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(provider('did:plc:secret').future),
        throwsStateError,
      );

      expect(reporter.contexts.single.feature, 'riverpod.provider');
      expect(
        reporter.contexts.single.safeDiagnostics.values.join(' '),
        isNot(contains('did:plc:secret')),
      );
    });

    test('UT-014 redacts arbitrary provider failure text', () async {
      const sentinels = [
        'private-token-sentinel',
        'routing-id-sentinel',
        'did:plc:private-sentinel',
        'private.handle.test',
      ];
      final reporter = _RecordingReporter();
      final records = <LogRecord>[];
      final previousLevel = Logger.root.level;
      Logger.root.level = Level.ALL;
      final subscription = Logger.root.onRecord.listen(records.add);
      addTearDown(() async {
        await subscription.cancel();
        Logger.root.level = previousLevel;
      });
      final provider = FutureProvider<int>(
        name: 'safeProvider',
        (ref) => throw StateError(sentinels.join(' ')),
      );
      final container = ProviderContainer(
        retry: appProviderRetry,
        observers: [ProviderLogger(reporter: reporter)],
      );
      addTearDown(container.dispose);

      await expectLater(container.read(provider.future), throwsStateError);
      await Future<void>.delayed(Duration.zero);

      final local = <String>[];
      final emitter = DiagnosticEmitter(platformSink: local.add);
      records.forEach(emitter.emitLocal);
      final diagnostic =
          '${local.join(' ')} ${reporter.errors.map(selectedCause).join(' ')}';
      expect(diagnostic, contains('StateError'));
      for (final sentinel in sentinels) {
        expect(diagnostic, isNot(contains(sentinel)));
      }
    });
  });
}

final class _RecordingReporter implements ErrorReporter {
  final errors = <Object>[];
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
    contexts.add(context);
    return '0123456789abcdef0123456789abcdef';
  }
}
