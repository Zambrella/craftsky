import 'dart:async';

import 'package:craftsky_app/auth/models/auth_state.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/providers/delete_post_provider.dart';
import 'package:craftsky_app/feed/providers/post_record_overlay.dart';
import 'package:craftsky_app/feed/providers/toggle_like_post_provider.dart';
import 'package:craftsky_app/feed/providers/toggle_repost_post_provider.dart';
import 'package:craftsky_app/feed/widgets/post_card.dart';
import 'package:craftsky_app/feed/widgets/post_composer_sheet.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/moderation/widgets/report_flow.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/theme/craftsky_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class SearchResultPostCard extends ConsumerWidget {
  const new({required this.post, super.key});

  final Post post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(postRecordListItemProvider(post));
    if (current == null) return const SizedBox.shrink();
    final auth = ref.watch(authSessionProvider).value;
    final l10n = AppLocalizations.of(context);
    return PostCard(
      post: current,
      collapseBody: true,
      imageInteractionMode: PostCardImageInteractionMode.navigate,
      hideWhenAuthorProtected: true,
      allowProfilePinAction: true,
      onOpenPost: (imageCid) => PostThreadRoute(
        imageCid: imageCid,
        did: current.author.did,
        rkey: current.rkey,
      ).push<void>(context),
      onLike: () =>
          ref.read(toggleLikePostProvider.notifier).toggle(post: current),
      onRepost: () =>
          ref.read(toggleRepostPostProvider.notifier).toggle(post: current),
      onQuote: (imageIndex) => unawaited(
        showPostComposerSheet(
          context,
          quoteTarget: current,
          quoteImageIndex: imageIndex,
        ),
      ),
      onReply: () => PostThreadRoute(
        did: current.author.did,
        rkey: current.rkey,
        showComments: true,
      ).push<void>(context),
      replyTooltip: l10n.postCommentAction,
      onDelete: auth is SignedIn && current.author.did == auth.did
          ? () => showCraftskyDestructiveConfirmDialog(
              context,
              title: l10n.postDeleteTitle,
              message: l10n.postDeleteMessage,
              confirmLabel: l10n.postDeleteConfirm,
              onConfirm: () =>
                  ref.read(deletePostProvider.notifier).delete(post: current),
            )
          : null,
      onReport: auth is SignedIn && current.author.did != auth.did
          ? () => showPostReportSheet(context, ref, current)
          : null,
    );
  }
}
