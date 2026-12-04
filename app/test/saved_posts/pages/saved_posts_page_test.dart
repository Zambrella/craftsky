import 'dart:async';

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/bootstrap.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/saved_posts/data/saved_post_repository.dart';
import 'package:craftsky_app/saved_posts/models/saved_post.dart';
import 'package:craftsky_app/saved_posts/models/saved_post_folder.dart';
import 'package:craftsky_app/saved_posts/pages/saved_posts_page.dart';
import 'package:craftsky_app/saved_posts/providers/saved_post_repository_provider.dart';
import 'package:craftsky_app/saved_posts/widgets/saved_post_sort_button.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/widgets/craftsky_skeleton.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_access_provider.dart';
import 'package:craftsky_app/subscriptions/subscription_build_config.dart';
import 'package:craftsky_app/subscriptions/widgets/plus_feature_lock.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/chunky_button.dart';
import 'package:craftsky_app/theme/yarn_refresh_scroll_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sliver_tools/sliver_tools.dart';

import '../../fakes/auth_session_fakes.dart';

void main() {
  setUpAll(initializeMappers);

  testWidgets(
    'AT-006 Free saved posts are flat including retained folder posts',
    (tester) async {
      final repository = _OverviewRepository(
        folders: SavedPostFolderPage(items: [_folder('folder-a', 'Ideas')]),
        unfiled: SavedPostPage(
          items: [
            _item('root'),
            _item('foldered').copyWith(folderId: 'folder-a'),
          ],
        ),
      );
      await _pump(tester, repository, tier: SubscriptionTier.free);
      await tester.pumpAndSettle();
      expect(find.text('root'), findsOneWidget);
      expect(find.text('foldered'), findsOneWidget);
      expect(find.text('Ideas'), findsNothing);
      expect(repository.lastScope?.kind, SavedPostScopeKind.all);
      expect(repository.folderCalls, 0);
    },
  );

  testWidgets('AT-004 renders folders before the Unfiled collection', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final repository = _OverviewRepository(
      folders: SavedPostFolderPage(
        items: [_folder('folder-a', 'Ideas'), _folder('folder-b', 'Later')],
      ),
      unfiled: SavedPostPage(items: [_item('saved-row')]),
    );
    await _pump(tester, repository);
    await tester.pumpAndSettle();

    expect(find.text('Saved posts'), findsOneWidget);
    expect(find.text('Folders'), findsOneWidget);
    expect(
      tester.getSemantics(find.text('Folders')).getSemanticsData().headingLevel,
      2,
    );
    expect(
      tester.getSemantics(find.text('Unfiled')).getSemanticsData().headingLevel,
      2,
    );
    expect(find.text('Ideas'), findsOneWidget);
    expect(find.text('Later'), findsOneWidget);
    expect(find.text('Unfiled'), findsOneWidget);
    expect(find.text('saved-row'), findsOneWidget);
    expect(find.byType(MultiSliver), findsNWidgets(2));
    expect(find.byType(SliverPinnedHeader), findsNWidgets(2));
    expect(
      find.descendant(
        of: find.byType(SliverPinnedHeader),
        matching: find.byType(ColoredBox),
      ),
      findsNWidgets(2),
    );
    expect(
      tester.getTopLeft(find.text('Later')).dy,
      lessThan(tester.getTopLeft(find.text('Unfiled')).dy),
    );
    expect(find.textContaining(RegExp(r'\d+ posts')), findsNothing);
    semantics.dispose();
  });

  testWidgets('AT-004 shows full empty state only when both sections empty', (
    tester,
  ) async {
    await _pump(
      tester,
      _OverviewRepository(
        folders: const SavedPostFolderPage(items: []),
        unfiled: const SavedPostPage(items: []),
      ),
    );
    expect(find.byType(CraftskySkeletonList), findsOneWidget);
    expect(find.byType(ManagementRowSkeleton), findsWidgets);
    await tester.pumpAndSettle();

    expect(find.text('Nothing saved yet'), findsOneWidget);
    expect(find.text('Unfiled'), findsNothing);
  });

  for (final tier in [SubscriptionTier.free, SubscriptionTier.plus]) {
    testWidgets('continues beyond a hidden first page for ${tier.name}', (
      tester,
    ) async {
      await _pump(
        tester,
        _OverviewRepository(
          folders: const SavedPostFolderPage(items: []),
          unfiled: const SavedPostPage(items: [], cursor: 'next'),
          nextPosts: SavedPostPage(items: [_item('Visible save')]),
        ),
        tier: tier,
      );
      await tester.pumpAndSettle();
      expect(find.text('Nothing saved yet'), findsNothing);

      await tester.tap(find.widgetWithText(TextButton, 'Load more'));
      await tester.pumpAndSettle();

      expect(find.text('Visible save'), findsOneWidget);
      expect(find.text('Load more'), findsNothing);
    });
  }

  testWidgets('skeletonizes only the unresolved overview section', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final repository = _PartialLoadingRepository();
    await _pump(tester, repository, disableAnimations: true);
    for (var pump = 0; pump < 20 && repository.folderCalls == 0; pump++) {
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(repository.folderCalls, 1);
    expect(find.byType(CraftskySkeletonSliverList), findsOneWidget);
    expect(find.bySemanticsLabel('Loading'), findsOneWidget);
    repository.folders.complete(
      SavedPostFolderPage(items: [_folder('folder-a', 'Ideas')]),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ideas'), findsOneWidget);
    expect(find.byType(CraftskySkeletonSliverList), findsOneWidget);
    expect(find.byType(ManagementRowSkeleton), findsWidgets);

    repository.unfiled.complete(const SavedPostPage(items: []));
    await tester.pumpAndSettle();

    expect(find.byType(CraftskySkeletonSliverList), findsNothing);
    expect(find.text('Ideas'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('IT-008 refreshes a fully empty overview into hierarchy', (
    tester,
  ) async {
    final repository = _OverviewRefreshRepository();
    await _pump(tester, repository);
    await tester.pumpAndSettle();

    expect(find.text('Nothing saved yet'), findsOneWidget);
    expect(find.byType(YarnRefreshScrollView), findsOneWidget);

    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, 320),
      1000,
    );
    await tester.pumpAndSettle();

    expect(find.text('Nothing saved yet'), findsNothing);
    expect(find.text('Ideas'), findsOneWidget);
    expect(find.text('refreshed-unfiled'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Ideas')).dy,
      lessThan(tester.getTopLeft(find.text('Unfiled')).dy),
    );
    expect(repository.folderCalls, 2);
    expect(repository.unfiledCalls, 2);
  });

  testWidgets('AT-007 creates a folder from the overview action', (
    tester,
  ) async {
    final repository = _OverviewRepository(
      folders: const SavedPostFolderPage(items: []),
      unfiled: const SavedPostPage(items: []),
    )..createdFolder = _folder('created-id', 'Fresh ideas');
    await _pump(tester, repository);
    await tester.pumpAndSettle();

    await tester.tap(
      find.ancestor(
        of: find.byTooltip('New folder'),
        matching: find.byType(PlusFeatureLock),
      ),
    );
    await tester.pumpAndSettle();
    if (subscriptionsEnabled) {
      await tester.enterText(find.byType(TextField), '  Fresh ideas  ');
      await tester.tap(find.widgetWithText(ChunkyButton, 'Create folder'));
      await tester.pumpAndSettle();
      expect(repository.createNames, ['Fresh ideas']);
      expect(find.text('Fresh ideas'), findsOneWidget);
    } else {
      expect(find.text('Folders is coming soon'), findsOneWidget);
      expect(repository.createNames, isEmpty);
    }
  });

  testWidgets(
    'IT-008 retains overview scroll across folder mutation',
    (
      tester,
    ) async {
      final repository = _OverviewRepository(
        folders: SavedPostFolderPage(
          items: [
            for (var i = 0; i < 18; i++) _folder('folder-$i', 'Folder $i'),
          ],
        ),
        unfiled: const SavedPostPage(items: []),
      )..createdFolder = _folder('created-id', 'Created while scrolled');
      await _pump(tester, repository);
      await tester.pumpAndSettle();

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -320));
      await tester.pumpAndSettle();
      final before = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position
          .pixels;
      expect(before, greaterThan(0));

      await tester.tap(find.byTooltip('New folder'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Created while scrolled');
      await tester.tap(find.widgetWithText(ChunkyButton, 'Create folder'));
      await tester.pumpAndSettle();

      final after = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position
          .pixels;
      expect(after, before);
      expect(tester.takeException(), isNull);
    },
    skip: !subscriptionsEnabled,
  );

  testWidgets('IT-008 overview retries a failed folder restart', (
    tester,
  ) async {
    final repository = _OverviewRestartRetryRepository();
    await _pump(tester, repository);
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('New folder'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Created');
    await tester.tap(find.widgetWithText(ChunkyButton, 'Create folder'));
    await tester.pumpAndSettle();

    expect(repository.folderCalls, 2);
    expect(find.text('Created'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Retry'), findsOneWidget);

    await tester.tap(find.widgetWithText(TextButton, 'Retry'));
    await tester.pumpAndSettle();

    expect(repository.folderCalls, 3);
    expect(find.widgetWithText(TextButton, 'Retry'), findsNothing);
    expect(find.text('Created'), findsOneWidget);
  }, skip: !subscriptionsEnabled);

  testWidgets('IT-008 overview sort changes only the Unfiled resource', (
    tester,
  ) async {
    final repository = _OverviewSortRepository();
    await _pump(tester, repository);
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.text('newer')).dy,
      lessThan(tester.getTopLeft(find.text('older')).dy),
    );
    final folderTop = tester.getTopLeft(find.text('Ideas')).dy;

    await tester.tap(find.byType(SavedPostSortButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oldest').last);
    await tester.pumpAndSettle();

    expect(
      tester.getTopLeft(find.text('older')).dy,
      lessThan(tester.getTopLeft(find.text('newer')).dy),
    );
    expect(tester.getTopLeft(find.text('Ideas')).dy, folderTop);
    expect(repository.sortCalls, [SavedPostSort.newest, SavedPostSort.oldest]);
  });

  testWidgets('IT-008 Unfiled hides Retry for non-retryable failure', (
    tester,
  ) async {
    final repository = _OverviewIncrementalErrorRepository();
    await _pump(tester, repository);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextButton, 'Load more'));
    await tester.pumpAndSettle();

    expect(find.text('confirmed'), findsOneWidget);
    expect(find.text("Saved posts couldn't load."), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Retry'), findsNothing);
  });

  testWidgets('IT-008 later folder pages remain above Unfiled', (
    tester,
  ) async {
    final repository = _OverviewPagedFoldersRepository();
    await _pump(tester, repository);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(TextButton, 'Load more folders'));
    await tester.pumpAndSettle();

    expect(find.text('Ideas'), findsOneWidget);
    expect(find.text('Later'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Later')).dy,
      lessThan(tester.getTopLeft(find.text('Unfiled')).dy),
    );
    expect(repository.folderCursors, [null, 'next-folders']);
  });
}

Future<void> _pump(
  WidgetTester tester,
  SavedPostRepository repository, {
  bool disableAnimations = false,
  SubscriptionTier tier = SubscriptionTier.plus,
}) => tester.pumpWidget(
  ProviderScope(
    overrides: [
      authSessionProvider.overrideWith(SignedInAuthSession.new),
      secureSessionRegistryStorageProvider.overrideWithValue(
        _SavedRegistryStorage(
          SessionRegistry.empty().upsertAndActivate(
            token: 'test-token',
            did: 'did:plc:test',
            handle: 'test.bsky.social',
          ),
        ),
      ),
      subscriptionAccessProvider.overrideWith(
        (ref, lease) async => SubscriptionAccess(
          did: Did.parse('did:plc:test'),
          effectiveTier: tier,
          givesAccess: tier != SubscriptionTier.free,
          assignedTier: tier == SubscriptionTier.free ? null : tier,
        ),
      ),
      accountSavedPostRepositoryProvider(
        AccountKey('did:plc:test'),
      ).overrideWith((ref) async => repository),
    ],
    child: MaterialApp(
      theme: AppTheme.lightThemeData,
      builder: disableAnimations
          ? (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            )
          : null,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const SavedPostsPage(),
    ),
  ),
);

SavedPostFolder _folder(String id, String name) => SavedPostFolder(
  id: id,
  name: name,
  createdAt: DateTime.utc(2026, 7, 21),
  updatedAt: DateTime.utc(2026, 7, 21),
);

SavedPostItem _item(String rkey) => SavedPostItemMapper.fromMap({
  'post': {
    'uri': 'at://did:plc:author/social.craftsky.feed.post/$rkey',
    'cid': 'bafy$rkey',
    'rkey': rkey,
    'text': rkey,
    'tags': <String>[],
    'likeCount': 0,
    'repostCount': 0,
    'quoteCount': 0,
    'replyCount': 0,
    'viewerHasLiked': false,
    'viewerHasReposted': false,
    'viewerHasReplied': false,
    'viewerHasSaved': true,
    'sponsored': false,
    'viewerSavedFolderId': null,
    'createdAt': '2026-07-21T10:00:00.000Z',
    'indexedAt': '2026-07-21T10:00:01.000Z',
    'author': {
      'did': 'did:plc:author',
      'handle': 'author.craftsky.social',
    },
  },
  'savedAt': '2026-07-21T12:00:00.000Z',
});

SavedPostItem _itemAt(String rkey, DateTime savedAt) =>
    SavedPostItemMapper.fromMap({
      'post': {
        'uri': 'at://did:plc:author/social.craftsky.feed.post/$rkey',
        'cid': 'bafy$rkey',
        'rkey': rkey,
        'text': rkey,
        'tags': <String>[],
        'likeCount': 0,
        'repostCount': 0,
        'quoteCount': 0,
        'replyCount': 0,
        'viewerHasLiked': false,
        'viewerHasReposted': false,
        'viewerHasReplied': false,
        'viewerHasSaved': true,
        'sponsored': false,
        'viewerSavedFolderId': null,
        'createdAt': '2026-07-21T10:00:00.000Z',
        'indexedAt': '2026-07-21T10:00:01.000Z',
        'author': {
          'did': 'did:plc:author',
          'handle': 'author.craftsky.social',
        },
      },
      'savedAt': savedAt.toIso8601String(),
    });

final class _OverviewRepository implements SavedPostRepository {
  new({required this.folders, required this.unfiled, this.nextPosts});

  final SavedPostFolderPage folders;
  final SavedPostPage unfiled;
  final SavedPostPage? nextPosts;
  SavedPostScope? lastScope;
  int folderCalls = 0;
  final List<String> createNames = [];
  SavedPostFolder? createdFolder;

  @override
  Future<SavedPostFolderPage> listFolders({String? cursor, int? limit}) async {
    folderCalls++;
    return folders;
  }

  @override
  Future<SavedPostPage> list({
    required SavedPostScope scope,
    required SavedPostSort sort,
    String? cursor,
    int? limit,
  }) async {
    lastScope = scope;
    return cursor == null ? unfiled : nextPosts ?? unfiled;
  }

  @override
  Future<SavedPostState> save(
    Post post, {
    required String? folderId,
    bool clearFolder = false,
  }) => throw UnimplementedError();

  @override
  Future<void> unsave(Post post) => throw UnimplementedError();

  @override
  Future<SavedPostFolder> createFolder(String name) async {
    createNames.add(name);
    return createdFolder!;
  }

  @override
  Future<SavedPostFolder> renameFolder(String folderId, String name) =>
      throw UnimplementedError();

  @override
  Future<void> deleteFolder(
    String folderId, {
    required bool deleteSaves,
  }) => throw UnimplementedError();
}

final class _PartialLoadingRepository extends Fake
    implements SavedPostRepository {
  final folders = Completer<SavedPostFolderPage>();
  final unfiled = Completer<SavedPostPage>();
  int folderCalls = 0;

  @override
  Future<SavedPostFolderPage> listFolders({String? cursor, int? limit}) {
    folderCalls++;
    return folders.future;
  }

  @override
  Future<SavedPostPage> list({
    required SavedPostScope scope,
    required SavedPostSort sort,
    String? cursor,
    int? limit,
  }) => unfiled.future;
}

final class _SavedRegistryStorage implements SessionRegistryStorage {
  new(this.registry);
  SessionRegistry registry;
  @override
  Future<SessionRegistry> read() async => registry;
  @override
  Future<void> write(SessionRegistry registry) async =>
      this.registry = registry;
}

final class _OverviewRefreshRepository implements SavedPostRepository {
  int folderCalls = 0;
  int unfiledCalls = 0;

  @override
  Future<SavedPostFolderPage> listFolders({String? cursor, int? limit}) async {
    folderCalls++;
    return folderCalls == 1
        ? const SavedPostFolderPage(items: [])
        : SavedPostFolderPage(items: [_folder('folder-a', 'Ideas')]);
  }

  @override
  Future<SavedPostPage> list({
    required SavedPostScope scope,
    required SavedPostSort sort,
    String? cursor,
    int? limit,
  }) async {
    unfiledCalls++;
    return unfiledCalls == 1
        ? const SavedPostPage(items: [])
        : SavedPostPage(items: [_item('refreshed-unfiled')]);
  }

  @override
  Future<SavedPostState> save(
    Post post, {
    required String? folderId,
    bool clearFolder = false,
  }) => throw UnimplementedError();

  @override
  Future<void> unsave(Post post) => throw UnimplementedError();

  @override
  Future<SavedPostFolder> createFolder(String name) =>
      throw UnimplementedError();

  @override
  Future<SavedPostFolder> renameFolder(String folderId, String name) =>
      throw UnimplementedError();

  @override
  Future<void> deleteFolder(
    String folderId, {
    required bool deleteSaves,
  }) => throw UnimplementedError();
}

final class _OverviewRestartRetryRepository implements SavedPostRepository {
  int folderCalls = 0;

  @override
  Future<SavedPostFolderPage> listFolders({String? cursor, int? limit}) async {
    folderCalls++;
    if (folderCalls == 2) throw StateError('restart failed');
    return folderCalls == 1
        ? SavedPostFolderPage(items: [_folder('folder-a', 'Ideas')])
        : SavedPostFolderPage(
            items: [
              _folder('created', 'Created'),
              _folder('folder-a', 'Ideas'),
            ],
          );
  }

  @override
  Future<SavedPostPage> list({
    required SavedPostScope scope,
    required SavedPostSort sort,
    String? cursor,
    int? limit,
  }) async => SavedPostPage(items: [_item('unfiled')]);

  @override
  Future<SavedPostFolder> createFolder(String name) async =>
      _folder('created', 'Created');

  @override
  Future<SavedPostState> save(
    Post post, {
    required String? folderId,
    bool clearFolder = false,
  }) => throw UnimplementedError();

  @override
  Future<void> unsave(Post post) => throw UnimplementedError();

  @override
  Future<SavedPostFolder> renameFolder(String folderId, String name) =>
      throw UnimplementedError();

  @override
  Future<void> deleteFolder(
    String folderId, {
    required bool deleteSaves,
  }) => throw UnimplementedError();
}

final class _OverviewSortRepository implements SavedPostRepository {
  final List<SavedPostSort> sortCalls = [];

  @override
  Future<SavedPostFolderPage> listFolders({String? cursor, int? limit}) async =>
      SavedPostFolderPage(items: [_folder('folder-a', 'Ideas')]);

  @override
  Future<SavedPostPage> list({
    required SavedPostScope scope,
    required SavedPostSort sort,
    String? cursor,
    int? limit,
  }) async {
    sortCalls.add(sort);
    final older = _itemAt('older', DateTime.utc(2026, 7, 20));
    final newer = _itemAt('newer', DateTime.utc(2026, 7, 21));
    return SavedPostPage(
      items: sort == SavedPostSort.newest ? [newer, older] : [older, newer],
    );
  }

  @override
  Future<SavedPostState> save(
    Post post, {
    required String? folderId,
    bool clearFolder = false,
  }) => throw UnimplementedError();

  @override
  Future<void> unsave(Post post) => throw UnimplementedError();

  @override
  Future<SavedPostFolder> createFolder(String name) =>
      throw UnimplementedError();

  @override
  Future<SavedPostFolder> renameFolder(String folderId, String name) =>
      throw UnimplementedError();

  @override
  Future<void> deleteFolder(
    String folderId, {
    required bool deleteSaves,
  }) => throw UnimplementedError();
}

final class _OverviewIncrementalErrorRepository implements SavedPostRepository {
  int listCalls = 0;

  @override
  Future<SavedPostFolderPage> listFolders({String? cursor, int? limit}) async =>
      const SavedPostFolderPage(items: []);

  @override
  Future<SavedPostPage> list({
    required SavedPostScope scope,
    required SavedPostSort sort,
    String? cursor,
    int? limit,
  }) async {
    listCalls++;
    if (cursor != null) throw const ApiBadRequest('validation_failed');
    return SavedPostPage(items: [_item('confirmed')], cursor: 'next');
  }

  @override
  Future<SavedPostState> save(
    Post post, {
    required String? folderId,
    bool clearFolder = false,
  }) => throw UnimplementedError();

  @override
  Future<void> unsave(Post post) => throw UnimplementedError();

  @override
  Future<SavedPostFolder> createFolder(String name) =>
      throw UnimplementedError();

  @override
  Future<SavedPostFolder> renameFolder(String folderId, String name) =>
      throw UnimplementedError();

  @override
  Future<void> deleteFolder(
    String folderId, {
    required bool deleteSaves,
  }) => throw UnimplementedError();
}

final class _OverviewPagedFoldersRepository implements SavedPostRepository {
  final List<String?> folderCursors = [];

  @override
  Future<SavedPostFolderPage> listFolders({String? cursor, int? limit}) async {
    folderCursors.add(cursor);
    return cursor == null
        ? SavedPostFolderPage(
            items: [_folder('folder-a', 'Ideas')],
            cursor: 'next-folders',
          )
        : SavedPostFolderPage(items: [_folder('folder-b', 'Later')]);
  }

  @override
  Future<SavedPostPage> list({
    required SavedPostScope scope,
    required SavedPostSort sort,
    String? cursor,
    int? limit,
  }) async => SavedPostPage(items: [_item('unfiled')]);

  @override
  Future<SavedPostState> save(
    Post post, {
    required String? folderId,
    bool clearFolder = false,
  }) => throw UnimplementedError();

  @override
  Future<void> unsave(Post post) => throw UnimplementedError();

  @override
  Future<SavedPostFolder> createFolder(String name) =>
      throw UnimplementedError();

  @override
  Future<SavedPostFolder> renameFolder(String folderId, String name) =>
      throw UnimplementedError();

  @override
  Future<void> deleteFolder(
    String folderId, {
    required bool deleteSaves,
  }) => throw UnimplementedError();
}
