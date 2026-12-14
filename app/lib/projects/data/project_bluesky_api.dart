import 'package:craftsky_app/auth/models/pending_handoff.dart';
import 'package:craftsky_app/shared/api/api_unwrap.dart';
import 'package:craftsky_app/shared/api/providers/dio_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final projectBlueskyApiProvider = Provider<ProjectBlueskyApi>(
  (ref) => ProjectBlueskyApi(ref.watch(dioProvider)),
);

final class ProjectBlueskyApi {
  const new(this._dio);

  final Dio _dio;

  Future<bool> isAuthorized() => unwrapApi(() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/v1/projects/bluesky/status',
    );
    final authorized = response.data?['authorized'];
    if (authorized is! bool) {
      throw const FormatException('Invalid Bluesky permission status');
    }
    return authorized;
  });

  Future<({Uri url, String attemptId})> authorize(String handoffMode) =>
      unwrapApi(() async {
        final response = await _dio.post<Map<String, dynamic>>(
          '/v1/projects/bluesky/authorization',
          data: {'handoffMode': handoffMode},
        );
        final raw = response.data?['authUrl'];
        final attemptId = response.data?['attemptId'];
        final uri = raw is String ? Uri.tryParse(raw) : null;
        if (uri == null ||
            uri.scheme != 'https' ||
            uri.host.isEmpty ||
            uri.userInfo.isNotEmpty ||
            uri.hasFragment ||
            !isBlueskyHandoffAttemptId(attemptId)) {
          throw const FormatException('Invalid Bluesky authorization response');
        }
        return (url: uri, attemptId: attemptId! as String);
      });
}
