import 'dart:async';
import 'dart:convert';

import 'package:craftsky_app/auth/models/auth_state.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/widgets/post_card.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/moderation/widgets/report_flow.dart';
import 'package:craftsky_app/profile/models/profile_account_summary.dart';
import 'package:craftsky_app/profile/models/profile_handle.dart';
import 'package:craftsky_app/profile/providers/recent_members_provider.dart';
import 'package:craftsky_app/profile/widgets/profile_account_list_tile.dart';
import 'package:craftsky_app/profile/widgets/profile_avatar.dart';
import 'package:craftsky_app/projects/options/project_option.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';
import 'package:craftsky_app/projects/providers/preferred_craft_links_provider.dart';
import 'package:craftsky_app/router/app_shell_drawer.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/safety/search_support_notice.dart';
import 'package:craftsky_app/search/models/blank_search_data.dart';
import 'package:craftsky_app/search/models/hashtag_search_page.dart';
import 'package:craftsky_app/search/models/profile_search_page.dart';
import 'package:craftsky_app/search/models/recent_search.dart';
import 'package:craftsky_app/search/models/search_queries.dart';
import 'package:craftsky_app/search/models/search_results_tab.dart';
import 'package:craftsky_app/search/models/search_suggestions.dart';
import 'package:craftsky_app/search/providers/blank_search_provider.dart';
import 'package:craftsky_app/search/providers/hashtag_result_search_provider.dart';
import 'package:craftsky_app/search/providers/post_search_provider.dart';
import 'package:craftsky_app/search/providers/profile_search_provider.dart';
import 'package:craftsky_app/search/providers/project_search_provider.dart';
import 'package:craftsky_app/search/providers/recent_searches_provider.dart';
import 'package:craftsky_app/search/providers/search_suggestions_provider.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/browsing/browsing_context.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/shared/messaging/context_messenger_extension.dart';
import 'package:craftsky_app/shared/widgets/auto_paginated_list_view.dart';
import 'package:craftsky_app/shared/widgets/craft_icon.dart';
import 'package:craftsky_app/shared/widgets/craftsky_empty_state.dart';
import 'package:craftsky_app/shared/widgets/craftsky_skeleton.dart';
import 'package:craftsky_app/theme/brand_text_field.dart';
import 'package:craftsky_app/theme/craftsky_divider.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:craftsky_app/theme/yarn_refresh_scroll_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

part 'blank_search_view.dart';
part 'search_results_tabs.dart';
part 'suggestion_list.dart';

const _suggestionDebounce = Duration(milliseconds: 300);

class SearchPage extends ConsumerStatefulWidget {
  const new({super.key, this.q, this.tab});

  final String? q;
  final SearchResultsTab? tab;

  @override
  ConsumerState<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends ConsumerState<SearchPage> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  Timer? _debounce;
  String _draftQuery = '';
  String _debouncedQuery = '';

  bool get _hasSubmittedQuery => (widget.q ?? '').trim().isNotEmpty;

  @override
  void initState() {
    super.initState();
    _draftQuery = widget.q ?? '';
    _debouncedQuery = _draftQuery;
    _controller = TextEditingController(text: _draftQuery);
    _focusNode = FocusNode()..addListener(_handleFocusChange);
  }

  @override
  void didUpdateWidget(covariant SearchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.q != widget.q) {
      final next = widget.q ?? '';
      _debounce?.cancel();
      _draftQuery = next;
      _debouncedQuery = next;
      _controller.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
      if (next.isNotEmpty) _focusNode.unfocus();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _focusNode
      ..removeListener(_handleFocusChange)
      ..dispose();
    _controller.dispose();
    super.dispose();
  }

  void _handleFocusChange() => setState(() {});

  void _onQueryChanged(String value) {
    setState(() => _draftQuery = value);
    _debounce?.cancel();
    if (ref.read(isGuestBrowsingProvider)) return;
    _debounce = Timer(_suggestionDebounce, () {
      if (!mounted) return;
      setState(() => _debouncedQuery = value);
    });
  }

  void _clearText() {
    _debounce?.cancel();
    _controller.clear();
    setState(() {
      _draftQuery = '';
      _debouncedQuery = '';
    });
    _focusNode.requestFocus();
    if (ref.read(isGuestBrowsingProvider)) const SearchRoute().go(context);
  }

  void _cancelSearch() {
    _debounce?.cancel();
    _controller.clear();
    setState(() {
      _draftQuery = '';
      _debouncedQuery = '';
    });
    _focusNode.unfocus();
    const SearchRoute().go(context);
  }

  Future<void> _submitQuery([String? value]) async {
    final query = (value ?? _controller.text).trim();
    if (query.isEmpty) return;
    await _saveQueryRecent(query);
    if (!mounted) return;
    final tab = switch (query[0]) {
      '@' => SearchResultsTab.profiles,
      '#' => SearchResultsTab.tags,
      _ => null,
    };
    SearchRoute(q: query, tab: tab).go(context);
  }

  Future<void> _saveQueryRecent(String query) {
    if (ref.read(isGuestBrowsingProvider)) return Future<void>.value();
    assert(query.isNotEmpty, 'query must not be empty');
    return ref
        .read(saveRecentSearchProvider.notifier)
        .save(
          SaveRecentSearchRequest(
            type: RecentSearchType.query,
            displayLabel: query,
            payload: QueryRecentSearchPayload(q: query),
          ),
        );
  }

  Future<void> _openResultTab(SearchResultsTab tab) async {
    final query = _controller.text.trim();
    if (query.isEmpty) return;
    await _saveQueryRecent(query);
    if (!mounted) return;
    SearchRoute(q: query, tab: tab).go(context);
  }

  Future<void> _saveProfileRecent(ProfileAccountSummary profile) async {
    if (ref.read(isGuestBrowsingProvider)) return;
    final handle = ProfileHandle(profile.handle);
    await ref
        .read(saveRecentSearchProvider.notifier)
        .save(
          SaveRecentSearchRequest(
            type: RecentSearchType.profile,
            displayLabel: handle.currentLabel(
              unavailableLabel: AppLocalizations.of(context).handleUnavailable,
            ),
            payload: ProfileRecentSearchPayload(
              did: profile.did,
              handle: profile.handle.toString(),
              displayName: profile.displayName,
              avatar: profile.avatar,
              crafts: profile.crafts,
            ),
          ),
        );
  }

  Future<void> _openHashtag(String tag) async {
    await _saveHashtagRecent(tag);
    if (!mounted) return;
    await TagSearchRoute(tag: tag).push<void>(context);
  }

  Future<void> _saveHashtagRecent(String tag) {
    if (ref.read(isGuestBrowsingProvider)) return Future<void>.value();
    return ref
        .read(saveRecentSearchProvider.notifier)
        .save(
          SaveRecentSearchRequest(
            type: RecentSearchType.hashtag,
            displayLabel: '#$tag',
            payload: HashtagRecentSearchPayload(tag: tag),
          ),
        );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (!ref.watch(isGuestBrowsingProvider)) {
      ref
        ..listen(saveRecentSearchProvider, (_, next) {
          if (next.hasError) context.showError(l10n.searchRecentSaveError);
        })
        ..listen(deleteRecentSearchProvider, (_, next) {
          if (next.hasError) context.showError(l10n.searchRecentDeleteError);
        });
    }

    final spacing =
        Theme.of(context).extension<SpacingTheme>() ?? const SpacingTheme();
    final draft = _draftQuery.trim();
    final guest = ref.watch(isGuestBrowsingProvider);
    final showSuggestions =
        !guest && !_hasSubmittedQuery && _focusNode.hasFocus;
    final headerSlivers = _headerSlivers(l10n, spacing);
    if (_hasSubmittedQuery) {
      return Scaffold(
        body: _SearchResultsTabs(
          query: widget.q!.trim(),
          initialTab: widget.tab ?? SearchResultsTab.posts,
          onOpenHashtag: _openHashtag,
          headerSlivers: [
            // Informational only: no changes to the search request/results.
            SliverAppBar(
              leading: AppShellDrawerScope.maybeOf(context) == null
                  ? null
                  : const AppShellDrawerButton(),
              title: Text(l10n.searchTitle),
              actions: [
                TextButton(
                  onPressed: () =>
                      AdvancedSearchRoute(words: _controller.text.trim())
                          .push<void>(context),
                  child: const Text('Advanced'),
                ),
              ],
              pinned: true,
            ),
            SliverPersistentHeader(
              pinned: true,
              delegate: _SearchInputHeaderDelegate(
                child: _SearchInputHeader(
                  l10n: l10n,
                  spacing: spacing,
                  controller: _controller,
                  focusNode: _focusNode,
                  draftQuery: _draftQuery,
                  onClear: _clearText,
                  onChanged: _onQueryChanged,
                  onSubmitted: _submitQuery,
                  onCancel: _cancelSearch,
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SearchSupportNotice(query: widget.q!.trim()),
            ),
          ],
        ),
      );
    }

    final body = guest
        ? <Widget>[
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Submit a search to explore CraftSky'),
              ),
            ),
          ]
        : switch ((_hasSubmittedQuery, showSuggestions, draft.isEmpty)) {
            (true, _, _) => const <Widget>[],
            (false, true, true) => const <Widget>[],
            (false, true, false) => _SuggestionList.slivers(
              context: context,
              ref: ref,
              query: _debouncedQuery.trim(),
              isWaitingForDebounce: _debouncedQuery.trim() != draft,
              beforeOpenProfile: _saveProfileRecent,
              onOpenHashtag: _openHashtag,
              onViewAllProfiles: () =>
                  _openResultTab(SearchResultsTab.profiles),
              onViewAllHashtags: () => _openResultTab(SearchResultsTab.tags),
            ),
            _ => _BlankSearchView.slivers(
              context: context,
              ref: ref,
              onOpenQuery: (query) => SearchRoute(q: query).go(context),
              onOpenHashtag: (tag) =>
                  TagSearchRoute(tag: tag).push<void>(context),
              onOpenProfile: (did) => unawaited(
                UserProfileRoute(did: did).push<void>(context),
              ),
              beforeOpenMaker: _saveProfileRecent,
            ),
          };

    return Scaffold(
      body: CustomScrollView(slivers: [...headerSlivers, ...body]),
    );
  }

  List<Widget> _headerSlivers(AppLocalizations l10n, SpacingTheme spacing) {
    return [
      SliverAppBar(
        leading: AppShellDrawerScope.maybeOf(context) == null
            ? null
            : const AppShellDrawerButton(),
        title: Text(l10n.searchTitle),
        actions: [
          TextButton(
            onPressed: () =>
                AdvancedSearchRoute(words: _controller.text.trim())
                    .push<void>(context),
            child: const Text('Advanced'),
          ),
        ],
        pinned: true,
      ),
      SliverToBoxAdapter(
        child: _SearchInputHeader(
          l10n: l10n,
          spacing: spacing,
          controller: _controller,
          focusNode: _focusNode,
          draftQuery: _draftQuery,
          onClear: _clearText,
          onChanged: _onQueryChanged,
          onSubmitted: _submitQuery,
          onCancel: _cancelSearch,
        ),
      ),
    ];
  }
}

class _SearchInputHeaderDelegate extends SliverPersistentHeaderDelegate {
  const new({required this.child});

  final Widget child;

  static const double height = 76;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return child;
  }

  @override
  bool shouldRebuild(covariant _SearchInputHeaderDelegate oldDelegate) {
    return child != oldDelegate.child;
  }
}

class _SearchInputHeader extends StatelessWidget {
  const new({
    required this.l10n,
    required this.spacing,
    required this.controller,
    required this.focusNode,
    required this.draftQuery,
    required this.onClear,
    required this.onChanged,
    required this.onSubmitted,
    required this.onCancel,
  });

  final AppLocalizations l10n;
  final SpacingTheme spacing;
  final TextEditingController controller;
  final FocusNode focusNode;
  final String draftQuery;
  final VoidCallback onClear;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final swatches = Theme.of(context).extension<BrandSwatchTheme>()!;
    return ColoredBox(
      color: swatches.paper,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          spacing.sp4,
          spacing.sp2,
          spacing.sp4,
          spacing.sp2,
        ),
        child: Row(
          children: [
            Expanded(
              child: BrandTextField(
                label: l10n.searchTitle,
                showLabel: false,
                textFieldKey: const ValueKey('search-input'),
                controller: controller,
                focusNode: focusNode,
                hintText: l10n.searchHint,
                prefixIcon: const Icon(CraftskyIcons.search),
                suffixIcon: draftQuery.isEmpty
                    ? null
                    : IconButton(
                        tooltip: l10n.searchClearAction,
                        icon: const Icon(CraftskyIconsBold.clear),
                        onPressed: onClear,
                      ),
                textInputAction: TextInputAction.search,
                autocorrect: false,
                enableSuggestions: false,
                onChanged: onChanged,
                onSubmitted: onSubmitted,
              ),
            ),
            if (focusNode.hasFocus) ...[
              SizedBox(width: spacing.sp2),
              TextButton(
                onPressed: onCancel,
                child: Text(l10n.searchCancelAction),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PostList extends ConsumerWidget {
  const new({
    required this.posts,
    required this.emptyState,
    required this.isLoadingMore,
    required this.hasLoadMoreError,
    required this.onNearEnd,
  });

  final List<Post> posts;
  final Widget emptyState;
  final bool isLoadingMore;
  final bool hasLoadMoreError;
  final VoidCallback onNearEnd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authSessionProvider).value;
    return AutoPaginatedSliverList(
      itemCount: posts.length,
      emptyState: emptyState,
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
          onOpenPost: (imageCid) => PostThreadRoute(
            imageCid: imageCid,
            did: post.author.did,
            rkey: post.rkey,
          ).push<void>(context),
          onReport: auth is SignedIn && post.author.did != auth.did
              ? () => showPostReportSheet(context, ref, post)
              : null,
        );
      },
    );
  }
}

class _ProfileResultTile extends StatelessWidget {
  const new({required this.profile, this.beforeOpen});

  final ProfileSearchResult profile;
  final Future<void> Function()? beforeOpen;

  @override
  Widget build(BuildContext context) {
    return ProfileAccountListTile(
      account: profile.summary,
      beforeOpen: beforeOpen,
    );
  }
}

class _HashtagResultTile extends StatelessWidget {
  new({required HashtagSearchResult hashtag, required this.onTap})
    : tag = hashtag.tag,
      postCount = hashtag.postCount,
      trailing = null;

  const new recent({required this.tag, required this.onTap, this.trailing})
    : postCount = null;

  final String tag;
  final int? postCount;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final count = postCount;
    return _SearchResultTile(
      leading: const Text('#'),
      title: '#$tag',
      subtitle: count == null
          ? null
          : AppLocalizations.of(context).searchTagPostCount(count),
      trailing: trailing,
      onTap: onTap,
    );
  }
}

class _SearchResultTile extends StatelessWidget {
  const new({
    required this.leading,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.trailing,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    horizontalTitleGap: 12,
    minLeadingWidth: 0,
    leading: SizedBox.square(
      dimension: ProfileAvatarSize.small.outerDimension,
      child: CircleAvatar(child: leading),
    ),
    title: Text(title),
    subtitle: subtitle == null ? null : Text(subtitle!),
    trailing: trailing,
    onTap: onTap,
  );
}

class _ErrorView extends StatelessWidget {
  const new({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final spacing =
        Theme.of(context).extension<SpacingTheme>() ?? const SpacingTheme();
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message),
            SizedBox(height: spacing.sp2),
            TextButton.icon(
              onPressed: onRetry,
              icon: const Icon(CraftskyIconsBold.refresh),
              label: Text(l10n.retryButton),
            ),
          ],
        ),
      ),
    );
  }
}

String _optionLabel(Iterable<ProjectOption> options, String value) {
  for (final option in options) {
    if (option.value == value) return option.label;
  }
  final hash = value.lastIndexOf('#');
  if (hash >= 0 && hash < value.length - 1) return value.substring(hash + 1);
  return value;
}
