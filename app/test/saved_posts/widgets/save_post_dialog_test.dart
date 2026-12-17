import 'dart:async';

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/session_registry.dart';
import 'package:craftsky_app/auth/providers/secure_token_storage.dart';
import 'package:craftsky_app/bootstrap.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/saved_posts/data/saved_post_repository.dart';
import 'package:craftsky_app/saved_posts/models/saved_post.dart';
import 'package:craftsky_app/saved_posts/models/saved_post_folder.dart';
import 'package:craftsky_app/saved_posts/providers/saved_post_folders_provider.dart';
import 'package:craftsky_app/saved_posts/providers/saved_post_repository_provider.dart';
import 'package:craftsky_app/saved_posts/widgets/save_post_dialog.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:craftsky_app/subscriptions/pages/subscription_page.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_access_provider.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_page_model_provider.dart';
import 'package:craftsky_app/subscriptions/subscription_build_config.dart';
import 'package:craftsky_app/subscriptions/widgets/plus_feature_lock.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/chunky_button.dart';
import 'package:craftsky_app/theme/craftsky_dialog.dart';
import 'package:craftsky_app/theme/craftsky_select_inputs.dart';
import 'package:craftsky_app/theme/craftsky_text_inputs.dart';
import 'package:craftsky_app/theme/plus_tier_icon.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/native_reference_capture.dart';

void main() {
  setUpAll(initializeMappers);

  testWidgets(
    'capture native Save dialog without saving or creating folders',
    (tester) async {
      await prepareNativeReference(tester);
      final repository = _DialogSavedPostRepository(
        folderPages: {null: const SavedPostFolderPage(items: [])},
      );
      await _pumpDialog(tester, AccountKey('did:plc:alice'), repository);
      await tester.pumpAndSettle();
      expect(repository.saveCalls, 0);
      expect(repository.createNames, isEmpty);
      await saveNativeReference(tester, 'save-post-dialog');
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(find.byType(SavePostDialog), findsNothing);
      expect(repository.saveCalls, 0);
      expect(repository.createNames, isEmpty);
    },
    skip: !const bool.fromEnvironment('CAPTURE_NATIVE_REFERENCES'),
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  group('folder-enabled save dialog', () {
    testWidgets('free saves skip folder loading and New folder opens Plus', (
      tester,
    ) async {
      final repository = _DialogSavedPostRepository(
        folderError: Exception('folders require Plus'),
      );
      await _pumpDialog(
        tester,
        AccountKey('did:plc:alice'),
        repository,
        tier: SubscriptionTier.free,
      );
      await tester.pumpAndSettle();
      expect(repository.folderCursors, isEmpty);
      expect(find.text("Folders couldn't load."), findsNothing);
      expect(find.byType(PlusTierIcon), findsOneWidget);
      await tester.tap(find.byType(PlusFeatureLock));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(SubscriptionPage), findsOneWidget);
      expect(
        tester
            .widget<SubscriptionPage>(find.byType(SubscriptionPage))
            .featureTier,
        SubscriptionTier.plus,
      );
      expect(repository.createNames, isEmpty);
      await tester.tap(find.text('Cancel').last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChunkyButton, 'Save post'));
      await tester.pumpAndSettle();
      expect(repository.saveCalls, 1);
      expect(repository.lastSavedFolderId, isNull);
      expect(repository.folderCursors, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'deleted folders clear the dialog selection for Plus accounts',
      (tester) async {
        final account = AccountKey('did:plc:alice');
        final repository = _DialogSavedPostRepository(
          folderPages: {
            null: SavedPostFolderPage(items: [_folder('folder-1', 'Ideas')]),
          },
        );
        await _pumpDialog(tester, account, repository);
        await tester.pumpAndSettle();
        final selector = find.byType(CraftskySingleSelectInput<String?>);
        tester.widget<CraftskySingleSelectInput<String?>>(selector).onChanged!(
          'folder-1',
        );
        await tester.pumpAndSettle();
        final container = ProviderScope.containerOf(
          tester.element(find.byType(SavePostDialog)),
        );
        await container
            .read(savedPostFoldersProvider(account).notifier)
            .delete('folder-1', deleteSaves: false);
        await tester.pumpAndSettle();
        expect(
          tester.widget<CraftskySingleSelectInput<String?>>(selector).value,
          isNull,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('AT-002 pages distinct folders and confirms once', (
      tester,
    ) async {
      final account = AccountKey('did:plc:alice');
      final repository = _DialogSavedPostRepository(
        folderPages: {
          null: SavedPostFolderPage(
            items: [
              _folder('folder-1', 'Ideas'),
              _folder('folder-2', 'IDEAS'),
            ],
            cursor: 'opaque/private cursor',
          ),
          'opaque/private cursor': SavedPostFolderPage(
            items: [_folder('folder-3', 'Ideas')],
          ),
        },
      )..saveCompleter = Completer<SavedPostState>();
      await _pumpDialog(tester, account, repository);
      await tester.pumpAndSettle();

      expect(find.byType(CraftskyDialog), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      final selector = find.byType(CraftskySingleSelectInput<String?>);
      expect(selector, findsOneWidget);
      expect(
        tester.widget<CraftskySingleSelectInput<String?>>(selector).value,
        isNull,
      );
      expect(
        tester
            .widget<CraftskySingleSelectInput<String?>>(selector)
            .options
            .map((option) => option.label),
        ['No folder', 'Ideas', 'IDEAS'],
      );
      expect(repository.saveCalls, 0);

      await tester.tap(find.widgetWithText(TextButton, 'Load more folders'));
      await tester.pumpAndSettle();
      expect(repository.folderCursors, [null, 'opaque/private cursor']);
      expect(
        tester
            .widget<CraftskySingleSelectInput<String?>>(selector)
            .options
            .where((option) => option.label == 'Ideas'),
        hasLength(2),
      );

      await tester.tap(find.byKey(const Key('saved-folder-select-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('saved-folder-option-folder-3')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChunkyButton, 'Save post'));
      await tester.pump();
      await tester.tap(find.byType(ChunkyButton).last);
      await tester.pump();

      expect(repository.saveCalls, 1);
      expect(repository.lastSavedFolderId, 'folder-3');
      expect(find.byType(SavePostDialog), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      repository.saveCompleter!.complete(
        SavedPostState(
          savedAt: DateTime.utc(2026, 7, 21, 15),
          folderId: 'folder-3',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SavePostDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('AT-002 folder failure leaves No folder savable', (
      tester,
    ) async {
      final account = AccountKey('did:plc:alice');
      final repository = _DialogSavedPostRepository(
        folderError: Exception('private folder failure'),
      );
      await _pumpDialog(tester, account, repository);
      await tester.pumpAndSettle();

      expect(find.text("Folders couldn't load."), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('No folder'), findsOneWidget);
      expect(find.textContaining('private folder failure'), findsNothing);
      expect(find.byType(SearchBar), findsNothing);

      await tester.tap(find.widgetWithText(ChunkyButton, 'Save post'));
      await tester.pumpAndSettle();
      expect(repository.saveCalls, 1);
      expect(repository.lastSavedFolderId, isNull);
    });

    testWidgets('AT-002 creates a folder independently and keeps it selected', (
      tester,
    ) async {
      final account = AccountKey('did:plc:alice');
      final repository = _DialogSavedPostRepository(
        folderPages: {null: const SavedPostFolderPage(items: [])},
        createdFolder: _folder('created-id', 'Fresh ideas'),
      );
      await _pumpDialog(tester, account, repository);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'New folder'));
      await tester.pump();
      expect(find.byType(CraftskyTextInput), findsOneWidget);
      expect(
        tester
            .getSize(
              find.byKey(const Key('saved-folder-create-spacing')),
            )
            .height,
        16,
      );
      await tester.enterText(find.byType(TextField), '  Fresh ideas  ');
      await tester.tap(find.widgetWithText(ChunkyButton, 'Create folder'));
      await tester.pumpAndSettle();

      expect(repository.createNames, ['Fresh ideas']);
      expect(find.byType(TextField), findsNothing);
      expect(find.text('Fresh ideas'), findsOneWidget);
      expect(
        tester
            .widget<CraftskySingleSelectInput<String?>>(
              find.byType(CraftskySingleSelectInput<String?>),
            )
            .value,
        'created-id',
      );

      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(repository.saveCalls, 0);
      expect(repository.createNames, hasLength(1));
    });

    testWidgets('AT-002 create failure stays editable with safe error', (
      tester,
    ) async {
      final account = AccountKey('did:plc:alice');
      final repository = _DialogSavedPostRepository(
        folderPages: {null: const SavedPostFolderPage(items: [])},
        createError: Exception('folder-name-private-sentinel'),
      );
      await _pumpDialog(tester, account, repository);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'New folder'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Ideas');
      await tester.tap(find.widgetWithText(ChunkyButton, 'Create folder'));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsOneWidget);
      expect(
        find.text("That folder couldn't be created. Try again."),
        findsOneWidget,
      );
      expect(find.textContaining('folder-name-private-sentinel'), findsNothing);
      expect(find.byType(SavePostDialog), findsOneWidget);
    });

    testWidgets(
      'IT-008 retries a failed folder mutation restart from page one',
      (
        tester,
      ) async {
        final account = AccountKey('did:plc:alice');
        final repository = _RestartRetryRepository();
        await _pumpDialog(tester, account, repository);
        await tester.pumpAndSettle();

        await tester.tap(find.widgetWithText(TextButton, 'New folder'));
        await tester.pump();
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
      },
    );

    testWidgets('UT-010 canceled folder creation stays silent and editable', (
      tester,
    ) async {
      final account = AccountKey('did:plc:alice');
      final repository = _DialogSavedPostRepository(
        folderPages: {null: const SavedPostFolderPage(items: [])},
        createError: const ApiCanceled(),
      );
      await _pumpDialog(tester, account, repository);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'New folder'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Ideas');
      await tester.tap(find.widgetWithText(ChunkyButton, 'Create folder'));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
      expect(
        find.text("That folder couldn't be created. Try again."),
        findsNothing,
      );
      expect(find.byType(SavePostDialog), findsOneWidget);
    });

    testWidgets('UT-010 hides Retry for a non-retryable folder failure', (
      tester,
    ) async {
      final account = AccountKey('did:plc:alice');
      final repository = _DialogSavedPostRepository(
        folderError: const ApiBadRequest('validation_failed'),
      );
      await _pumpDialog(tester, account, repository);
      await tester.pumpAndSettle();

      expect(find.text("Folders couldn't load."), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Retry'), findsNothing);
      expect(find.text('No folder'), findsOneWidget);
    });

    testWidgets('long folder lists use a scrollable selector without search', (
      tester,
    ) async {
      final account = AccountKey('did:plc:alice');
      final repository = _DialogSavedPostRepository(
        folderPages: {
          null: SavedPostFolderPage(
            items: [
              for (var index = 1; index <= 6; index++)
                _folder('folder-$index', 'Folder $index'),
            ],
          ),
        },
      );
      await _pumpDialog(tester, account, repository);
      await tester.pumpAndSettle();

      expect(
        find.byType(CraftskySingleSelectInput<String?>),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('saved-folder-search-input')),
        findsNothing,
      );

      await tester.tap(find.byKey(const Key('saved-folder-select-button')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('saved-folder-options-panel')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('saved-folder-option-folder-1')),
        findsOneWidget,
      );
      await tester.drag(
        find.byKey(const Key('saved-folder-options-panel')),
        const Offset(0, -240),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('saved-folder-option-folder-6')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('saved-folder-option-folder-6')));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<CraftskySingleSelectInput<String?>>(
              find.byType(CraftskySingleSelectInput<String?>),
            )
            .value,
        'folder-6',
      );
    });
  }, skip: !subscriptionsEnabled);

  testWidgets(
    'beta saves without loading folders and explains New folder',
    (
      tester,
    ) async {
      final account = AccountKey('did:plc:alice');
      final repository = _DialogSavedPostRepository(
        folderError: Exception('private folder failure'),
      );
      await _pumpDialog(tester, account, repository);
      await tester.pumpAndSettle();

      expect(repository.folderCursors, isEmpty);
      expect(find.text("Folders couldn't load."), findsNothing);
      final selector = find.byType(CraftskySingleSelectInput<String?>);
      expect(selector, findsOneWidget);
      expect(
        tester
            .widget<CraftskySingleSelectInput<String?>>(selector)
            .options
            .map((option) => option.label),
        ['No folder'],
      );
      expect(find.byType(CraftskyTextInput), findsNothing);
      final lock = find.byType(PlusFeatureLock);
      expect(lock, findsOneWidget);
      expect(
        tester
            .widget<Opacity>(
              find.descendant(of: lock, matching: find.byType(Opacity)),
            )
            .opacity,
        0.72,
      );

      await tester.tap(lock);
      await tester.pumpAndSettle();
      expect(find.text('New folder is coming soon'), findsOneWidget);
      expect(find.byType(CraftskyTextInput), findsNothing);
      expect(repository.createNames, isEmpty);

      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChunkyButton, 'Save post'));
      await tester.pumpAndSettle();
      expect(repository.saveCalls, 1);
      expect(repository.lastSavedFolderId, isNull);
      expect(find.byType(SavePostDialog), findsNothing);
    },
    skip: subscriptionsEnabled,
  );
}

Future<void> _pumpDialog(
  WidgetTester tester,
  AccountKey account,
  SavedPostRepository repository, {
  SubscriptionTier tier = SubscriptionTier.plus,
}) => tester
    .pumpWidget(
      NativeReferenceFrame(
        child: ProviderScope(
          overrides: [
            // This override belongs to the test harness root ProviderScope.
            // ignore: riverpod_lint/scoped_providers_should_specify_dependencies
            secureSessionRegistryStorageProvider.overrideWithValue(
              _RegistryStorage(
                SessionRegistry.empty().upsertAndActivate(
                  token: 'test-token',
                  did: account.did.value,
                  handle: 'test.craftsky.social',
                ),
              ),
            ),
            // These overrides belong to the test harness root ProviderScope.
            // ignore: riverpod_lint/scoped_providers_should_specify_dependencies
            subscriptionAccessProvider.overrideWith(
              (ref, lease) async => SubscriptionAccess(
                did: lease.account.did,
                effectiveTier: tier,
                givesAccess: tier != SubscriptionTier.free,
                assignedTier: tier == SubscriptionTier.free ? null : tier,
              ),
            ),
            // This override belongs to the test harness root ProviderScope.
            // ignore: riverpod_lint/scoped_providers_should_specify_dependencies
            subscriptionPageModelProvider.overrideWith(
              (ref) => Completer<SubscriptionPageModel>().future,
            ),
            // This override belongs to the test harness's root ProviderScope.
            // ignore: riverpod_lint/scoped_providers_should_specify_dependencies
            accountSavedPostRepositoryProvider(
              account,
            ).overrideWith((ref) async => repository),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) => FilledButton(
                  onPressed: () => showSavePostDialog(
                    context,
                    account: account,
                    post: _post(),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ),
    )
    .then((_) async {
      await tester.tap(find.text('Open'));
      await tester.pump();
    });

SavedPostFolder _folder(String id, String name) => SavedPostFolder(
  id: id,
  name: name,
  createdAt: DateTime.utc(2026, 7, 21),
  updatedAt: DateTime.utc(2026, 7, 21),
);

Post _post() => PostMapper.fromMap({
  'uri': 'at://did:plc:author/social.craftsky.feed.post/dialog',
  'cid': 'bafydialog',
  'rkey': 'dialog',
  'text': 'Save this post.',
  'tags': <String>[],
  'likeCount': 0,
  'repostCount': 0,
  'quoteCount': 0,
  'replyCount': 0,
  'viewerHasLiked': false,
  'viewerHasReposted': false,
  'viewerHasReplied': false,
  'viewerHasSaved': false,
  'sponsored': false,
  'viewerSavedFolderId': null,
  'createdAt': '2026-07-21T10:00:00.000Z',
  'indexedAt': '2026-07-21T10:00:01.000Z',
  'author': {
    'did': 'did:plc:author',
    'handle': 'author.craftsky.social',
  },
});

final class _DialogSavedPostRepository implements SavedPostRepository {
  new({
    this.folderPages = const {},
    this.folderError,
    this.createdFolder,
    this.createError,
  });

  final Map<String?, SavedPostFolderPage> folderPages;
  final Exception? folderError;
  final SavedPostFolder? createdFolder;
  final Exception? createError;
  final List<String?> folderCursors = [];
  final List<String> createNames = [];
  Completer<SavedPostState>? saveCompleter;
  int saveCalls = 0;
  String? lastSavedFolderId;

  @override
  Future<SavedPostState> save(
    Post post, {
    required String? folderId,
    bool clearFolder = false,
  }) {
    saveCalls++;
    lastSavedFolderId = folderId;
    return saveCompleter?.future ??
        Future.syncValue(
          SavedPostState(
            savedAt: DateTime.utc(2026, 7, 21),
            folderId: folderId,
          ),
        );
  }

  @override
  Future<SavedPostFolderPage> listFolders({String? cursor, int? limit}) async {
    folderCursors.add(cursor);
    if (folderError case final error?) throw error;
    return folderPages[cursor] ?? const SavedPostFolderPage(items: []);
  }

  @override
  Future<SavedPostFolder> createFolder(String name) async {
    createNames.add(name);
    if (createError case final error?) throw error;
    return createdFolder!;
  }

  @override
  Future<void> unsave(Post post) => throw UnimplementedError();

  @override
  Future<SavedPostPage> list({
    required SavedPostScope scope,
    required SavedPostSort sort,
    String? cursor,
    int? limit,
  }) => throw UnimplementedError();

  @override
  Future<SavedPostFolder> renameFolder(String folderId, String name) =>
      throw UnimplementedError();

  @override
  Future<void> deleteFolder(
    String folderId, {
    required bool deleteSaves,
  }) async {}
}

final class _RestartRetryRepository implements SavedPostRepository {
  int folderCalls = 0;

  @override
  Future<SavedPostFolderPage> listFolders({String? cursor, int? limit}) async {
    folderCalls++;
    if (folderCalls == 2) throw StateError('restart failed');
    return folderCalls == 1
        ? const SavedPostFolderPage(items: [])
        : SavedPostFolderPage(items: [_folder('created', 'Created')]);
  }

  @override
  Future<SavedPostFolder> createFolder(String name) async =>
      _folder('created', 'Created');

  @override
  Future<SavedPostState> save(
    Post post, {
    required String? folderId,
    bool clearFolder = false,
  }) async => SavedPostState(
    savedAt: DateTime.utc(2026, 7, 21),
    folderId: folderId,
  );

  @override
  Future<void> unsave(Post post) => throw UnimplementedError();

  @override
  Future<SavedPostPage> list({
    required SavedPostScope scope,
    required SavedPostSort sort,
    String? cursor,
    int? limit,
  }) => throw UnimplementedError();

  @override
  Future<SavedPostFolder> renameFolder(String folderId, String name) =>
      throw UnimplementedError();

  @override
  Future<void> deleteFolder(
    String folderId, {
    required bool deleteSaves,
  }) => throw UnimplementedError();
}

final class _RegistryStorage implements SessionRegistryStorage {
  new(this.registry);
  SessionRegistry registry;
  @override
  Future<SessionRegistry> read() async => registry;
  @override
  Future<void> write(SessionRegistry value) async {
    registry = value;
  }
}
