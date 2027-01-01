import 'dart:async';
import 'dart:convert' show utf8;

import 'package:craftsky_app/auth/models/auth_error.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/chat/data/chat_draft_store.dart';
import 'package:craftsky_app/drafts/data/draft_file_store.dart';
import 'package:craftsky_app/drafts/data/local_post_draft_repository.dart';
import 'package:craftsky_app/drafts/data/video_draft_stream_store.dart';
import 'package:craftsky_app/drafts/models/draft_manifest_error.dart';
import 'package:craftsky_app/feed/composer/composer_submission_coordinator.dart';
import 'package:craftsky_app/feed/data/video_service_client.dart';
import 'package:craftsky_app/service_status/data/service_status_repository.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/api/pds_mutation_contract.dart';
import 'package:craftsky_app/shared/errors/app_error.dart';
import 'package:craftsky_app/shared/observability/diagnostic_details.dart';
import 'package:craftsky_app/shared/observability/diagnostic_emitter.dart';
import 'package:craftsky_app/shared/observability/diagnostic_failure.dart';
import 'package:craftsky_app/shared/observability/diagnostic_outcome.dart';
import 'package:craftsky_app/shared/observability/diagnostic_text.dart';
import 'package:craftsky_app/shared/observability/error_reporter.dart';
import 'package:craftsky_app/shared/observability/observability_bootstrap.dart';
import 'package:craftsky_app/shared/observability/sentry_config.dart';
import 'package:craftsky_app/shared/observability/sentry_sanitizer.dart';
import 'package:craftsky_app/subscriptions/services/revenuecat_service.dart';
import 'package:craftsky_app/subscriptions/services/revenuecat_service_native.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:logging/logging.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
import 'package:sentry_logging/sentry_logging.dart';

/// Shuts down automatic SDK integrations as well as explicit reporting.
Future<void> closeSentrySdk() => Sentry.close();

final class SentryFlutterBootstrapAdapter implements SentryBootstrapAdapter {
  const new({this.appRunner});
  final Future<void> Function(ErrorReporter)? appRunner;

  @override
  Future<ErrorReporter> initialize(SentryConfig config) async {
    await SentryFlutter.init(
      (options) {
        options
          ..dsn = config.dsn
          ..environment = config.environment
          ..release = config.release
          ..dist = config.dist
          ..sendDefaultPii = false
          ..tracesSampleRate = null
          ..enableAutoPerformanceTracing = false
          ..captureFailedRequests = false
          ..captureNativeFailedRequests = false;
        configureDiagnosticOptions(options);
        options.replay
          ..sessionSampleRate = 0
          ..onErrorSampleRate = 0;
      },
      appRunner: appRunner == null
          ? null
          : () => appRunner!(const GuardedErrorReporter(SentryErrorReporter())),
    );
    return const SentryErrorReporter();
  }
}

final class SentryErrorReporter implements ErrorReporter {
  const new();

  @override
  bool get enabled => true;

  @override
  Future<String?> captureException(
    Object error, {
    required ReportContext context,
    StackTrace? stackTrace,
  }) async {
    if (isExpectedDiagnostic(error, context)) return null;
    final eventId = await Sentry.captureException(
      error,
      stackTrace: stackTrace,
      withScope: (scope) async {
        await applyContext(scope, context, failure: true);
      },
    );
    return _eventIdOrNull(eventId);
  }

  static Future<void> applyContext(
    Scope scope,
    ReportContext context, {
    bool failure = false,
  }) async {
    final workflow = selectedWorkflow(context, failure: failure);
    if (workflow != null) {
      await scope.setContexts(
        'diagnostic',
        _boundFields(workflow.selectedFields),
      );
    }
    final sanitized = SentrySanitizer.sanitizeContext({
      'feature': context.feature,
      'operation': context.operation,
      'classification': context.classification,
      'severity': context.severity,
      ...context.safeDiagnostics,
    });
    await scope.setContexts('operation', sanitized);
    for (final entry in sanitized.entries) {
      if (!_diagnosticTagKeys.contains(entry.key)) continue;
      unawaited(scope.setTag(entry.key, entry.value.toString()));
    }
  }

  static SentryAttribute _attribute(Object? value) => switch (value) {
    int() => SentryAttribute.int(value),
    double() => SentryAttribute.double(value),
    bool() => SentryAttribute.bool(value),
    _ => SentryAttribute.string(value.toString()),
  };

  static String? _eventIdOrNull(SentryId id) {
    final value = id.toString();
    return value == const SentryId.empty().toString() ? null : value;
  }
}

// Final SDK hooks are the privacy boundary for automatic enrichment.
const _diagnosticTagKeys = {
  'feature',
  'operation',
  'classification',
  'severity',
  'appErrorKind',
  'httpStatus',
  'appViewError',
  'authState',
  'platform',
  'environment',
  'release',
};
const _workflowKeys = {
  'actorDid',
  'targetDid',
  'recordUri',
  'handle',
  'cid',
  'nsid',
  'recordKey',
  'attemptedDid',
  'identifierValid',
  'validationReason',
  'publicExcerpt',
  'operationAccountDid',
  'workflowRef',
  'model',
  'state',
  'itemCount',
  'hasMore',
  'hasImage',
};

/// GoRouter supplies static route names/path patterns, never concrete locations.
/// Remove arguments before the SDK formats them. Transactions remain disabled.
NavigatorObserver diagnosticNavigationObserver() => SentryNavigatorObserver(
  enableAutoTransactions: false,
  routeNameExtractor: (settings) => RouteSettings(name: settings?.name),
);

void configureDiagnosticOptions(
  SentryOptions options, {
  bool enableLogs = true,
}) {
  // Install after the client chooses its HTTP/native transport, before other
  // integrations run. Scope attachments are assembled after beforeSend.
  <ExceptionCauseExtractor<dynamic>>[
    // The SDK looks up extractors by exact runtime type, not by interface.
    _DiagnosticCauseExtractor<ServerUnavailable>(),
    _DiagnosticCauseExtractor<RegistrationStartFailure>(),
    _DiagnosticCauseExtractor<StorageFailure>(),
    _DiagnosticCauseExtractor<SessionRegistryStorageException>(),
    _DiagnosticCauseExtractor<ChatDraftStorageException>(),
    _DiagnosticCauseExtractor<DraftFileStoreException>(),
    _DiagnosticCauseExtractor<DraftRepositoryException>(),
    _DiagnosticCauseExtractor<DraftManifestException>(),
    _DiagnosticCauseExtractor<VideoDraftStreamException>(),
    _DiagnosticCauseExtractor<ComposerSubmissionFailure>(),
    _DiagnosticCauseExtractor<VideoTransportException>(),
    _DiagnosticCauseExtractor<StatusNetworkFailure>(),
    _DiagnosticCauseExtractor<RevenueCatServiceException>(),
    _DiagnosticCauseExtractor<StoreOwnershipUnverifiedException>(),
    _DiagnosticCauseExtractor<DiagnosticFormatException>(),
    _DiagnosticCauseExtractor<PdsMutationAmbiguousException>(),
    _DiagnosticCauseExtractor<PdsMutationUnresolvedException>(),
    _DiagnosticCauseExtractor<AppError>(),
    _DiagnosticCauseExtractor<ApiUnauthorized>(),
    _DiagnosticCauseExtractor<ApiCanceled>(),
    _DiagnosticCauseExtractor<ApiBadRequest>(),
    _DiagnosticCauseExtractor<ApiServerError>(),
    _DiagnosticCauseExtractor<ApiNetworkError>(),
    _DiagnosticCauseExtractor<DioException>(),
    _DiagnosticCauseExtractor<ProviderException>(),
  ].forEach(options.addExceptionCauseExtractor);
  options
    // Retain the filtered transaction path; production tracing is disabled.
    ..traceLifecycle = SentryTraceLifecycle.static
    ..addIntegrationByIndex(0, _AttachmentPrivacyIntegration())
    ..addIntegration(
      LoggingIntegration(
        minEventLevel: Level.OFF,
        minSentryLogLevel: enableLogs ? Level.INFO : Level.OFF,
      ),
    )
    ..maxBreadcrumbs = 50
    // Sentry 10 enables metrics by default; this app only exports diagnostics.
    ..beforeSendMetric = (metric, hint) {
      return null;
    }
    ..beforeBreadcrumb = (breadcrumb, hint) {
      if (breadcrumb == null) return null;
      final safe = _protectBreadcrumb(breadcrumb);
      final record = hint.get(TypeCheckHint.record);
      if (safe != null && record is LogRecord) {
        safe.data = {
          'logger': boundDiagnosticText(record.loggerName, 160),
          ...?safe.data,
        };
        if (record.object case final DiagnosticMessage message) {
          safe.data!.addAll(
            _breadcrumbContext(message.context, failure: record.error != null),
          );
        }
      }
      return safe;
    }
    ..beforeSendLog = (log, hint) {
      log.body = boundDiagnosticText(log.body, 512);
      final fields = {
        for (final entry in log.attributes.entries)
          entry.key: entry.value.value,
      };
      final selected = <String, Object?>{
        ...SentrySanitizer.sanitizeContext(fields),
        ..._boundFields({
          for (final entry in fields.entries)
            if (_workflowKeys.contains(entry.key)) entry.key: entry.value,
        }),
      };
      for (final key in const [
        'loggerName',
        'sentry.origin',
        'sentry.trace_id',
        'sentry.span_id',
      ]) {
        final value = fields[key];
        if (value is String &&
            RegExp(r'^[A-Za-z0-9_.:-]{1,160}$').hasMatch(value)) {
          selected[key] = value;
        }
      }
      log.attributes = {
        for (final entry in selected.entries)
          entry.key: SentryErrorReporter._attribute(entry.value),
      };
      return log;
    }
    ..beforeSendTransaction = (transaction, hint) {
      _protectEvent(transaction);
      transaction.measurements.clear();
      transaction.contexts.trace?.description = null;
      transaction.contexts.trace?.data = null;
      transaction.transaction = _safeOperation(
        transaction.transaction ?? 'unknown',
      );
      for (final span in transaction.spans) {
        span.context.description = null;
        span.context.operation = _safeOperation(span.context.operation);
        span.data.clear();
        span.tags.clear();
      }
      return transaction;
    }
    ..beforeSend = (event, hint) {
      // SDK automatic integrations decorate the original typed throwable.
      // Explicit owners already classify with their terminal/retry context.
      if (event.throwableMechanism case ThrowableMechanism(:final throwable)) {
        if (throwable is Object &&
            isExpectedDiagnostic(
              throwable,
              const ReportContext(
                feature: 'flutter',
                operation: 'automatic_error',
                classification: 'flutter.automatic',
              ),
            )) {
          return null;
        }
      }
      hint.attachments.clear();
      hint
        ..screenshot = null
        ..viewHierarchy = null;
      return _protectEvent(event);
    };
}

// The SDK builds native cause relationships and stacks; the app only exposes
// the causes carried by its wrappers. No parallel diagnostic exception model.
final class _DiagnosticCauseExtractor<T> extends ExceptionCauseExtractor<T> {
  @override
  ExceptionCause? cause(T error) {
    final (cause, stack) = switch (error) {
      DiagnosticFailureCause(:final diagnosticCause, :final diagnosticStack) ||
      PdsMutationAmbiguousException(
        :final diagnosticCause,
        :final diagnosticStack,
      ) ||
      PdsMutationUnresolvedException(
        :final diagnosticCause,
        :final diagnosticStack,
      ) => (diagnosticCause, diagnosticStack),
      ApiException(:final details) => (details.cause, details.stackTrace),
      DioException(:final error, :final stackTrace) => (error, stackTrace),
      ProviderException(:final exception, :final stackTrace) => (
        exception,
        stackTrace,
      ),
      _ => (null, null),
    };
    return cause == null ? null : ExceptionCause(cause, stack);
  }
}

final class _AttachmentPrivacyIntegration extends Integration<SentryOptions> {
  @override
  void call(Hub hub, SentryOptions options) {
    options.transport = _WithoutAttachmentsTransport(options.transport);
  }
}

final class _WithoutAttachmentsTransport implements Transport {
  const new(this.delegate);
  final Transport delegate;

  @override
  Future<SentryId?> send(SentryEnvelope envelope) {
    // Remove items before their loaders run or the SDK caches the envelope.
    envelope.items.removeWhere((item) => item.header.type == 'attachment');
    return delegate.send(envelope);
  }
}

// Early initialization/native callbacks may run before a Flutter binding exists.
// Diagnostic enrichment must not prevent the original event from being sent.
Map<String, Object?> _runtimeDiagnosticContext() {
  try {
    final binding = WidgetsBinding.instance;
    return {
      'schedulerPhase': binding.schedulerPhase.name,
      'lifecycleState': binding.lifecycleState?.name,
      'semanticsEnabled': binding.platformDispatcher.semanticsEnabled,
      'accessibilityAnimationsDisabled':
          binding.platformDispatcher.accessibilityFeatures.disableAnimations,
    };
  } on Object {
    return const {};
  }
}

SentryEvent _protectEvent(SentryEvent event) {
  event.contexts['operation'] = {
    if (event.contexts['operation'] case final Map<String, dynamic> operation)
      ...operation,
    ..._runtimeDiagnosticContext(),
  };
  event
    ..request = null
    ..user = null
    // Remove legacy SDK enrichment as well as supported request/user fields.
    // ignore: deprecated_member_use
    ..extra = null
    ..message = null
    ..serverName = null;
  // Retain the sampled crashing/current thread for native hang diagnosis.
  // Thread names, unknown SDK fields, locals and source remain excluded.
  event.threads = [
    for (final thread in event.threads ?? <SentryThread>[])
      if ((thread.crashed == true || thread.current == true) &&
          thread.stacktrace != null)
        SentryThread(
          id: thread.id,
          crashed: thread.crashed,
          current: thread.current,
          stacktrace: _protectStack(thread.stacktrace!, stripUnknown: true),
        ),
  ];
  // Filter tags separately from the private-field clearing cascade above.
  event.tags = {
    for (final entry in SentrySanitizer.sanitizeContext(
      Map<String, Object?>.from(event.tags ?? {}),
    ).entries)
      if (_diagnosticTagKeys.contains(entry.key))
        entry.key: entry.value.toString(),
  };
  if (event.contexts['trace'] case final SentryTraceContext trace) {
    trace
      ..data = null
      ..description = null;
  }
  if (event.contexts['device'] case final SentryDevice device) {
    device
      ..name = null
      ..deviceUniqueIdentifier = null;
  }
  if (event.contexts['app'] case final SentryApp app) {
    app.deviceAppHash = null;
  }
  // Keep standard SDK metadata, and only our small operational custom contexts.
  for (final key in event.contexts.keys.toList()) {
    final value = event.contexts[key];
    if (key == 'diagnostic' && value is Map) {
      event.contexts[key] = _boundFields({
        for (final entry in value.entries)
          if (_workflowKeys.contains(entry.key))
            entry.key as String: entry.value,
      });
    } else if (key == 'operation' && value is Map) {
      event.contexts[key] = SentrySanitizer.sanitizeContext(
        Map<String, Object?>.from(value),
      );
    } else if (!const {
      'app',
      'device',
      'os',
      'runtime',
      'trace',
      'browser',
      'gpu',
    }.contains(key)) {
      event.contexts.remove(key);
    }
  }
  for (final exception in event.exceptions ?? <SentryException>[]) {
    final throwable = exception.throwable;
    if (throwable is ApiException) {
      final details = throwable.details;
      final operation = event.contexts['operation'];
      // Cause enrichment is diagnostic-only: retry wrappers retain their UI
      // mapping and terminal/expected classification behavior.
      event.contexts['operation'] = {
        ...SentrySanitizer.sanitizeContext({
          'httpStatus': details.statusCode,
          'httpMethod': details.method,
          'appViewError': details.appViewError,
          'appViewRequestId': details.requestId,
          'responseKind': details.responseKind,
          'transportFailure': details.transportFailure,
          'requestElapsedMs': details.requestElapsedMs,
          'retryAfterSeconds': details.retryAfterSeconds,
        }),
        if (operation is Map<String, dynamic>) ...operation,
      };
    }
    exception.value = throwable is Object
        ? selectedCause(throwable)['message']! as String
        : 'Operation failed';
    if (exception.stackTrace case final SentryStackTrace stack) {
      exception.stackTrace = _protectStack(stack);
    }
  }
  event.breadcrumbs = [
    for (final breadcrumb in event.breadcrumbs ?? <Breadcrumb>[])
      if (_protectBreadcrumb(breadcrumb) case final Breadcrumb safe) safe,
  ];
  return event;
}

SentryStackTrace _protectStack(
  SentryStackTrace original, {
  bool stripUnknown = false,
}) {
  var stack = original;
  if (stripUnknown ||
      stack.frames.any(
        (frame) =>
            frame.vars.isNotEmpty ||
            frame.contextLine != null ||
            frame.preContext.isNotEmpty ||
            frame.postContext.isNotEmpty,
      )) {
    // Only frames carrying private locals/source need replacement. Native
    // frames without those fields keep the SDK structure and symbolication.
    stack = SentryStackTrace(
      snapshot: stack.snapshot,
      lang: stack.lang,
      frames: [
        for (final frame in stack.frames)
          SentryStackFrame(
            function: frame.function,
            module: frame.module,
            fileName: frame.fileName,
            absPath: frame.absPath,
            lineNo: frame.lineNo,
            colNo: frame.colNo,
            inApp: frame.inApp,
            instructionAddr: frame.instructionAddr,
            imageAddr: frame.imageAddr,
            symbolAddr: frame.symbolAddr,
            rawFunction: frame.rawFunction,
            package: frame.package,
            native: frame.native,
            platform: frame.platform,
            stackStart: frame.stackStart,
            symbol: frame.symbol,
            framesOmitted: frame.framesOmitted,
          ),
      ],
    );
  }
  for (final frame in stack.frames) {
    frame.absPath = null;
    if (frame.fileName != null) {
      frame.fileName = boundDiagnosticText(
        frame.fileName!.replaceAll(r'\', '/').split('/').last,
        160,
      );
    }
    if (frame.function != null) {
      frame.function = boundDiagnosticText(frame.function!, 256);
    }
  }
  return stack;
}

Map<String, Object?> _boundFields(Map<String, Object?> fields) => {
  for (final entry in fields.entries.take(20))
    entry.key: switch (entry.value) {
      final String value =>
        utf8.encode(value).length > maxDiagnosticTextBytes &&
                entry.key != 'publicExcerpt'
            ? '[OMITTED: oversized identifier]'
            : sanitizeKnownDiagnosticText(value),
      bool() || num() => entry.value,
      _ => '[OMITTED]',
    },
};
String _safeOperation(String value) =>
    RegExp(r'^[a-z][a-z0-9_]*(?:\.[a-z][a-z0-9_]*)+$').hasMatch(value)
    ? value
    : 'unknown';
Breadcrumb? _protectBreadcrumb(Breadcrumb breadcrumb) {
  final safe = SentrySanitizer.sanitizeBreadcrumb(
    SafeBreadcrumb(
      category: breadcrumb.category ?? '',
      message: breadcrumb.message ?? '',
      data: Map<String, Object?>.from(breadcrumb.data ?? {}),
    ),
  );
  if (safe == null) return null;
  return Breadcrumb(
    timestamp: breadcrumb.timestamp,
    category: safe.category,
    message: safe.message,
    data: {
      ...safe.data,
      ...SentrySanitizer.sanitizeContext(
        Map<String, Object?>.from(breadcrumb.data ?? {}),
      ),
      ..._boundFields({
        for (final entry in (breadcrumb.data ?? {}).entries)
          if (_workflowKeys.contains(entry.key)) entry.key: entry.value,
      }),
    },
    level: breadcrumb.level,
  );
}

Map<String, Object?> _breadcrumbContext(
  ReportContext context, {
  required bool failure,
}) => {
  ...SentrySanitizer.sanitizeContext({
    'feature': context.feature,
    'operation': context.operation,
    ...context.safeDiagnostics,
  }),
  ...?_workflowFields(context, failure: failure),
};
Map<String, Object?>? _workflowFields(
  ReportContext context, {
  required bool failure,
}) {
  final workflow = selectedWorkflow(context, failure: failure);
  return workflow == null ? null : _boundFields(workflow.selectedFields);
}
