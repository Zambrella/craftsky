import 'dart:async';

import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/observability/diagnostic_failure.dart';

final class ComposerImageUploadTimeout extends TimeoutException {
  new(super.message, super.duration);
}

enum PhotoFailure {
  timeout('Photo upload timed out'),
  connection('Photo upload connection failed'),
  pds('PDS rejected photo upload'),
  authorization('Photo upload authorization failed'),
  invalid('Invalid photo upload response');

  new(this.logMessage);
  final String logMessage;
}

/// Content-free error passed across the UI failure boundary.
final class ComposerSubmissionFailure
    implements Exception, DiagnosticFailureCause {
  const new({
    this.diagnosticCause,
    this.diagnosticStack,
    this.photoNumber,
    this.photoFailure,
    this.exhausted = false,
  });

  final int? photoNumber;
  final PhotoFailure? photoFailure;
  final bool exhausted;

  @override
  final Object? diagnosticCause;
  @override
  final StackTrace? diagnosticStack;

  bool get imageUploadTimedOut => switch (diagnosticCause) {
    ComposerImageUploadTimeout() ||
    ApiNetworkError(message: 'image_upload_timeout') => true,
    _ => false,
  };

  @override
  String toString() => 'ComposerSubmissionFailure';
}
