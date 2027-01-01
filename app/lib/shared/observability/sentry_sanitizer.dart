import 'package:craftsky_app/shared/observability/diagnostic_text.dart';
import 'package:craftsky_app/shared/observability/error_reporter.dart';

final class SentrySanitizer {
  const new _();

  static const _allowedContextKeys = {
    'appErrorKind',
    'failureStage',
    'itemCount',
    'suppressedCount',
    'providerStatus',
    'providerCode',
    'retryable',
    'attempt',
    'outcome',
    'byteBand',
    'severity',
    'feature',
    'operation',
    'classification',
    'appViewError',
    'httpStatus',
    'authState',
    'platform',
    'environment',
    'release',
    'schedulerPhase',
    'lifecycleState',
    'semanticsEnabled',
    'accessibilityAnimationsDisabled',
  };

  static const _allowedBreadcrumbCategories = {
    'navigation',
    'feature',
    'lifecycle',
    'ui.action',
    'log',
    'device.connectivity',
    'app.lifecycle',
  };

  static const _allowedBreadcrumbDataKeys = {
    'routeName',
    'feature',
    'lifecycleState',
    'action',
    'connectivity',
    'state',
    'logger',
  };

  static final RegExp _sensitivePattern = RegExp(
    r'(did:|https?://|bearer\s+|token=|[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,})',
    caseSensitive: false,
  );

  static Map<String, Object?> sanitizeContext(Map<String, Object?> context) {
    final selected = <String, Object?>{
      for (final entry in context.entries)
        if (_allowedContextKeys.contains(entry.key) &&
            _isSafeValue(entry.value))
          entry.key: entry.value,
    };
    final code = context['appViewError'];
    final requestId = context['appViewRequestId'];
    if (requestId is String &&
        RegExp(
          '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-'
          r'[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
        ).hasMatch(requestId)) {
      selected['appViewRequestId'] = requestId;
    }
    if (code is String && RegExp(r'^[a-z][a-z0-9_]{0,79}$').hasMatch(code)) {
      selected['appViewError'] = code;
    }
    final lifecycle = context['readStartLifecycle'];
    if (const {
      'resumed',
      'inactive',
      'paused',
      'hidden',
      'detached',
    }.contains(lifecycle)) {
      selected['readStartLifecycle'] = lifecycle;
    }
    final retryAfter = context['retryAfterSeconds'];
    if (retryAfter is int && retryAfter >= 0 && retryAfter <= 86400) {
      selected['retryAfterSeconds'] = retryAfter;
    }
    final elapsed = context['requestElapsedMs'];
    if (elapsed is int && elapsed >= 0 && elapsed <= 3600000) {
      selected['requestElapsedMs'] = elapsed;
    }
    final responseKind = context['responseKind'];
    if (const {
      'appViewError',
      'json',
      'nonJson',
      'empty',
    }.contains(responseKind)) {
      selected['responseKind'] = responseKind;
    }
    final playbackSource = context['playbackSource'];
    if (const {'local', 'published'}.contains(playbackSource)) {
      selected['playbackSource'] = playbackSource;
    }
    final playbackBackend = context['playbackBackend'];
    if (const {'android_video_player', 'ios_video_player'}.contains(
      playbackBackend,
    )) {
      selected['playbackBackend'] = playbackBackend;
    }
    final playbackFullscreen = context['playbackFullscreen'];
    if (playbackFullscreen is bool) {
      selected['playbackFullscreen'] = playbackFullscreen;
    }
    final transportFailure = context['transportFailure'];
    if (const {
      'connectionTimeout',
      'sendTimeout',
      'receiveTimeout',
      'transformTimeout',
      'badCertificate',
      'badResponse',
      'cancel',
      'connectionError',
      'unknown',
    }.contains(transportFailure)) {
      selected['transportFailure'] = transportFailure;
    }
    final method = context['httpMethod'];
    if (method is String &&
        const {
          'GET',
          'POST',
          'PUT',
          'PATCH',
          'DELETE',
          'HEAD',
          'OPTIONS',
        }.contains(method)) {
      selected['httpMethod'] = method;
    }
    return selected;
  }

  static SafeBreadcrumb? sanitizeBreadcrumb(SafeBreadcrumb breadcrumb) {
    if (!_allowedBreadcrumbCategories.contains(breadcrumb.category)) {
      return null;
    }
    final data = <String, Object?>{
      for (final entry in breadcrumb.data.entries)
        if (_allowedBreadcrumbDataKeys.contains(entry.key) &&
            _isSafeValue(entry.value) &&
            (entry.value is! String ||
                RegExp(
                  r'^[A-Za-z0-9_.]{1,160}$',
                ).hasMatch(entry.value! as String)))
          entry.key: entry.value,
    };

    // Native observer names originate from GoRouter's static route patterns.
    // Concrete locations, query strings and route arguments are never selected.
    if (breadcrumb.category == 'navigation') {
      for (final key in ['from', 'to']) {
        final name = breadcrumb.data[key];
        if (name is String &&
            RegExp(
              r'^(?:/[A-Za-z0-9_:/.-]*|[A-Za-z0-9_.-]+)$',
            ).hasMatch(name) &&
            name.length <= 160 &&
            !name.contains('://')) {
          data[key] = name;
        }
      }
    }
    return SafeBreadcrumb(
      category: breadcrumb.category,
      message: switch (breadcrumb.category) {
        'device.connectivity' => 'Connectivity changed',
        'app.lifecycle' => 'Application lifecycle changed',
        'navigation' => 'Navigation',
        _ => boundDiagnosticText(breadcrumb.message, 256),
      },
      data: data,
    );
  }

  static bool _isSafeValue(Object? value) {
    return switch (value) {
      null => false,
      String() => _isSafeString(value),
      int() || double() || bool() => true,
      _ => false,
    };
  }

  static bool _isSafeString(String value) {
    if (value.isEmpty || value.length > 160) return false;
    return RegExp(r'^[A-Za-z0-9_.:-]{1,160}$').hasMatch(value) &&
        !_sensitivePattern.hasMatch(value);
  }
}
