import 'package:craftsky_app/collections/models.dart';
import 'package:craftsky_app/shared/api/api_unwrap.dart';
import 'package:craftsky_app/shared/api/pds_mutation_contract.dart';
import 'package:craftsky_app/shared/api/providers/dio_provider.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;

export 'package:craftsky_app/collections/models.dart';

String _segment(String value) => Uri.encodeComponent(value);

final Provider<CollectionApi> collectionApiProvider = Provider(
  (ref) => CollectionApi(ref.watch(dioProvider)),
);
final FutureProviderFamily<List<Json>, String> collectionListProvider =
    FutureProvider.autoDispose.family<List<Json>, String>(
      (ref, did) => ref.watch(collectionApiProvider).list(did),
    );

final FutureProviderFamily<Json, GalleryId> collectionProvider = FutureProvider
    .autoDispose
    .family<Json, GalleryId>(
      (ref, id) => ref.watch(collectionApiProvider).get(id),
    );

class CollectionApi {
  const new(this.client);
  final Dio client;
  String path(GalleryId id) =>
      '/v1/collections/${_segment(id.did)}/${_segment(id.rkey)}';
  Future<Json> _read(String path, [Json? query]) => unwrapApi(
    () async => (await client.get<Json>(path, queryParameters: query)).data!,
  );
  Future<Json> get(GalleryId id) => _get(id, 'gallery');
  Future<Json> editView(GalleryId id) => _get(id, 'edit');
  Future<Json> _get(GalleryId id, String view) async {
    final first = await _read(path(id), {'view': view});
    final items = [...rows(first)];
    var cursor = first['cursor'] as String?;
    while (cursor != null && cursor.isNotEmpty) {
      final next = await _read(path(id), {'cursor': cursor});
      final batch = rows(next);
      if (next['did'] != first['did'] ||
          next['rkey'] != first['rkey'] ||
          batch.isEmpty ||
          items.length + batch.length > 200) {
        throw const FormatException('Invalid collection page');
      }
      items.addAll(batch);
      cursor = next['cursor'] as String?;
    }
    return {...first, 'items': items}..remove('cursor');
  }

  Future<Json> memberships(GalleryId id) async {
    final all = <Json>[];
    String? cursor;
    Json? project;
    var pending = <Json>[];
    do {
      final page = await _read('/v1/profiles/${_segment(id.did)}/collections', {
        'post': id.rkey,
        'cursor': ?cursor,
      });
      all.addAll(rows(page));
      pending = rows(page, 'pending');
      project ??= page['project'] as Json?;
      cursor = page['cursor'] as String?;
    } while (cursor != null && cursor.isNotEmpty);
    return {'items': all, 'project': ?project, 'pending': pending};
  }

  Future<void> resolve(GalleryId id, String make, String action) async {
    await unwrapApi(
      () => client.post<void>(
        '${path(id)}/publication',
        data: {'make': make, 'action': action},
      ),
    );
  }

  Future<List<Json>> list(String did) async {
    final all = <Json>[];
    String? cursor;
    do {
      final page = await _read('/v1/profiles/${_segment(did)}/collections', {
        'cursor': ?cursor,
      });
      all.addAll(rows(page));
      cursor = page['cursor'] as String?;
    } while (cursor != null && cursor.isNotEmpty);
    return all;
  }

  Future<Json> choices(String q, String? cursor) => _read(
    '/v1/profiles/me/project-suggestions',
    {'q': q, 'cursor': ?cursor, 'forCollection': 'true'},
  );
  Future<Json?> write({required String operation, Json? old, Json? record}) =>
      unwrapPdsMutationApi(() async {
        final remove = record == null;
        if (remove && old == null) throw ArgumentError('Missing collection');
        final response = await client.request<Object?>(
          old == null
              ? '/v1/collections'
              : path((did: old['did'] as String, rkey: old['rkey'] as String)),
          data: record,
          options: Options(
            method: remove
                ? 'DELETE'
                : old == null
                ? 'POST'
                : 'PUT',
            headers: {
              'Idempotency-Key': operation,
              if (old != null) 'If-Match': old['cid'],
            },
          ),
        );
        return parsePdsMutationResponse<Json?>(
          response,
          requireEmptyNoContent: remove,
          accepted: (data) {
            if (remove) return null;
            if (data is! Json ||
                data['rkey'] is! String ||
                data['cid'] is! String ||
                data['did'] is! String) {
              throw const FormatException('Invalid collection response');
            }
            return data;
          },
        );
      });
}
