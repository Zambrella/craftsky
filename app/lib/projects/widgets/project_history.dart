import 'dart:async';

import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/providers/post_provider.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/projects/data/project_relationships_api.dart';
import 'package:craftsky_app/projects/models/project_relationships.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/browsing/browsing_context.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/shared/time/relative_time_text.dart';
import 'package:craftsky_app/theme/stitch_progress_indicator.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

Map<String, dynamic>? _navigation(
  WidgetRef ref,
  Post post,
  BrowsingContext audience,
) =>
    post.projectNavigation ??
    ref
        .watch(postProvider(post.author.did, post.rkey, audience: audience))
        .value
        ?.projectNavigation;

Future<void> _openPost(BuildContext context, ProjectPostAddress post) =>
    PostThreadRoute(
      did: post.did.value,
      rkey: post.rkey.value,
    ).push<void>(context);

class ProjectHistoryTimeline extends ConsumerWidget {
  const new({required this.post, required this.child, super.key});

  final Post post;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (post.project == null || post.isProtected || post.reply != null) {
      return child;
    }
    final audience = ref.watch(browsingContextProvider);
    return _Timeline(
      key: ValueKey((post.uri, audience)),
      post: (uri: post.uri, did: post.author.did, rkey: post.rkey),
      audience: audience,
      enabled: _navigation(ref, post, audience)?['hasHistory'] == true,
      child: child,
    );
  }
}

class _Timeline extends ConsumerStatefulWidget {
  const new({
    required this.post,
    required this.audience,
    required this.enabled,
    required this.child,
    super.key,
  });

  final ProjectPostAddress post;
  final BrowsingContext audience;
  final bool enabled;
  final Widget child;

  @override
  ConsumerState<_Timeline> createState() => _TimelineState();
}

class _HistorySide {
  List<ProjectHistoryItem> items = const [];
  String? cursor;
  bool loading = false;
  bool failed = false;

  bool get visible => items.isNotEmpty || cursor != null || loading || failed;
}

class _TimelineState extends ConsumerState<_Timeline> {
  final GlobalKey _currentPost = GlobalKey();
  final GlobalKey _timeline = GlobalKey();
  final _cancellation = CancelToken();
  final _newer = _HistorySide();
  final _older = _HistorySide();
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(covariant _Timeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    _start();
  }

  @override
  void dispose() {
    _cancellation.cancel();
    super.dispose();
  }

  void _start() {
    if (!widget.enabled || _started) return;
    _started = true;
    unawaited(_load(ProjectHistoryDirection.newer));
    unawaited(_load(ProjectHistoryDirection.older));
  }

  bool get _isCurrent =>
      mounted &&
      widget.enabled &&
      ref.read(browsingContextProvider) == widget.audience;

  Future<void> _load(ProjectHistoryDirection direction) async {
    final newer = direction == ProjectHistoryDirection.newer;
    final side = newer ? _newer : _older;
    if (side.loading || !_isCurrent) return;
    setState(() {
      side
        ..loading = true
        ..failed = false;
    });

    final api = ref.read(projectRelationshipsApiProvider);
    var cursor = side.cursor;
    Future<ProjectHistoryPage> read(String? after) => api.history(
      widget.post,
      direction: direction,
      cursor: after,
      cancelToken: _cancellation,
    );
    bool canApply() =>
        _isCurrent && identical(api, ref.read(projectRelationshipsApiProvider));

    try {
      late ProjectHistoryPage page;
      try {
        page = await read(cursor);
      } on ApiBadRequest catch (error) {
        if (cursor == null || error.code != 'invalid_cursor') rethrow;
        if (!canApply()) return;
        cursor = null;
        page = await read(null);
      }
      if (!mounted || !canApply()) return;
      final position = Scrollable.maybeOf(context)?.position;
      final viewport = position?.context.notificationContext
          ?.findRenderObject();
      final bottom = _positionOf(_timeline, bottom: true);
      final belowTimeline =
          bottom != null &&
          viewport is RenderBox &&
          bottom <= viewport.localToGlobal(Offset.zero).dy;
      final preserve =
          position != null &&
          position.hasContentDimensions &&
          ((newer && side.cursor != null) ||
              (position.pixels > position.minScrollExtent &&
                  (newer || (belowTimeline && side.cursor == null))));
      final anchor = belowTimeline ? _timeline : _currentPost;
      final oldPosition = preserve
          ? _positionOf(anchor, bottom: belowTimeline)
          : null;
      final offset = preserve ? position.pixels : null;
      final retained = cursor == null
          ? const <ProjectHistoryItem>[]
          : side.items;
      final seen = {widget.post.uri, ...retained.map((item) => item.post.uri)};
      final next = page.items.where((item) => seen.add(item.post.uri));
      setState(() {
        side
          ..items = newer ? [...next, ...retained] : [...retained, ...next]
          ..cursor = page.cursor
          ..loading = false;
      });
      if (oldPosition != null && offset != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          // Keep the viewed post at its previous screen position. A comments
          // reveal or a scroll that already took place takes precedence.
          if (!_isCurrent ||
              Scrollable.maybeOf(context)?.position != position ||
              position!.pixels != offset) {
            return;
          }
          final newPosition = _positionOf(anchor, bottom: belowTimeline);
          if (newPosition != null && newPosition != oldPosition) {
            position.jumpTo(
              (offset + newPosition - oldPosition).clamp(
                position.minScrollExtent,
                position.maxScrollExtent,
              ),
            );
          }
        });
      }
    } on Object {
      if (!canApply()) return;
      setState(() {
        side
          ..loading = false
          ..failed = true;
      });
    }
  }

  double? _positionOf(GlobalKey key, {required bool bottom}) {
    final render = key.currentContext?.findRenderObject();
    return render is RenderBox && render.hasSize && render.attached
        ? render.localToGlobal(Offset(0, bottom ? render.size.height : 0)).dy
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spacing = theme.extension<SpacingTheme>()!;
    final hasRelatedPosts =
        widget.enabled && (_newer.items.isNotEmpty || _older.items.isNotEmpty);
    final groupInset = EdgeInsetsDirectional.only(
      start: hasRelatedPosts ? spacing.sp4 * 2 : spacing.sp4,
      end: spacing.sp4,
    );

    return Stack(
      key: _timeline,
      children: [
        if (hasRelatedPosts)
          PositionedDirectional(
            start: spacing.sp4 - 0.5,
            top: spacing.sp2,
            bottom: spacing.sp2,
            width: 1,
            child: ColoredBox(color: theme.colorScheme.outlineVariant),
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.enabled && _newer.visible)
              Padding(
                padding: groupInset,
                child: _HistoryGroup(
                  newer: true,
                  side: _newer,
                  onLoad: () => unawaited(_load(ProjectHistoryDirection.newer)),
                ),
              ),
            Stack(
              key: _currentPost,
              children: [
                if (hasRelatedPosts)
                  PositionedDirectional(
                    start: spacing.sp4 - 6.5,
                    top: spacing.sp3 + 17.5,
                    child: const _TimelineMarker(featured: true),
                  ),
                Padding(
                  padding: EdgeInsetsDirectional.only(
                    start: hasRelatedPosts ? spacing.sp4 : 0,
                  ),
                  child: widget.child,
                ),
              ],
            ),
            if (widget.enabled && _older.visible)
              Padding(
                padding: groupInset,
                child: _HistoryGroup(
                  newer: false,
                  side: _older,
                  onLoad: () => unawaited(_load(ProjectHistoryDirection.older)),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _HistoryGroup extends StatelessWidget {
  const new({
    required this.newer,
    required this.side,
    required this.onLoad,
  });

  final bool newer;
  final _HistorySide side;
  final VoidCallback onLoad;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spacing = theme.extension<SpacingTheme>()!;
    final l10n = AppLocalizations.of(context);
    final loadButton = OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: theme.colorScheme.primary,
        side: BorderSide(color: theme.colorScheme.outlineVariant),
        shape: const StadiumBorder(),
        minimumSize: const Size(0, 36),
        padding: EdgeInsets.symmetric(horizontal: spacing.sp3),
      ),
      onPressed: side.loading ? null : onLoad,
      icon: side.loading
          ? const StitchProgressIndicator(size: 16)
          : Icon(newer ? Icons.arrow_upward : Icons.arrow_downward, size: 16),
      label: Text(
        newer ? l10n.projectHistoryLoadNewer : l10n.projectHistoryLoadOlder,
      ),
    );
    final canLoadMore = side.cursor != null && !side.failed;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: newer ? l10n.projectHistoryNewer : l10n.projectHistoryOlder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (newer && canLoadMore)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: loadButton,
            ),
          for (final (index, item) in side.items.indexed) ...[
            if (index > 0) const Divider(height: 1),
            _HistoryRow(key: ValueKey(item.post.uri), item: item),
          ],
          if (side.loading && side.cursor == null)
            Semantics(
              liveRegion: true,
              child: Row(
                children: [
                  const StitchProgressIndicator(size: 16),
                  SizedBox(width: spacing.sp2),
                  Expanded(
                    child: Text(
                      newer
                          ? l10n.projectHistoryLoadingNewer
                          : l10n.projectHistoryLoadingOlder,
                    ),
                  ),
                ],
              ),
            ),
          if (side.failed)
            Padding(
              padding: EdgeInsets.symmetric(vertical: spacing.sp2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      newer
                          ? l10n.projectHistoryFailedNewer
                          : l10n.projectHistoryFailedOlder,
                    ),
                  ),
                  TextButton(
                    onPressed: onLoad,
                    child: Text(l10n.retryButton),
                  ),
                ],
              ),
            )
          else if (!newer && canLoadMore)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: loadButton,
            ),
        ],
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const new({required this.item, super.key});

  final ProjectHistoryItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spacing = theme.extension<SpacingTheme>()!;
    final swatches = theme.extension<BrandSwatchTheme>()!;
    final l10n = AppLocalizations.of(context);
    final post = item.post;
    final kind = item.isProjectUpdate
        ? l10n.projectUpdateLabel
        : l10n.projectLinkedPost;
    final warned = post.moderation?.warningKind != null;
    final caption = switch ((post.isProtected, warned)) {
      (true, _) => l10n.postUnavailablePlaceholder,
      (_, true) => l10n.projectHistoryContentWarning,
      _ => post.text.trim().replaceAll(RegExp(r'\s+'), ' '),
    };
    final status = item.isProjectUpdate && !post.isProtected && !warned
        ? post.project?.common.status?.trim()
        : null;
    final (badgeLabel, badgeColor) = switch (status) {
      'finished' || ProjectOptionCatalogs.finishedStatusToken => (
        l10n.projectHistoryFinishedBadge,
        swatches.done,
      ),
      'wip' || ProjectOptionCatalogs.wipStatusToken => (
        l10n.projectHistoryWipBadge,
        swatches.wip,
      ),
      _ => (null, null),
    };
    final secondaryStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        PositionedDirectional(
          start: -spacing.sp4 - 4.5,
          top: 20,
          child: _TimelineMarker(square: item.isProjectUpdate),
        ),
        InkWell(
          onTap: post.isProtected
              ? null
              : () => unawaited(
                  _openPost(
                    context,
                    (uri: post.uri, did: post.author.did, rkey: post.rkey),
                  ),
                ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              vertical: spacing.sp2,
              horizontal: spacing.sp3,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            kind,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (badgeLabel != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: badgeColor,
                                border: Border.all(
                                  color: theme.colorScheme.onSurface,
                                  width: 1.2,
                                ),
                                borderRadius: BorderRadius.circular(
                                  theme.extension<RadiusTheme>()!.rPill,
                                ),
                              ),
                              child: Text(
                                badgeLabel,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  fontSize: 11,
                                  height: 1.2,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (!post.isProtected) ...[
                      SizedBox(width: spacing.sp2),
                      RelativeTimeText(
                        timestamp: post.createdAt,
                        style: secondaryStyle,
                      ),
                    ],
                  ],
                ),
                if (caption.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    caption,
                    style: secondaryStyle,
                    maxLines: item.isProjectUpdate ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _TimelineMarker extends StatelessWidget {
  const new({this.square = false, this.featured = false});

  final bool square;
  final bool featured;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: featured ? 13 : 9,
      height: featured ? 13 : 9,
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(
          color: square || featured ? colors.primary : colors.outline,
        ),
        borderRadius: BorderRadius.circular(square ? 2 : 20),
      ),
      child: featured
          ? Center(
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colors.primary,
                ),
              ),
            )
          : null,
    );
  }
}
