import 'package:at_primitives/record_key.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/models/post_uri.dart';
import 'package:craftsky_app/projects/models/project.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';

typedef ProjectPostAddress = ({AtUri uri, Did did, RecordKey rkey});

const maxLinkedProjects = 10;

ProjectPostAddress projectPostAddressFromMap(Map<Object?, Object?> map) => (
  uri: AtUri.parse(map['uri']! as String),
  did: Did.parse(map['did']! as String),
  rkey: RecordKey.parse(map['rkey']! as String),
);

String projectPostPermalink(ProjectPostAddress post) => Uri.https(
  'app.craftsky.social',
  '/posts/${post.did.value}/${post.rkey.value}',
).toString();

final _projectPostPermalinkPattern = RegExp(
  r'^([a-zA-Z]+)://([^/?#]+)/posts/([^/?#]+)/([^/?#]+)$',
);

ProjectPostAddress? projectPostAddressFromPermalink(String link) {
  final match = _projectPostPermalinkPattern.firstMatch(link);
  if (match == null ||
      match.end != link.length ||
      match[1]!.toLowerCase() != 'https' ||
      !const {'app.craftsky.social', 'app.craftsky.social:443'}.contains(
        match[2]!.toLowerCase(),
      )) {
    return null;
  }
  try {
    final did = Did.parse(Uri.decodeComponent(match[3]!));
    final key = Uri.decodeComponent(match[4]!);
    ensureValidRecordKey(key);
    final rkey = RecordKey.parse(key);
    return (
      uri: AtUri.parse(
        'at://${did.value}/social.craftsky.feed.post/${rkey.value}',
      ),
      did: did,
      rkey: rkey,
    );
  } on Object {
    return null;
  }
}

final class ProjectUpdateSource {
  const new({required this.makeUri, required this.previousUri});

  factory fromMap(Map<Object?, Object?> map) => ProjectUpdateSource(
    makeUri: AtUri.parse(map['makeUri']! as String),
    previousUri: AtUri.parse(map['previousUri']! as String),
  );

  final AtUri makeUri;
  final AtUri previousUri;

  Map<String, Object?> toMap() => {
    'makeUri': makeUri.value,
    'previousUri': previousUri.value,
  };

  ProjectPostAddress get previousPost {
    final parts = parseCraftskyPostUri(previousUri);
    if (parts == null) {
      throw const FormatException('Invalid project update source');
    }
    return (
      uri: previousUri,
      did: Did.parse(parts.did),
      rkey: RecordKey.parse(parts.rkey),
    );
  }
}

final class ProjectTarget {
  const new({
    required this.post,
    required this.makeUri,
    required this.displayName,
    this.thumbnailUrl,
    this.status,
    this.summaryPost,
  });

  factory fromMap(Map<Object?, Object?> map) {
    final thumbnail = map['thumbnail'] as Map<Object?, Object?>?;
    final summaryPost = map['post'] as Map?;
    return ProjectTarget(
      post: projectPostAddressFromMap(map['postRef']! as Map<Object?, Object?>),
      makeUri: AtUri.parse(map['makeUri']! as String),
      displayName: map['displayName']! as String,
      thumbnailUrl:
          thumbnail?['thumb'] as String? ??
          thumbnail?['fullsize'] as String? ??
          thumbnail?['url'] as String?,
      status: map['status'] as String?,
      summaryPost: summaryPost == null
          ? null
          : PostMapper.fromMap(summaryPost.cast<String, dynamic>()),
    );
  }

  final ProjectPostAddress post;
  final AtUri makeUri;
  final String displayName;
  final String? thumbnailUrl;
  final String? status;
  final Post? summaryPost;
}

typedef ProjectTargetPage = ({List<ProjectTarget> items, String? cursor});

final class ProjectUpdateSeed {
  const new({
    required this.source,
    required this.update,
    required this.project,
  });

  factory fromMap(Map<String, dynamic> map) => ProjectUpdateSeed(
    source: ProjectTarget.fromMap(map['source']! as Map),
    update: ProjectUpdateSource.fromMap(map['update']! as Map),
    project: ProjectMapper.fromMap(map['project']! as Map<String, dynamic>),
  );

  final ProjectTarget source;
  final ProjectUpdateSource update;
  final Project project;
}

typedef ProjectHistoryItem = ({Post post, bool isProjectUpdate});
typedef ProjectHistoryPage = ({List<ProjectHistoryItem> items, String? cursor});

enum ProjectHistoryDirection { newer, older }
