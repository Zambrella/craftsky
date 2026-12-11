import 'dart:async';

import 'package:craftsky_app/auth/models/auth_state.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/pages/feed_page.dart';
import 'package:craftsky_app/feed/providers/delete_post_provider.dart';
import 'package:craftsky_app/feed/providers/feed_reselect_provider.dart';
import 'package:craftsky_app/feed/providers/toggle_like_post_provider.dart';
import 'package:craftsky_app/feed/providers/toggle_repost_post_provider.dart';
import 'package:craftsky_app/feed/widgets/post_card.dart';
import 'package:craftsky_app/feed/widgets/post_composer_sheet.dart';
import 'package:craftsky_app/feed/widgets/post_type_chooser.dart';
import 'package:craftsky_app/home/models/home_feed_definition.dart';
import 'package:craftsky_app/home/models/home_feed_preferences.dart';
import 'package:craftsky_app/home/providers/home_feed_preferences_provider.dart';
import 'package:craftsky_app/home/widgets/home_feed_label.dart';
import 'package:craftsky_app/keys.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/moderation/widgets/report_flow.dart';
import 'package:craftsky_app/projects/models/project_browse_filters.dart';
import 'package:craftsky_app/projects/options/project_detail_filters.dart';
import 'package:craftsky_app/projects/options/project_option.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';
import 'package:craftsky_app/projects/providers/project_feed_provider.dart';
import 'package:craftsky_app/projects/widgets/project_item_select_options.dart';
import 'package:craftsky_app/router/app_shell_drawer.dart';
import 'package:craftsky_app/router/responsive_modal_navigation.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/search/models/search_sort.dart';
import 'package:craftsky_app/shared/browsing/browsing_context.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/shared/messaging/context_messenger_extension.dart';
import 'package:craftsky_app/shared/widgets/auto_paginated_list_view.dart';
import 'package:craftsky_app/shared/widgets/craft_icon.dart';
import 'package:craftsky_app/shared/widgets/craftsky_empty_state.dart';
import 'package:craftsky_app/shared/widgets/craftsky_skeleton.dart';
import 'package:craftsky_app/shared/widgets/scroll_to_top_button.dart';
import 'package:craftsky_app/shared/widgets/sort_menu_button.dart';
import 'package:craftsky_app/theme/craftsky_context_menu.dart';
import 'package:craftsky_app/theme/craftsky_dialog.dart';
import 'package:craftsky_app/theme/craftsky_divider.dart';
import 'package:craftsky_app/theme/craftsky_floating_action_button.dart';
import 'package:craftsky_app/theme/craftsky_form_builder_select_fields.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/form_factor.dart';
import 'package:craftsky_app/theme/stitch_progress_indicator.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:craftsky_app/theme/yarn_refresh_scroll_view.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

part 'project_filter_sheet.dart';

class HomePage extends ConsumerStatefulWidget {
  const new({this.craft, this.source, super.key});

  final String? craft;
  final String? source;

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage>
    with TickerProviderStateMixin {
  static const _scrollToTopThreshold = 200.0;
  late TabController _tabController;
  final _scrollControllers = <String, ScrollController>{};
  final _feedKeys = <String, GlobalKey>{};
  late List<HomeFeedDefinition> _catalog;
  late List<HomeFeedDefinition> _feeds;
  late HomeFeedDefinition _activeFeed;
  HomeFeedPreferences? _preferences;
  var _initialPreferencesResolved = false;
  var _explicitSelection = false;
  var _updatingController = false;
  var _hasShownVisibleFeeds = false;
  final _sorts = <String, SearchSort>{};
  SearchSort _sortFor(String id) => _sorts[id] ?? SearchSort.chronological;
  final _craftFilters = <String, ProjectBrowseFilters>{};
  var _isPastScrollThreshold = false;

  @override
  void initState() {
    super.initState();
    _catalog = ref.read(homeFeedCatalogProvider);
    final initialPreferences = ref.read(activeHomeFeedPreferencesProvider);
    _preferences = initialPreferences?.value?.preferences;
    _initialPreferencesResolved =
        _preferences != null || initialPreferences?.hasError == true;
    _feeds = _visibleFeeds;
    _activeFeed = _routeFeed ?? _feeds.first;
    _explicitSelection = _routeFeed != null;
    _tabController = TabController(
      initialIndex: _activeTabIndex,
      length: _feeds.length,
      vsync: this,
    )..addListener(_handleTabChanged);
    ref
      ..listenManual(homeFeedCatalogProvider, (_, catalog) {
        setState(() {
          _catalog = catalog;
          _updateFeeds();
        });
      })
      ..listenManual(activeHomeFeedPreferencesProvider, (_, result) {
        final preferences = result?.value?.preferences;
        if (preferences != null || result?.hasError == true) {
          _initialPreferencesResolved = true;
        }
        if (identical(_preferences, preferences)) return;
        final firstLoad = _preferences == null;
        setState(() {
          _preferences = preferences;
          _updateFeeds(firstLoad: firstLoad);
        });
      });
  }

  List<HomeFeedDefinition> get _visibleFeeds =>
      _preferences?.arrange(_catalog).visible ?? _catalog;

  HomeFeedDefinition? get _routeFeed {
    final id = switch (widget.craft) {
      final craft? => HomeFeedDefinition.projectId(craft),
      null => widget.source,
    };
    return _catalog.where((feed) => feed.id == id).firstOrNull;
  }

  bool get _showingHiddenFeed =>
      !_feeds.any((feed) => feed.id == _activeFeed.id);

  int get _activeTabIndex {
    final index = _feeds.indexWhere((feed) => feed.id == _activeFeed.id);
    return index < 0 ? 0 : index;
  }

  void _updateFeeds({bool firstLoad = false, bool routeChanged = false}) {
    final wasShowingHiddenFeed = _showingHiddenFeed;
    final previousId = _activeFeed.id;
    final previousFeeds = _feeds;
    _feeds = _visibleFeeds;
    final requested = _routeFeed;
    final current = _feeds.where((feed) => feed.id == previousId).firstOrNull;
    if (routeChanged || (firstLoad && !_explicitSelection)) {
      _activeFeed = requested ?? _feeds.first;
    } else {
      final linked =
          (wasShowingHiddenFeed || firstLoad) && requested?.id == previousId
          ? requested
          : null;
      _activeFeed = current ?? linked ?? _feeds.first;
    }
    final layoutChanged = !listEquals(
      previousFeeds.map((feed) => feed.id).toList(),
      _feeds.map((feed) => feed.id).toList(),
    );
    _syncTabController(rebuild: layoutChanged);
    if (previousId != _activeFeed.id) _updateScrollThresholdAfterFrame();
  }

  void _syncTabController({bool rebuild = false}) {
    _updatingController = true;
    if (rebuild) {
      _tabController
        ..removeListener(_handleTabChanged)
        ..dispose();
      _tabController = TabController(
        length: _feeds.length,
        initialIndex: _activeTabIndex,
        vsync: this,
      )..addListener(_handleTabChanged);
    } else {
      _tabController.index = _activeTabIndex;
    }
    _updatingController = false;
  }

  @override
  void didUpdateWidget(HomePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.craft == widget.craft && oldWidget.source == widget.source) {
      return;
    }
    _explicitSelection = _routeFeed != null;
    _updateFeeds(routeChanged: true);
  }

  void _updateScrollThresholdAfterFrame() {
    _isPastScrollThreshold = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateScrollThreshold();
    });
  }

  @override
  void dispose() {
    _tabController
      ..removeListener(_handleTabChanged)
      ..dispose();
    for (final controller in _scrollControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final waitingForPreferences = ref.watch(
      activeHomeFeedPreferencesProvider.select(
        (result) =>
            result != null &&
            result.isLoading &&
            !result.hasValue &&
            !result.hasError,
      ),
    );
    if (waitingForPreferences && !_initialPreferencesResolved) {
      return Scaffold(
        appBar: AppBar(
          leading: AppShellDrawerScope.maybeOf(context) == null
              ? null
              : const AppShellDrawerButton(),
          title: Text(l10n.homeTitle),
        ),
        body: Center(
          child: Semantics(
            label: l10n.homeFeedsLoading,
            liveRegion: true,
            child: const StitchProgressIndicator(),
          ),
        ),
      );
    }
    if (!_showingHiddenFeed) _hasShownVisibleFeeds = true;
    if (!ref.watch(isGuestBrowsingProvider) &&
        _activeFeed.source == HomeFeedSource.projects) {
      ref
        ..listen(deletePostProvider, (previous, next) {
          switch ((previous, next)) {
            case (AsyncLoading(), AsyncData(value: != null)):
              context.showInfo(l10n.postDeleteSuccess);
              ref.read(deletePostProvider.notifier).reset();
            case (AsyncLoading(), AsyncError()):
              context.showError(l10n.postDeleteError);
              ref.read(deletePostProvider.notifier).reset();
            case _:
              break;
          }
        })
        ..listen(toggleLikePostProvider, (previous, next) {
          if (next.hasError) {
            context.showError(l10n.postLikeError);
            ref.read(toggleLikePostProvider.notifier).reset();
          }
        })
        ..listen(toggleRepostPostProvider, (previous, next) {
          if (next.hasError) {
            context.showError(l10n.postRepostError);
            ref.read(toggleRepostPostProvider.notifier).reset();
          }
        });
    }
    final spacing =
        Theme.of(context).extension<SpacingTheme>() ?? const SpacingTheme();
    final activeFeed = _activeFeed;
    final activeCraft = activeFeed.craftType;
    final activeQuery = activeCraft == null ? null : _projectQuery(activeFeed);
    final hasActiveProjects =
        activeQuery != null &&
        (ref
                .watch(
                  projectFeedProvider(
                    activeQuery,
                    audience: ref.read(browsingContextProvider),
                  ),
                )
                .value
                ?.items
                .isNotEmpty ??
            false);
    ref.listen(feedReselectProvider, (_, _) => unawaited(_reselectHome()));
    return Scaffold(
      floatingActionButton: activeFeed.supportsFilters
          ? CraftskyFloatingActionButton.extended(
              tooltip: l10n.projectsFilterAction,
              onPressed: _openFilters,
              icon: const Icon(CraftskyIconsBold.adjustments),
              label: Text(l10n.projectsFilterAction),
            )
          : !ref.watch(isGuestBrowsingProvider) &&
                FormFactor.fromWidth(MediaQuery.sizeOf(context).width).isSmall
          ? Builder(
              builder: (buttonContext) => CraftskyFloatingActionButton.extended(
                key: keys.feed.compose,
                tooltip: l10n.postComposeAction,
                icon: const Icon(CraftskyIconsBold.add),
                label: Text(l10n.postComposeAction),
                onPressed: () => unawaited(
                  showTopLevelPostComposerChooser(
                    buttonContext,
                    position: craftskyContextMenuAnchorPosition(buttonContext),
                  ),
                ),
              ),
            )
          : null,
      appBar: AppBar(
        leading: AppShellDrawerScope.maybeOf(context) == null
            ? null
            : const AppShellDrawerButton(),
        title: Text(
          _showingHiddenFeed ? homeFeedLabel(activeFeed, l10n) : l10n.homeTitle,
        ),
        actions: [
          if (activeFeed.supportsSort)
            Padding(
              padding: EdgeInsetsDirectional.only(end: spacing.sp4),
              child: SortMenuButton<SearchSort>(
                selectedValue: _sortFor(activeFeed.id),
                options: _sortOptions(l10n),
                onChanged: (sort) => _setSort(activeFeed.id, sort),
              ),
            ),
          if (ref.watch(browsingContextProvider) is MemberBrowsingContext)
            IconButton(
              tooltip: l10n.homeManageFeedsTitle,
              icon: const Icon(CraftskyIcons.adjustments),
              onPressed: () => unawaited(_openManageFeeds()),
            ),
        ],
      ),
      body: Stack(
        children: [
          Column(
            children: [
              _HomeFeedTabBar(
                controller: _tabController,
                feeds: _feeds,
                showingHiddenFeed: _showingHiddenFeed,
                onTap: (index) => _selectFeed(_feeds[index]),
              ),
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (_hasShownVisibleFeeds)
                      Offstage(
                        key: const ValueKey('visible-feeds'),
                        offstage: _showingHiddenFeed,
                        child: TickerMode(
                          enabled: !_showingHiddenFeed,
                          child: TabBarView(
                            controller: _tabController,
                            children: [
                              for (final feed in _feeds) _buildFeed(feed),
                            ],
                          ),
                        ),
                      ),
                    if (_showingHiddenFeed) _buildFeed(activeFeed),
                  ],
                ),
              ),
            ],
          ),
          Positioned(
            left: spacing.sp4,
            bottom: spacing.sp4,
            child: ScrollToTopButton(
              visible: hasActiveProjects && _isPastScrollThreshold,
              tooltip: l10n.scrollToTopAction,
              onPressed: _scrollToTop,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFeed(HomeFeedDefinition feed) {
    final key = _feedKeys.putIfAbsent(
      feed.id,
      () => GlobalKey(debugLabel: feed.id),
    );
    final craft = feed.craftType;
    if (craft == null) {
      return FeedPage(
        key: key,
        embedded: true,
        active: _activeFeed.id == feed.id,
        extendedNetwork: feed.source == HomeFeedSource.extendedNetwork,
        homeReselectTarget: _feeds.first.id == feed.id,
      );
    }
    return _ProjectTabScrollView(
      key: key,
      craftType: craft,
      controller: _controllerFor(feed.id),
      filters: _filtersFor(craft),
      sort: _sortFor(feed.id),
      onRemoveFilter: (family, value) => _setFilters(
        craft,
        ProjectDetailFilters.retainCompatibleSelections(
          craft,
          _filtersFor(craft),
          _filtersFor(craft).withoutValue(family, value),
        ),
      ),
      onClearFilters: () => _setFilters(craft, const ProjectBrowseFilters()),
    );
  }

  ProjectBrowseQuery _projectQuery(HomeFeedDefinition feed) {
    final craft = feed.craftType!;
    return ProjectBrowseQuery(
      craftTypes: craft.isEmpty ? [] : [craft],
      filters: _filtersFor(craft),
      sort: _sortFor(feed.id),
    );
  }

  Future<void> _reselectHome() async {
    final firstFeed = _feeds.first;
    final switchedTab = _activeFeed.id != firstFeed.id;
    _selectFeed(firstFeed);
    // Embedded timeline feeds handle their own scroll and refresh.
    if (firstFeed.source != HomeFeedSource.projects) return;
    if (switchedTab) await WidgetsBinding.instance.endOfFrame;
    if (!mounted || _activeFeed.id != firstFeed.id) return;
    _scrollToTop();
    ref.invalidate(
      projectFeedProvider(
        _projectQuery(firstFeed),
        audience: ref.read(browsingContextProvider),
      ),
    );
  }

  void _handleTabChanged() {
    if (_updatingController) return;
    _selectFeed(_feeds[_tabController.index]);
  }

  void _selectFeed(HomeFeedDefinition feed) {
    if (feed.id == _activeFeed.id) return;
    setState(() {
      _explicitSelection = true;
      _activeFeed = feed;
      _syncTabController();
      _updateScrollThresholdAfterFrame();
    });
    _replaceFeedLocation();
  }

  void _replaceFeedLocation() {
    if (GoRouter.maybeOf(context) != null) {
      final craft = _activeFeed.craftType;
      FeedRoute(
        craft: craft == null || craft.isEmpty
            ? null
            : ProjectOptionCatalogs.profileIdForCraftToken(craft),
        source: craft == null ? _activeFeed.id : null,
      ).replace(context);
    }
  }

  Future<void> _openManageFeeds() async {
    final activeId = _activeFeed.id;
    final wasVisible = !_showingHiddenFeed;
    final saved = await ManageFeedsRoute(
      craft: widget.craft,
      source: widget.source,
    ).push<HomeFeedPreferences>(context);
    if (!mounted) return;
    if (saved != null) {
      if (!identical(saved, _preferences)) {
        setState(() {
          _preferences = saved;
          _updateFeeds();
        });
      }
      if (wasVisible && !_feeds.any((feed) => feed.id == activeId)) {
        _selectFeed(_feeds.first);
      }
    }
    if (_activeFeed.id != (_routeFeed ?? _feeds.first).id) {
      _replaceFeedLocation();
    }
  }

  ScrollController _controllerFor(String craftType) =>
      _scrollControllers.putIfAbsent(
        craftType,
        () => ScrollController(
          onAttach: (_) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _updateScrollThreshold();
            });
          },
        )..addListener(_updateScrollThreshold),
      );

  ScrollController get _activeScrollController =>
      _controllerFor(_activeFeed.id);

  void _updateScrollThreshold() {
    final controller = _activeScrollController;
    _setScrollThreshold(
      controller.hasClients && controller.offset >= _scrollToTopThreshold,
    );
  }

  void _setScrollThreshold(bool value) {
    if (!mounted || value == _isPastScrollThreshold) return;
    setState(() => _isPastScrollThreshold = value);
  }

  void _scrollToTop() {
    final controller = _activeScrollController;
    if (!controller.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      controller.jumpTo(0);
      return;
    }
    final durations = Theme.of(context).extension<DurationTheme>()!;
    controller.animateTo(
      0,
      duration: durations.medium,
      curve: durations.ease,
    );
  }

  ProjectBrowseFilters _filtersFor(String craftType) =>
      _craftFilters[craftType] ?? const ProjectBrowseFilters();

  void _setFilters(String craftType, ProjectBrowseFilters filters) {
    if (filters == _filtersFor(craftType)) return;
    final controller = _controllerFor(HomeFeedDefinition.projectId(craftType));
    setState(() => _craftFilters[craftType] = filters);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !controller.hasClients) return;
      controller.jumpTo(0);
    });
  }

  void _setSort(String id, SearchSort sort) {
    if (sort == _sortFor(id)) return;
    final controller = _controllerFor(id);
    setState(() => _sorts[id] = sort);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && controller.hasClients) controller.jumpTo(0);
    });
  }

  Future<void> _openFilters() async {
    final craftType = _activeFeed.craftType;
    if (craftType == null) return;
    final filters = await responsiveModalNavigator(context)
        .push<ProjectBrowseFilters>(
          FullscreenModalRoute<ProjectBrowseFilters>(
            builder: (_) => _ProjectFilterSheet(
              craftType: craftType,
              initialFilters: _filtersFor(craftType),
            ),
          ),
        );
    if (filters == null || !mounted) return;
    _setFilters(craftType, filters);
  }

  List<SortMenuOption<SearchSort>> _sortOptions(AppLocalizations l10n) => [
    SortMenuOption(
      value: SearchSort.chronological,
      icon: CraftskyIcons.schedule,
      label: l10n.searchSortNewest,
      description: l10n.searchSortNewestDescription,
    ),
    SortMenuOption(
      value: SearchSort.popular,
      icon: CraftskyIcons.trending,
      label: l10n.searchSortPopular,
      description: l10n.searchSortPopularDescription,
    ),
  ];
}

class _HomeFeedTabBar extends StatelessWidget {
  const new({
    required this.controller,
    required this.feeds,
    required this.showingHiddenFeed,
    required this.onTap,
  });

  final TabController controller;
  final List<HomeFeedDefinition> feeds;
  final bool showingHiddenFeed;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final swatches = theme.extension<BrandSwatchTheme>()!;
    final spacing = theme.extension<SpacingTheme>() ?? const SpacingTheme();
    final barPadding = EdgeInsets.symmetric(horizontal: spacing.sp2);
    return SizedBox(
      height: 48,
      child: ColoredBox(
        color: swatches.paper,
        child: Column(
          children: [
            Expanded(
              child: showingHiddenFeed
                  ? SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: barPadding,
                      child: Semantics(
                        role: SemanticsRole.tabBar,
                        container: true,
                        explicitChildNodes: true,
                        child: DefaultTextStyle.merge(
                          style: theme.tabBarTheme.unselectedLabelStyle,
                          child: IconTheme.merge(
                            data: IconThemeData(
                              color: theme.tabBarTheme.unselectedLabelColor,
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final (index, feed) in feeds.indexed)
                                  MergeSemantics(
                                    child: InkWell(
                                      onTap: () => onTap(index),
                                      child: Semantics(
                                        role: SemanticsRole.tab,
                                        selected: false,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                          ),
                                          child: _tabLabel(feed, l10n),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    )
                  : TabBar(
                      controller: controller,
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      onTap: onTap,
                      padding: barPadding,
                      tabs: [
                        for (final feed in feeds)
                          Tab(child: _tabLabel(feed, l10n)),
                      ],
                    ),
            ),
            const CraftskyDivider(),
          ],
        ),
      ),
    );
  }

  Widget _tabLabel(HomeFeedDefinition feed, AppLocalizations l10n) =>
      switch (feed.craftType) {
        '' || null => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              switch (feed.source) {
                HomeFeedSource.following => CraftskyIcons.people,
                HomeFeedSource.extendedNetwork => CraftskyIcons.extendedNetwork,
                HomeFeedSource.projects => CraftskyIcons.home,
              },
              size: 18,
            ),
            const SizedBox(width: 6),
            Text(homeFeedLabel(feed, l10n)),
          ],
        ),
        final craft => CraftIconLabel(craft: craft, label: feed.label!),
      };
}

class _ProjectTabScrollView extends ConsumerStatefulWidget {
  const new({
    required this.craftType,
    required this.filters,
    required this.sort,
    required this.controller,
    required this.onRemoveFilter,
    required this.onClearFilters,
    super.key,
  });

  final String craftType;
  final ProjectBrowseFilters filters;
  final SearchSort sort;
  final ScrollController controller;
  final void Function(ProjectBrowseFilterFamily family, String value)
  onRemoveFilter;
  final VoidCallback onClearFilters;

  @override
  ConsumerState<_ProjectTabScrollView> createState() =>
      _ProjectTabScrollViewState();
}

class _ProjectTabScrollViewState extends ConsumerState<_ProjectTabScrollView>
    with AutomaticKeepAliveClientMixin<_ProjectTabScrollView> {
  // Retain both the scroll position and the feed subscription while offscreen.
  // A reload could otherwise clamp a deep offset to the loading skeleton.
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final query = ProjectBrowseQuery(
      craftTypes: widget.craftType.isEmpty ? [] : [widget.craftType],
      filters: widget.filters,
      sort: widget.sort,
    );
    final projectFeedAsync = ref.watch(
      projectFeedProvider(query, audience: ref.read(browsingContextProvider)),
    );
    return YarnRefreshScrollView(
      controller: widget.controller,
      onRefresh: () async {
        final _ = await ref.refresh(
          projectFeedProvider(
            query,
            audience: ref.read(browsingContextProvider),
          ).future,
        );
      },
      slivers: [
        SliverToBoxAdapter(
          child: _ActiveFilterChips(
            craftType: widget.craftType,
            filters: widget.filters,
            onRemove: widget.onRemoveFilter,
            onClear: widget.onClearFilters,
          ),
        ),
        switch (projectFeedAsync) {
          AsyncValue(:final value?) => _ProjectPostSlivers(
            posts: value.items,
            isLoadingMore: projectFeedAsync.isLoading,
            hasLoadMoreError: projectFeedAsync.hasError,
            hasActiveFilters: widget.filters.toQueryParameters().isNotEmpty,
            onClearFilters: widget.onClearFilters,
            onNearEnd: () => ref
                .read(
                  projectFeedProvider(
                    query,
                    audience: ref.read(browsingContextProvider),
                  ).notifier,
                )
                .loadMore(),
          ),
          _ when projectFeedAsync.hasError => _ProjectErrorSliver(
            onRetry: () => ref.invalidate(
              projectFeedProvider(
                query,
                audience: ref.read(browsingContextProvider),
              ),
            ),
          ),
          _ => CraftskySkeletonSliverList(
            itemCount: 3,
            itemBuilder: (context, index) => PostCardSkeleton(
              showMedia: index == 0,
            ),
          ),
        },
      ],
      scrollViewKey: PageStorageKey<String>('projects_tab_${widget.craftType}'),
    );
  }
}

class _ProjectPostSlivers extends ConsumerWidget {
  const new({
    required this.posts,
    required this.isLoadingMore,
    required this.hasLoadMoreError,
    required this.hasActiveFilters,
    required this.onClearFilters,
    required this.onNearEnd,
  });

  final List<Post> posts;
  final bool isLoadingMore;
  final bool hasLoadMoreError;
  final bool hasActiveFilters;
  final VoidCallback onClearFilters;
  final VoidCallback onNearEnd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final viewerDid = switch (ref.watch(authSessionProvider).value) {
      SignedIn(:final did) => did,
      _ => null,
    };
    return AutoPaginatedSliverList(
      itemCount: posts.length,
      emptyState: CraftskyEmptyState(
        icon: CraftskyIcons.projects,
        title: l10n.projectsTitle,
        subtitle: l10n.projectsEmpty,
        actionLabel: hasActiveFilters ? l10n.projectsClearFiltersAction : null,
        onAction: hasActiveFilters ? onClearFilters : null,
      ),
      isLoadingMore: isLoadingMore,
      hasLoadMoreError: hasLoadMoreError,
      onNearEnd: onNearEnd,
      itemBuilder: (context, index) {
        final post = posts[index];
        return PostCard(
          post: post,
          collapseBody: true,
          imageInteractionMode: PostCardImageInteractionMode.navigate,
          hideWhenAuthorProtected: true,
          allowProfilePinAction: true,
          onOpenPost: (imageCid) => PostThreadRoute(
            imageCid: imageCid,
            did: post.author.did,
            rkey: post.rkey,
          ).push<void>(context),
          onReply: () => PostThreadRoute(
            did: post.author.did,
            rkey: post.rkey,
            showComments: true,
          ).push<void>(context),
          onLike: () =>
              ref.read(toggleLikePostProvider.notifier).toggle(post: post),
          onRepost: () =>
              ref.read(toggleRepostPostProvider.notifier).toggle(post: post),
          onQuote: (imageIndex) => unawaited(
            showPostComposerSheet(
              context,
              quoteTarget: post,
              quoteImageIndex: imageIndex,
            ),
          ),
          onDelete: viewerDid == post.author.did
              ? () => unawaited(_confirmProjectPostDelete(context, ref, post))
              : null,
          onReport: viewerDid != null && viewerDid != post.author.did
              ? () => showPostReportSheet(context, ref, post)
              : null,
          replyTooltip: l10n.postCommentAction,
        );
      },
    );
  }
}

Future<void> _confirmProjectPostDelete(
  BuildContext context,
  WidgetRef ref,
  Post post,
) async {
  final l10n = AppLocalizations.of(context);
  await showCraftskyDestructiveConfirmDialog(
    context,
    title: l10n.postDeleteTitle,
    message: l10n.postDeleteMessage,
    confirmLabel: l10n.postDeleteConfirm,
    onConfirm: () => ref.read(deletePostProvider.notifier).delete(post: post),
  );
}

class _ProjectErrorSliver extends StatelessWidget {
  const new({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Center(
        child: TextButton.icon(
          onPressed: onRetry,
          icon: const Icon(CraftskyIconsBold.refresh),
          label: Text(l10n.projectsLoadError),
        ),
      ),
    );
  }
}

class _ActiveFilterChips extends StatelessWidget {
  const new({
    required this.craftType,
    required this.filters,
    required this.onRemove,
    required this.onClear,
  });

  final String craftType;
  final ProjectBrowseFilters filters;
  final void Function(ProjectBrowseFilterFamily family, String value) onRemove;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final spacing =
        Theme.of(context).extension<SpacingTheme>() ?? const SpacingTheme();
    final chips = _activeFilters(
      filters,
      craftType,
      l10n.projectsFilterSelfDrafted,
    );
    if (chips.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.fromLTRB(spacing.sp4, 0, spacing.sp4, spacing.sp2),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(
          spacing: spacing.sp2,
          runSpacing: spacing.sp2,
          children: [
            for (final chip in chips)
              InputChip(
                label: Text(chip.label),
                onDeleted: () => onRemove(chip.family, chip.value),
              ),
            TextButton(
              onPressed: onClear,
              child: Text(l10n.projectsClearFiltersAction),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChipData {
  const new({
    required this.family,
    required this.value,
    required this.label,
  });

  final ProjectBrowseFilterFamily family;
  final String value;
  final String label;
}

List<_FilterChipData> _activeFilters(
  ProjectBrowseFilters filters,
  String craftType,
  String selfDraftedLabel,
) => [
  for (final value in filters.status)
    _FilterChipData(
      family: ProjectBrowseFilterFamily.status,
      value: value,
      label: _optionLabel(ProjectOptionCatalogs.statuses, value),
    ),
  for (final value in filters.patternDifficulty)
    _FilterChipData(
      family: ProjectBrowseFilterFamily.patternDifficulty,
      value: value,
      label: _optionLabel(ProjectOptionCatalogs.patternDifficulties, value),
    ),
  if (filters.selfDrafted)
    _FilterChipData(
      family: ProjectBrowseFilterFamily.selfDrafted,
      value: 'true',
      label: selfDraftedLabel,
    ),
  for (final value in filters.color)
    _FilterChipData(
      family: ProjectBrowseFilterFamily.color,
      value: value,
      label: _optionLabel(ProjectOptionCatalogs.colours, value),
    ),
  for (final value in filters.designTag)
    _FilterChipData(
      family: ProjectBrowseFilterFamily.designTag,
      value: value,
      label: _optionLabel(ProjectOptionCatalogs.designTags, value),
    ),
  for (final value in filters.selectedProjectItems)
    _FilterChipData(
      family: ProjectBrowseFilterFamily.projectItem,
      value: value,
      label: projectItemFilterLabel(
        projectItemSelectOptions(craftType),
        value,
      ),
    ),
  for (final value in filters.yarnWeight)
    _FilterChipData(
      family: ProjectBrowseFilterFamily.yarnWeight,
      value: value,
      label: _optionLabel(ProjectOptionCatalogs.yarnWeights, value),
    ),
  for (final value in filters.piecingTechnique)
    _FilterChipData(
      family: ProjectBrowseFilterFamily.piecingTechnique,
      value: value,
      label: _optionLabel(
        ProjectOptionCatalogs.quiltingPiecingTechniques,
        value,
      ),
    ),
  for (final value in filters.quiltingMethod)
    _FilterChipData(
      family: ProjectBrowseFilterFamily.quiltingMethod,
      value: value,
      label: _optionLabel(ProjectOptionCatalogs.quiltingMethods, value),
    ),
  for (final filter in ProjectDetailFilters.forCraft(craftType))
    for (final value in filters.valuesFor(filter.family))
      _FilterChipData(
        family: filter.family,
        value: value,
        label: _optionLabel(filter.allOptionsFor(craftType), value),
      ),
];

String _optionLabel(Iterable<ProjectOption> options, String value) {
  for (final option in options) {
    if (option.value == value) return option.label;
  }
  final hash = value.lastIndexOf('#');
  if (hash >= 0 && hash < value.length - 1) return value.substring(hash + 1);
  return value;
}
