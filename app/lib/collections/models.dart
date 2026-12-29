typedef Json = Map<String, dynamic>;
List<Json> rows(Json? data, [String field = 'items']) =>
    (data?[field] as List? ?? const []).cast<Json>();
String recordKey(String uri) => uri.split('/').last;

typedef GalleryId = ({String did, String rkey});

/// Typed views keep unknown record fields intact when editing externally
/// authored collections.
extension type CollectionSummary(Json json) {
  String get key => json['rkey'] as String;
  String get name => json['name'] as String;
  String? get revision => json['cid'] as String?;
  bool get containsProject => json['contains'] == true;
  CollectionMedia? get cover => switch (json['cover']) {
    final Json data => CollectionMedia(data),
    _ => null,
  };
}

extension type ProjectCollection(Json json) {
  CollectionSummary get summary => CollectionSummary(json);
  String? get description => json['description'] as String?;
  String? get handle => json['handle'] as String?;
  int get count => json['count'] as int? ?? 0;
  bool get editable => json['record'] != null;
  Json get record => json['record'] as Json;
  Iterable<CollectionTile> get tiles => rows(json).map(CollectionTile.new);
  Iterable<CollectionEntry> get entries =>
      rows(record).map(CollectionEntry.new);

  Json withMembership(String make, {required bool include}) {
    final updated = {
      ...record,
      'items': [
        for (final entry in entries)
          if (entry.make != make) entry.json,
        if (include) {'make': make},
      ],
    };
    if (!include && (updated['cover'] as Json?)?['make'] == make) {
      updated.remove('cover');
    }
    return updated;
  }
}

extension type CollectionEntry(Json json) {
  String get make => json['make'] as String;
  CollectionPhoto? get photo => switch (json['photo']) {
    final Json data => CollectionPhoto(data),
    _ => null,
  };
}

extension type CollectionPhoto(Json json) {
  String get source => json['source'] as String;
  String get image => json['image'] as String;
}

extension type CollectionTile(Json json) {
  String get makeUri => json['makeUri'] as String;
  String? get title => json['title'] as String?;
  String get postUri => json['postUri'] as String;
  CollectionMedia? get media => switch (json['media']) {
    final Json data => CollectionMedia(data),
    _ => null,
  };
}

extension type CollectionMedia(Json json) {
  String get source => json['source'] as String;
  bool get video => json['video'] == true;
  Json get image => json['image'] as Json;
  String get thumbnail => image['thumb'] as String;
  String get fullsize => image['fullsize'] as String;
  String get cid => image['cid'] as String;
  String? get alt => image['alt'] as String?;
  double get ratio {
    final size = image['aspectRatio'] as Json?;
    return ((size?['width'] as num?) ?? 1) / ((size?['height'] as num?) ?? 1);
  }

  CollectionPhoto get photo =>
      CollectionPhoto({'source': recordKey(source), 'image': cid});
}

extension type CollectionPublicationTarget(Json json) {
  String get make => json['make'] as String;
  String get key => json['rkey'] as String;
  String get state => json['state'] as String;
}
