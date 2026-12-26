import 'dart:io';

import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:dio/dio.dart';

/// Both the session Dio and the handoff
/// Dio attach this interceptor; the session Dio additionally installs
/// `_SignOutOn401Interceptor` (see Task 14b).
class ErrorMappingInterceptor extends Interceptor {
  const new();

  // Associate timing with the request lifetime without mutating headers,
  // payloads or extra (which adapters may forward or copy).
  static final _timers = Expando<Stopwatch>();

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    _timers[options] = Stopwatch()..start();
    handler.next(options);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    handler.next(
      DioException(
        requestOptions: err.requestOptions,
        response: err.response,
        type: err.type,
        error: _mapDioError(err),
        stackTrace: err.stackTrace,
      ),
    );
  }

  ApiException _mapDioError(DioException err) {
    final details = detailsFor(err);
    return switch (err.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.transformTimeout ||
      DioExceptionType.connectionError => ApiNetworkError(
        err.message ?? err.type.name,
        details: details,
      ),
      DioExceptionType.badResponse => _mapBadResponse(err),
      DioExceptionType.cancel => ApiCanceled(details: details),
      // Dart's HTTP client can deliver a socket loss as an unknown Dio
      // failure. Keep parser errors and unknown messages actionable.
      DioExceptionType.unknown
          when err.response == null && _connectionLost(err.error) =>
        ApiNetworkError('connection_lost', details: details),
      // Adapter and certificate failures remain actionable with their cause.
      DioExceptionType.badCertificate || DioExceptionType.unknown =>
        ApiServerError(err.message ?? 'server_error', details: details),
    };
  }

  static bool _connectionLost(Object? cause) =>
      cause is HttpException &&
      const {
        'Software caused connection abort',
        'Connection reset by peer',
        'Connection closed before response was received',
        'Connection closed before full header was received',
        'Connection closed before full body was received',
        'Connection closed while receiving data',
        'Socket closed before request was sent',
      }.contains(cause.message);

  ApiException _mapBadResponse(DioException err) {
    final status = err.response?.statusCode ?? 0;
    final details = detailsFor(err);
    if (status == 401) return ApiUnauthorized(details: details);
    if (status >= 400 && status < 500) {
      return ApiBadRequest(details.appViewError, details: details);
    }
    return ApiServerError('http_$status', details: details);
  }

  static ApiFailureDetails detailsFor(DioException err) {
    final data = err.response?.data;
    final statusCode = err.response?.statusCode;
    String? field(String key, RegExp pattern) {
      final value = data is Map ? data[key] : null;
      return value is String && pattern.hasMatch(value) ? value : null;
    }

    final envelopeRequestId = field(
      'requestId',
      _requestId,
    );
    final headerRequestIds = err.response?.headers['x-request-id'];
    final headerRequestId = headerRequestIds?.length == 1
        ? headerRequestIds!.single
        : null;
    final validHeaderRequestId =
        headerRequestId != null && _requestId.hasMatch(headerRequestId)
        ? headerRequestId
        : null;
    final code = field('error', RegExp(r'^[a-z][a-z0-9_]{0,79}$'));
    final responseKind = err.response == null
        ? null
        : code != null && envelopeRequestId != null
        ? 'appViewError'
        : data == null || data == ''
        ? 'empty'
        : data is Map || data is List || data is num || data is bool
        ? 'json'
        : 'nonJson';

    // Server prose and resource paths stay out of diagnostics.
    // Validation fields are retained separately for UI validation.
    // Codes are a bounded API contract, not a catalogue of server wording.
    final retryAfter = int.tryParse(
      err.response?.headers.value('retry-after') ?? '',
    );
    return ApiFailureDetails(
      transportFailure: err.type.name,
      requestElapsedMs: _timers[err.requestOptions]?.elapsedMilliseconds,
      retryAfterSeconds:
          const {408, 429, 500, 502, 503, 504}.contains(statusCode) &&
              retryAfter != null &&
              retryAfter > 0 &&
              retryAfter <= 2147483647
          ? retryAfter
          : null,
      statusCode: err.response?.statusCode,
      appViewError: code,
      requestId: envelopeRequestId ?? validHeaderRequestId,
      responseKind: responseKind,
      method: err.requestOptions.method,
      cause: err.error ?? err,
      stackTrace: err.stackTrace,
      fields:
          statusCode != null &&
              statusCode >= 400 &&
              statusCode < 500 &&
              data is Map &&
              data['fields'] is Map &&
              err.requestOptions.uri.path != '/v1/auth/registrations'
          ? Map.unmodifiable({
              for (final entry in (data['fields'] as Map).entries)
                if (entry.key is String && entry.value is String)
                  entry.key as String: entry.value as String,
            })
          : const {},
    );
  }

  static final _requestId = RegExp(
    '^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-'
    r'[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );
}
