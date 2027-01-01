import 'dart:async';
import 'dart:io';

import 'package:craftsky_app/drafts/data/local_post_draft_repository.dart';
import 'package:craftsky_app/feed/composer/video_publication_coordinator.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/api/pds_mutation_contract.dart';
import 'package:craftsky_app/shared/observability/diagnostic_failure.dart';
import 'package:craftsky_app/shared/observability/diagnostic_text.dart';
import 'package:craftsky_app/subscriptions/services/revenuecat_service.dart';
import 'package:craftsky_app/subscriptions/services/revenuecat_service_native.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:sqflite/sqflite.dart' show DatabaseException;

Map<String, Object?> selectedCause(Object error) {
  final causes = selectedCauses(error);
  return {
    ...causes.first,
    if (causes.length > 1) 'causes': causes.skip(1).toList(),
  };
}

List<Map<String, Object?>> selectedCauses(Object error) {
  final causes = <Map<String, Object?>>[];
  final visited = Set<Object>.identity();
  Object? current = error;
  while (current != null && causes.length < 8 && visited.add(current)) {
    causes.add({
      'type': boundDiagnosticText(current.runtimeType.toString(), 256),
      'message': switch (current) {
        DiagnosticStateError(:final message) ||
        DiagnosticFormatException(
          :final message,
        ) => boundDiagnosticText(message, 512),
        DraftRepositoryException(:final reason, :final validationFailure) =>
          'Draft operation failed (${reason.name}'
              '; validation=${validationFailure?.name ?? 'unspecified'})',
        StateError(:final message)
            when message ==
                "Can't establish connection after the adapter was closed." =>
          'HTTP client adapter already closed',
        VideoPublicationException(
          :final outcome,
          ineligibilityReason: final reason,
        ) =>
          'Video publication failed ('
              '${reason?.name ?? outcome?.name ?? 'missingResult'})',
        DatabaseException() => _databaseSummary(current),
        StoreOwnershipUnverifiedException(:final reason) =>
          'Store ownership unverified (${reason.name})',
        RevenueCatServiceException(:final sdkFailure?) =>
          'Store SDK failure (${sdkFailure.name})',
        TimeoutException(:final message, :final duration?)
            when (message == 'image transfer timed out' ||
                    message == 'preview thumbnail transfer timed out') &&
                duration.inSeconds >= 0 &&
                duration.inSeconds <= 3600 =>
          'Media transfer timed out after ${duration.inSeconds}s',
        TimeoutException(:final duration?)
            when duration.inMilliseconds >= 0 &&
                duration.inMilliseconds <= 3600000 =>
          'Operation timed out after ${duration.inMilliseconds}ms',
        SocketException(osError: OSError(:final errorCode))
            when errorCode > 0 && errorCode <= 255 =>
          'Socket failure (errno $errorCode)',
        FlutterError() => selectedFrameworkFailure(current),
        ApiUnauthorized() || ApiCanceled() => current.toString(),
        TypeError()
            when current.toString() ==
                'Null check operator used on a null value' =>
          'Null check operator used on a null value',
        PdsMutationUnresolvedException() =>
          'PDS mutation retry budget exhausted',
        PdsMutationAmbiguousException(responsePending: true) =>
          'AppView accepted mutation; PDS outcome pending',
        PdsMutationAmbiguousException() => 'PDS mutation outcome uncertain',
        HttpException(:final message) => switch (message) {
          // Exact Dart HTTP parser/client strings and socket messages. Some
          // HttpExceptions wrap a socket error's message without its errno.
          'Socket closed before request was sent' =>
            'HTTP connection closed before request was sent',
          'Connection closed before response was received' =>
            'HTTP connection closed before response',
          'Connection closed before full header was received' =>
            'HTTP connection closed during response headers',
          'Connection closed before full body was received' ||
          'Connection closed while receiving data' =>
            'HTTP connection closed during response body',
          'Software caused connection abort' => 'HTTP connection aborted',
          'Connection reset by peer' => 'HTTP connection reset by peer',
          'Connection timed out' ||
          'Operation timed out' => 'HTTP connection timed out',
          'Network is down' ||
          'Network is unreachable' ||
          'No route to host' => 'HTTP network route unavailable',
          'Connection refused' => 'HTTP connection refused',
          'Read failed' => 'HTTP socket read failed',
          'Write failed' || 'Broken pipe' => 'HTTP socket write failed',
          'Request has been aborted' => 'HTTP request was aborted',
          _ => 'HTTP transport failed',
        },
        DioException(:final response)
            when response?.statusCode != null &&
                response!.statusCode! >= 100 &&
                response.statusCode! <= 599 =>
          'HTTP request failed (HTTP ${response.statusCode})',
        DioException(:final type) => 'HTTP transport failure (${type.name})',
        _ => 'Operation failed',
      },
    });
    if (current is PlatformException &&
        const {
          'read_error',
          'write_error',
          'storage_unavailable',
          'Missing Parameter',
          'Unexpected security result code',
          'Exception encountered',
          'invalid_image',
          'invalid_source',
          'invalid_result',
          'multiple_request',
          'already_active',
          'create_error',
          'no_available_camera',
          'no_activity',
          'no_valid_video_uri',
          'video_probe_failed',
          'camera_access_denied',
          'photo_access_denied',
          'photo_access_restricted',
        }.contains(current.code)) {
      causes.last['code'] = current.code;
      final status =
          current.code == 'Unexpected security result code' &&
              current.details is int &&
              (current.details as int).abs() <= 999999
          ? current.details
          : null;
      causes.last['message'] =
          'Platform operation failed (code ${current.code}'
          "${status == null ? '' : ', status $status'})";
      if (status != null) causes.last['status'] = status;
    }
    current = switch (current) {
      DiagnosticFailureCause(:final diagnosticCause) => diagnosticCause,
      PdsMutationAmbiguousException(:final diagnosticCause) ||
      PdsMutationUnresolvedException(:final diagnosticCause) => diagnosticCause,
      ApiException(:final details) => details.cause,
      DioException(:final error) => error,
      ProviderException(:final exception) => exception,
      _ => null,
    };
  }
  if (current != null) {
    if (causes.length == 8) causes.removeLast();
    causes.add({
      'type': 'DiagnosticOmission',
      'message': '[OMITTED: cyclic or excess causes]',
    });
  }
  return causes;
}

/// Select structural framework failures, never widget dumps or arbitrary
/// ErrorSummary prose (which can contain text supplied by the user).
String selectedFrameworkFailure(FlutterError error) {
  for (final node in error.diagnostics.whereType<ErrorSummary>()) {
    final summary = node.toDescription();
    if (summary == 'No Overlay widget found.' ||
        summary ==
            'No Overlay widget found within the closest LookupBoundary.') {
      return summary;
    }
    if (summary == 'Floating SnackBar presented off screen.') return summary;
    if (summary == 'Cannot get renderObject of inactive element.') {
      return summary;
    }
  }
  return 'Framework failure';
}

final _frame = RegExp(
  r'^#\d+\s+(.+?)\s+\((.*?):(\d+)(?::(\d+))?\)$',
);
List<Map<String, Object?>> selectedStack(StackTrace stack) {
  final frames = <Map<String, Object?>>[];
  for (final line in stack.toString().split('\n')) {
    final match = _frame.firstMatch(line.trim());
    if (match == null) {
      if (line.trim().isNotEmpty) {
        frames.add({'frame': scrubKnownDiagnosticText(line)});
      }
      continue;
    }
    final frame = <String, Object?>{
      'function': scrubKnownDiagnosticText(match[1]!),
      'file': scrubKnownDiagnosticText(
        match[2]!.replaceAll(r'\', '/').split('/').last,
      ),
      'line': int.tryParse(match[3]!),
      if (match[4] != null) 'column': int.tryParse(match[4]!),
    };
    frames.add(frame);
  }
  return frames;
}

// Some drivers parse the code from native prose. A malformed message must
// never break reporting or expose the SQL statement or its arguments.
String _databaseSummary(DatabaseException error) {
  try {
    final code = error.getResultCode();
    if (code != null && code > 0 && code <= 65535) {
      return 'SQLite failure (code $code)';
    }
  } on Object {
    // Keep the original exception and stack.
  }
  return 'SQLite failure';
}
