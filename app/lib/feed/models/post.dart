import 'package:craftsky_app/business/models/business_profile.dart';
import 'package:craftsky_app/moderation/models/moderation_metadata.dart';
import 'package:craftsky_app/profile/models/profile_customisation.dart';
import 'package:craftsky_app/projects/models/project.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:dart_mappable/dart_mappable.dart';

part 'post.mapper.dart';

/// Wire shape for `social.craftsky.feed.post` records as returned by
/// the AppView's post endpoints. Author hydration (`{did, handle,
/// displayName, avatarCid}`) is embedded so the client can render a
/// feed without N+1 lookups.
///
/// `facets` is preserved as raw JSON (`List<Map<String, dynamic>>?`) —
/// no client code renders rich text yet, and the AppView treats facets
/// as a pass-through (lexicon-validated by the receiving PDS). A typed
/// `Facet` model lands when the richtext renderer does.
///
/// `images` carries optional post-image metadata returned by AppView for
/// rendering feed cards and full-screen galleries.
@MappableClass(
  ignoreNull: true,
  hook: PostWireHook(),
  includeCustomMappers: [
    DidMapper(),
    HandleMapper(),
    CidMapper(),
    AtUriMapper(),
    RecordKeyMapper(),
  ],
)
class Post with PostMappable {
  new({
    required String uri,
    required String cid,
    required String rkey,
    required this.text,
    required this.tags,
    required this.createdAt,
    required this.indexedAt,
    required this.author,
    required this.likeCount,
    required this.repostCount,
    required this.replyCount,
    required this.viewerHasLiked,
    required this.viewerHasReposted,
    required this.viewerHasSaved,
    required this.sponsored,
    this.editedAt,
    this.recordRevision,
    this.langs = const [],
    this.crafts,
    this.quoteCount = 0,
    this.viewerHasReplied = false,
    this.viewerSavedFolderId,
    this.images,
    this.video,
    this.facets,
    this.reply,
    this.quote,
    this.quoteView,
    this.externalImport,
    this.external,
    this.moderation,
    this.project,
    this.projectNavigation,
    this.profilePinSourceUri,
    this.availability,
    this.relationship,
  }) : uri = AtUri.parse(uri),
       cid = Cid.parse(cid),
       rkey = RecordKey.parse(rkey);

  final AtUri uri;
  final Cid cid;
  final RecordKey rkey;
  final String text;
  final List<Map<String, dynamic>>? facets;
  final List<String> tags;
  final List<String> langs;
  final List<ProjectCraft>? crafts;
  final PostReply? reply;
  final PostRef? quote;
  final QuoteView? quoteView;
  final ExternalImport? externalImport;
  final PostExternal? external;
  final DateTime createdAt;
  final DateTime indexedAt;
  final DateTime? editedAt;
  final String? recordRevision;
  final PostAuthor author;
  final int likeCount;
  final int repostCount;
  final int quoteCount;
  final int replyCount;
  final bool viewerHasLiked;
  final bool viewerHasReposted;
  final bool viewerHasReplied;
  final bool viewerHasSaved;
  final bool sponsored;
  final String? viewerSavedFolderId;
  final List<PostImage>? images;
  final PostVideo? video;
  final ModerationMetadata? moderation;
  final Project? project;
  final Map<String, dynamic>? projectNavigation;
  final AtUri? profilePinSourceUri;
  final String? availability;
  final ContentRelationship? relationship;

  bool get isProtected => availability == 'muted' || availability == 'blocked';
}

/// Self-asserted provenance supplied by the public post record.
///
/// It is presentation metadata only and does not verify ownership of an
/// account on the named service.
@MappableClass()
class ExternalImport with ExternalImportMappable {
  const new({required this.source});

  final String source;

  bool get isInstagram => source == 'instagram';
}

@MappableClass(ignoreNull: true, includeCustomMappers: [CidMapper()])
class PostExternal with PostExternalMappable {
  const new({
    required this.uri,
    required this.title,
    required this.description,
    this.thumb,
  });

  final String uri;
  final String title;
  final String description;
  final PostExternalThumb? thumb;
}

@MappableClass(includeCustomMappers: [CidMapper()])
class PostExternalThumb with PostExternalThumbMappable {
  new({
    required String cid,
    required this.mime,
    required this.size,
    required this.url,
  }) : cid = Cid.parse(cid);

  final Cid cid;
  final String mime;
  final int size;
  final String url;
}

class PostWireHook extends MappingHook {
  const new();

  @override
  Object? beforeDecode(Object? value) {
    if (value is! Map<String, dynamic>) return value;
    final normalized = value['langs'] == null
        ? <String, dynamic>{...value, 'langs': <String>[]}
        : value;
    if (normalized.containsKey('viewerHasSaved') &&
        normalized['viewerHasSaved'] is! bool) {
      throw const FormatException('viewerHasSaved must be a boolean');
    }
    if (normalized['viewerSavedFolderId'] != null &&
        normalized['viewerSavedFolderId'] is! String) {
      throw const FormatException('viewerSavedFolderId must be a string');
    }
    final availability = normalized['availability'];
    if (availability != 'muted' && availability != 'blocked') {
      return normalized;
    }
    return <String, dynamic>{
      'uri':
          value['uri'] ??
          'at://did:plc:unavailable/social.craftsky.feed.post/unavailable',
      'cid': 'unavailable',
      'rkey': 'unavailable',
      'text': '',
      'tags': <String>[],
      'langs': <String>[],
      'createdAt': '1970-01-01T00:00:00.000Z',
      'indexedAt': '1970-01-01T00:00:00.000Z',
      'author': const {
        'did': 'did:plc:unavailable',
        'handle': 'unavailable.invalid',
      },
      'likeCount': 0,
      'repostCount': 0,
      'quoteCount': 0,
      'replyCount': 0,
      'viewerHasLiked': false,
      'viewerHasReposted': false,
      'viewerHasReplied': false,
      'viewerHasSaved': false,
      'viewerSavedFolderId': null,
      'sponsored': false,
      ...normalized,
    };
  }
}

@MappableClass()
class ContentRelationship with ContentRelationshipMappable {
  const new({required this.state, required this.revealable});

  final String state;
  final bool revealable;
}

/// Compact one-level preview for quoted content. The AppView owns visibility
/// policy and sends stable states so quote posts can remain renderable when the
/// target is unavailable.
@MappableClass(ignoreNull: true)
class QuoteView with QuoteViewMappable {
  const new({required this.state, this.revealable, this.post});

  final String state;
  final bool? revealable;
  final QuotePreviewPost? post;
}

@MappableClass(
  ignoreNull: true,
  includeCustomMappers: [AtUriMapper(), CidMapper()],
)
class QuotePreviewPost with QuotePreviewPostMappable {
  new({
    required String uri,
    required String cid,
    required this.text,
    required this.author,
    required this.createdAt,
    required this.sponsored,
    this.editedAt,
    this.recordRevision,
    this.images,
    this.video,
    this.project,
    this.externalImport,
    this.external,
  }) : uri = AtUri.parse(uri),
       cid = Cid.parse(cid);

  final AtUri uri;
  final Cid cid;
  final String text;
  final PostAuthor author;
  final DateTime createdAt;
  final DateTime? editedAt;
  final String? recordRevision;
  final bool sponsored;
  final List<PostImage>? images;
  final PostVideo? video;
  final Project? project;
  final ExternalImport? externalImport;
  final PostExternal? external;
}

@MappableClass(ignoreNull: true, includeCustomMappers: [CidMapper()])
class PostImage with PostImageMappable {
  new({
    required String cid,
    required this.mime,
    required this.size,
    required this.alt,
    this.aspectRatio,
    this.thumb,
    this.fullsize,
  }) : cid = Cid.parse(cid);

  final Cid cid;
  final String mime;
  final int size;
  final String alt;
  final PostImageAspectRatio? aspectRatio;
  final String? thumb;
  final String? fullsize;
}

@MappableClass()
class PostImageAspectRatio with PostImageAspectRatioMappable {
  const new({required this.width, required this.height});

  final int width;
  final int height;
}

@MappableClass(ignoreNull: true, includeCustomMappers: [CidMapper()])
class PostVideo with PostVideoMappable {
  new({
    required String cid,
    required this.mime,
    required this.size,
    this.alt,
    this.aspectRatio,
    this.playlist,
    this.thumbnail,
    this.captions = const [],
  }) : cid = Cid.parse(cid);

  final Cid cid;
  final String mime;
  final int size;
  final String? alt;
  final PostImageAspectRatio? aspectRatio;
  final String? playlist;
  final String? thumbnail;
  final List<PostVideoCaption> captions;
}

@MappableClass()
class PostVideoCaption with PostVideoCaptionMappable {
  const new({
    required this.lang,
    required this.name,
    required this.uri,
  });

  final String lang;
  final String name;
  final String uri;
}

/// Author identity embedded in every [Post] response.
///
/// `avatar` is the display-ready URL. `avatarCid` is retained because older
/// AppView responses and notification-style payloads may still include only
/// the raw CID.
@MappableClass(
  ignoreNull: true,
  includeCustomMappers: [
    DidMapper(),
    HandleMapper(),
    CidMapper(),
    ProfileCustomisationMapper(),
  ],
)
class PostAuthor with PostAuthorMappable {
  new({
    required String did,
    required String handle,
    this.displayName,
    this.avatar,
    this.crafts = const [],
    this.accountType,
    String? avatarCid,
    this.muted,
    this.blocking,
    this.blockedBy,
    this.customisation = ProfileCustomisation.defaults,
  }) : did = Did.parse(did),
       handle = Handle.parse(handle),
       avatarCid = avatarCid == null ? null : Cid.parse(avatarCid);

  final Did did;
  final Handle handle;
  final String? displayName;
  final String? avatar;
  final List<String> crafts;
  final AccountType? accountType;

  bool get isBusiness => accountType == AccountType.business;
  final Cid? avatarCid;
  final bool? muted;
  final bool? blocking;
  final bool? blockedBy;
  final ProfileCustomisation customisation;

  bool get hasViewerState =>
      muted != null || blocking != null || blockedBy != null;
}

/// `(uri, cid)` reference to another atproto record. Used for reply
/// roots/parents and embedded quotes.
@MappableClass(includeCustomMappers: [AtUriMapper(), CidMapper()])
class PostRef with PostRefMappable {
  new({required String uri, required String cid})
    : uri = AtUri.parse(uri),
      cid = Cid.parse(cid);
  final AtUri uri;
  final Cid cid;
}

/// Reply target, lexicon-shaped.
@MappableClass()
class PostReply with PostReplyMappable {
  const new({required this.root, required this.parent});
  final PostRef root;
  final PostRef parent;
}
