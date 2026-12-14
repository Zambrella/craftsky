import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:craftsky_app/app.dart';
import 'package:craftsky_app/app_dependencies.dart';
import 'package:craftsky_app/auth/models/active_account_initialization.dart';
import 'package:craftsky_app/auth/models/session_registry.dart' as model;
import 'package:craftsky_app/auth/providers/active_account_initialization_provider.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart';
import 'package:craftsky_app/auth/services/session_validation_coordinator.dart';
import 'package:craftsky_app/bootstrap.dart';
import 'package:craftsky_app/languages/models/language_preferences.dart';
import 'package:craftsky_app/notifications/data/notification_repository.dart';
import 'package:craftsky_app/notifications/models/foreground_notification_event.dart';
import 'package:craftsky_app/notifications/models/notification_open_event.dart';
import 'package:craftsky_app/notifications/models/notification_permission.dart';
import 'package:craftsky_app/notifications/providers/notification_repository_provider.dart';
import 'package:craftsky_app/notifications/providers/notification_service_provider.dart';
import 'package:craftsky_app/notifications/services/notification_service.dart';
import 'package:craftsky_app/service_status/providers/service_status_controller.dart';
import 'package:craftsky_app/shared/api/providers/dio_provider.dart';
import 'package:craftsky_app/shared/api/providers/error_mapping_interceptor.dart';
import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'loopback_service_status.dart';

final class CriticalJourneyHarness {
  new _({
    required this.server,
    required this.status,
    required this.storage,
    required this.notificationService,
    required this.container,
  });

  final LoopbackAppView server;
  final LoopbackServiceStatus status;
  final InMemorySessionRegistryStorage storage;
  final IntegrationNotificationService notificationService;
  final ProviderContainer container;

  static Future<CriticalJourneyHarness> start() async {
    initializeMappers();
    final preferences = await SharedPreferences.getInstance();
    await preferences.clear();

    final server = await LoopbackAppView.start();
    final status = await LoopbackServiceStatus.start();
    final storage = InMemorySessionRegistryStorage(_initialRegistry());
    final notificationService = IntegrationNotificationService();
    final newness = ZeroNotificationNewnessRepository();

    final container = ProviderContainer(
      overrides: [
        serviceStatusRepositoryProvider.overrideWithValue(status.repository),
        secureSessionRegistryStorageProvider.overrideWithValue(storage),
        sessionValidationLauncherProvider.overrideWithValue((_) async {}),
        activeAccountInitializationProvider.overrideWith((ref) async {
          final registry = await ref.watch(sessionRegistryProvider.future);
          final lease = registry.activeLease;
          if (lease == null) return null;
          return ActiveAccountInitialization(
            lease: lease,
            languagePreferences: const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
            onboardingComplete: true,
          );
        }),
        dioProvider.overrideWith((ref) {
          final registry = ref.watch(sessionRegistryProvider).requireValue;
          final activeDid = registry.activeDid;
          final token = activeDid == null
              ? null
              : registry.sessions[activeDid]?.token;
          final dio = server.client(token: token);
          ref.onDispose(() => dio.close(force: true));
          return dio;
        }),
        accountDioProvider.overrideWith((ref, account) async {
          final registry = await ref.watch(sessionRegistryProvider.future);
          final token = registry.sessions[account.did]?.token;
          final dio = server.client(token: token);
          ref.onDispose(() => dio.close(force: true));
          return dio;
        }),
        notificationServiceProvider.overrideWithValue(notificationService),
        notificationNewnessRepositoryProvider.overrideWithValue(newness),
        accountNotificationNewnessRepositoryProvider.overrideWith(
          (ref, account) async => newness,
        ),
      ],
    );

    return CriticalJourneyHarness._(
      server: server,
      status: status,
      storage: storage,
      notificationService: notificationService,
      container: container,
    );
  }

  Widget get app => UncontrolledProviderScope(
    container: container,
    child: const App(onInitializationResolved: _ignore),
  );

  Future<AppDependencies> loadPlatformDependencies() =>
      container.read(appDependenciesProvider.future);

  Future<void> close() async {
    container.dispose();
    await notificationService.shutdown();
    await server.close();
    await status.close();
  }
}

void configureCriticalJourneyPreferences() {
  SharedPreferences.setPrefix('craftsky.integration.');
}

void _ignore() {}

model.SessionRegistry _initialRegistry() {
  final registry = model.SessionRegistry.empty()
      .upsertAndActivate(
        token: 'bob-token',
        did: 'did:plc:bob',
        handle: 'bob.test',
        cachedDisplayName: 'Bob',
      )
      .upsertAndActivate(
        token: 'alice-token',
        did: 'did:plc:alice',
        handle: 'alice.test',
        cachedDisplayName: 'Alice',
      );
  return registry.saveRoutingBinding(
    registry.activeLease!.session,
    'integration-alice-binding',
  );
}

final class InMemorySessionRegistryStorage implements SessionRegistryStorage {
  new(this.value);

  model.SessionRegistry value;

  @override
  Future<model.SessionRegistry> read() async => value;

  @override
  Future<void> write(model.SessionRegistry registry) async => value = registry;
}

final class ZeroNotificationNewnessRepository
    implements NotificationNewnessRepository {
  @override
  Future<int> count() async => 0;

  @override
  Future<void> markSeen() async {}
}

final class IntegrationNotificationService implements NotificationService {
  final _opens = StreamController<NotificationOpenAttempt>.broadcast();
  bool initialized = false;

  @override
  Future<void> initialize() async => initialized = true;

  @override
  Future<void> dispose() async {}

  Future<void> shutdown() => _opens.close();

  @override
  Future<void> deleteToken() async {}

  @override
  Stream<ForegroundNotificationEvent> get foregroundEvents =>
      const Stream.empty();

  @override
  Future<NotificationPermission> getPermission() async =>
      NotificationPermission.denied;

  @override
  Future<String?> getToken() async => null;

  @override
  Stream<NotificationOpenAttempt> get openedNotifications => _opens.stream;

  @override
  Future<void> openSystemNotificationSettings() async {}

  @override
  Future<NotificationPermission> requestPermission() async =>
      NotificationPermission.denied;

  @override
  Future<NotificationOpenAttempt?> takeInitialOpen() async => null;

  @override
  Stream<String> get tokenRefreshes => const Stream.empty();
}

final class RecordedRequest {
  const new({
    required this.method,
    required this.path,
    required this.authorization,
    this.body,
    this.expectedCid,
    this.operationKey,
  });

  final String method;
  final String path;
  final String? authorization;
  final Map<String, dynamic>? body;
  final String? expectedCid;
  final String? operationKey;
}

final class LoopbackAppView {
  new _(this._server);

  final HttpServer _server;
  final requests = <RecordedRequest>[];
  final createBodies = <Map<String, dynamic>>[];
  Map<String, dynamic>? _acceptedSharedProject;
  bool sharedProjectIndexed = false;
  Future<void>? createGate;
  final editBodies = <Map<String, dynamic>>[];
  bool conflictNextEdit = false;
  Map<String, dynamic>? _editedAlicePost;
  int _editVersion = 0;

  static Future<LoopbackAppView> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final appView = LoopbackAppView._(server);
    server.listen(appView._handle);
    return appView;
  }

  String get baseUrl => 'http://${_server.address.address}:${_server.port}';

  Dio client({String? token}) => Dio(
    BaseOptions(
      baseUrl: baseUrl,
      headers: {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      },
    ),
  )..interceptors.add(const ErrorMappingInterceptor());

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    Map<String, dynamic>? body;
    if (request.method != 'GET' && request.method != 'HEAD') {
      final source = await utf8.decoder.bind(request).join();
      if (source.isNotEmpty) {
        body = jsonDecode(source) as Map<String, dynamic>;
      }
    }
    final authorization = request.headers.value(
      HttpHeaders.authorizationHeader,
    );
    requests.add(
      RecordedRequest(
        method: request.method,
        path: request.uri.path,
        authorization: authorization,
        body: body,
        expectedCid: request.headers.value('If-Match'),
        operationKey: request.headers.value('Idempotency-Key'),
      ),
    );

    if (request.method == 'POST' && request.uri.path == '/v1/posts') {
      await createGate;
    }
    if (request.method == 'GET' &&
        request.uri.path == '/v1/posts/did:plc:alice/alice-created/comments' &&
        !sharedProjectIndexed) {
      request.response
        ..statusCode = HttpStatus.notFound
        ..headers.contentType = ContentType.json
        ..write(jsonEncode({'error': 'post_not_found'}));
      await request.response.close();
      return;
    }
    if (request.method == 'PATCH' &&
        request.uri.path == '/v1/posts/did:plc:alice/alice-read' &&
        conflictNextEdit) {
      conflictNextEdit = false;
      request.response
        ..statusCode = HttpStatus.conflict
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'error': 'pds_record_conflict',
            'message': 'Post changed',
            'requestId': 'loopback-conflict',
          }),
        );
      await request.response.close();
      return;
    }
    final response = switch ((
      request.method,
      request.uri.path,
    )) {
      ('GET', '/v1/feed/timeline') => _timeline(authorization),
      ('POST', '/v1/posts') => _createPost(body!, authorization),
      ('GET', '/v1/posts/did:plc:alice/alice-read/edit') => _editSeed(),
      ('GET', '/v1/posts/did:plc:alice/alice-read') => _alicePost(),
      ('GET', '/v1/posts/did:plc:alice/alice-created/comments') => {
        'post': _acceptedSharedProject,
        'comments': {'items': <dynamic>[]},
        'sort': 'oldest',
      },
      ('PATCH', '/v1/posts/did:plc:alice/alice-read') => _editPost(body!),
      ('GET', '/v1/profiles/me') => _profileForToken(authorization),
      ('GET', '/v1/projects/bluesky/status') => {'authorized': true},
      ('GET', '/v1/facets/mentions')
          when request.uri.queryParameters['q'] == 'bob' =>
        {
          'items': [
            {
              'did': 'did:plc:bob',
              'handle': 'bob.test',
              'displayName': 'Bob the knitter',
              'avatar': null,
            },
          ],
        },
      ('GET', '/v1/facets/mentions/resolve')
          when request.uri.queryParameters['handle'] == 'bob.test' =>
        {'did': 'did:plc:bob'},
      ('GET', '/v1/facets/hashtags')
          when request.uri.queryParameters['q'] == 'sock' =>
        {
          'items': [
            {'tag': 'SockKnitting', 'postCount': 12},
          ],
        },
      ('GET', '/v1/profiles/me/project-suggestions') => <String, dynamic>{
        'items': [_socksTarget()],
      },
      ('GET', '/v1/posts/did:plc:alice/socks-update/project-update-source') =>
        <String, dynamic>{
          'source': _socksTarget(),
          'update': {
            'makeUri': _socksMakeUri,
            'previousUri': _socksUpdateUri,
          },
          'project': {
            'common': {
              'title': 'Birch socks',
              'craftType': 'social.craftsky.feed.defs#knitting',
              'status': 'social.craftsky.feed.defs#finished',
            },
          },
        },
      ('GET', '/v1/chat/status') => <String, dynamic>{
        'generation': 0,
        'enabled': false,
        'pushEnabled': false,
        'state': 'disabled',
        'capabilities': {
          'canRead': false,
          'canSend': false,
          'canReport': false,
          'canSetPolicy': false,
        },
      },
      ('GET', final path) when path.startsWith('/v1/profiles/@') =>
        _profileResponse(path),
      ('GET', '/v1/scheduled-posts') => <String, dynamic>{
        'items': <dynamic>[],
      },
      _ => <String, dynamic>{'items': <dynamic>[]},
    };

    request.response
      ..statusCode = request.method == 'POST'
          ? HttpStatus.created
          : HttpStatus.ok
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(response));
    await request.response.close();
  }

  Map<String, dynamic> _timeline(String? authorization) {
    final account = authorization == 'Bearer bob-token' ? 'bob' : 'alice';
    final post = account == 'alice'
        ? _alicePost()
        : _post(
            did: 'did:plc:$account',
            handle: '$account.test',
            rkey: '$account-read',
            text: '${_title(account)} timeline',
          );
    return {
      'items': [
        {'itemKey': 'post:${post['uri']}', 'post': post},
      ],
    };
  }

  Map<String, dynamic> _alicePost() =>
      _editedAlicePost ??
      _post(
        did: 'did:plc:alice',
        handle: 'alice.test',
        rkey: 'alice-read',
        text: 'Alice timeline',
      );

  static const _socksMakeUri =
      'at://did:plc:alice/social.craftsky.feed.post/socks-root';
  static const _socksUpdateUri =
      'at://did:plc:alice/social.craftsky.feed.post/socks-update';

  Map<String, dynamic> _socksTarget() => {
    'postRef': {
      'uri': _socksUpdateUri,
      'did': 'did:plc:alice',
      'rkey': 'socks-update',
    },
    'makeUri': _socksMakeUri,
    'displayName': 'Birch socks',
    'craftType': 'social.craftsky.feed.defs#knitting',
    'status': 'social.craftsky.feed.defs#finished',
    'publishedAt': '2026-12-01T10:00:00Z',
  };

  Map<String, dynamic> _editSeed() {
    final post = _alicePost();
    return {
      'post': post,
      'baseCid': post['cid'],
      'recordRevision': '3aaaaaaaaaaa2',
      'editable': {
        'text': post['text'],
        'sponsored': post['sponsored'],
        'langs': post['langs'],
      },
    };
  }

  Map<String, dynamic> _editPost(Map<String, dynamic> body) {
    editBodies.add(body);
    _editVersion++;
    final changes = body['changes']! as Map<String, dynamic>;
    final post = {
      ..._alicePost(),
      ...changes,
      'cid': 'bafyedit$_editVersion',
      'editedAt': '2026-10-26T12:00:00.000Z',
      'editTimeSource': 'confirmed',
      'recordRevision': '3aaaaaaaaaaa3',
    };
    _editedAlicePost = post;
    return {
      'post': post,
      'acceptedCid': post['cid'],
      'changed': true,
      'projectionPending': false,
      'editedAt': post['editedAt'],
      'editTimeSource': 'confirmed',
      'recordRevision': '3aaaaaaaaaaa3',
    };
  }

  Map<String, dynamic> _createPost(
    Map<String, dynamic> body,
    String? authorization,
  ) {
    createBodies.add(body);
    final account = authorization == 'Bearer bob-token' ? 'bob' : 'alice';
    final post = _post(
      did: 'did:plc:$account',
      handle: '$account.test',
      rkey: '$account-created',
      text: body['text']! as String,
      langs: (body['langs']! as List<dynamic>).cast<String>(),
    );
    if (body['project'] case final Map<String, dynamic> project) {
      post['project'] = project;
    }
    if (body.containsKey('blueskyCrossPost')) {
      final project = post['project'] as Map<String, dynamic>;
      final common = project['common'] as Map<String, dynamic>;
      _acceptedSharedProject = {
        ...post,
        'project': {
          ...project,
          'common': {...common, 'title': 'Indexed Birch socks'},
        },
      };
      post['blueskyCrossPost'] = {'status': 'posted'};
    }
    return post;
  }

  Map<String, dynamic> _profileForToken(String? authorization) {
    final account = authorization == 'Bearer bob-token' ? 'bob' : 'alice';
    return _profile(account, _title(account));
  }

  Map<String, dynamic> _profileResponse(String path) {
    if (path.endsWith('/posts') ||
        path.endsWith('/comments') ||
        path.endsWith('/projects')) {
      return {'items': <Map<String, dynamic>>[]};
    }
    final encoded = path.substring('/v1/profiles/@'.length);
    final identifier = Uri.decodeComponent(encoded);
    if (identifier == 'did:plc:notified') {
      return _profile('notified', 'Notified Maker');
    }
    final account = identifier.contains('bob') ? 'bob' : 'alice';
    return _profile(account, _title(account));
  }

  static String _title(String account) =>
      '${account[0].toUpperCase()}${account.substring(1)}';

  static Map<String, dynamic> _profile(String account, String displayName) => {
    'did': 'did:plc:$account',
    'handle': '$account.test',
    'displayName': displayName,
    'description': 'Deterministic integration profile',
    'crafts': ['sewing'],
  };

  static Map<String, dynamic> _post({
    required String did,
    required String handle,
    required String rkey,
    required String text,
    List<String> langs = const ['en'],
  }) => {
    'uri': 'at://$did/social.craftsky.feed.post/$rkey',
    'cid': 'bafy$rkey',
    'rkey': rkey,
    'text': text,
    'langs': langs,
    'tags': <String>[],
    'likeCount': 0,
    'repostCount': 0,
    'replyCount': 0,
    'viewerHasLiked': false,
    'viewerHasReposted': false,
    'viewerHasSaved': false,
    'sponsored': false,
    'viewerHasReplied': false,
    'createdAt': '2026-09-17T10:00:00.000Z',
    'indexedAt': '2026-09-17T10:00:01.000Z',
    'author': {'did': did, 'handle': handle, 'displayName': _title(handle[0])},
  };
}
