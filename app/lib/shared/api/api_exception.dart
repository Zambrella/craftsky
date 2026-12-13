/// Errors surfaced by the API client. Sealed so call sites can
/// exhaustively switch.
sealed class ApiException implements Exception {
  const new(this.message, {this.details = const ApiFailureDetails()});
  final String message;
  final ApiFailureDetails details;

  @override
  String toString() => 'ApiException: $message';
}

final class ApiFailureDetails {
  const new({
    this.statusCode,
    this.retryAfterSeconds,
    this.appViewError,
    this.requestId,
    this.responseKind,
    this.transportFailure,
    this.requestElapsedMs,
    this.method,
    this.cause,
    this.stackTrace,
    this.fields = const {},
  });

  final int? statusCode;
  final int? retryAfterSeconds;
  final String? appViewError;

  final String? requestId;
  final String? responseKind;
  final String? transportFailure;
  final int? requestElapsedMs;
  final String? method;
  final Object? cause;
  final StackTrace? stackTrace;
  // Validation fields support UI only; diagnostics never serialize them.
  final Map<String, String> fields;
}

/// HTTP 401. The global 401 handler in `_ErrorMappingInterceptor`
/// signs the user out before this is rethrown to the caller.
final class ApiUnauthorized extends ApiException {
  const new({super.details}) : super('unauthorized');

  @override
  String toString() => 'ApiUnauthorized: $message';
}

/// HTTP 4xx (non-401). [code] comes from the server's `{"error": "…"}`
/// body when present, else null.
final class ApiBadRequest extends ApiException {
  const new(this.code, {super.details}) : super(code ?? 'bad_request');
  final String? code;

  @override
  String toString() => 'ApiBadRequest: $message code:$code';
}

/// HTTP 5xx or any non-mapped error response.
final class ApiServerError extends ApiException {
  const new(super.message, {super.details});

  @override
  String toString() => 'ApiServerError: $message';
}

/// Timeout, connection failure, or socket error. Distinct from
/// [ApiServerError] so the background `whoami` validation can
/// tolerate offline launches without signing the user out.
final class ApiNetworkError extends ApiException {
  const new(super.message, {super.details});

  @override
  String toString() => 'ApiNetworkError: $message';
}

/// Request canceled by the caller. This is expected for removable uploads.
final class ApiCanceled extends ApiException {
  const new({super.details}) : super('canceled');

  @override
  String toString() => 'ApiCanceled: $message';
}
