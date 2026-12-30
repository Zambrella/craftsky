import 'dart:async';

import 'package:craftsky_app/auth/models/auth_state.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/challenges/challenges.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/models/timeline_page.dart';
import 'package:craftsky_app/feed/providers/delete_post_provider.dart';
import 'package:craftsky_app/feed/providers/feed_reselect_provider.dart';
import 'package:craftsky_app/feed/providers/timeline_provider.dart';
import 'package:craftsky_app/feed/providers/toggle_like_post_provider.dart';
import 'package:craftsky_app/feed/providers/toggle_repost_post_provider.dart';
import 'package:craftsky_app/feed/widgets/inline_pinch_zoom.dart';
import 'package:craftsky_app/feed/widgets/post_card.dart';
import 'package:craftsky_app/feed/widgets/post_composer_sheet.dart';
import 'package:craftsky_app/feed/widgets/post_type_chooser.dart';
import 'package:craftsky_app/keys.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/moderation/widgets/report_flow.dart';
import 'package:craftsky_app/projects/providers/preferred_project_crafts_provider.dart';
import 'package:craftsky_app/router/app_shell_drawer.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/shared/messaging/context_messenger_extension.dart';
import 'package:craftsky_app/shared/widgets/anchored_sliver_list.dart';
import 'package:craftsky_app/shared/widgets/craftsky_empty_state.dart';
import 'package:craftsky_app/shared/widgets/craftsky_skeleton.dart';
import 'package:craftsky_app/shared/widgets/scroll_to_top_button.dart';
import 'package:craftsky_app/theme/craftsky_context_menu.dart';
import 'package:craftsky_app/theme/craftsky_dialog.dart';
import 'package:craftsky_app/theme/craftsky_floating_action_button.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/form_factor.dart';
import 'package:craftsky_app/theme/stitch_progress_indicator.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:craftsky_app/theme/yarn_refresh_scroll_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

const _autoLoadMoreThreshold = 3;

class FeedPage extends ConsumerStatefulWidget {
  const new({
    this.embedded = false,
    this.active = true,
    this.extendedNetwork = false,
    this.homeReselectTarget = true,
    super.key,
  });

  final bool embedded;
  final bool active;
  final bool extendedNetwork;
  final bool homeReselectTarget;

  @override
  ConsumerState<FeedPage> createState() => _FeedPageState();
}

class _FeedPageState extends ConsumerState<FeedPage>
    with AutomaticKeepAliveClientMixin<FeedPage> {
  @override
  bool get wantKeepAlive => true;
  static const _scrollToTopThreshold = 200.0;
  final _scrollController = ScrollController();
  var _isPastScrollThreshold = false;
  var _isPinchingImage = false;
  var _wasActive = false;
  late int _lastHomeReselect = ref.read(feedReselectProvider);

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
  }

  @override
  void didUpdateWidget(FeedPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.homeReselectTarget != oldWidget.homeReselectTarget) {
      _lastHomeReselect = ref.read(feedReselectProvider);
    }
  }

  @override
  void dispose() {
    _scrollController
      ..removeListener(_handleScroll)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (widget.extendedNetwork && !widget.active && !_wasActive) {
      return const SizedBox.shrink();
    }
    _wasActive = _wasActive || widget.active;
    final l10n = AppLocalizations.of(context);
    final timelineAsync = widget.extendedNetwork
        ? ref.watch(extendedNetworkProvider)
        : ref.watch(timelineProvider);
    final hasItems = timelineAsync.value?.items.isNotEmpty ?? false;
    final isCompact = FormFactor.fromWidth(
      MediaQuery.sizeOf(context).width,
    ).isSmall;
    if (widget.embedded && widget.homeReselectTarget) {
      final reselection = ref.watch(feedReselectProvider);
      // A retained Home feed can receive the update after it reappears.
      if (widget.active && reselection != _lastHomeReselect) {
        _lastHomeReselect = reselection;
        WidgetsBinding.instance.addPostFrameCallback((_) => _reselectFeed());
      }
    } else if (!widget.embedded) {
      ref.listen(feedReselectProvider, (_, _) => _reselectFeed());
    }
    ref
      ..listen(deletePostProvider, (previous, next) {
        if (!widget.active) return;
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
        if (widget.active && next.hasError) {
          context.showError(l10n.postLikeError);
          ref.read(toggleLikePostProvider.notifier).reset();
        }
      })
      ..listen(toggleRepostPostProvider, (previous, next) {
        if (widget.active && next.hasError) {
          context.showError(l10n.postRepostError);
          ref.read(toggleRepostPostProvider.notifier).reset();
        }
      });
    final body = Stack(
      children: [
        InlinePinchZoomScope(
          onPinchChanged: _handleImagePinchChanged,
          child: YarnRefreshScrollView(
            scrollViewKey: keys.feed.scrollView(
              extendedNetwork: widget.extendedNetwork,
            ),
            notificationPredicate: (notification) =>
                !_isPinchingImage &&
                defaultScrollNotificationPredicate(notification),
            onRefresh: () async {
              if (widget.embedded) ref.invalidate(activeChallengesProvider);
              if (widget.extendedNetwork) {
                final _ = await ref.refresh(extendedNetworkProvider.future);
              } else {
                final _ = await ref.refresh(timelineProvider.future);
              }
            },
            headerSliverCount: widget.embedded ? 0 : 1,
            controller: _scrollController,
            slivers: [
              if (!widget.embedded)
                SliverAppBar(
                  leading: AppShellDrawerScope.maybeOf(context) == null
                      ? null
                      : const AppShellDrawerButton(),
                  title: Text(
                    widget.extendedNetwork
                        ? l10n.homeExtendedNetworkTab
                        : l10n.feedTitle,
                  ),
                  pinned: true,
                ),
              switch (timelineAsync) {
                AsyncValue(:final value?) => _FeedLoadedSlivers(
                  items: value.items,
                  hasMore: value.hasMore,
                  isLoadingMore: timelineAsync.isLoading,
                  hasLoadMoreError: timelineAsync.hasError,
                  extendedNetwork: widget.extendedNetwork,
                ),
                _ when timelineAsync.hasError => _FeedErrorSliver(
                  onRetry: _invalidate,
                ),
                _ => CraftskySkeletonSliverList(
                  itemCount: 3,
                  itemBuilder: (context, index) => PostCardSkeleton(
                    showMedia: index == 0,
                  ),
                ),
              },
              // Keep the last post's actions reachable above the compact FAB,
              // including when this feed is embedded in Home's scaffold.
              if (isCompact && hasItems)
                const SliverToBoxAdapter(child: SizedBox(height: 88)),
            ],
          ),
        ),
        Positioned(
          left: 16,
          bottom: isCompact && Directionality.of(context) == TextDirection.rtl
              ? 88
              : 16,
          child: ScrollToTopButton(
            visible: hasItems && _isPastScrollThreshold,
            tooltip: l10n.scrollToTopAction,
            onPressed: _scrollToTop,
          ),
        ),
      ],
    );
    if (widget.embedded) return body;
    return Scaffold(
      floatingActionButton: isCompact
          ? Builder(
              builder: (buttonContext) => CraftskyFloatingActionButton.extended(
                key: keys.feed.compose,
                tooltip: l10n.postComposeAction,
                onPressed: () => _openComposer(buttonContext),
                icon: const Icon(CraftskyIconsBold.add),
                label: Text(l10n.postComposeAction),
              ),
            )
          : null,
      body: body,
    );
  }

  void _handleScroll() {
    final isPastThreshold =
        _scrollController.hasClients &&
        _scrollController.offset >= _scrollToTopThreshold;
    if (isPastThreshold == _isPastScrollThreshold || !mounted) return;
    setState(() => _isPastScrollThreshold = isPastThreshold);
  }

  void _invalidate() {
    if (widget.extendedNetwork) {
      ref.invalidate(extendedNetworkProvider);
    } else {
      ref.invalidate(timelineProvider);
    }
  }

  void _reselectFeed() {
    if (!mounted || !widget.active) return;
    _scrollToTop();
    _invalidate();
  }

  void _handleImagePinchChanged(bool active) {
    if (_isPinchingImage == active || !mounted) return;
    // The refresh surface cancels multi-pointer pulls itself. Keep its
    // scrollable mounted so releasing a pinch preserves the feed position.
    setState(() => _isPinchingImage = active);
  }

  void _openComposer(BuildContext buttonContext) {
    unawaited(
      showTopLevelPostComposerChooser(
        buttonContext,
        position: craftskyContextMenuAnchorPosition(buttonContext),
      ),
    );
  }

  void _scrollToTop() {
    if (!_scrollController.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scrollController.jumpTo(_scrollController.position.minScrollExtent);
      return;
    }
    final durations = Theme.of(context).extension<DurationTheme>()!;
    _scrollController.animateTo(
      _scrollController.position.minScrollExtent,
      duration: durations.medium,
      curve: durations.ease,
    );
  }
}

class _FeedLoadedSlivers extends ConsumerWidget {
  const new({
    required this.items,
    required this.hasMore,
    required this.isLoadingMore,
    required this.hasLoadMoreError,
    this.extendedNetwork = false,
  });

  final List<TimelineItem> items;
  final bool hasMore;
  final bool isLoadingMore;
  final bool hasLoadMoreError;
  final bool extendedNetwork;

  Future<void> _loadMore(WidgetRef ref) => extendedNetwork
      ? ref.read(extendedNetworkProvider.notifier).loadMore()
      : ref.read(timelineProvider.notifier).loadMore();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final auth = ref.watch(authSessionProvider).value;
    return SliverMainAxisGroup(
      slivers: [
        if (items.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: CraftskyEmptyState(
              icon: CraftskyIcons.home,
              title: extendedNetwork
                  ? l10n.homeExtendedNetworkTab
                  : l10n.feedTitle,
              subtitle: extendedNetwork
                  ? l10n.feedExtendedNetworkEmpty
                  : l10n.feedEmpty,
              actionLabel: extendedNetwork
                  ? null
                  : l10n.feedConnectInstagramAction,
              onAction: extendedNetwork
                  ? null
                  : () => const InstagramMigrationRoute().push<void>(context),
              additionalActions: [
                TextButton(
                  onPressed: () => const SearchRoute().go(context),
                  child: Text(l10n.feedSearchAction),
                ),
                TextButton(
                  onPressed: () => FeedRoute(
                    craft: ref
                        .read(preferredProjectCraftsProvider)
                        .first
                        .value
                        .split('#')
                        .last,
                  ).go(context),
                  child: Text(l10n.feedViewProjectsAction),
                ),
              ],
            ),
          )
        else
          AnchoredSliverList(
            identities: [for (final item in items) item.itemKey],
            itemBuilder: (context, index) {
              if (hasMore &&
                  !isLoadingMore &&
                  !hasLoadMoreError &&
                  index >= items.length - _autoLoadMoreThreshold) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (context.mounted) {
                    unawaited(_loadMore(ref));
                  }
                });
              }
              final item = items[index];
              final post = item.post;
              return PostCard(
                key: keys.feed.post(post.uri),
                post: post,
                collapseBody: true,
                imageInteractionMode: PostCardImageInteractionMode.navigate,
                hideWhenAuthorProtected: true,
                allowProfilePinAction: true,
                repostReason: item.reason,
                followedBy: item.followedBy,
                onOpenPost: (imageCid) => PostThreadRoute(
                  imageCid: imageCid,
                  did: post.author.did,
                  rkey: post.rkey,
                ).push<void>(context),
                onLike: () => ref
                    .read(toggleLikePostProvider.notifier)
                    .toggle(post: post),
                onRepost: () => ref
                    .read(toggleRepostPostProvider.notifier)
                    .toggle(post: post),
                onQuote: (imageIndex) => unawaited(
                  showPostComposerSheet(
                    context,
                    quoteTarget: post,
                    quoteImageIndex: imageIndex,
                  ),
                ),
                onReply: () => PostThreadRoute(
                  did: post.author.did,
                  rkey: post.rkey,
                  showComments: true,
                ).push<void>(context),
                onDelete: auth is SignedIn && post.author.did == auth.did
                    ? () => _confirmDelete(context, ref, post)
                    : null,
                onReport: auth is SignedIn && post.author.did != auth.did
                    ? () => showPostReportSheet(context, ref, post)
                    : null,
                replyTooltip: l10n.postCommentAction,
              );
            },
          ),
        if (items.isNotEmpty && (isLoadingMore || hasLoadMoreError))
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Center(
                child: switch ((isLoadingMore, hasLoadMoreError)) {
                  (true, _) => const StitchProgressIndicator(),
                  (_, true) => TextButton.icon(
                    onPressed: () => _loadMore(ref),
                    icon: const Icon(CraftskyIconsBold.refresh),
                    label: Text(l10n.retryButton),
                  ),
                  _ => const SizedBox.shrink(),
                },
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _confirmDelete(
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
}

class _FeedErrorSliver extends StatelessWidget {
  const new({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(CraftskyIcons.error, color: theme.colorScheme.error),
            const SizedBox(height: 12),
            Text(l10n.feedLoadError, style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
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
