import 'dart:async';

import 'package:craftsky_app/home/models/home_feed_definition.dart';
import 'package:craftsky_app/home/models/home_feed_preferences.dart';
import 'package:craftsky_app/home/providers/home_feed_preferences_provider.dart';
import 'package:craftsky_app/home/widgets/home_feed_label.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/shared/browsing/browsing_context.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/shared/widgets/craft_icon.dart';
import 'package:craftsky_app/theme/craftsky_card.dart';
import 'package:craftsky_app/theme/craftsky_dialog.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/stitch_progress_indicator.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class ManageFeedsPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final browsing = ref.watch(browsingContextProvider);
    if (browsing is MemberBrowsingContext) {
      return _ManageFeedsEditor(
        key: ValueKey(browsing.lease),
        browsing: browsing,
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context).homeManageFeedsTitle),
      ),
    );
  }
}

class _ManageFeedsEditor extends ConsumerStatefulWidget {
  const new({required this.browsing, super.key});

  final MemberBrowsingContext browsing;

  @override
  ConsumerState<_ManageFeedsEditor> createState() => _ManageFeedsEditorState();
}

class _ManageFeedsEditorState extends ConsumerState<_ManageFeedsEditor>
    with SingleTickerProviderStateMixin {
  var _checkingLatest = true;
  var _saving = false;
  var _confirmingDiscard = false;
  HomeFeedSaveResult? _saveResult;
  HomeFeedPreferences? _draft;
  ({String id, HomeFeedLayout origin, bool hiding})? _visibilityMove;
  var _arriving = false;
  late final _rowAnimation = AnimationController(vsync: this)
    ..addListener(_updateMovePhase)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed && _visibilityMove != null) {
        setState(() => _visibilityMove = null);
      }
    });
  late final _departure = ReverseAnimation(
    _rowAnimation.drive(
      CurveTween(curve: const Interval(0, 0.5, curve: Curves.easeIn)),
    ),
  );
  late final Animation<double> _arrival = _rowAnimation.drive(
    CurveTween(curve: const Interval(0.5, 1, curve: Curves.easeOut)),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_isCurrent) return;
      final provider = homeFeedPreferencesProvider(widget.browsing);
      final result = ref.read(provider);
      if (!result.isLoading && result.value?.saving != true) {
        ref.invalidate(provider);
      }
      setState(() => _checkingLatest = false);
    });
  }

  @override
  void dispose() {
    _rowAnimation.dispose();
    super.dispose();
  }

  bool get _isCurrent =>
      mounted && ref.read(browsingContextProvider) == widget.browsing;

  Future<void> _save(
    HomeFeedPreferences draft,
  ) async {
    if (!_isCurrent || _saving || !identical(_draft, draft)) return;
    final provider = homeFeedPreferencesProvider(widget.browsing);
    final settings = ref.read(provider);
    final current = settings.asData?.value;
    if (current == null || current.saving || settings.isLoading) {
      return;
    }
    if (current.preferences.revision != draft.revision) {
      _clearStaleDraft();
      return;
    }
    setState(() {
      _saveResult = null;
      _saving = true;
      _visibilityMove = null;
    });
    _rowAnimation.stop();
    final result = await ref.read(provider.notifier).save(draft);
    if (!mounted || !_isCurrent) return;
    setState(() {
      _saveResult = result;
      _saving = false;
      if (result == HomeFeedSaveResult.saved ||
          result == HomeFeedSaveResult.conflict) {
        _draft = null;
      }
    });
    if (result == HomeFeedSaveResult.saved &&
        ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop(ref.read(provider).requireValue.preferences);
    }
  }

  void _clearStaleDraft() {
    _rowAnimation.stop();
    setState(() {
      _draft = null;
      _visibilityMove = null;
      _saveResult = HomeFeedSaveResult.conflict;
    });
  }

  Future<void> _discardAndClose() async {
    if (_confirmingDiscard || _saving) return;
    _confirmingDiscard = true;
    final l10n = AppLocalizations.of(context);
    final discard = await showCraftskyConfirmDialog(
      context,
      title: l10n.editProfileDiscardTitle,
      message: l10n.homeManageFeedsDiscardMessage,
      confirmLabel: l10n.editProfileDiscardConfirm,
      cancelLabel: l10n.editProfileDiscardCancel,
    );
    _confirmingDiscard = false;
    if (!mounted || !discard || !_isCurrent) return;
    _rowAnimation.stop();
    setState(() {
      _draft = null;
      _visibilityMove = null;
    });
    Navigator.of(context).pop();
  }

  void _updateMovePhase() {
    if (_visibilityMove != null && !_arriving && _rowAnimation.value >= 0.5) {
      // The old slot is collapsed before the destination begins expanding.
      setState(() => _arriving = true);
    }
  }

  void _stage(
    HomeFeedPreferences baseline,
    HomeFeedLayout layout, {
    required HomeFeedLayout origin,
    String? movingFeedId,
  }) {
    final animate =
        movingFeedId != null && !MediaQuery.disableAnimationsOf(context);
    setState(() {
      _draft = baseline.withLayout(layout);
      _arriving = false;
      _visibilityMove = animate
          ? (
              id: movingFeedId,
              origin: origin,
              hiding: origin.visible.any((feed) => feed.id == movingFeedId),
            )
          : null;
    });
    if (!animate) return;
    _rowAnimation.duration = Theme.of(context)
        .extension<DurationTheme>()!
        .medium;
    _rowAnimation.forward(from: 0);
  }

  Widget _positionRow(String id, Widget row) {
    final move = _visibilityMove;
    if (move == null || move.id != id) {
      return KeyedSubtree(key: ValueKey(id), child: row);
    }
    final reveal = _arriving ? _arrival : _departure;
    final direction = move.hiding == _arriving ? -1 : 1;
    return SizeTransition(
      key: ValueKey('feed-visibility-$id'),
      alignment: Alignment.topCenter,
      sizeFactor: reveal,
      child: FadeTransition(
        opacity: reveal,
        child: SlideTransition(
          position: reveal.drive(
            Tween(begin: Offset(0, 0.22 * direction), end: Offset.zero),
          ),
          child: row,
        ),
      ),
    );
  }

  bool _sameLayout(HomeFeedLayout left, HomeFeedLayout right) =>
      listEquals(
        left.visible.map((feed) => feed.id).toList(),
        right.visible.map((feed) => feed.id).toList(),
      ) &&
      listEquals(
        left.hidden.map((feed) => feed.id).toList(),
        right.hidden.map((feed) => feed.id).toList(),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final provider = homeFeedPreferencesProvider(widget.browsing);
    final result = ref.watch(provider);
    final preferences = result.asData?.value.preferences;
    ref.listen(provider, (_, next) {
      final loaded = next.asData?.value.preferences;
      if (!_saving &&
          !next.isLoading &&
          loaded != null &&
          _draft != null &&
          loaded.revision != _draft!.revision) {
        _clearStaleDraft();
      }
    });
    final catalog = ref.watch(homeFeedCatalogProvider);
    final baseline = preferences?.arrange(catalog);
    final draft = _draft;
    final layout = draft?.arrange(catalog) ?? baseline;
    final dirty =
        baseline != null && layout != null && !_sameLayout(baseline, layout);
    final canSave =
        !_checkingLatest &&
        !result.isLoading &&
        !_saving &&
        dirty &&
        draft != null;
    final spacing =
        Theme.of(context).extension<SpacingTheme>() ?? const SpacingTheme();
    final message = switch (_saveResult) {
      HomeFeedSaveResult.conflict => l10n.homeManageFeedsConflict,
      HomeFeedSaveResult.failed => l10n.homeManageFeedsSaveError,
      _ => null,
    };
    return PopScope<Object?>(
      canPop: !_saving && !dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && dirty) unawaited(_discardAndClose());
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(l10n.homeManageFeedsTitle),
          actions: [
            TextButton(
              onPressed: canSave ? () => unawaited(_save(draft)) : null,
              child: Text(l10n.homeManageFeedsSaveAction),
            ),
          ],
        ),
        body: Column(
          children: [
            if (message != null)
              Padding(
                padding: EdgeInsets.all(spacing.sp4),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    message,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ),
            Expanded(
              child: _checkingLatest || (result.isLoading && !result.hasError)
                  ? const Center(child: StitchProgressIndicator())
                  : preferences == null || layout == null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(l10n.homeManageFeedsLoadError),
                          TextButton(
                            onPressed: () => ref.invalidate(provider),
                            child: Text(l10n.retryButton),
                          ),
                        ],
                      ),
                    )
                  : _buildFeedList(context, preferences, layout),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFeedList(
    BuildContext context,
    HomeFeedPreferences preferences,
    HomeFeedLayout layout,
  ) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final spacing = theme.extension<SpacingTheme>() ?? const SpacingTheme();
    final motion = _visibilityMove;
    final displayed = _arriving ? layout : motion?.origin ?? layout;
    final visible = displayed.visible;
    final hidden = displayed.hidden;
    final canEdit = !_saving && motion == null;
    final canReorder = canEdit && visible.length > 1;
    final draftAtBuild = _draft;

    void stageLayout(HomeFeedLayout next, {String? movingFeedId}) {
      if (!_isCurrent ||
          !canEdit ||
          _visibilityMove != null ||
          _saving ||
          !identical(_draft, draftAtBuild)) {
        return;
      }
      final settings = ref.read(homeFeedPreferencesProvider(widget.browsing));
      final current = settings.asData?.value;
      if (current == null ||
          current.saving ||
          settings.isLoading ||
          !identical(current.preferences, preferences)) {
        return;
      }
      if (_draft case final HomeFeedPreferences draft
          when draft.revision != preferences.revision) {
        _clearStaleDraft();
        return;
      }
      _stage(preferences, next, origin: displayed, movingFeedId: movingFeedId);
    }

    void move(int from, int to) {
      if (!canReorder || from == to || to < 0 || to >= visible.length) return;
      final reordered = [...visible];
      reordered.insert(to, reordered.removeAt(from));
      stageLayout((visible: reordered, hidden: hidden));
    }

    Widget visibleRow(BuildContext context, int index) {
      final feed = visible[index];
      return _positionRow(
        feed.id,
        _ManageFeedRow(
          feed: feed,
          isHidden: false,
          showDragGrip: !_saving && visible.length > 1,
          dragIndex: canReorder ? index : null,
          moveUp: canReorder && index > 0 ? () => move(index, index - 1) : null,
          moveDown: canReorder && index < visible.length - 1
              ? () => move(index, index + 1)
              : null,
          lastVisible: visible.length == 1,
          toggleVisibility: canReorder
              ? () => stageLayout((
                  visible: [...visible]..remove(feed),
                  hidden: [...hidden, feed],
                ), movingFeedId: feed.id)
              : null,
        ),
      );
    }

    final hiddenRows = [
      for (final feed in hidden)
        _positionRow(
          feed.id,
          _ManageFeedRow(
            feed: feed,
            isHidden: true,
            lastVisible: false,
            toggleVisibility: canEdit
                ? () => stageLayout((
                    visible: [...visible, feed],
                    hidden: [...hidden]..remove(feed),
                  ), movingFeedId: feed.id)
                : null,
          ),
        ),
    ];
    final listPadding = EdgeInsets.only(
      top: spacing.sp2,
      bottom: spacing.sp2 + MediaQuery.paddingOf(context).bottom,
    );

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Column(
          children: [
            if (_saving)
              LinearProgressIndicator(
                semanticsLabel: l10n.homeManageFeedsSaving,
              ),
            Expanded(
              child: canReorder
                  ? ReorderableListView.builder(
                      key: const PageStorageKey('manage-feeds-list'),
                      padding: listPadding,
                      itemCount: visible.length,
                      itemBuilder: visibleRow,
                      footer: Column(children: hiddenRows),
                      buildDefaultDragHandles: false,
                      onReorderItem: move,
                      proxyDecorator: (child, index, animation) => CraftskyCard(
                        margin: EdgeInsets.symmetric(
                          horizontal: spacing.sp3,
                        ),
                        child: child,
                      ),
                    )
                  : ListView(
                      key: const PageStorageKey('manage-feeds-list'),
                      padding: listPadding,
                      children: [
                        for (var i = 0; i < visible.length; i++)
                          visibleRow(context, i),
                        ...hiddenRows,
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ManageFeedRow extends StatelessWidget {
  const new({
    required this.feed,
    required this.isHidden,
    required this.lastVisible,
    required this.toggleVisibility,
    this.showDragGrip = false,
    this.dragIndex,
    this.moveUp,
    this.moveDown,
  });

  final HomeFeedDefinition feed;
  final int? dragIndex;
  final bool isHidden;
  final VoidCallback? moveUp;
  final VoidCallback? moveDown;
  final bool lastVisible;
  final VoidCallback? toggleVisibility;
  final bool showDragGrip;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final feedLabel = homeFeedLabel(feed, l10n);
    final muted = isHidden ? theme.colorScheme.onSurfaceVariant : null;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowUp, alt: true): ?moveUp,
        const SingleActivator(LogicalKeyboardKey.arrowDown, alt: true):
            ?moveDown,
      },
      child: ListTile(
        leading: switch (feed.source) {
          HomeFeedSource.following => Icon(
            CraftskyIcons.people,
            color: muted,
          ),
          HomeFeedSource.extendedNetwork => Icon(
            CraftskyIcons.extendedNetwork,
            color: muted,
          ),
          HomeFeedSource.challenges => Icon(CraftskyIcons.trophy, color: muted),
          HomeFeedSource.projects => CraftIcon(
            craft: feed.craftType!,
            size: 24,
            color: muted,
          ),
        },
        title: Text(feedLabel, style: TextStyle(color: muted)),
        subtitle: isHidden ? Text(l10n.homeFeedHiddenLabel) : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: lastVisible
                  ? l10n.homeFeedLastVisible
                  : isHidden
                  ? l10n.homeFeedShowAction(feedLabel)
                  : l10n.homeFeedHideAction(feedLabel),
              onPressed: toggleVisibility,
              icon: Icon(
                isHidden
                    ? CraftskyIcons.visibilityOff
                    : CraftskyIcons.visibility,
              ),
            ),
            if (dragIndex case final index?)
              ReorderableDragStartListener(
                index: index,
                child: const SizedBox(
                  width: 48,
                  height: 48,
                  child: Icon(CraftskyIcons.reorder),
                ),
              )
            else
              SizedBox(
                width: 48,
                child: showDragGrip ? const Icon(CraftskyIcons.reorder) : null,
              ),
          ],
        ),
      ),
    );
  }
}
