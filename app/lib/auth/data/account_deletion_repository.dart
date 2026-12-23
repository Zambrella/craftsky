import 'package:craftsky_app/shared/api/api_unwrap.dart';
import 'package:dio/dio.dart';

final class AccountDeletionIntent {
  const new({
    required this.jobId,
    required this.authUrl,
    required this.confirmationDid,
    required this.expiresAt,
  });

  factory fromMap(Map<String, dynamic> map) => AccountDeletionIntent(
    jobId: _requiredString(map, 'jobId'),
    authUrl: Uri.parse(_requiredString(map, 'authUrl')),
    confirmationDid: _requiredString(map, 'confirmationDid'),
    expiresAt: DateTime.parse(_requiredString(map, 'expiresAt')).toUtc(),
  );

  final String jobId;
  final Uri authUrl;
  final String confirmationDid;
  final DateTime expiresAt;

  @override
  String toString() => 'AccountDeletionIntent(<redacted>)';
}

final class AccountDeletionApiClient {
  const new(this._dio);

  final Dio _dio;

  Future<AccountDeletionIntent> createIntent({bool nativeSession = false}) =>
      unwrapApi(() async {
        final response = await _dio.post<Map<String, dynamic>>(
          '/v1/account-deletion/intents',
          data: nativeSession ? {'nativeSession': true} : null,
        );
        return AccountDeletionIntent.fromMap(response.data!);
      });

  Future<void> accept({
    required String jobId,
    required String reauthProof,
    required String confirmationDid,
  }) => unwrapApi(() async {
    await _dio.post<void>(
      '/v1/account-deletions/$jobId',
      data: {
        'reauthProof': reauthProof,
        'confirmationDid': confirmationDid,
      },
    );
  });

  Future<void> cancelIntent({required String jobId}) => unwrapApi(() async {
    await _dio.delete<void>('/v1/account-deletion/intents/$jobId');
  });
}

String _requiredString(Map<String, dynamic> map, String key) {
  final value = map[key];
  if (value is! String || value.isEmpty) {
    throw FormatException('Invalid $key');
  }
  return value;
}
