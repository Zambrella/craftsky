import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/bootstrap.dart';
import 'package:craftsky_app/feed/models/interaction_write_response.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/models/post_comment_section.dart';
import 'package:craftsky_app/feed/models/post_page.dart';
import 'package:craftsky_app/feed/models/timeline_page.dart';
import 'package:craftsky_app/feed/pages/feed_page.dart';
import 'package:craftsky_app/feed/pages/post_thread_page.dart';
import 'package:craftsky_app/feed/providers/feed_reselect_provider.dart';
import 'package:craftsky_app/feed/providers/like_post_overlay.dart';
import 'package:craftsky_app/feed/providers/post_repository_provider.dart';
import 'package:craftsky_app/feed/providers/toggle_like_post_provider.dart';
import 'package:craftsky_app/feed/widgets/post_card.dart';
import 'package:craftsky_app/home/pages/home_page.dart';
import 'package:craftsky_app/home/pages/manage_feeds_page.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/models/language_preferences.dart';
import 'package:craftsky_app/languages/providers/language_preferences_provider.dart';
import 'package:craftsky_app/profile/models/profile.dart';
import 'package:craftsky_app/profile/providers/user_profile_provider.dart';
import 'package:craftsky_app/projects/models/project_browse_filters.dart';
import 'package:craftsky_app/projects/options/project_option.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';
import 'package:craftsky_app/projects/options/project_taxonomy.g.dart';
import 'package:craftsky_app/projects/providers/preferred_project_crafts_provider.dart';
import 'package:craftsky_app/projects/providers/project_feed_provider.dart';
import 'package:craftsky_app/projects/providers/project_repository_provider.dart';
import 'package:craftsky_app/search/models/search_sort.dart';
import 'package:craftsky_app/shared/api/providers/dio_provider.dart';
import 'package:craftsky_app/shared/api/providers/error_mapping_interceptor.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/browsing/browsing_context.dart';
import 'package:craftsky_app/shared/messaging/messenger_scope.dart';
import 'package:craftsky_app/shared/mutations/pds_record_operation_controller.dart';
import 'package:craftsky_app/shared/widgets/craft_icon.dart';
import 'package:craftsky_app/shared/widgets/craftsky_skeleton.dart';
import 'package:craftsky_app/shared/widgets/sort_menu_button.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/craftsky_card.dart';
import 'package:craftsky_app/theme/craftsky_floating_action_button.dart';
import 'package:craftsky_app/theme/craftsky_form_builder_select_fields.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/form_factor.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../fakes/auth_session_fakes.dart';
import '../../fakes/recording_messenger.dart';
import '../../feed/fakes/fake_post_repository.dart';
import '../../test_support/deterministic_pump.dart';
import '../../test_support/member_browsing_context.dart';
import '../fakes/fake_project_repository.dart';

Post _post(int index) => PostMapper.fromMap({
  'uri': 'at://did:plc:alice/social.craftsky.feed.post/project-$index',
  'cid': 'bafy_project_$index',
  'rkey': 'project-$index',
  'text': 'Project $index',
  'tags': <String>[],
  'likeCount': 0,
  'repostCount': 0,
  'replyCount': 0,
  'viewerHasLiked': false,
  'viewerHasReposted': false,
  'viewerHasSaved': false,
  'sponsored': false,
  'createdAt': '2026-05-04T18:23:45.000Z',
  'indexedAt': '2026-05-04T18:23:47.000Z',
  'author': {'did': 'did:plc:alice', 'handle': 'alice.craftsky.social'},
});

Future<void> _pumpProjects(
  WidgetTester tester,
  FakeProjectRepository repository, {
  List<ProjectOption>? craftTypes,
  Future<Profile>? profile,
  bool following = false,
  bool guest = false,
  String? source,
  FakePostRepository? timelineRepository,
  Dio? preferencesDio,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (guest) testGuestBrowsingOverride else testMemberBrowsingOverride,
        authSessionProvider.overrideWith(
          profile == null ? SignedOutAuthSession.new : SignedInAuthSession.new,
        ),
        if (profile != null)
          userProfileProvider(
            Did.parse('did:plc:test'),
            audience: testMemberBrowsingAudience,
          ).overrideWith(
            () => _TestUserProfile(profile),
          ),
        activeLanguagePreferencesProvider.overrideWith(
          (ref) => const LanguagePreferences(
            primaryLanguage: 'en',
            contentLanguages: ['en'],
          ),
        ),
        postRepositoryProvider.overrideWithValue(
          timelineRepository ??
              FakePostRepository(
                onListTimeline: ({cursor, limit}) async =>
                    const TimelinePage(items: []),
              ),
        ),
        projectRepositoryProvider.overrideWithValue(repository),
        if (craftTypes != null)
          preferredProjectCraftsProvider.overrideWithValue(craftTypes),
        if (preferencesDio != null)
          accountDioProvider(testMemberBrowsingAudience.lease.session.account)
              .overrideWith((ref) async => preferencesDio)
        else if (!guest)
          testDefaultHomeFeedPreferencesOverride,
      ],
      child: MaterialApp(
        theme: AppTheme.lightThemeData,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: HomePage(
          source: source,
          craft: following
              ? null
              : (craftTypes ?? ProjectOptionCatalogs.craftTypes).first.value
                    .split('#')
                    .last,
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(initializeMappers);

  testWidgets(
    'Home remembers the active feed through edits and opens hidden links',
    (
      tester,
    ) async {
      var reads = 0;
      var saves = 0;
      var networkReads = 0;
      var preferenceResponse = <String, Object>{
        'feedOrder': <String>[
          'extended-network',
          'following',
          'projects:knitting',
        ],
        'hiddenFeedIds': <String>[],
        'revision': 0,
      };
      final dio = Dio(
        BaseOptions(
          baseUrl: 'https://appview.example.com',
          headers: {'Content-Type': 'application/json'},
        ),
      );
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            expectSync(options.path, '/v1/home/feed-preferences');
            if (options.method == 'PUT') {
              saves++;
              final data = options.data! as Map<String, Object?>;
              expectSync(data['revision'], saves - 1);
              preferenceResponse = {
                'feedOrder': data['feedOrder']!,
                'hiddenFeedIds': data['hiddenFeedIds']!,
                'revision': saves,
              };
            } else {
              expectSync(options.method, 'GET');
              reads++;
            }
            handler.resolve(
              Response(requestOptions: options, data: preferenceResponse),
            );
          },
        ),
      );
      final router = GoRouter(
        initialLocation: '/feed',
        routes: [
          GoRoute(
            path: '/feed',
            builder: (_, state) => HomePage(
              craft: state.uri.queryParameters['craft'],
              source: state.uri.queryParameters['source'],
            ),
            routes: [
              GoRoute(
                path: 'manage',
                builder: (_, _) => const ManageFeedsPage(),
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedOutAuthSession.new),
            activeLanguagePreferencesProvider.overrideWith(
              (ref) => const LanguagePreferences(
                primaryLanguage: 'en',
                contentLanguages: ['en'],
              ),
            ),
            accountDioProvider(testMemberBrowsingAudience.lease.session.account)
                .overrideWith((ref) async => dio),
            preferredProjectCraftsProvider.overrideWithValue([
              ProjectOptionCatalogs.craftTypes.first,
            ]),
            postRepositoryProvider.overrideWithValue(
              FakePostRepository(
                onListTimeline: ({cursor, limit}) async =>
                    const TimelinePage(items: []),
                onListExtendedNetwork: ({cursor, limit}) async {
                  networkReads++;
                  return TimelinePage(
                    items: [
                      for (var i = 0; i < 20; i++)
                        TimelineItem(itemKey: 'post:$i', post: _post(i)),
                    ],
                  );
                },
              ),
            ),
            projectRepositoryProvider.overrideWithValue(
              FakeProjectRepository(
                onListProjects: ({required query, limit, cursor}) async =>
                    const PostPage(items: []),
              ),
            ),
          ],
          child: MaterialApp.router(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
          ),
        ),
      );
      await tester.pumpAndSettle();

      FeedPage activeFeed() => tester.widget<FeedPage>(
        find.byWidgetPredicate((widget) => widget is FeedPage && widget.active),
      );
      final networkScroll = find.descendant(
        of: find.byWidgetPredicate(
          (widget) => widget is FeedPage && widget.active,
        ),
        matching: find.byType(CustomScrollView),
      );
      double offset() =>
          tester.widget<CustomScrollView>(networkScroll).controller!.offset;
      expect(activeFeed().extendedNetwork, isTrue);
      await tester.drag(networkScroll, const Offset(0, -550));
      await tester.pumpAndSettle();
      final savedOffset = offset();
      expect(savedOffset, greaterThan(200));

      await tester.tap(find.byTooltip('Manage feeds'));
      await tester.pumpAndSettle();
      final save = find.widgetWithText(TextButton, 'Save');
      bool canSave() => tester.widget<TextButton>(save).onPressed != null;
      expect(
        reads,
        2,
        reason: 'The editor checks the account preferences again',
      );
      expect(canSave(), isFalse);
      final dragHandle = find.descendant(
        of: find.widgetWithText(ListTile, 'Extended network'),
        matching: find.byIcon(CraftskyIcons.reorder),
      );
      final rowHeight = tester
          .getSize(find.widgetWithText(ListTile, 'Extended network'))
          .height;
      final rowBounds = tester.getRect(
        find.widgetWithText(ListTile, 'Extended network'),
      );
      final drag = await tester.startGesture(tester.getCenter(dragHandle));
      await tester.pump(const Duration(milliseconds: 100));
      await drag.moveBy(const Offset(0, 24));
      await tester.pump(const Duration(milliseconds: 80));
      final proxy = find.byType(CraftskyCard);
      expect(proxy, findsOneWidget);
      final proxySurface = tester.getRect(
        find.descendant(of: proxy, matching: find.byType(Material)).first,
      );
      expect(proxySurface.left - rowBounds.left, greaterThanOrEqualTo(8));
      expect(rowBounds.right - proxySurface.right, greaterThanOrEqualTo(8));
      await drag.cancel();
      await tester.pumpAndSettle();
      expect(canSave(), isFalse);
      await tester.timedDrag(
        dragHandle,
        Offset(0, rowHeight),
        const Duration(milliseconds: 450),
      );
      await tester.pumpAndSettle();
      expect(saves, 0);
      expect(canSave(), isTrue);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(saves, 1);
      expect(save, findsNothing);
      expect(
        find.text('Could not save your feed settings. Try again.'),
        findsNothing,
      );
      expect(preferenceResponse['feedOrder'], [
        'following',
        'extended-network',
        'projects:knitting',
      ]);
      expect(activeFeed().extendedNetwork, isTrue);
      expect(networkReads, 1);
      expect(offset(), savedOffset);

      await tester.tap(find.byTooltip('Manage feeds'));
      await tester.pumpAndSettle();
      final networkRow = find.widgetWithText(ListTile, 'Extended network');
      final beforeHide = tester.getRect(networkRow);
      final motion = find.byKey(
        const ValueKey('feed-visibility-extended-network'),
      );
      await tester.tap(find.byTooltip('Hide Extended network'));
      await tester.pump();
      expect(tester.getRect(motion), beforeHide);
      final movingOpacity = find.descendant(
        of: motion,
        matching: find.byType(FadeTransition),
      );
      expect(tester.widget<FadeTransition>(movingOpacity).opacity.value, 1);
      await tester.pump(const Duration(milliseconds: 48));
      final departure = tester.getRect(motion);
      expect(departure.top, beforeHide.top);
      expect(departure.height, greaterThan(0));
      expect(departure.height, lessThan(beforeHide.height));
      await tester.pump(const Duration(milliseconds: 110));
      final arrival = tester.getRect(motion);
      expect(arrival.top, greaterThan(beforeHide.top));
      expect(arrival.height, greaterThan(0));
      await tester.pumpAndSettle();
      expect(motion, findsNothing);
      expect(tester.getRect(networkRow).top, arrival.top);
      expect(preferenceResponse['hiddenFeedIds'], isEmpty);
      expect(saves, 1);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('Discard changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Show Extended network'), findsOneWidget);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(preferenceResponse['hiddenFeedIds'], ['extended-network']);
      expect(
        (preferenceResponse['feedOrder']! as List<String>).last,
        'extended-network',
      );
      expect(activeFeed().extendedNetwork, isFalse);
      expect(
        find.descendant(
          of: find.byType(TabBar),
          matching: find.text('Extended network'),
        ),
        findsNothing,
      );

      router.go('/feed?source=extended-network');
      await tester.pumpAndSettle();
      expect(activeFeed().extendedNetwork, isTrue);
      expect(find.byType(TabBar), findsNothing);
      expect(
        tester.getSemantics(find.text('Following')).flagsCollection.isSelected,
        Tristate.isFalse,
      );
      await tester.tap(find.text('Following'));
      await tester.pumpAndSettle();
      expect(activeFeed().extendedNetwork, isFalse);
      router.go('/feed?source=extended-network');
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Manage feeds'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ReorderableListView>(find.byType(ReorderableListView))
            .itemCount,
        2,
      );
      expect(
        tester
            .getSemantics(find.text('Following'))
            .getSemanticsData()
            .customSemanticsActionIds,
        isNotEmpty,
      );
      expect(
        tester
            .getSemantics(find.text('Extended network'))
            .getSemanticsData()
            .customSemanticsActionIds,
        anyOf(isNull, isEmpty),
      );
      final beforeRestore = tester.getRect(networkRow);
      await tester.tap(find.byTooltip('Show Extended network'));
      await tester.pump();
      expect(tester.getRect(motion), beforeRestore);
      expect(tester.widget<FadeTransition>(movingOpacity).opacity.value, 1);
      await tester.pumpAndSettle();
      expect(preferenceResponse['hiddenFeedIds'], ['extended-network']);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(preferenceResponse['hiddenFeedIds'], isEmpty);
      expect(
        (preferenceResponse['feedOrder']! as List<String>).last,
        'extended-network',
      );
      expect(saves, 3);

      await tester.tap(find.byTooltip('Manage feeds'));
      await tester.pumpAndSettle();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 164);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpAndSettle();
      final following = find.widgetWithText(ListTile, 'Following');
      final followingOrigin = tester.getRect(following);
      await tester.tap(find.byTooltip('Hide Following'));
      await tester.pump();
      final offscreenMotion = find.byKey(
        const ValueKey('feed-visibility-following'),
      );
      expect(tester.getRect(offscreenMotion), followingOrigin);
      await tester.pump(const Duration(milliseconds: 48));
      expect(
        tester.getSize(offscreenMotion).height,
        inExclusiveRange(0, followingOrigin.height),
      );
      await tester.pumpAndSettle();
      final showFollowing = find.byTooltip('Show Following');
      expect(showFollowing.hitTestable(), findsNothing);
      await tester.drag(
        find.byType(ReorderableListView),
        const Offset(0, -140),
      );
      await tester.pumpAndSettle();
      expect(showFollowing.hitTestable(), findsOneWidget);
      expect(saves, 3);
    },
  );

  for (final source in [null, 'extended-network']) {
    testWidgets(
      'Home waits for prefs before choosing ${source ?? 'the default feed'}',
      (tester) async {
        final gate = Completer<void>();
        var timelineReads = 0;
        var extendedReads = 0;
        var projectReads = 0;
        final dio = Dio(BaseOptions(baseUrl: 'https://appview.example.com'));
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (request, handler) async {
              await gate.future;
              handler.resolve(
                Response(
                  requestOptions: request,
                  data: <String, Object>{
                    'feedOrder': [
                      'projects:knitting',
                      'following',
                      'extended-network',
                    ],
                    'hiddenFeedIds': ['following', 'extended-network'],
                    'revision': 1,
                  },
                ),
              );
            },
          ),
        );
        await _pumpProjects(
          tester,
          FakeProjectRepository(
            onListProjects: ({required query, limit, cursor}) async {
              projectReads++;
              return const PostPage(items: []);
            },
          ),
          following: true,
          source: source,
          craftTypes: [ProjectOptionCatalogs.craftTypes.first],
          preferencesDio: dio,
          timelineRepository: FakePostRepository(
            onListTimeline: ({cursor, limit}) async {
              timelineReads++;
              return const TimelinePage(items: []);
            },
            onListExtendedNetwork: ({cursor, limit}) async {
              extendedReads++;
              return const TimelinePage(items: []);
            },
          ),
        );
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.byType(TabBar), findsNothing);
        expect(find.byType(FeedPage), findsNothing);
        expect([timelineReads, extendedReads, projectReads], [0, 0, 0]);
        gate.complete();
        await tester.pumpAndSettle();
        expect(find.text('Knitting'), findsOneWidget);
        expect(timelineReads, 0);
        if (source == null) {
          expect(find.widgetWithText(TabBar, 'Knitting'), findsOneWidget);
          expect(extendedReads, 0);
          expect(projectReads, 1);
        } else {
          expect(find.byType(TabBar), findsNothing);
          expect(find.byType(FeedPage), findsOneWidget);
          expect(extendedReads, 1);
          expect(projectReads, 0);
        }
      },
    );
  }

  testWidgets(
    'Manage feeds reloads conflicting settings and prevents stale writes',
    (tester) async {
      var reads = 0;
      final revisions = <int>[];
      final firstWrite = Completer<void>();
      final dio = Dio(BaseOptions(baseUrl: 'https://appview.example.com'));
      dio.interceptors
        ..add(
          InterceptorsWrapper(
            onRequest: (request, handler) async {
              Response<Map<String, Object>> response(
                Map<String, Object> data, {
                int status = 200,
              }) => Response(
                requestOptions: request,
                data: data,
                statusCode: status,
              );
              void reject(int status, String error) => handler.reject(
                DioException.badResponse(
                  statusCode: status,
                  requestOptions: request,
                  response: response({'error': error}, status: status),
                ),
                true,
              );
              if (request.method == 'GET') {
                reads++;
                if (reads == 2) {
                  reject(503, 'unavailable');
                } else {
                  handler.resolve(
                    response({
                      'feedOrder': [
                        'following',
                        'extended-network',
                        'projects:knitting',
                      ],
                      'hiddenFeedIds': reads > 2
                          ? ['projects:knitting']
                          : <String>[],
                      'revision': reads > 2 ? 4 : 3,
                    }),
                  );
                }
                return;
              }
              final body = request.data! as Map<String, Object>;
              revisions.add(body['revision']! as int);
              if (revisions.length == 1) {
                await firstWrite.future;
                reject(409, 'home_feed_preferences_conflict');
              } else if (revisions.length == 2) {
                reject(503, 'unavailable');
              } else {
                handler.resolve(response({...body, 'revision': 5}));
              }
            },
          ),
        )
        ..add(const ErrorMappingInterceptor());
      await tester.pumpWidget(
        ProviderScope(
          retry: (_, _) => null,
          overrides: [
            testMemberBrowsingOverride,
            authSessionProvider.overrideWith(SignedOutAuthSession.new),
            accountDioProvider(testMemberBrowsingAudience.lease.session.account)
                .overrideWith((ref) async => dio),
            preferredProjectCraftsProvider.overrideWithValue([
              ProjectOptionCatalogs.craftTypes.first,
            ]),
          ],
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: child!,
            ),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push<Object?>(
                    MaterialPageRoute<Object?>(
                      builder: (_) => const ManageFeedsPage(),
                    ),
                  ),
                  child: const Text('Open feeds'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open feeds'));
      await tester.pumpAndSettle();
      VoidCallback hide(String feed) => tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (widget) =>
                  widget is IconButton && widget.tooltip == 'Hide $feed',
            ),
          )
          .onPressed!;
      final hideFollowing = hide('Following');
      final hideNetwork = hide('Extended network');
      hideFollowing();
      hideNetwork();
      await tester.pump();
      expect(revisions, isEmpty);
      expect(
        find.byKey(const ValueKey('feed-visibility-following')),
        findsNothing,
      );
      expect(find.byTooltip('Show Following'), findsOneWidget);
      expect(find.byTooltip('Show Extended network'), findsNothing);
      expect(
        tester.getCenter(find.text('Following')).dy,
        greaterThan(tester.getCenter(find.text('Knitting')).dy),
      );
      final save = find.widgetWithText(TextButton, 'Save');
      await tester.tap(save);
      await tester.pump(const Duration(milliseconds: 100));
      expect(revisions, [3]);
      expect(tester.widget<TextButton>(save).onPressed, isNull);
      expect(find.byType(ReorderableListView), findsNothing);
      firstWrite.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('This edit wasn’t saved.'), findsOneWidget);
      expect(find.text('Could not load your feed settings.'), findsOneWidget);
      expect(find.byTooltip('Hide Following'), findsNothing);
      hideNetwork();
      await tester.pumpAndSettle();
      expect(revisions, [3]);
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Show Knitting'), findsOneWidget);
      expect(find.byTooltip('Hide Following'), findsOneWidget);
      await tester.tap(find.byTooltip('Hide Extended network'));
      await tester.pumpAndSettle();
      expect(revisions, [3]);
      expect(find.byTooltip('Show Extended network'), findsOneWidget);
      expect(
        find.byTooltip('At least one feed must stay visible'),
        findsOneWidget,
      );
      expect(find.byType(ReorderableListView), findsNothing);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(revisions, [3, 4]);
      expect(
        find.text('Could not save your feed settings. Try again.'),
        findsOneWidget,
      );
      expect(find.byTooltip('Show Extended network'), findsOneWidget);
      expect(tester.widget<TextButton>(save).onPressed, isNotNull);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(revisions, [3, 4, 4]);
      expect(find.text('Open feeds'), findsOneWidget);
    },
  );

  testWidgets('Extended network retains its own rows, attribution and scroll', (
    tester,
  ) async {
    var networkReads = 0;
    var followingReads = 0;
    await _pumpProjects(
      tester,
      FakeProjectRepository(
        onListProjects: ({required query, limit, cursor}) async =>
            const PostPage(items: []),
      ),
      following: true,
      timelineRepository: FakePostRepository(
        onListTimeline: ({cursor, limit}) async {
          followingReads++;
          return const TimelinePage(items: []);
        },
        onListExtendedNetwork: ({cursor, limit}) async {
          networkReads++;
          return TimelinePage(
            items: [
              for (var i = 0; i < 30; i++)
                TimelineItem(
                  itemKey: 'network:$i',
                  post: _post(i),
                  followedBy: PostAuthor(
                    did: 'did:plc:bridge',
                    handle: 'bridge.example',
                    displayName: 'Bridge',
                  ),
                ),
            ],
          );
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(
      networkReads,
      0,
      reason: 'The network feed loads when first selected',
    );
    await tester.ensureVisible(find.text('Extended network'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Extended network'));
    await tester.pumpAndSettle();
    expect(find.text('Followed by Bridge'), findsWidgets);
    expect(find.byTooltip('Filters'), findsNothing);
    final scroll = find.descendant(
      of: find.byWidgetPredicate(
        (widget) => widget is FeedPage && widget.extendedNetwork,
      ),
      matching: find.byType(CustomScrollView),
    );
    double offset() =>
        tester.widget<CustomScrollView>(scroll).controller!.position.pixels;
    await tester.drag(scroll, const Offset(0, -1000));
    await tester.pumpAndSettle();
    final savedOffset = offset();
    expect(savedOffset, greaterThan(200));
    await tester.ensureVisible(find.text('Following'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Following'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Extended network'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Extended network'));
    await tester.pumpAndSettle();
    expect(networkReads, 1);
    expect(followingReads, 1);
    expect(offset(), closeTo(savedOffset, 0.01));

    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomePage)),
    );
    container.read(feedReselectProvider.notifier).reselect();
    await tester.pumpAndSettle();
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 0);
    expect(networkReads, 1);
    expect(followingReads, 2);
    await tester.ensureVisible(find.text('Extended network'));
    await tester.tap(find.text('Extended network'));
    await tester.pumpAndSettle();
    expect(offset(), closeTo(savedOffset, 0.01));
  });

  testWidgets('Extended network deep link opens its tab and empty state', (
    tester,
  ) async {
    await _pumpProjects(
      tester,
      FakeProjectRepository(
        onListProjects: ({required query, limit, cursor}) async =>
            const PostPage(items: []),
      ),
      following: true,
      source: 'extended-network',
      timelineRepository: FakePostRepository(
        onListTimeline: ({cursor, limit}) async =>
            const TimelinePage(items: []),
        onListExtendedNetwork: ({cursor, limit}) async =>
            const TimelinePage(items: []),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 1);
    expect(
      find.text(
        'Posts from people followed by accounts you follow will appear here.',
      ),
      findsOneWidget,
    );
    expect(find.text('Connect Instagram'), findsNothing);
  });

  testWidgets('Unknown feed source falls back to Following', (tester) async {
    await _pumpProjects(
      tester,
      FakeProjectRepository(
        onListProjects: ({required query, limit, cursor}) async =>
            const PostPage(items: []),
      ),
      following: true,
      source: 'unknown',
    );
    await tester.pumpAndSettle();
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 0);
  });

  testWidgets('Home defaults to Feed and switches contextual controls', (
    tester,
  ) async {
    var timelineReads = 0;
    final queries = <ProjectBrowseQuery>[];
    await _pumpProjects(
      tester,
      FakeProjectRepository(
        onListProjects: ({required query, limit, cursor}) async {
          queries.add(query);
          return const PostPage(items: []);
        },
      ),
      following: true,
      timelineRepository: FakePostRepository(
        onListTimeline: ({cursor, limit}) async {
          timelineReads++;
          return TimelinePage(
            items: [
              for (var i = 0; i < 30; i++)
                TimelineItem(itemKey: 'post:$i', post: _post(i)),
            ],
          );
        },
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Home'), findsOneWidget);
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 0);
    final followingTab = find.ancestor(
      of: find.text('Following'),
      matching: find.byType(Tab),
    );
    expect(followingTab, findsOneWidget);
    expect(
      find.descendant(
        of: followingTab,
        matching: find.byIcon(CraftskyIcons.people),
      ),
      findsOneWidget,
    );
    expect(find.byTooltip('New post'), findsOneWidget);
    expect(find.byTooltip('Filters'), findsNothing);
    expect(find.byType(SortMenuButton<SearchSort>), findsNothing);
    expect(timelineReads, 1);
    expect(queries, isEmpty);
    final followingScroll = find.descendant(
      of: find.byWidgetPredicate(
        (widget) => widget is FeedPage && !widget.extendedNetwork,
      ),
      matching: find.byType(CustomScrollView),
    );
    ScrollController followingController() =>
        tester.widget<CustomScrollView>(followingScroll).controller!;
    await tester.drag(followingScroll, const Offset(0, -1000));
    await tester.pumpAndSettle();
    expect(followingController().offset, greaterThan(200));
    await tester.ensureVisible(find.text('Knitting'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Knitting'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('New post'), findsNothing);
    expect(find.byTooltip('Filters'), findsOneWidget);
    final sort = find.byType(SortMenuButton<SearchSort>);
    expect(sort, findsOneWidget);
    tester
        .widget<SortMenuButton<SearchSort>>(sort)
        .onChanged(SearchSort.popular);
    await tester.pumpAndSettle();
    expect(queries.last.sort, SearchSort.popular);
    await tester.ensureVisible(find.text('Crochet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crochet'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SortMenuButton<SearchSort>>(sort).selectedValue,
      SearchSort.chronological,
    );
    await tester.ensureVisible(find.text('Knitting'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Knitting'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<SortMenuButton<SearchSort>>(sort).selectedValue,
      SearchSort.popular,
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomePage)),
    );
    final craftReads = queries.length;
    container.read(feedReselectProvider.notifier).reselect();
    await tester.pumpAndSettle();
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 0);
    expect(find.byTooltip('New post'), findsOneWidget);
    expect(
      followingController().offset,
      followingController().position.minScrollExtent,
    );
    expect(timelineReads, 2);
    expect(queries, hasLength(craftReads));
    container.read(feedReselectProvider.notifier).reselect();
    await tester.pumpAndSettle();
    expect(timelineReads, 3);
    expect(queries, hasLength(craftReads));
  });

  testWidgets('Guest Home reselection returns to and refreshes All crafts', (
    tester,
  ) async {
    final queries = <ProjectBrowseQuery>[];
    await _pumpProjects(
      tester,
      FakeProjectRepository(
        onListProjects: ({required query, limit, cursor}) async {
          queries.add(query);
          return PostPage(
            items: [
              if (query.craftTypes.isEmpty)
                for (var i = 0; i < 30; i++) _post(i),
            ],
          );
        },
      ),
      following: true,
      guest: true,
    );
    await tester.pumpAndSettle();
    expect(find.text('All crafts'), findsOneWidget);
    expect(find.byTooltip('Manage feeds'), findsNothing);
    expect(queries.single.craftTypes, isEmpty);
    final allCrafts = find.byKey(const PageStorageKey<String>('projects_tab_'));
    final scroll = tester.widget<CustomScrollView>(allCrafts).controller!;
    await tester.drag(allCrafts, const Offset(0, -1000));
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(200));

    final knitting = find.text('Knitting');
    await tester.ensureVisible(knitting);
    await tester.pumpAndSettle();
    await tester.tap(knitting);
    await tester.pumpAndSettle();
    expect(queries.last.craftTypes, [ProjectOptionCatalogs.knittingCraftToken]);
    final readsBeforeReselect = queries.length;
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomePage)),
    );
    container.read(feedReselectProvider.notifier).reselect();
    await tester.pumpAndSettle();

    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 0);
    expect(scroll.offset, scroll.position.minScrollExtent);
    expect(queries, hasLength(readsBeforeReselect + 1));
    expect(queries.last.craftTypes, isEmpty);
  });

  testWidgets('Feed retains its loaded rows and offset between craft tabs', (
    tester,
  ) async {
    var reads = 0;
    await _pumpProjects(
      tester,
      FakeProjectRepository(
        onListProjects: ({required query, limit, cursor}) async =>
            const PostPage(items: []),
      ),
      following: true,
      timelineRepository: FakePostRepository(
        onListTimeline: ({cursor, limit}) async {
          reads++;
          return TimelinePage(
            items: [
              for (var i = 0; i < 30; i++)
                TimelineItem(itemKey: 'post:$i', post: _post(i)),
            ],
          );
        },
      ),
    );
    await tester.pumpAndSettle();
    final scroll = find.descendant(
      of: find.byType(FeedPage),
      matching: find.byType(CustomScrollView),
    );
    ScrollPosition position() =>
        tester.widget<CustomScrollView>(scroll).controller!.position;
    await tester.drag(scroll, const Offset(0, -1000));
    await tester.pumpAndSettle();
    final offset = position().pixels;
    expect(offset, greaterThan(200));
    await tester.ensureVisible(find.text('Knitting'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Knitting'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Following'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Following'));
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(position().pixels, closeTo(offset, 0.01));
  });

  for (final (freshDetail, numberOfLikes) in [
    (false, 1),
    (true, 1),
    (false, 2),
    (true, 2),
  ]) {
    final detailDescription = freshDetail
        ? 'likes survive a fresh detail read'
        : 'likes survive a stale detail read';
    testWidgets(
      'issue 279: $numberOfLikes likes, $detailDescription',
      (tester) async {
        final posts = List.generate(numberOfLikes, _post);
        final post = posts.last;
        var projectReads = 0;
        var refreshed = false;
        final router = GoRouter(
          initialLocation: '/projects',
          routes: [
            GoRoute(
              path: '/projects',
              builder: (_, _) => const HomePage(craft: 'knitting'),
            ),
            GoRoute(
              path: '/posts/:did/:rkey',
              builder: (_, state) => FormFactorWidget(
                child: PostThreadPage(
                  did: Did.parse(state.pathParameters['did']!),
                  rkey: RecordKey.parse(state.pathParameters['rkey']!),
                ),
              ),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              testMemberBrowsingOverride,
              testDefaultHomeFeedPreferencesOverride,
              authSessionProvider.overrideWith(
                () => SignedInAuthSession(did: 'did:plc:alice'),
              ),
              preferredProjectCraftsProvider.overrideWithValue([
                ProjectOptionCatalogs.craftTypes.first,
              ]),
              activeLanguagePreferencesProvider.overrideWith(
                (ref) => const LanguagePreferences(
                  primaryLanguage: 'en',
                  contentLanguages: ['en'],
                ),
              ),
              // Keep overlay expiry separate from the navigation assertions.
              pdsRecordOperationControllerProvider.overrideWith((ref) {
                final controller = PdsRecordOperationController(
                  now: () => DateTime.utc(2026, 10, 29),
                  schedule: (_, _) {},
                );
                ref.onDispose(controller.reset);
                return controller;
              }),
              projectRepositoryProvider.overrideWithValue(
                FakeProjectRepository(
                  onListProjects: ({required query, limit, cursor}) async {
                    projectReads++;
                    return PostPage(
                      items: [
                        for (final item in posts)
                          if (refreshed)
                            item.copyWith(viewerHasLiked: true, likeCount: 1)
                          else
                            item,
                      ],
                    );
                  },
                ),
              ),
              postRepositoryProvider.overrideWithValue(
                FakePostRepository(
                  onLike: (did, rkey) async => InteractionWriteResponse(
                    uri: 'at://did:plc:alice/social.craftsky.feed.like/like1',
                    cid: 'bafylike',
                    rkey: 'like1',
                    subject: PostRef(uri: post.uri, cid: post.cid),
                    createdAt: DateTime.utc(2026, 10, 29),
                  ),
                  onCommentSection:
                      (did, rkey, {cursor, sort, focus, limit}) async =>
                          PostCommentSection(
                            post: post.copyWith(
                              viewerHasLiked: freshDetail,
                              likeCount: freshDetail ? 1 : 0,
                            ),
                            comments: const CommentPage(items: []),
                            sort: sort ?? CommentSort.oldest,
                          ),
                ),
              ),
            ],
            child: MessengerScope(
              messenger: RecordingMessenger(),
              child: MaterialApp.router(
                theme: AppTheme.lightThemeData,
                localizationsDelegates: appLocalizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                routerConfig: router,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final projectsElement = tester.element(find.byType(HomePage));
        final container = ProviderScope.containerOf(projectsElement);
        final controller = container.read(pdsRecordOperationControllerProvider);
        final scope = likePostMutationScopeForLease(null, post);
        for (var i = 0; i < numberOfLikes; i++) {
          await tester.tap(
            find.descendant(
              of: find.byType(PostCard).at(i),
              matching: find.byWidgetPredicate(
                (widget) => widget is Tooltip && widget.message == 'Like',
              ),
            ),
          );
          await tester.pumpAndSettle();
        }
        await tester.pumpAndSettle();
        expect(find.byIcon(CraftskyIcons.liked), findsNWidgets(numberOfLikes));
        for (final likedPost in posts) {
          expect(
            controller.overlayFor(
              likePostMutationScopeForLease(null, likedPost),
            ),
            isNotNull,
          );
        }
        expect(controller.overlayFor(scope), isNotNull);
        final readsBeforePush = projectReads;

        tester.widget<PostCard>(find.byType(PostCard).last).onOpenPost!(null);
        await tester.pumpAndSettle();
        expect(find.byType(PostThreadPage), findsOneWidget);
        expect(find.byIcon(CraftskyIcons.liked), findsOneWidget);
        expect(controller.overlayFor(scope), isNotNull);
        router.pop();
        await tester.pumpAndSettle();

        expect(
          identical(tester.element(find.byType(HomePage)), projectsElement),
          isTrue,
        );
        expect(
          identical(
            container.read(pdsRecordOperationControllerProvider),
            controller,
          ),
          isTrue,
        );
        expect(projectReads, readsBeforePush);
        // The mounted row can keep its old render until a later rebuild.
        expect(find.byIcon(CraftskyIcons.liked), findsNWidgets(numberOfLikes));
        for (final element in find.byType(PostCard).evaluate()) {
          element.markNeedsBuild();
        }
        await tester.pump();
        expect(
          find.byIcon(CraftskyIcons.liked),
          findsNWidgets(numberOfLikes),
        );
        expect(
          container.read(toggleLikePostProvider).value?.viewerHasLiked,
          isTrue,
        );
        refreshed = true;
        container.invalidate(projectFeedProvider);
        await tester.pumpAndSettle();
        expect(find.byIcon(CraftskyIcons.liked), findsNWidgets(numberOfLikes));
        // Cancel the accepted overlay's timers before the test ends.
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets('preferred tabs drive the project query and filter craft', (
    tester,
  ) async {
    final gate = Completer<Profile>();
    final requestedCrafts = <String>[];
    final repository = FakeProjectRepository(
      onListProjects: ({required query, limit, cursor}) async {
        requestedCrafts.add(query.craftTypes.single);
        return const PostPage(items: []);
      },
    );
    await _pumpProjects(
      tester,
      repository,
      profile: gate.future,
      following: true,
    );
    await tester.pumpAndSettle();
    gate.complete(
      Profile(
        did: 'did:plc:test',
        handle: 'test.bsky.social',
        crafts: ['quilting', 'sewing'],
      ),
    );
    await tester.pumpAndSettle();
    final tabs = tester.widget<TabBar>(find.byType(TabBar));
    expect(
      tabs.tabs
          .skip(2)
          .map((tab) => ((tab as Tab).child! as CraftIconLabel).label),
      [
        'Quilting',
        'Sewing',
        'Knitting',
        'Crochet',
        'Embroidery',
        if (ProjectTaxonomy.releasePhase >= 2) ...[
          'Cross-stitch',
          'Spinning',
          'Dyeing',
          'Punch Needle',
          'Macramé',
          'Weaving',
          'Felting',
        ],
      ],
    );
    expect(tabs.controller!.index, 0);
    expect(requestedCrafts, isEmpty);
    await tester.ensureVisible(find.text('Sewing'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sewing'));
    await tester.pumpAndSettle();
    expect(tabs.controller!.index, 3);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(HomePage)),
    );
    container
        .read(
          userProfileProvider(
            Did.parse('did:plc:test'),
            audience: testMemberBrowsingAudience,
          ).notifier,
        )
        .setCached(
          Profile(
            did: 'did:plc:test',
            handle: 'test.bsky.social',
            crafts: ['quilting'],
          ),
        );
    await tester.pumpAndSettle();
    expect(
      tester.widget<TabBar>(find.byType(TabBar)).controller!.index,
      2 +
          ProjectOptionCatalogs.craftTypesForPreferences(['quilting'])
              .indexWhere(
                (craft) =>
                    craft.value == ProjectOptionCatalogs.sewingCraftToken,
              ),
    );
    expect(requestedCrafts, contains(ProjectOptionCatalogs.sewingCraftToken));
    await tester.ensureVisible(find.text('Quilting'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quilting'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CraftskyFloatingActionButton, 'Filters'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Filter Quilting projects'), findsOneWidget);
  });

  testWidgets('shows three project post skeletons while initially loading', (
    tester,
  ) async {
    final gate = Completer<PostPage>();
    await _pumpProjects(
      tester,
      FakeProjectRepository(
        onListProjects: ({required query, limit, cursor}) => gate.future,
      ),
    );

    expect(
      tester
          .widget<CraftskySkeletonSliverList>(
            find.byType(CraftskySkeletonSliverList),
          )
          .itemCount,
      3,
    );
    expect(
      tester
          .widget<PostCardSkeleton>(find.byType(PostCardSkeleton).first)
          .showMedia,
      isTrue,
    );

    gate.complete(const PostPage(items: []));
    await pumpUntilAbsent(
      tester,
      find.byType(CraftskySkeletonSliverList),
      description: 'the project loading skeleton to disappear',
    );
  });

  testWidgets('shows Filters as an extended floating action', (tester) async {
    await _pumpProjects(
      tester,
      FakeProjectRepository(
        onListProjects: ({required query, limit, cursor}) async =>
            const PostPage(items: []),
      ),
    );
    await pumpUntilFound(
      tester,
      find.widgetWithText(CraftskyFloatingActionButton, 'Filters'),
      description: 'the project filters action',
    );

    expect(
      find.widgetWithText(CraftskyFloatingActionButton, 'Filters'),
      findsOneWidget,
    );
    expect(find.widgetWithText(OutlinedButton, 'Filters'), findsNothing);
    expect(CraftskyIconsBold.filter, PhosphorIconsBold.funnelSimple);
    expect(find.byIcon(CraftskyIconsBold.filter), findsOneWidget);
  });

  testWidgets('project posts offer owner delete and visitor report actions', (
    tester,
  ) async {
    final deleted = <String>[];
    final own = _post(0);
    final other = _post(1).copyWith(
      author: _post(1).author.copyWith(
        did: 'did:plc:bob',
        handle: 'bob.craftsky.social',
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          testMemberBrowsingOverride,
          testDefaultHomeFeedPreferencesOverride,
          authSessionProvider.overrideWith(
            () => SignedInAuthSession(did: 'did:plc:alice'),
          ),
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
          projectRepositoryProvider.overrideWithValue(
            FakeProjectRepository(
              onListProjects: ({required query, limit, cursor}) async =>
                  PostPage(items: [own, other]),
            ),
          ),
          postRepositoryProvider.overrideWithValue(
            FakePostRepository(
              onDelete: (did, rkey) async => deleted.add('$did/$rkey'),
            ),
          ),
        ],
        child: MessengerScope(
          messenger: RecordingMessenger(),
          child: MaterialApp(
            theme: AppTheme.lightThemeData,
            localizationsDelegates: appLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const HomePage(craft: 'knitting'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PostCard), findsNWidgets(2));

    await tester.tap(find.byTooltip('More actions').last);
    await tester.pumpAndSettle();
    expect(find.text('Report post'), findsOneWidget);
    expect(find.text('Delete post'), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('More actions').first);
    await tester.pumpAndSettle();
    expect(find.text('Delete post'), findsOneWidget);
    expect(find.text('Report post'), findsNothing);
    await tester.tap(find.text('Delete post'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(deleted, ['did:plc:alice/project-0']);
    expect(find.text('Project 0'), findsNothing);
    expect(find.text('Project 1'), findsOneWidget);
  });

  testWidgets('Embroidery filters offer independent method and style', (
    tester,
  ) async {
    await _pumpProjects(
      tester,
      FakeProjectRepository(
        onListProjects: ({required query, limit, cursor}) async =>
            const PostPage(items: []),
      ),
      craftTypes: [
        ProjectOptionCatalogs.craftTypes.singleWhere(
          (craft) => craft.value == ProjectOptionCatalogs.embroideryCraftToken,
        ),
      ],
    );
    await pumpUntilFound(
      tester,
      find.text('Filters'),
      description: 'the project filters action',
    );

    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();

    expect(find.text('Filter Embroidery projects'), findsOneWidget);
    expect(find.text('Pattern difficulty'), findsOneWidget);
    expect(find.text('Materials and style'), findsNothing);
    expect(find.text('Embroidery method'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(
            find.byKey(const Key('Embroidery style-search-input')),
          )
          .enabled,
      isTrue,
    );
    expect(find.text('Project type'), findsOneWidget);
    expect(find.text('Project subtype'), findsNothing);
  });

  testWidgets('Sewing item filters reach the feed and can be removed', (
    tester,
  ) async {
    final requests = <ProjectBrowseQuery>[];
    await _pumpProjects(
      tester,
      FakeProjectRepository(
        onListProjects: ({required query, limit, cursor}) async {
          requests.add(query);
          return const PostPage(items: []);
        },
      ),
      craftTypes: [
        ProjectOptionCatalogs.craftTypes.singleWhere(
          (craft) => craft.value == ProjectOptionCatalogs.sewingCraftToken,
        ),
      ],
    );
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();

    final typeFilter = find.byKey(const Key('Project type-select-button'));
    await tester.ensureVisible(typeFilter);
    await tester.pumpAndSettle();
    await tester.tap(typeFilter);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('Project type-search-input')),
      'Garment',
    );
    await tester.pumpAndSettle();
    final option = find.widgetWithText(CheckboxListTile, 'Garment');
    await tester.ensureVisible(option);
    await tester.tap(option);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('Project type-search-input')),
      'overalls',
    );
    await tester.pumpAndSettle();
    final dungarees = find.widgetWithText(CheckboxListTile, 'Dungarees');
    expect(
      find.descendant(of: dungarees, matching: find.text('Overalls')),
      findsOneWidget,
    );
    await tester.ensureVisible(dungarees);
    await tester.tap(dungarees);
    await tester.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Apply filters'));
    await tester.pumpAndSettle();

    final chip = find.widgetWithText(InputChip, 'Garment');
    final subtypeChip = find.widgetWithText(InputChip, 'Garment · Dungarees');
    expect(chip, findsOneWidget);
    expect(subtypeChip, findsOneWidget);
    expect(requests.last.filters.toQueryParameters(), {
      'projectItem': [
        'social.craftsky.project.defs#garment',
        'social.craftsky.project.sewing.defs#dungarees',
      ],
    });
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    CraftskySearchableMultiSelectInput<String> filter(String label) =>
        tester.widget(
          find.byWidgetPredicate(
            (widget) =>
                widget is CraftskySearchableMultiSelectInput<String> &&
                widget.label == label,
          ),
        );
    expect(filter('Project type').values, [
      'social.craftsky.project.defs#garment',
      'social.craftsky.project.sewing.defs#dungarees',
    ]);
    await tester.tap(find.widgetWithText(TextButton, 'Clear all').last);
    await tester.pumpAndSettle();
    expect(filter('Project type').values, isEmpty);
    await tester.tap(find.widgetWithIcon(IconButton, CraftskyIconsBold.close));
    await tester.pumpAndSettle();
    tester.widget<InputChip>(chip).onDeleted!();
    await tester.pumpAndSettle();
    expect(chip, findsNothing);
    expect(requests.last.filters.toQueryParameters(), {
      'projectItem': ['social.craftsky.project.sewing.defs#dungarees'],
    });
    tester.widget<InputChip>(subtypeChip).onDeleted!();
    await tester.pumpAndSettle();
    expect(requests.last.filters.toQueryParameters(), isEmpty);
  });

  testWidgets('filter sheet orders controls and nests item options', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1600);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await _pumpProjects(
      tester,
      FakeProjectRepository(
        onListProjects: ({required query, limit, cursor}) async =>
            const PostPage(items: []),
      ),
    );
    await pumpUntilFound(
      tester,
      find.text('Filters'),
      description: 'the project filters action',
    );

    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();

    CraftskySearchableMultiSelectInput<String> itemInput() => tester.widget(
      find.byWidgetPredicate(
        (widget) =>
            widget is CraftskySearchableMultiSelectInput<String> &&
            widget.label == 'Project type',
      ),
    );
    expect(find.byKey(const Key('Status-search-input')), findsOneWidget);
    expect(find.byType(ExpansionTile), findsNothing);
    expect(find.text('Pattern details'), findsNothing);
    expect(find.text('Craft details'), findsNothing);
    final positions = [
      for (final label in [
        'Status',
        'Pattern difficulty',
        'Self drafted',
        'Project type',
        'Knitting methods',
      ])
        tester.getTopLeft(find.text(label)).dy,
    ];
    expect(positions, [...positions]..sort());
    expect(find.text('Project subtype'), findsNothing);
    for (final input
        in tester.widgetList<CraftskySearchableMultiSelectInput<String>>(
          find.byType(CraftskySearchableMultiSelectInput<String>),
        )) {
      final labels = input.options
          .where((option) => option.parentValue == null)
          .map((option) => option.label)
          .toList();
      if (input.label == 'Project type') {
        expect(labels.removeLast(), 'Other');
      }
      expect(labels, [...labels]..sort());
    }

    await tester.tap(find.byKey(const Key('Project type-select-button')));
    await tester.pumpAndSettle();
    final itemOptions = itemInput().options;
    final nextGroup = itemOptions.indexWhere(
      (option) => option.parentValue == null,
      1,
    );
    Finder itemTile(int index) =>
        find.byKey(Key('Project type-option-${itemOptions[index].value}'));
    final firstGroup = itemTile(0);
    final firstChild = itemTile(1);
    final secondGroup = itemTile(nextGroup);
    final previousChild = itemTile(nextGroup - 1);
    final panel = find.byKey(const Key('Project type-options-panel'));
    expect(
      tester.getTopLeft(firstGroup).dy - tester.getTopLeft(panel).dy,
      8,
    );
    expect(
      tester.getTopLeft(firstChild).dy,
      tester.getBottomLeft(firstGroup).dy,
    );
    expect(
      tester.getTopLeft(secondGroup).dy -
          tester.getBottomLeft(previousChild).dy,
      6,
    );
    expect(
      itemOptions
          .where((option) => option.parentValue?.endsWith('#garment') ?? false)
          .map((option) => option.label),
      containsAll(['Jumper', 'Coat or jacket']),
    );
    final itemSearch = find.byKey(const Key('Project type-search-input'));
    await tester.enterText(itemSearch, 'costume');
    await tester.pumpAndSettle();
    final costume = find.widgetWithText(CheckboxListTile, 'Costume');
    expect(
      (tester.widget<CheckboxListTile>(costume).title! as Text)
          .style
          ?.fontWeight,
      FontWeight.bold,
    );
    await tester.enterText(itemSearch, 'pullover');
    await tester.pumpAndSettle();
    final jumper = find.widgetWithText(CheckboxListTile, 'Jumper');
    final garment = find.widgetWithText(CheckboxListTile, 'Garment');
    expect(garment, findsOneWidget);
    expect(
      (tester.widget<CheckboxListTile>(garment).title! as Text)
          .style
          ?.fontWeight,
      FontWeight.bold,
    );
    expect(
      (tester.widget<CheckboxListTile>(jumper).title! as Text).style,
      isNull,
    );
    expect(
      tester.getTopLeft(garment).dx,
      lessThan(tester.getTopLeft(jumper).dx),
    );
    expect(
      find.descendant(of: jumper, matching: find.text('Pullover')),
      findsOneWidget,
    );
    await tester.ensureVisible(jumper);
    await tester.tap(jumper);
    await tester.pumpAndSettle();
    expect(itemInput().values, [
      'social.craftsky.project.knitting.defs#pullover',
    ]);
    for (final retired in ['Color', 'Design', 'Yarn weight', 'Techniques']) {
      expect(find.text(retired), findsNothing);
    }
  });

  testWidgets('each active project list refreshes, including empty data', (
    tester,
  ) async {
    final calls = <String, int>{};
    await _pumpProjects(
      tester,
      FakeProjectRepository(
        onListProjects: ({required query, limit, cursor}) async {
          final craft = query.craftTypes.single;
          calls.update(craft, (count) => count + 1, ifAbsent: () => 1);
          return PostPage(
            items: craft == ProjectOptionCatalogs.knittingCraftToken
                ? [_post(calls[craft]!)]
                : const [],
          );
        },
      ),
    );
    await tester.pumpAndSettle();

    final knittingCalls = calls[ProjectOptionCatalogs.knittingCraftToken]!;
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, 400),
    );
    await tester.pumpAndSettle();
    expect(calls[ProjectOptionCatalogs.knittingCraftToken], knittingCalls + 1);

    await tester.drag(find.byType(TabBarView), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('No projects found.'), findsOneWidget);
    final crochetCalls = calls[ProjectOptionCatalogs.crochetCraftToken]!;

    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, 400),
    );
    await tester.pumpAndSettle();
    expect(calls[ProjectOptionCatalogs.crochetCraftToken], crochetCalls + 1);
  });

  testWidgets('project back-to-top follows active nonempty data', (
    tester,
  ) async {
    await _pumpProjects(
      tester,
      FakeProjectRepository(
        onListProjects: ({required query, limit, cursor}) async => PostPage(
          items:
              query.craftTypes.single ==
                  ProjectOptionCatalogs.knittingCraftToken
              ? List.generate(20, _post)
              : const [],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Back to top'), findsNothing);

    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -300),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Back to top'), findsOneWidget);

    await tester.drag(find.byType(TabBarView), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('No projects found.'), findsOneWidget);
    expect(find.byTooltip('Back to top'), findsNothing);

    await tester.drag(find.byType(TabBarView), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Back to top'), findsOneWidget);
  });

  testWidgets('craft tabs retain independent offsets and fixed headers', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await _pumpProjects(
      tester,
      FakeProjectRepository(
        onListProjects: ({required query, limit, cursor}) async =>
            PostPage(items: List.generate(20, _post)),
      ),
    );
    await tester.pumpAndSettle();

    ScrollPosition position(String craft) => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byKey(PageStorageKey<String>('projects_tab_$craft')),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            ),
          ),
        )
        .position;
    const knitting = ProjectOptionCatalogs.knittingCraftToken;
    const crochet = ProjectOptionCatalogs.crochetCraftToken;
    final headerPosition = tester.getTopLeft(find.byType(TabBar));
    expect(position(knitting).pixels, 0);
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -600),
    );
    await tester.pumpAndSettle();
    final knittingOffset = position(knitting).pixels;
    expect(knittingOffset, greaterThan(200));
    expect(tester.getTopLeft(find.byType(TabBar)), headerPosition);

    await tester.drag(find.byType(TabBarView), const Offset(-800, 0));
    await tester.pumpAndSettle();
    expect(position(crochet).pixels, 0);
    expect(
      tester.getTopLeft(find.byType(PostCard).first).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.byType(TabBar)).dy),
    );
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -350),
    );
    await tester.pumpAndSettle();
    final crochetOffset = position(crochet).pixels;
    expect(crochetOffset, greaterThan(200));

    // Tab taps and swipes must both restore the previous craft position.
    await tester.ensureVisible(find.text('Knitting'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Knitting'));
    await tester.pumpAndSettle();
    expect(position(knitting).pixels, closeTo(knittingOffset, 0.01));
    await tester.tap(find.byTooltip('Back to top'));
    await tester.pumpAndSettle();
    expect(position(knitting).pixels, 0);
    expect(find.byTooltip('Back to top'), findsNothing);
    expect(tester.getTopLeft(find.byType(TabBar)), headerPosition);

    await tester.ensureVisible(find.text('Crochet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crochet'));
    await tester.pumpAndSettle();
    expect(position(crochet).pixels, closeTo(crochetOffset, 0.01));
    expect(find.byTooltip('Back to top'), findsOneWidget);

    // Visit a distant tab and verify earlier crafts still retain their offsets.
    final tabs = tester.widget<TabBar>(find.byType(TabBar));
    tabs.controller!.animateTo(tabs.tabs.length - 1);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Knitting'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Knitting'));
    await tester.pumpAndSettle();
    expect(position(knitting).pixels, 0);
    await tester.ensureVisible(find.text('Crochet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crochet'));
    await tester.pumpAndSettle();
    expect(position(crochet).pixels, closeTo(crochetOffset, 0.01));
  });

  testWidgets('returning to a craft keeps its loaded feed and deep offset', (
    tester,
  ) async {
    final requests = <String, int>{};
    final reload = Completer<PostPage>();
    addTearDown(() {
      if (!reload.isCompleted) reload.complete(const PostPage(items: []));
    });
    await _pumpProjects(
      tester,
      FakeProjectRepository(
        onListProjects: ({required query, limit, cursor}) {
          final craft = query.craftTypes.single;
          final count = requests.update(craft, (n) => n + 1, ifAbsent: () => 1);
          // A repeat request stays pending to expose loading-state scroll loss.
          return count == 1
              ? Future.value(PostPage(items: List.generate(30, _post)))
              : reload.future;
        },
      ),
    );
    await tester.pumpAndSettle();
    const knitting = ProjectOptionCatalogs.knittingCraftToken;
    const listKey = PageStorageKey<String>('projects_tab_$knitting');
    ScrollPosition position() => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byKey(listKey),
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            ),
          ),
        )
        .position;
    await tester.drag(find.byKey(listKey), const Offset(0, -1800));
    await tester.pumpAndSettle();
    final offset = position().pixels;
    expect(offset, greaterThan(1000));

    await tester.drag(find.byType(TabBarView), const Offset(-800, 0));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(TabBarView), const Offset(800, 0));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    expect(requests[knitting], 1);
    expect(position().pixels, closeTo(offset, 0.01));
    expect(find.byType(CraftskySkeletonSliverList), findsNothing);

    final tabs = tester.widget<TabBar>(find.byType(TabBar));
    tabs.controller!.animateTo(tabs.tabs.length - 1);
    await tester.pumpAndSettle();
    tabs.controller!.animateTo(2);
    await tester.pumpAndSettle();
    expect(requests[knitting], 1);
    expect(position().pixels, closeTo(offset, 0.01));

    // Retention ends when the Projects page is removed.
    final context = tester.element(find.byType(HomePage));
    final container = ProviderScope.containerOf(context);
    final feed = projectFeedProvider(
      const ProjectBrowseQuery(craftTypes: [knitting]),
      audience: testMemberBrowsingAudience,
    );
    expect(container.exists(feed), isTrue);
    Navigator.of(context).pushReplacement<void, void>(
      MaterialPageRoute<void>(builder: (_) => const SizedBox()),
    );
    await tester.pumpAndSettle();
    await tester.pump();
    expect(container.exists(feed), isFalse);
  });

  testWidgets('back-to-top jumps immediately with reduced motion', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pumpProjects(
      tester,
      FakeProjectRepository(
        onListProjects: ({required query, limit, cursor}) async =>
            PostPage(items: List.generate(20, _post)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -500),
    );
    await tester.pumpAndSettle();
    final scrollable = tester.state<ScrollableState>(
      find.byWidgetPredicate(
        (widget) =>
            widget is Scrollable && widget.axisDirection == AxisDirection.down,
      ),
    );
    expect(scrollable.position.pixels, greaterThan(200));
    await tester.tap(find.byTooltip('Back to top'));
    expect(scrollable.position.pixels, 0);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Back to top'), findsNothing);
  });

  testWidgets('applying a filter returns the project list to the top', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final posts = List.generate(20, _post);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          testMemberBrowsingOverride,
          testDefaultHomeFeedPreferencesOverride,
          authSessionProvider.overrideWith(SignedOutAuthSession.new),
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
          projectRepositoryProvider.overrideWithValue(
            FakeProjectRepository(
              onListProjects: ({required query, limit, cursor}) async =>
                  PostPage(items: posts),
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const HomePage(craft: 'knitting'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -1200),
    );
    await tester.pumpAndSettle();
    expect(find.text('Project 0'), findsNothing);

    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Self drafted'));
    await tester.pump();
    tester
        .widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Apply filters'),
        )
        .onPressed!();
    await tester.pumpAndSettle();

    expect(find.text('Project 0'), findsOneWidget);

    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -1200),
    );
    await tester.pumpAndSettle();
    expect(find.text('Project 0'), findsNothing);

    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Self drafted'));
    await tester.pump();
    tester
        .widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Apply filters'),
        )
        .onPressed!();
    await tester.pumpAndSettle();

    expect(find.text('Project 0'), findsOneWidget);
  });

  testWidgets('each craft retains its own filters and clears independently', (
    tester,
  ) async {
    final queries = <ProjectBrowseQuery>[];
    await _pumpProjects(
      tester,
      FakeProjectRepository(
        onListProjects: ({required query, limit, cursor}) async {
          queries.add(query);
          return PostPage(items: List.generate(20, _post));
        },
      ),
    );
    await tester.pumpAndSettle();

    Future<void> openFilters({required bool selected}) async {
      await tester.tap(find.text('Filters'));
      await tester.pumpAndSettle();
      final checkbox = find.widgetWithText(CheckboxListTile, 'Self drafted');
      await tester.ensureVisible(checkbox);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(checkbox).value, selected);
    }

    Future<void> applyFilters() async {
      await tester.tap(find.widgetWithText(FilledButton, 'Apply filters'));
      await tester.pumpAndSettle();
    }

    Future<void> toggleSelfDrafted() async {
      await tester.tap(find.widgetWithText(CheckboxListTile, 'Self drafted'));
      await tester.pump();
      await applyFilters();
    }

    Future<void> switchTo(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await openFilters(selected: false);
    await toggleSelfDrafted();
    expect(find.widgetWithText(InputChip, 'Self drafted'), findsOneWidget);
    await switchTo('Crochet');
    await openFilters(selected: false);
    await toggleSelfDrafted();
    final knittingRequests = queries
        .where(
          (query) =>
              query.craftTypes.single ==
              ProjectOptionCatalogs.knittingCraftToken,
        )
        .length;

    await switchTo('Knitting');
    await openFilters(selected: true);
    await applyFilters();
    expect(
      queries
          .where(
            (query) =>
                query.craftTypes.single ==
                ProjectOptionCatalogs.knittingCraftToken,
          )
          .length,
      knittingRequests,
    );

    // Removing a chip only changes the current craft.
    tester
        .widget<InputChip>(find.widgetWithText(InputChip, 'Self drafted'))
        .onDeleted!();
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsNothing);
    await switchTo('Crochet');
    await openFilters(selected: true);
    await applyFilters();
    await switchTo('Knitting');
    await openFilters(selected: false);
    await toggleSelfDrafted();

    // Clear-all is scoped to the current craft too.
    await switchTo('Crochet');
    await tester.tap(find.widgetWithText(TextButton, 'Clear all'));
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsNothing);
    await switchTo('Knitting');
    await openFilters(selected: true);
    await applyFilters();
    await switchTo('Crochet');
    await openFilters(selected: false);
    await applyFilters();
  });

  testWidgets('swiping craft tabs updates the filter sheet craft', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          testMemberBrowsingOverride,
          testDefaultHomeFeedPreferencesOverride,
          authSessionProvider.overrideWith(SignedOutAuthSession.new),
          activeLanguagePreferencesProvider.overrideWith(
            (ref) => const LanguagePreferences(
              primaryLanguage: 'en',
              contentLanguages: ['en'],
            ),
          ),
          projectRepositoryProvider.overrideWithValue(
            FakeProjectRepository(
              onListProjects: ({required query, limit, cursor}) async =>
                  const PostPage(items: []),
            ),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightThemeData,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const HomePage(craft: 'knitting'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.byType(TabBarView), const Offset(-500, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();

    expect(find.text('Filter Crochet projects'), findsOneWidget);
    expect(find.text('Crochet methods'), findsOneWidget);
  });
}

class _TestUserProfile extends UserProfile {
  new(this.profile);
  final Future<Profile> profile;
  @override
  Future<Profile> build(
    Did did, {
    BrowsingContext? audience,
    Object? readScope,
  }) => profile;
}
