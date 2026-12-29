import 'package:craftsky_app/collections/collection_api.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

final Override emptyCollectionsOverride = collectionApiProvider
    .overrideWithValue(_EmptyCollections());

class _EmptyCollections extends Fake implements CollectionApi {
  @override
  Future<List<Json>> list(String did) async => const [];

  @override
  Future<Json> memberships(GalleryId id) async => const {'items': <Json>[]};
}
