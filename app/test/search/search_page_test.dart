import 'dart:async';

import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/bootstrap.dart';
import 'package:craftsky_app/business/models/business_profile.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/models/language_preferences.dart';
import 'package:craftsky_app/languages/providers/language_preferences_provider.dart';
import 'package:craftsky_app/moderation/widgets/report_subject_sheet.dart';
import 'package:craftsky_app/profile/models/profile.dart';
import 'package:craftsky_app/profile/models/profile_account_summary.dart';
import 'package:craftsky_app/profile/models/profile_customisation.dart';
import 'package:craftsky_app/profile/providers/recent_members_provider.dart';
import 'package:craftsky_app/profile/providers/user_profile_provider.dart';
import 'package:craftsky_app/profile/widgets/profile_account_list_tile.dart';
import 'package:craftsky_app/profile/widgets/profile_avatar.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/search/models/hashtag_search_page.dart';
import 'package:craftsky_app/search/models/profile_search_page.dart';
import 'package:craftsky_app/search/models/recent_search.dart';
import 'package:craftsky_app/search/models/search_post_page.dart';
import 'package:craftsky_app/search/models/search_results_tab.dart';
import 'package:craftsky_app/search/models/search_suggestions.dart';
import 'package:craftsky_app/search/models/top_hashtags.dart';
import 'package:craftsky_app/search/pages/search_page.dart';
import 'package:craftsky_app/search/pages/tag_search_page.dart';
import 'package:craftsky_app/search/providers/search_repository_provider.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/browsing/browsing_context.dart';
import 'package:craftsky_app/shared/widgets/business_identity_icon.dart';
import 'package:craftsky_app/shared/widgets/craft_icon.dart';
import 'package:craftsky_app/shared/widgets/craftsky_skeleton.dart';
import 'package:craftsky_app/theme/app_theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../fakes/auth_session_fakes.dart';
import '../test_support/member_browsing_context.dart';
import 'fakes/fake_search_repository.dart';

void main() {
  setUpAll(initializeMappers);

  for (final tab in [SearchResultsTab.posts, SearchResultsTab.projects]) {
    testWidgets('can report another maker’s ${tab.name} result', (
      tester,
    ) async {
      final items = [
        _post('other'),
        _post('own', did: 'did:plc:test'),
      ];
      await tester.pumpWidget(
        _searchPageApp(
          home: SearchPage(q: 'knitting', tab: tab),
          signedIn: true,
          repository: FakeSearchRepository(
            onSearchPosts: ({required q, limit, cursor}) async =>
                SearchPostPage(items: items),
            onSearchProjects: ({required q, limit, cursor}) async =>
                SearchPostPage(items: items),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final menus = find.byTooltip('More actions');
      await tester.tap(menus.last);
      await tester.pumpAndSettle();
      expect(find.text('Copy link'), findsOneWidget);
      expect(find.text('Report post'), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      await tester.tap(menus.first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Report post'));
      await tester.pumpAndSettle();
      expect(find.byType(ReportSubjectSheet), findsOneWidget);
    });
  }

  for (final (query, expectedTab) in [
    ('@alice', SearchResultsTab.profiles),
    ('#knitting', SearchResultsTab.tags),
    ('  @alice  ', SearchResultsTab.profiles),
    ('  #knitting  ', SearchResultsTab.tags),
    ('knitting', SearchResultsTab.posts),
    ('knitting @alice #socks', SearchResultsTab.posts),
  ]) {
    for (final initialLocation in ['/search', '/search?q=socks&tab=projects']) {
      testWidgets('submitting "$query" from $initialLocation selects '
          '${expectedTab.name}', (tester) async {
        final router = GoRouter(
          initialLocation: initialLocation,
          routes: [
            GoRoute(
              path: '/search',
              builder: (context, state) => SearchPage(
                q: state.uri.queryParameters['q'],
                tab: SearchResultsTab.fromWire(
                  state.uri.queryParameters['tab'],
                ),
              ),
            ),
          ],
        );
        addTearDown(router.dispose);
        final savedQueries = <String>[];
        await tester.pumpWidget(
          _searchPageApp(
            home: const SearchPage(),
            router: router,
            repository: FakeSearchRepository(
              onListRecentSearches: () async =>
                  const RecentSearchPage(items: []),
              onTopHashtags: ({craftTypes, limit}) async =>
                  const TopHashtagsResponse(groups: []),
              onSaveRecentSearch: (request) async {
                savedQueries.add(request.displayLabel);
                return RecentSearchItem(
                  id: 'recent-query',
                  type: request.type,
                  displayLabel: request.displayLabel,
                  payload: request.payload,
                  updatedAt: DateTime.utc(2026),
                );
              },
              onSearchPosts: ({required q, limit, cursor}) async =>
                  const SearchPostPage(items: []),
              onSearchProjects: ({required q, limit, cursor}) async =>
                  const SearchPostPage(items: []),
              onSearchProfiles: ({required q, limit, cursor}) async =>
                  const ProfileSearchPage(items: []),
              onSearchHashtags: ({required q, limit, cursor}) async =>
                  const HashtagSearchPage(items: []),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('search-input')),
          query,
        );
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();

        expect(
          tester.widget<TabBar>(find.byType(TabBar)).controller!.index,
          expectedTab.index,
        );
        expect(
          router.routeInformationProvider.value.uri.queryParameters['q'],
          query.trim(),
        );
        expect(savedQueries, [query.trim()]);
        expect(
          tester
              .widget<EditableText>(find.byType(EditableText))
              .controller
              .text,
          query.trim(),
        );
      });
    }
  }

  testWidgets(
    'SearchPage shows compact skeletons for blank discovery loading',
    (
      tester,
    ) async {
      final recentGate = Completer<RecentSearchPage>();
      final hashtagGate = Completer<TopHashtagsResponse>();
      await tester.pumpWidget(
        _searchPageApp(
          repository: FakeSearchRepository(
            onListRecentSearches: () => recentGate.future,
            onTopHashtags: ({craftTypes, limit}) => hashtagGate.future,
          ),
          home: const SearchPage(),
        ),
      );

      expect(find.byType(AccountRowSkeleton), findsNWidgets(6));

      recentGate.complete(const RecentSearchPage(items: []));
      hashtagGate.complete(const TopHashtagsResponse(groups: []));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('SearchPage shows post skeletons for submitted result loading', (
    tester,
  ) async {
    final postGate = Completer<SearchPostPage>();
    await tester.pumpWidget(
      _searchPageApp(
        repository: FakeSearchRepository(
          onSearchPosts: ({required q, limit, cursor}) => postGate.future,
          onSearchProjects: ({required q, limit, cursor}) async =>
              const SearchPostPage(items: []),
          onSearchProfiles: ({required q, limit, cursor}) async =>
              const ProfileSearchPage(items: []),
          onSearchHashtags: ({required q, limit, cursor}) async =>
              const HashtagSearchPage(items: []),
        ),
        home: const SearchPage(q: 'alpaca'),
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

    postGate.complete(const SearchPostPage(items: []));
    await tester.pumpAndSettle();
  });

  testWidgets('TagSearchPage shows three post skeletons while loading', (
    tester,
  ) async {
    final gate = Completer<SearchPostPage>();
    await tester.pumpWidget(
      _searchPageApp(
        repository: FakeSearchRepository(
          onSearchHashtagPosts: (tag, {sort, limit, cursor}) => gate.future,
        ),
        home: const TagSearchPage(tag: 'knitting'),
      ),
    );

    expect(
      tester
          .widget<CraftskySkeletonList>(find.byType(CraftskySkeletonList))
          .itemCount,
      3,
    );
    expect(
      tester
          .widget<PostCardSkeleton>(find.byType(PostCardSkeleton).first)
          .showMedia,
      isTrue,
    );

    gate.complete(const SearchPostPage(items: []));
    await tester.pumpAndSettle();
  });

  testWidgets('SearchPage shows trending hashtags in saved craft order', (
    tester,
  ) async {
    await tester.pumpWidget(
      _searchPageApp(
        home: const SearchPage(),
        crafts: ['knitting', ProjectOptionCatalogs.sewingCraftToken],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Recent searches'), findsOneWidget);
    expect(find.text('linen dress'), findsOneWidget);
    expect(find.text('Trending hashtags'), findsOneWidget);
    expect(find.text('#MeMadeMay'), findsOneWidget);
    expect(find.text('#sockkal'), findsOneWidget);
    expect(find.text('#grannysquare'), findsNothing);
    expect(
      tester
          .widgetList<CraftIcon>(find.byType(CraftIcon))
          .map((icon) => icon.craft),
      [
        ProjectOptionCatalogs.knittingCraftToken,
        ProjectOptionCatalogs.sewingCraftToken,
      ],
    );
  });

  testWidgets('SearchPage hides trending hashtags without preferred crafts', (
    tester,
  ) async {
    await tester.pumpWidget(_searchPageApp(home: const SearchPage()));
    await tester.pumpAndSettle();

    expect(find.text('Recent searches'), findsOneWidget);
    expect(find.text('Trending hashtags'), findsNothing);
    expect(find.text('New makers'), findsNothing);
    expect(find.byType(ActionChip), findsNothing);
  });

  testWidgets('SearchPage shows new makers and saves opened profiles', (
    tester,
  ) async {
    final maker = ProfileAccountSummary(
      did: 'did:plc:alice',
      handle: 'alice.test',
      displayName: 'Alice Maker',
      isCraftskyProfile: true,
      crafts: ['sewing'],
    );
    final saved = <SaveRecentSearchRequest>[];
    final router = GoRouter(
      initialLocation: '/search',
      routes: [
        GoRoute(path: '/search', builder: (_, _) => const SearchPage()),
        GoRoute(
          path: '/profiles/:did',
          builder: (_, state) => Text(state.pathParameters['did']!),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      _searchPageApp(
        home: const SearchPage(),
        router: router,
        crafts: ['sewing'],
        makers: [maker],
        repository: FakeSearchRepository(
          onListRecentSearches: () async => const RecentSearchPage(items: []),
          onTopHashtags: ({craftTypes, limit}) async =>
              const TopHashtagsResponse(
                groups: [
                  TopHashtagGroup(
                    craftType: ProjectOptionCatalogs.sewingCraftToken,
                    items: [TopHashtagItem(tag: 'MeMadeMay', count: 12)],
                  ),
                ],
              ),
          onSaveRecentSearch: (request) async {
            saved.add(request);
            return RecentSearchItem(
              id: 'recent-maker',
              type: request.type,
              displayLabel: request.displayLabel,
              payload: request.payload,
              updatedAt: DateTime.utc(2026),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final heading = find.text('New makers');
    expect(heading, findsOneWidget);
    expect(
      tester.getTopLeft(heading).dy,
      greaterThan(tester.getTopLeft(find.text('Trending hashtags')).dy),
    );
    expect(find.text('Alice Maker'), findsOneWidget);
    await tester.tap(find.text('Alice Maker'));
    await tester.pumpAndSettle();

    expect(find.text('did:plc:alice'), findsOneWidget);
    expect(saved.single.type, RecentSearchType.profile);
    expect((saved.single.payload as ProfileRecentSearchPayload).did, maker.did);
  });

  testWidgets('SearchPage shows only the 10 newest recent searches', (
    tester,
  ) async {
    await tester.pumpWidget(
      _searchPageApp(
        home: const SearchPage(),
        repository: FakeSearchRepository(
          onListRecentSearches: () async => RecentSearchPage(
            items: [
              for (var index = 12; index >= 1; index--)
                RecentSearchItem(
                  id: 'recent-$index',
                  type: RecentSearchType.query,
                  displayLabel: 'Search $index',
                  payload: QueryRecentSearchPayload(q: 'Search $index'),
                  updatedAt: DateTime.utc(2026, 1, index),
                ),
            ],
          ),
          onTopHashtags: ({craftTypes, limit}) async =>
              const TopHashtagsResponse(groups: []),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Search 12'), findsOneWidget);
    expect(find.text('Search 3'), findsOneWidget);
    expect(find.text('Search 2'), findsNothing);
    expect(find.text('Search 1'), findsNothing);
  });

  testWidgets(
    'recent profile rows retain business identity and selected colour',
    (tester) async {
      await tester.pumpWidget(
        _searchPageApp(
          repository: FakeSearchRepository(
            onTopHashtags: ({craftTypes, limit}) async =>
                const TopHashtagsResponse(groups: []),
            onListRecentSearches: () async => RecentSearchPage.fromMap({
              'items': [
                {
                  'id': 'recent_profile',
                  'type': 'profile',
                  'displayLabel': 'Alice',
                  'updatedAt': '2026-11-16T12:00:00Z',
                  'payload': {
                    'did': 'did:plc:alice',
                    'handle': 'alice.test',
                    'accountType': 'business',
                    'customisation': {
                      'colour': 'orchid',
                      'profileBackground': 'animated-flow',
                    },
                  },
                },
              ],
            }),
          ),
          home: const SearchPage(),
        ),
      );
      await tester.pumpAndSettle();
      final tile = tester.widget<ProfileAccountListTile>(
        find.byType(ProfileAccountListTile),
      );
      expect(tile.account.accountType, AccountType.business);
      expect(tile.account.customisation.colour, 'orchid');
      expect(find.byType(BusinessIdentityIcon), findsOneWidget);
      expect(
        tester
            .widget<ProfileAvatar>(find.byType(ProfileAvatar))
            .customisation
            .colour,
        'orchid',
      );
    },
  );

  testWidgets('SearchPage renders debounced profile and hashtag suggestions', (
    tester,
  ) async {
    await tester.pumpWidget(
      _searchPageApp(
        repository: FakeSearchRepository(
          onListRecentSearches: () async => const RecentSearchPage(items: []),
          onTopHashtags: ({craftTypes, limit}) async =>
              const TopHashtagsResponse(groups: []),
          onSearchSuggestions:
              ({required q, types, profileLimit, hashtagLimit}) async {
                expect(q, 'sock');
                return SearchSuggestions(
                  profiles: SearchSuggestionProfileSection(
                    hasMore: true,
                    items: [
                      ProfileSearchResult(
                        did: 'did:plc:alice',
                        handle: 'alice.craftsky.social',
                        displayName: 'Alice',
                        isCraftskyProfile: true,
                        viewerIsFollowing: false,
                        customisation: const ProfileCustomisation(
                          colour: 'amber',
                        ),
                        crafts: const [
                          ProjectOptionCatalogs.knittingCraftToken,
                        ],
                      ),
                    ],
                  ),
                  hashtags: const SearchSuggestionHashtagSection(
                    hasMore: true,
                    items: [
                      HashtagSearchResult(
                        tag: 'SockKAL',
                        postCount: 12,
                      ),
                    ],
                  ),
                );
              },
        ),
        home: const SearchPage(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('search-input')));
    await tester.enterText(find.byKey(const ValueKey('search-input')), 'sock');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    expect(find.text('Profiles'), findsWidgets);
    expect(find.text('@alice.craftsky.social'), findsOneWidget);
    expect(find.text('Alice'), findsOneWidget);
    expect(find.text('Knitting'), findsNothing);
    expect(find.byType(CraftIcon), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(ProfileAvatar)).dx,
      greaterThanOrEqualTo(16),
    );
    expect(find.text('Hashtags'), findsOneWidget);
    expect(find.text('#SockKAL'), findsOneWidget);
    expect(find.text('12 posts'), findsOneWidget);
    expect(find.text('View all'), findsNWidgets(2));
    final avatar = tester.widget<ProfileAvatar>(find.byType(ProfileAvatar));
    expect(avatar.customisation.colour, 'amber');
  });

  testWidgets(
    'AT-007 preserves entered typo across separate post/project results',
    (tester) async {
      final router = GoRouter(
        initialLocation: '/search?q=crochett%20blanket',
        routes: [
          GoRoute(
            path: '/search',
            builder: (context, state) => SearchPage(
              q: state.uri.queryParameters['q'],
              tab: SearchResultsTab.fromWire(state.uri.queryParameters['tab']),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        _searchPageApp(
          router: router,
          repository: FakeSearchRepository(
            onSearchPosts: ({required q, limit, cursor}) async {
              expect(q, 'crochett blanket');
              return SearchPostPage(items: [_post('result-a')]);
            },
            onSearchProjects: ({required q, limit, cursor}) async {
              expect(q, 'crochett blanket');
              return SearchPostPage(items: [_post('project-result')]);
            },
            onSearchProfiles: ({required q, limit, cursor}) async =>
                const ProfileSearchPage(items: []),
            onSearchHashtags: ({required q, limit, cursor}) async =>
                const HashtagSearchPage(items: []),
          ),
          home: const SearchPage(q: 'crochett blanket'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Posts'), findsOneWidget);
      expect(find.text('Projects'), findsOneWidget);
      expect(find.text('Profiles'), findsOneWidget);
      expect(find.text('Tags'), findsOneWidget);
      expect(find.text('search result result-a'), findsOneWidget);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'crochett blanket',
      );
      await tester.tap(find.text('Projects'));
      await tester.pumpAndSettle();
      expect(find.text('search result project-result'), findsOneWidget);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'crochett blanket',
      );
      expect(find.text('All'), findsNothing);
      expect(find.textContaining('Did you mean'), findsNothing);
    },
  );

  testWidgets('SearchPage renders submitted empty and error states', (
    tester,
  ) async {
    await tester.pumpWidget(
      _searchPageApp(
        repository: FakeSearchRepository(
          onSearchPosts: ({required q, limit, cursor}) async =>
              const SearchPostPage(items: []),
          onSearchProjects: ({required q, limit, cursor}) async =>
              const SearchPostPage(items: []),
          onSearchProfiles: ({required q, limit, cursor}) async =>
              const ProfileSearchPage(items: []),
          onSearchHashtags: ({required q, limit, cursor}) async =>
              await Future<HashtagSearchPage>.error(StateError('boom')),
        ),
        home: const SearchPage(q: 'alpaca', tab: SearchResultsTab.tags),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text("Search didn't load."), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    await tester.pumpWidget(
      _searchPageApp(
        repository: FakeSearchRepository(
          onSearchPosts: ({required q, limit, cursor}) async =>
              const SearchPostPage(items: []),
          onSearchProjects: ({required q, limit, cursor}) async =>
              const SearchPostPage(items: []),
          onSearchProfiles: ({required q, limit, cursor}) async =>
              const ProfileSearchPage(items: []),
          onSearchHashtags: ({required q, limit, cursor}) async =>
              const HashtagSearchPage(items: []),
        ),
        home: const SearchPage(q: 'alpaca'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No posts found.'), findsOneWidget);
  });

  testWidgets('SearchPage triggers load-more from submitted post results', (
    tester,
  ) async {
    var postCalls = 0;
    String? seenCursor;
    await tester.pumpWidget(
      _searchPageApp(
        repository: FakeSearchRepository(
          onSearchPosts: ({required q, limit, cursor}) async {
            postCalls++;
            if (postCalls == 1) {
              return SearchPostPage(
                items: [_post('result-a'), _post('result-b')],
                cursor: 'opaque:posts',
              );
            }
            seenCursor = cursor;
            return SearchPostPage(items: [_post('result-c')]);
          },
          onSearchProjects: ({required q, limit, cursor}) async =>
              const SearchPostPage(items: []),
          onSearchProfiles: ({required q, limit, cursor}) async =>
              const ProfileSearchPage(items: []),
          onSearchHashtags: ({required q, limit, cursor}) async =>
              const HashtagSearchPage(items: []),
        ),
        home: const SearchPage(q: 'alpaca'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();

    expect(seenCursor, 'opaque:posts');
    expect(find.text('search result result-a'), findsOneWidget);
    expect(find.text('search result result-b'), findsOneWidget);
    expect(find.text('search result result-c'), findsOneWidget);
  });

  for (final tab in SearchResultsTab.values) {
    testWidgets('submitted ${tab.name} tab refreshes from an empty result', (
      tester,
    ) async {
      var calls = 0;
      final repository = FakeSearchRepository(
        onSearchPosts: ({required q, limit, cursor}) async {
          if (tab != SearchResultsTab.posts) {
            return const SearchPostPage(items: []);
          }
          calls++;
          return SearchPostPage(
            items: calls == 1 ? const [] : [_post('refreshed-post')],
          );
        },
        onSearchProjects: ({required q, limit, cursor}) async {
          if (tab != SearchResultsTab.projects) {
            return const SearchPostPage(items: []);
          }
          calls++;
          return SearchPostPage(
            items: calls == 1 ? const [] : [_post('refreshed-project')],
          );
        },
        onSearchProfiles: ({required q, limit, cursor}) async {
          if (tab != SearchResultsTab.profiles) {
            return const ProfileSearchPage(items: []);
          }
          calls++;
          return ProfileSearchPage(
            items: calls == 1
                ? const []
                : [
                    ProfileSearchResult(
                      did: 'did:plc:refresh',
                      handle: 'refresh.test',
                      isCraftskyProfile: true,
                      viewerIsFollowing: false,
                    ),
                  ],
          );
        },
        onSearchHashtags: ({required q, limit, cursor}) async {
          if (tab != SearchResultsTab.tags) {
            return const HashtagSearchPage(items: []);
          }
          calls++;
          return HashtagSearchPage(
            items: calls == 1
                ? const []
                : const [
                    HashtagSearchResult(tag: 'refreshed', postCount: 1),
                  ],
          );
        },
      );
      await tester.pumpWidget(
        _searchPageApp(
          repository: repository,
          home: SearchPage(q: 'refresh', tab: tab),
        ),
      );
      await tester.pumpAndSettle();

      final scrollView = find.byKey(
        PageStorageKey<String>('search_results_tab_${tab.name}'),
      );
      await tester.drag(scrollView, const Offset(0, 400));
      await tester.pumpAndSettle();

      expect(calls, 2);
      switch (tab) {
        case SearchResultsTab.posts:
          expect(find.text('search result refreshed-post'), findsOneWidget);
        case SearchResultsTab.projects:
          expect(find.text('search result refreshed-project'), findsOneWidget);
        case SearchResultsTab.profiles:
          expect(find.text('@refresh.test'), findsOneWidget);
        case SearchResultsTab.tags:
          expect(find.text('#refreshed'), findsOneWidget);
      }
    });
  }

  testWidgets('hashtag result page refreshes from an empty result', (
    tester,
  ) async {
    var calls = 0;
    await tester.pumpWidget(
      _searchPageApp(
        repository: FakeSearchRepository(
          onSearchHashtagPosts: (tag, {sort, limit, cursor}) async {
            calls++;
            return SearchPostPage(
              items: calls == 1 ? const [] : [_post('tag-refreshed')],
            );
          },
        ),
        home: const TagSearchPage(tag: 'knitting'),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 400));
    await tester.pumpAndSettle();

    expect(calls, 2);
    expect(find.text('search result tag-refreshed'), findsOneWidget);
  });

  for (final surface in ['suggestion', 'result', 'top']) {
    testWidgets('AT-005 opens representative spelling from $surface', (
      tester,
    ) async {
      String? requestedTag;
      final repository = FakeSearchRepository(
        onListRecentSearches: () async => const RecentSearchPage(items: []),
        onTopHashtags: ({craftTypes, limit}) async => const TopHashtagsResponse(
          groups: [
            TopHashtagGroup(
              craftType: ProjectOptionCatalogs.sewingCraftToken,
              items: [TopHashtagItem(tag: 'MeMadeMay', count: 9)],
            ),
          ],
        ),
        onSearchSuggestions:
            ({required q, types, profileLimit, hashtagLimit}) async =>
                const SearchSuggestions(
                  profiles: SearchSuggestionProfileSection(
                    items: [],
                    hasMore: false,
                  ),
                  hashtags: SearchSuggestionHashtagSection(
                    items: [
                      HashtagSearchResult(tag: 'MeMadeMay', postCount: 0),
                    ],
                    hasMore: false,
                  ),
                ),
        onSearchHashtags: ({required q, limit, cursor}) async =>
            const HashtagSearchPage(
              items: [
                HashtagSearchResult(tag: 'MeMadeMay', postCount: 1),
              ],
            ),
        onSearchPosts: ({required q, limit, cursor}) async =>
            const SearchPostPage(items: []),
        onSearchProjects: ({required q, limit, cursor}) async =>
            const SearchPostPage(items: []),
        onSearchProfiles: ({required q, limit, cursor}) async =>
            const ProfileSearchPage(items: []),
        onSearchHashtagPosts: (tag, {sort, limit, cursor}) async {
          requestedTag = tag;
          return const SearchPostPage(items: []);
        },
        onSaveRecentSearch: (request) async => RecentSearchItem(
          id: 'selected',
          type: request.type,
          displayLabel: request.displayLabel,
          payload: request.payload,
          updatedAt: DateTime.utc(2026),
        ),
      );
      final router = GoRouter(
        initialLocation: '/search',
        routes: [
          GoRoute(
            path: '/search',
            builder: (context, state) => surface == 'result'
                ? const SearchPage(q: 'mema', tab: SearchResultsTab.tags)
                : const SearchPage(),
          ),
          GoRoute(
            path: '/search/tags',
            builder: (context, state) =>
                TagSearchPage(tag: state.uri.queryParameters['tag']!),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        _searchPageApp(
          home: const SearchPage(),
          router: router,
          repository: repository,
          crafts: ['sewing'],
        ),
      );
      await tester.pumpAndSettle();
      if (surface == 'suggestion') {
        await tester.enterText(
          find.byKey(const ValueKey('search-input')),
          'mema',
        );
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pumpAndSettle();
      }
      expect(find.text('#MeMadeMay'), findsOneWidget);
      if (surface == 'suggestion') expect(find.text('0 posts'), findsOneWidget);
      if (surface == 'result') expect(find.text('1 post'), findsOneWidget);
      await tester.tap(find.text('#MeMadeMay'));
      await tester.pumpAndSettle();
      expect(find.byType(TagSearchPage), findsOneWidget);
      expect(find.text('#MeMadeMay'), findsOneWidget);
      expect(requestedTag, 'MeMadeMay');
    });
  }

  test('SearchRoute preserves submitted query context', () {
    expect(const SearchRoute(q: 'sock').location, '/search?q=sock');
  });

  test('SearchRoute preserves tab context', () {
    expect(
      const SearchRoute(q: 'sock', tab: SearchResultsTab.profiles).location,
      '/search?q=sock&tab=profiles',
    );
  });

  test('TagSearchRoute preserves tag query context', () {
    expect(
      const TagSearchRoute(tag: 'SockKAL').location,
      '/search/tags?tag=SockKAL',
    );
  });
}

Widget _searchPageApp({
  required Widget home,
  bool signedIn = false,
  FakeSearchRepository? repository,
  GoRouter? router,
  List<String> crafts = const [],
  List<ProfileAccountSummary> makers = const [],
}) {
  return ProviderScope(
    overrides: [
      testMemberBrowsingOverride,
      if (signedIn) authSessionProvider.overrideWith(SignedInAuthSession.new),
      // This override belongs to the test harness's root ProviderScope.
      // ignore: riverpod_lint/scoped_providers_should_specify_dependencies
      userProfileProvider(
        testMemberBrowsingAudience.lease.session.account.did,
        audience: testMemberBrowsingAudience,
      ).overrideWith(() => _SearchProfile(crafts)),
      // This override belongs to the test harness's root ProviderScope.
      // ignore: riverpod_lint/scoped_providers_should_specify_dependencies
      recentMembersProvider(testMemberBrowsingAudience.lease).overrideWith(
        (ref) async => makers,
      ),
      // This override belongs to the test harness's root ProviderScope.
      // ignore: riverpod_lint/scoped_providers_should_specify_dependencies
      activeLanguagePreferencesProvider.overrideWith(
        (ref) => const LanguagePreferences(
          primaryLanguage: 'en',
          contentLanguages: ['en'],
        ),
      ),
      // This override belongs to the test harness's root ProviderScope.
      // ignore: riverpod_lint/scoped_providers_should_specify_dependencies
      searchRepositoryProvider.overrideWithValue(
        repository ?? _blankSearchRepository(),
      ),
    ],
    child: _LocalizedApp(home: home, router: router),
  );
}

FakeSearchRepository _blankSearchRepository() {
  return FakeSearchRepository(
    onListRecentSearches: () async => RecentSearchPage(
      items: [
        RecentSearchItem(
          id: 'recent-1',
          type: RecentSearchType.query,
          displayLabel: 'linen dress',
          payload: const QueryRecentSearchPayload(q: 'linen dress'),
          updatedAt: DateTime.utc(2026),
        ),
      ],
    ),
    onTopHashtags: ({craftTypes, limit}) async => const TopHashtagsResponse(
      groups: [
        TopHashtagGroup(
          craftType: ProjectOptionCatalogs.sewingCraftToken,
          items: [TopHashtagItem(tag: 'MeMadeMay', count: 12)],
        ),
        TopHashtagGroup(
          craftType: ProjectOptionCatalogs.crochetCraftToken,
          items: [TopHashtagItem(tag: 'grannysquare', count: 10)],
        ),
        TopHashtagGroup(
          craftType: ProjectOptionCatalogs.knittingCraftToken,
          items: [TopHashtagItem(tag: 'sockkal', count: 8)],
        ),
      ],
    ),
  );
}

class _SearchProfile extends UserProfile {
  new(this.crafts);

  final List<String> crafts;

  @override
  Future<Profile> build(
    Did did, {
    BrowsingContext? audience,
    Object? readScope,
  }) async => Profile(did: did.value, handle: 'test.test', crafts: crafts);
}

Post _post(String rkey, {String did = 'did:plc:alice'}) => PostMapper.fromMap({
  'uri': 'at://$did/social.craftsky.feed.post/$rkey',
  'cid': 'bafy_$rkey',
  'rkey': rkey,
  'text': 'search result $rkey',
  'tags': <String>[],
  'likeCount': 0,
  'repostCount': 0,
  'replyCount': 0,
  'viewerHasLiked': false,
  'viewerHasReposted': false,
  'viewerHasSaved': false,
  'sponsored': false,
  'viewerHasReplied': false,
  'createdAt': '2026-05-04T18:23:45.000Z',
  'indexedAt': '2026-05-04T18:23:47.000Z',
  'author': {'did': did, 'handle': 'alice.craftsky.social'},
});

class _LocalizedApp extends StatelessWidget {
  const new({required this.home, this.router});

  final Widget home;
  final GoRouter? router;

  @override
  Widget build(BuildContext context) {
    if (router != null) {
      return MaterialApp.router(
        theme: AppTheme.lightThemeData,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      );
    }
    return MaterialApp(
      theme: AppTheme.lightThemeData,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    );
  }
}
