import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/projects/models/project_relationships.dart';
import 'package:craftsky_app/shared/api/api_unwrap.dart';
import 'package:craftsky_app/shared/api/providers/dio_provider.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final projectRelationshipsApiProvider = Provider<ProjectRelationshipsApi>(
  (ref) => ProjectRelationshipsApi(ref.watch(dioProvider)),
);

final class ProjectRelationshipsApi {
  const new(this._dio);

  final Dio _dio;

  Future<ProjectTargetPage> suggestions(
    String query, {
    String? cursor,
    bool includePost = false,
  }) => unwrapApi(() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/v1/profiles/me/project-suggestions',
      queryParameters: {
        'q': query,
        'limit': 20,
        'cursor': ?cursor,
        if (includePost) 'includePost': true,
      },
    );
    final data = response.data!;
    return (
      items: (data['items']! as List)
          .cast<Map<Object?, Object?>>()
          .map(ProjectTarget.fromMap)
          .toList(),
      cursor: data['cursor'] as String?,
    );
  });

  Future<ProjectTarget> linkTarget(ProjectPostAddress post) =>
      unwrapApi(() async {
        final response = await _dio.get<Map<String, dynamic>>(
          '${_path(post)}/project-link-target',
        );
        return ProjectTarget.fromMap(response.data!);
      });

  Future<Set<AtUri>> resolveLinkedMakes(Set<ProjectPostAddress> posts) async {
    final makes = await Future.wait(posts.map(_resolveLinkedMake));
    return makes.nonNulls.toSet();
  }

  Future<AtUri?> _resolveLinkedMake(ProjectPostAddress post) async {
    try {
      return (await linkTarget(post)).makeUri;
    } on Object {
      // AppView remains authoritative when an eligibility check is unavailable.
      return null;
    }
  }

  Future<ProjectUpdateSeed> updateSource(
    ProjectPostAddress post, {
    CancelToken? cancelToken,
  }) => unwrapApi(() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '${_path(post)}/project-update-source',
      cancelToken: cancelToken,
    );
    return ProjectUpdateSeed.fromMap(response.data!);
  });

  Future<ProjectHistoryPage> history(
    ProjectPostAddress post, {
    required ProjectHistoryDirection direction,
    String? cursor,
    CancelToken? cancelToken,
  }) => unwrapApi(() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '${_path(post)}/project-history',
      queryParameters: {
        'direction': direction.name,
        'limit': 3,
        'cursor': ?cursor,
      },
      cancelToken: cancelToken,
    );
    final data = response.data!;
    return (
      items: [
        for (final item
            in (data['items']! as List).cast<Map<Object?, Object?>>())
          (
            post: PostMapper.fromMap(
              (item['post']! as Map).cast<String, dynamic>(),
            ),
            isProjectUpdate: item['kind'] == 'projectUpdate',
          ),
      ],
      cursor: data['cursor'] as String?,
    );
  });

  static String _path(ProjectPostAddress post) =>
      '/v1/posts/${post.did.value}/${post.rkey.value}';
}
