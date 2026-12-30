import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/providers/account_operation_guard.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart';
import 'package:craftsky_app/feed/widgets/post_composer_sheet.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/projects/widgets/project_composer_sheet.dart';
import 'package:craftsky_app/router/app_shell_drawer.dart';
import 'package:craftsky_app/scheduled_posts/models/scheduled_post.dart';
import 'package:craftsky_app/scheduled_posts/models/scheduled_post_row_model.dart';
import 'package:craftsky_app/scheduled_posts/providers/scheduled_post_repository_provider.dart';
import 'package:craftsky_app/scheduled_posts/providers/scheduled_posts_provider.dart';
import 'package:craftsky_app/scheduled_posts/widgets/scheduled_media_thumbnail.dart';
import 'package:craftsky_app/shared/messaging/context_messenger_extension.dart';
import 'package:craftsky_app/shared/widgets/action_progress.dart';
import 'package:craftsky_app/shared/widgets/async_action_builder.dart';
import 'package:craftsky_app/shared/widgets/craftsky_empty_state.dart';
import 'package:craftsky_app/shared/widgets/craftsky_skeleton.dart';
import 'package:craftsky_app/theme/craftsky_dialog.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/yarn_refresh_scroll_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

enum _ScheduledPostAction { edit, delete }

class ScheduledPostsPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final activeLease = ref.watch(sessionRegistryProvider).value?.activeLease;
    final account = activeLease?.session.account;
    if (activeLease == null || account == null) {
      return Scaffold(
        appBar: AppBar(
          leading: AppShellDrawerScope.maybeOf(context) == null
              ? null
              : const AppShellDrawerButton(),
          title: Text(l10n.scheduledPostsTitle),
        ),
        body: const CraftskySkeletonList(
          itemBuilder: _buildScheduledPostSkeleton,
        ),
      );
    }
    final scheduled = ref.watch(scheduledPostsProvider(account));
    return Scaffold(
      appBar: AppBar(
        leading: AppShellDrawerScope.maybeOf(context) == null
            ? null
            : const AppShellDrawerButton(),
        title: Text(l10n.scheduledPostsTitle),
      ),
      body: switch (scheduled) {
        AsyncData(:final value) => ScheduledPostsPageContent(
          items: value.items,
          showTitle: false,
          onRefresh: ref.read(scheduledPostsProvider(account).notifier).refresh,
          thumbnailBuilder: (mediaId) => ScheduledMediaThumbnail(
            account: account,
            mediaId: mediaId,
          ),
          onEdit: (item) async {
            final operation = ActiveAccountOperation.fromWidget(
              ref,
              activeLease,
            );
            final ScheduledPostDetail detail;
            try {
              final repository = await operation.step(
                () => ref.read(
                  accountScheduledPostRepositoryProvider(account).future,
                ),
              );
              detail = await operation.step(() => repository.get(item.id));
            } on Object {
              if (context.mounted && operation.isCurrent) {
                context.showError(l10n.scheduledPostsLoadError);
                ref.invalidate(scheduledPostsProvider(account));
              }
              return;
            }
            if (!context.mounted || !_isActiveLeaseCurrent(ref, activeLease)) {
              return;
            }
            if (detail.status == ScheduledPostStatus.publishing) {
              ref.invalidate(scheduledPostsProvider(account));
              return;
            }
            if (item.kind == ScheduledPostKind.project) {
              await showProjectComposerSheet(
                context,
                scheduledPost: detail,
                scheduledOwner: activeLease,
              );
            } else {
              await showPostComposerSheet(
                context,
                scheduledPost: detail,
                scheduledOwner: activeLease,
              );
            }
          },
          onDelete: (item) async {
            final confirmed = await showCraftskyConfirmDialog(
              context,
              title: l10n.scheduledPostsDeleteTitle,
              message: l10n.scheduledPostsDeleteMessage,
              confirmLabel: l10n.scheduledPostsDeleteAction,
              cancelLabel: l10n.languageCancel,
            );
            if (!confirmed || !context.mounted) return;
            final operation = ActiveAccountOperation.fromWidget(
              ref,
              activeLease,
            );
            try {
              final repository = await operation.step(
                () => ref.read(
                  accountScheduledPostRepositoryProvider(account).future,
                ),
              );
              await operation.step(() => repository.delete(item.id));
              operation.publish(
                () => ref.invalidate(scheduledPostsProvider(account)),
              );
            } on Object {
              if (context.mounted && operation.isCurrent) {
                context.showError(l10n.scheduledPostDeleteError);
                ref.invalidate(scheduledPostsProvider(account));
              }
            }
          },
        ),
        AsyncError() => _ScheduledPostsError(
          onRetry: ref.read(scheduledPostsProvider(account).notifier).refresh,
        ),
        _ => const CraftskySkeletonList(
          itemBuilder: _buildScheduledPostSkeleton,
        ),
      },
    );
  }
}

Widget _buildScheduledPostSkeleton(BuildContext context, int index) =>
    const ManagementRowSkeleton();

bool _isActiveLeaseCurrent(WidgetRef ref, ActiveAccountLease lease) =>
    ActiveAccountOperation.fromWidget(ref, lease).isCurrent;

class ScheduledPostsPageContent extends StatelessWidget {
  const new({
    required this.items,
    required this.onRefresh,
    required this.onEdit,
    required this.onDelete,
    this.thumbnailBuilder,
    this.showTitle = true,
    super.key,
  });

  final List<ScheduledPostSummary> items;
  final Future<void> Function() onRefresh;
  final Future<void> Function(ScheduledPostSummary item) onEdit;
  final Future<void> Function(ScheduledPostSummary item) onDelete;
  final Widget Function(String mediaId)? thumbnailBuilder;
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return YarnRefreshScrollView.list(
      onRefresh: onRefresh,
      children: [
        if (showTitle)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
            child: Text(
              l10n.scheduledPostsTitle,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
        if (items.isEmpty)
          CraftskyEmptyState(
            icon: CraftskyIcons.schedule,
            title: l10n.scheduledPostsTitle,
            subtitle: l10n.scheduledPostsEmpty,
          )
        else
          for (final item in items)
            _ScheduledPostTile(
              key: ValueKey(item.id),
              item: item,
              onEdit: onEdit,
              onDelete: onDelete,
              thumbnailBuilder: thumbnailBuilder,
            ),
      ],
    );
  }
}

class _ScheduledPostTile extends StatelessWidget {
  const new({
    required this.item,
    required this.onEdit,
    required this.onDelete,
    this.thumbnailBuilder,
    super.key,
  });

  final ScheduledPostSummary item;
  final Future<void> Function(ScheduledPostSummary item) onEdit;
  final Future<void> Function(ScheduledPostSummary item) onDelete;
  final Widget Function(String mediaId)? thumbnailBuilder;

  @override
  Widget build(BuildContext context) {
    return AsyncActionBuilder(
      builder: (context, actions) {
        final l10n = AppLocalizations.of(context);
        final locked = item.status == ScheduledPostStatus.publishing;
        final local = item.scheduledAt.utc.toLocal();
        final row = ScheduledPostRowModel.fromSummary(
          item,
          zoneName: local.timeZoneName,
          offset: local.timeZoneOffset,
        );
        final date = MaterialLocalizations.of(
          context,
        ).formatMediumDate(row.time.wallTime);
        final time = MaterialLocalizations.of(
          context,
        ).formatTimeOfDay(TimeOfDay.fromDateTime(row.time.wallTime));
        return ListTile(
          onTap: locked || actions.isBusy
              ? null
              : () =>
                    actions.run(_ScheduledPostAction.edit, () => onEdit(item)),
          leading: row.firstMediaId == null
              ? const Icon(CraftskyIcons.schedule)
              : thumbnailBuilder?.call(row.firstMediaId!) ??
                    const Icon(CraftskyIcons.image),
          title: Text(
            row.projectTitle ?? row.preview,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (row.projectTitle != null)
                Text(
                  row.preview,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              Text(
                l10n.scheduledPostsRowDateTime(
                  row.kind == ScheduledPostKind.project
                      ? l10n.scheduledPostsKindProject
                      : l10n.scheduledPostsKindStandard,
                  date,
                  '$time · ${row.time.zoneLabel}',
                ),
              ),
              Semantics(
                liveRegion: true,
                child: Text(
                  item.hasVideo && item.status == ScheduledPostStatus.publishing
                      ? l10n.postVideoProcessing
                      : _statusLabel(l10n, item.status),
                ),
              ),
              if (item.subscriptionRequired)
                Text(l10n.scheduledPostSubscriptionPending),
              if (item.lastErrorCode == 'subscription_required')
                Text(l10n.scheduledPostSubscriptionMissed),
              if (item.needsAttentionExpiresAt case final expiresAt?)
                Text(
                  l10n.scheduledPostsDeletedOn(
                    MaterialLocalizations.of(
                      context,
                    ).formatMediumDate(expiresAt.toLocal()),
                  ),
                ),
              if (locked) Text(l10n.scheduledPostsPublishingLocked),
            ],
          ),
          trailing: locked
              ? Semantics(
                  label: l10n.scheduledPostsPublishingLockSemantics,
                  child: const ExcludeSemantics(
                    child: Icon(CraftskyIcons.lock),
                  ),
                )
              : Wrap(
                  children: [
                    IconButton(
                      tooltip: l10n.scheduledPostsEditTooltip,
                      onPressed: actions.isBusy
                          ? null
                          : () => actions.run(
                              _ScheduledPostAction.edit,
                              () => onEdit(item),
                            ),
                      icon: ActionProgress(
                        isLoading: actions.isRunning(_ScheduledPostAction.edit),
                        child: const Icon(CraftskyIconsBold.edit),
                      ),
                    ),
                    IconButton(
                      tooltip: l10n.scheduledPostsDeleteTooltip,
                      onPressed: actions.isBusy
                          ? null
                          : () => actions.run(
                              _ScheduledPostAction.delete,
                              () => onDelete(item),
                            ),
                      icon: ActionProgress(
                        isLoading: actions.isRunning(
                          _ScheduledPostAction.delete,
                        ),
                        child: const Icon(CraftskyIconsBold.delete),
                      ),
                    ),
                  ],
                ),
        );
      },
    );
  }
}

String _statusLabel(AppLocalizations l10n, ScheduledPostStatus status) =>
    switch (status) {
      ScheduledPostStatus.scheduled => l10n.scheduledPostsStatusScheduled,
      ScheduledPostStatus.publishing => l10n.scheduledPostsStatusPublishing,
      ScheduledPostStatus.retrying => l10n.scheduledPostsStatusRetrying,
      ScheduledPostStatus.needsAttention =>
        l10n.scheduledPostsStatusNeedsAttention,
    };

class _ScheduledPostsError extends StatelessWidget {
  const new({required this.onRetry});
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l10n.scheduledPostsLoadError),
          FilledButton(
            onPressed: onRetry,
            child: Text(l10n.scheduledPostsRetryAction),
          ),
        ],
      ),
    );
  }
}
