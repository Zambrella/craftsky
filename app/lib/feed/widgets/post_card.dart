import 'dart:async';

import 'package:craftsky_app/auth/models/account_key.dart';
import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/models/auth_state.dart';
import 'package:craftsky_app/auth/providers/auth_session_provider.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/models/post_uri.dart';
import 'package:craftsky_app/feed/models/profile_pin_state.dart';
import 'package:craftsky_app/feed/models/timeline_page.dart';
import 'package:craftsky_app/feed/providers/like_post_overlay.dart';
import 'package:craftsky_app/feed/providers/post_api_client_provider.dart';
import 'package:craftsky_app/feed/providers/post_record_overlay.dart';
import 'package:craftsky_app/feed/providers/profile_pins_provider.dart';
import 'package:craftsky_app/feed/providers/toggle_like_post_provider.dart';
import 'package:craftsky_app/feed/providers/toggle_repost_post_provider.dart';
import 'package:craftsky_app/feed/widgets/external_card.dart';
import 'package:craftsky_app/feed/widgets/native_video_player.dart';
import 'package:craftsky_app/feed/widgets/post_image_carousel.dart';
import 'package:craftsky_app/feed/widgets/post_image_gallery.dart';
import 'package:craftsky_app/feed/widgets/post_like_reaction.dart';
import 'package:craftsky_app/feed/widgets/published_post_editor.dart';
import 'package:craftsky_app/keys.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/moderation/widgets/moderation_warning_banner.dart';
import 'package:craftsky_app/moderation/widgets/report_flow.dart';
import 'package:craftsky_app/moderation/widgets/report_subject_sheet.dart';
import 'package:craftsky_app/profile/models/profile_customisation.dart';
import 'package:craftsky_app/profile/models/profile_handle.dart';
import 'package:craftsky_app/profile/models/profile_relationship.dart';
import 'package:craftsky_app/profile/providers/block_profile_overlay.dart';
import 'package:craftsky_app/profile/providers/profile_relationship_provider.dart';
import 'package:craftsky_app/profile/providers/toggle_block_profile_provider.dart';
import 'package:craftsky_app/profile/sharing/profile_share_card_dialog.dart';
import 'package:craftsky_app/profile/widgets/compact_profile_identity.dart';
import 'package:craftsky_app/profile/widgets/profile_avatar.dart';
import 'package:craftsky_app/profile/widgets/profile_avatar_hero.dart';
import 'package:craftsky_app/projects/widgets/project_card.dart';
import 'package:craftsky_app/projects/widgets/project_picker.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/saved_posts/widgets/saved_post_bookmark_button.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/shared/browsing/guest_frame.dart';
import 'package:craftsky_app/shared/messaging/context_messenger_extension.dart';
import 'package:craftsky_app/shared/mutations/pds_record_operation_controller.dart';
import 'package:craftsky_app/shared/observability/error_reporter_provider.dart';
import 'package:craftsky_app/shared/rich_text/faceted_text_model.dart';
import 'package:craftsky_app/shared/rich_text/widgets/faceted_text.dart';
import 'package:craftsky_app/shared/sharing/copy_link_menu_item.dart';
import 'package:craftsky_app/shared/sharing/record_links.dart';
import 'package:craftsky_app/shared/time/relative_time_text.dart';
import 'package:craftsky_app/shared/widgets/post_summary.dart';
import 'package:craftsky_app/shared/widgets/quote_embed_surface.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:craftsky_app/subscriptions/providers/subscription_access_provider.dart';
import 'package:craftsky_app/subscriptions/widgets/plus_feature_lock.dart';
import 'package:craftsky_app/theme/brand_colors.dart';
import 'package:craftsky_app/theme/craftsky_card.dart';
import 'package:craftsky_app/theme/craftsky_context_menu.dart';
import 'package:craftsky_app/theme/craftsky_divider.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

const _postCardMenuWidth = 48.0;
const _postCardActionIconSize = 22.0;

enum PostCardStyle { card, flat }

enum PostCardContentKind { post, comment, reply }

enum PostCardImageInteractionMode { navigate, fullscreenGallery }

SubscriptionAccess? _confirmedPinAccess(
  AsyncValue<SubscriptionAccess>? access,
) => switch (access) {
  AsyncData(:final value, isLoading: false, hasError: false) => value,
  _ => null,
};

Post _postWithInteractionState(WidgetRef ref, Post post) {
  if (ref.watch(isGuestBrowsingProvider)) return post;
  // Mutation state notifies rows to rebuild; the value itself is per subject.
  ref
    ..watch(toggleLikePostProvider)
    ..watch(toggleRepostPostProvider);
  final lease = ref.watch(sessionRegistryProvider).value?.activeLease?.session;
  return applyPostInteractionOverlaysForLease(
    ref.read(pdsRecordOperationControllerProvider),
    lease,
    post,
    reconcile: false,
  );
}

/// Card-shaped post row used by the feed and the profile Posts tab.
class PostCard extends ConsumerWidget {
  const new({
    required this.post,
    super.key,
    this.onReply,
    this.onTap,
    this.onOpenPost,
    this.onLike,
    this.onViewLikes,
    this.onRepost,
    this.onQuote,
    this.onQuotedPostTap,
    this.onQuotedAuthorTap,
    this.onRevealQuotedPost,
    this.onRevealPost,
    this.onReposterTap,
    this.onDelete,
    this.onAddToCollections,
    this.onReport,
    this.deleteTooltip,
    this.deleteLabel,
    this.reportLabel,
    this.replyTooltip,
    this.showRepostAction = true,
    this.showReplyCount = true,
    this.showReplyLabel = false,
    this.replyRequiresAccount = false,
    this.isHighlighted = false,
    this.style = PostCardStyle.card,
    this.contentKind = PostCardContentKind.post,
    this.projectVariant = ProjectCardVariant.summary,
    this.repostReason,
    this.followedBy,
    this.hideWhenAuthorProtected = false,
    this.allowProfilePinAction = false,
    this.showPinnedProfileAttribution = false,
    this.videoPlayerBuilder,
    this.imageInteractionMode = PostCardImageInteractionMode.fullscreenGallery,
    this.collapseBody = false,
    this.initialImageCid,
  });

  final Post post;
  final VoidCallback? onReply;
  final VoidCallback? onTap;

  /// Opens the post with the currently selected carousel image, when present.
  final ValueChanged<String?>? onOpenPost;
  final VoidCallback? onLike;
  final VoidCallback? onViewLikes;
  final VoidCallback? onRepost;
  final ValueChanged<int?>? onQuote;
  final VoidCallback? onQuotedPostTap;
  final VoidCallback? onQuotedAuthorTap;
  final VoidCallback? onRevealQuotedPost;
  final VoidCallback? onRevealPost;
  final VoidCallback? onReposterTap;
  final VoidCallback? onDelete;
  final VoidCallback? onAddToCollections;
  final VoidCallback? onReport;
  final String? deleteTooltip;
  final String? deleteLabel;
  final String? reportLabel;
  final String? replyTooltip;
  final bool showRepostAction;
  final bool showReplyCount;
  final bool showReplyLabel;
  final bool replyRequiresAccount;
  final bool isHighlighted;
  final PostCardStyle style;
  final PostCardContentKind contentKind;
  final ProjectCardVariant projectVariant;
  final RepostReason? repostReason;
  final PostAuthor? followedBy;
  final bool hideWhenAuthorProtected;
  final bool allowProfilePinAction;
  final bool showPinnedProfileAttribution;
  final Widget Function(PostVideo video)? videoPlayerBuilder;
  final PostCardImageInteractionMode imageInteractionMode;
  final bool collapseBody;
  final String? initialImageCid;

  int _initialImageIndex(Post post) {
    final index =
        post.images?.indexWhere((image) => image.cid == initialImageCid) ?? -1;
    return index < 0 ? 0 : index;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final post = _postWithInteractionState(
      ref,
      ref.watch(postRecordPresentationProvider(this.post)),
    );
    if (post.isProtected) {
      return _ProtectedPostCard(
        post: post,
        onReveal: onRevealPost,
        style: style,
        contentKind: contentKind,
      );
    }
    if (ref.watch(isGuestBrowsingProvider)) {
      return _PostCardImageSelection(
        key: ValueKey(post.uri),
        initialIndex: _initialImageIndex(post),
        builder: (selection) =>
            _buildContent(context, ref, post, null, selection),
      );
    }
    final activeLease = ref.watch(sessionRegistryProvider).value?.activeLease;
    final scope = likePostMutationScopeForLease(activeLease?.session, post);
    final failed =
        ref
            .read(pdsRecordOperationControllerProvider)
            .operationFor(scope)
            ?.status ==
        PdsMutationStatus.failed;
    return PostLikeReaction(
      key: ValueKey((post.uri, activeLease)),
      liked: post.viewerHasLiked,
      cancelled: failed,
      onLike: onLike,
      builder: (context, reactToLike) => Consumer(
        builder: (context, ref, child) => _PostCardImageSelection(
          key: ValueKey(post.uri),
          initialIndex: _initialImageIndex(post),
          builder: (selection) =>
              _buildContent(context, ref, post, reactToLike, selection),
        ),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    WidgetRef ref,
    Post post,
    VoidCallback? onLike,
    ValueNotifier<int> imageSelection,
  ) {
    final openPost = onOpenPost == null
        ? onTap
        : () {
            final images = post.images;
            final index = imageSelection.value;
            final cid =
                images != null &&
                    images.length > 1 &&
                    index >= 0 &&
                    index < images.length
                ? images[index].cid
                : null;
            onOpenPost!(cid);
          };
    final guest = ref.watch(isGuestBrowsingProvider);
    void requireAccount() => unawaited(showGuestSignIn(context, ref));
    final auth = ref.watch(authSessionProvider).value;
    final isViewerOwned = auth is SignedIn && auth.did == post.author.did;
    final account = auth is SignedIn ? AccountKey(auth.did.toString()) : null;
    final relationshipProvider = account == null || isViewerOwned
        ? null
        : profileRelationshipProvider(account, post.author.did);
    final relationship = relationshipProvider == null
        ? null
        : ref.watch(relationshipProvider);
    final authorViewerRelationship = applyBlockRelationshipOverlay(
      ref.read,
      post.author.hasViewerState
          ? ProfileRelationship.fromProfileFlags(
              muted: post.author.muted ?? false,
              blocking: post.author.blocking ?? false,
              blockedBy: post.author.blockedBy ?? false,
            )
          : const ProfileRelationship(initialized: true),
      post.author.did,
    );
    final effectiveRelationship = applyBlockRelationshipOverlay(
      ref.read,
      relationship?.initialized ?? false
          ? relationship!
          : post.author.hasViewerState
          ? authorViewerRelationship
          : const ProfileRelationship(initialized: true),
      post.author.did,
    );
    final reposter = repostReason?.by ?? followedBy;
    final isReposterViewerOwned =
        auth is SignedIn && reposter != null && auth.did == reposter.did;
    final reposterRelationshipProvider =
        reposter == null || account == null || isReposterViewerOwned
        ? null
        : reposter.did == post.author.did
        ? relationshipProvider
        : profileRelationshipProvider(account, reposter.did);
    final reposterRelationship = reposterRelationshipProvider == null
        ? null
        : reposterRelationshipProvider == relationshipProvider
        ? relationship
        : ref.watch(reposterRelationshipProvider);
    final reposterViewerRelationship = reposter == null
        ? null
        : applyBlockRelationshipOverlay(
            ref.read,
            reposter.hasViewerState
                ? ProfileRelationship.fromProfileFlags(
                    muted: reposter.muted ?? false,
                    blocking: reposter.blocking ?? false,
                    blockedBy: reposter.blockedBy ?? false,
                  )
                : const ProfileRelationship(initialized: true),
            reposter.did,
          );
    final effectiveReposterRelationship = reposter == null
        ? null
        : applyBlockRelationshipOverlay(
            ref.read,
            reposterRelationship?.initialized ?? false
                ? reposterRelationship!
                : reposterViewerRelationship!,
            reposter.did,
          );
    final blockState = ref.watch(toggleBlockProfileProvider);
    if (hideWhenAuthorProtected &&
        (effectiveRelationship.muted ||
            effectiveRelationship.hasBlock ||
            (effectiveReposterRelationship?.muted ?? false) ||
            (effectiveReposterRelationship?.hasBlock ?? false))) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final spacing = theme.extension<SpacingTheme>()!;
    final radii = theme.extension<RadiusTheme>()!;
    final swatches = theme.extension<BrandSwatchTheme>()!;
    final semanticColors = theme.extension<SemanticColorsTheme>()!;
    final colors = theme.colorScheme;
    final replyAccent = theme.brightness == Brightness.dark
        ? BrandColors.clay
        : swatches.clay;
    final l10n = AppLocalizations.of(context);
    final authorHandle = ProfileHandle(post.author.handle);
    final displayName = authorHandle.displayLabel(
      displayName: post.author.displayName,
      unavailableLabel: l10n.handleUnavailable,
    );
    final isFlat = style == PostCardStyle.flat;
    final canShowShareAction = showRepostAction && post.reply == null;
    void likeOnDoubleTap() {
      if (guest) {
        requireAccount();
      } else if (!post.viewerHasLiked) {
        onLike?.call();
      }
    }

    Widget postBody() {
      return _ExpandablePostBody(
        postIdentity: post.uri.value,
        text: post.text,
        facets: post.facets,
        style: theme.textTheme.bodyLarge,
        collapse: collapseBody,
        showMoreLabel: l10n.postShowMore,
        showLessLabel: l10n.postShowLess,
        onTap: openPost,
        onDoubleTap: likeOnDoubleTap,
      );
    }

    final responseAction =
        post.reply == null && contentKind == PostCardContentKind.post
        ? l10n.postCommentAction
        : l10n.postThreadReplyAction;
    final effectiveReportLabel =
        reportLabel ??
        (post.reply == null
            ? l10n.postReportAction
            : post.reply!.parent.uri == post.reply!.root.uri
            ? l10n.commentReportAction
            : l10n.replyReportAction);

    final pinSlot = classifyProfilePinSlot(
      isReply: post.reply != null,
      isProject: post.project != null,
      hasQuote: post.quote != null,
    );
    final ownerLease = ref.watch(sessionRegistryProvider).value?.activeLease;
    final activeLease = allowProfilePinAction ? ownerLease : null;
    final pinProvider =
        isViewerOwned &&
            pinSlot != null &&
            activeLease != null &&
            activeLease.session.account.did == post.author.did
        ? profilePinsProvider(activeLease)
        : null;
    final pinPresentation = pinProvider == null
        ? null
        : ref.watch(pinProvider).value;
    final pinAccess = pinProvider == null || activeLease == null
        ? null
        : ref.watch(subscriptionAccessProvider(activeLease.session));
    final pinEligible = _confirmedPinAccess(pinAccess)?.allowsPlus == true;
    final savedPinUri = pinEligible && pinSlot != null
        ? pinPresentation?.confirmed.postUriFor(pinSlot)
        : null;
    final pinSource = post.profilePinSourceUri;
    final unpinRkey = switch (savedPinUri) {
      final uri when uri == post.uri.value => post.rkey,
      final uri?
          when pinSlot == ProfilePinSlot.project &&
              pinSource != null &&
              pinSource.value == uri =>
        parseCraftskyPostUri(pinSource)?.rkey,
      _ => null,
    };
    final isCurrentPin = unpinRkey != null;
    final isPinPending =
        pinSlot != null &&
        pinPresentation != null &&
        pinPresentation.isPending(pinSlot);
    final showPinAction =
        pinProvider != null && (!pinEligible || pinPresentation != null);
    final borderRadius = isFlat
        ? BorderRadius.zero
        : BorderRadius.circular(radii.r3);
    final quotedPost = post.quoteView?.post;
    final quotedPostParts = quotedPost == null
        ? null
        : parseCraftskyPostUri(quotedPost.uri);
    final openQuotedPost =
        onQuotedPostTap ??
        (quotedPostParts == null
            ? null
            : () => PostThreadRoute(
                did: quotedPostParts.did,
                rkey: quotedPostParts.rkey,
                imageCid: quotedPost?.images?.firstOrNull?.cid,
              ).push<void>(context));
    final openReposter =
        onReposterTap ??
        (repostReason == null
            ? null
            : () => unawaited(
                UserProfileRoute(did: repostReason!.by.did).push<void>(context),
              ));

    final content = AnimatedContainer(
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: isHighlighted ? swatches.sky.withValues(alpha: 0.32) : null,
        border: isHighlighted
            ? Border(left: BorderSide(color: colors.primary, width: 6))
            : null,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: borderRadius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('post-card-tap-target'),
          borderRadius: borderRadius,
          onTap: openPost,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  spacing.sp3,
                  isFlat ? spacing.sp2 : spacing.sp3,
                  spacing.sp3,
                  isFlat ? spacing.sp2 : 0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (showPinnedProfileAttribution) ...[
                      const _PinnedPostAttribution(),
                      SizedBox(height: spacing.sp2),
                    ] else if (repostReason case final reason?) ...[
                      _RepostAttribution(reason: reason, onTap: openReposter),
                      SizedBox(height: spacing.sp2),
                    ] else if (followedBy case final connection?) ...[
                      _NetworkAttribution(author: connection),
                      SizedBox(height: spacing.sp2),
                    ],
                    if (effectiveRelationship.muted) ...[
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          l10n.profileMuteAnnotation,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                      SizedBox(height: spacing.sp2),
                    ],
                    ProfileAvatarHeroSource(
                      did: post.author.did,
                      handle: post.author.handle.toString(),
                      displayName: post.author.displayName,
                      crafts: post.author.crafts,
                      isBusiness: post.author.isBusiness,
                      avatar: ProfileAvatar(
                        seed: displayName,
                        avatarUrl: post.author.avatar,
                        size: ProfileAvatarSize.small,
                        customisation: post.author.customisation,
                      ),
                      builder: (context, avatar, openAuthorProfile) => Row(
                        children: [
                          _PostCardAuthorTapTarget(
                            onTap: openAuthorProfile,
                            child: avatar,
                          ),
                          SizedBox(width: spacing.sp3),
                          Expanded(
                            child: Align(
                              alignment: AlignmentDirectional.centerStart,
                              child: _PostCardHeader(
                                displayName: displayName,
                                handle: post.author.handle.toString(),
                                crafts: post.author.crafts,
                                isBusiness: post.author.isBusiness,
                                customisation: post.author.customisation,
                                onTap: openAuthorProfile,
                              ),
                            ),
                          ),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: post.editedAt == null ? openPost : null,
                            onDoubleTap: post.editedAt == null
                                ? likeOnDoubleTap
                                : null,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(
                                minWidth: _postCardMenuWidth,
                              ),
                              child: Align(
                                widthFactor: 1,
                                alignment: AlignmentDirectional.centerEnd,
                                child: RelativeTimeText(
                                  timestamp: post.createdAt,
                                  editedAt: post.editedAt,
                                  textAlign: TextAlign.end,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (post.project == null &&
                        (post.crafts?.isNotEmpty ?? false)) ...[
                      SizedBox(height: spacing.sp2),
                      CraftBadges(
                        crafts: [
                          for (final craft in post.crafts!) craft.craftType,
                        ],
                      ),
                    ],
                    if (post.externalImport?.isInstagram ?? false) ...[
                      SizedBox(height: spacing.sp2),
                      const ImportedPostLabel(),
                    ],
                    if (post.sponsored) ...[
                      const Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: SponsoredLabel(),
                      ),
                    ],
                    SizedBox(height: spacing.sp3),
                    if (post.project == null) ...[
                      postBody(),
                      if (post.video != null ||
                          (post.images?.isNotEmpty ?? false))
                        SizedBox(height: spacing.sp3),
                    ],
                    if (post.video case final video?) ...[
                      videoPlayerBuilder?.call(video) ??
                          NativeVideoPlayer(
                            video: video,
                            reporter: ref.read(errorReporterProvider),
                            loadCaption: ref
                                .read(postApiClientProvider)
                                .downloadVideoCaption,
                          ),
                      SizedBox(height: spacing.sp3),
                    ],
                    if (post.images case final images?
                        when images.isNotEmpty) ...[
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        excludeFromSemantics: true,
                        onTap: () {},
                        child: PostImageCarousel(
                          initialIndex: _initialImageIndex(post),
                          onPageChanged: (index) =>
                              imageSelection.value = index,
                          images: images,
                          onImageTap: (index, heroTags) =>
                              switch (imageInteractionMode) {
                                PostCardImageInteractionMode.navigate =>
                                  openPost?.call(),
                                PostCardImageInteractionMode
                                    .fullscreenGallery =>
                                  unawaited(
                                    showPostImageGallery(
                                      context,
                                      images: images,
                                      initialIndex: index,
                                      heroTags: heroTags,
                                    ),
                                  ),
                              },
                          onImageDoubleTap: likeOnDoubleTap,
                        ),
                      ),
                      SizedBox(height: spacing.sp3),
                    ],
                    if (post.moderation?.warningKind case final kind?) ...[
                      ModerationWarningBanner(warningKind: kind),
                      SizedBox(height: spacing.sp3),
                    ],
                    if (post.project case final project?) ...[
                      ProjectCard(project: project, variant: projectVariant),
                      SizedBox(height: spacing.sp3),
                    ],
                    if (post.project != null) postBody(),
                    if (post.external case final external?
                        when post.images?.isNotEmpty != true &&
                            post.video == null) ...[
                      SizedBox(height: spacing.sp3),
                      ExternalCard(external: external),
                    ],
                    if (post.quoteView case final quoteView?) ...[
                      SizedBox(height: spacing.sp3),
                      _QuotePreviewCard(
                        quoteView: quoteView,
                        onPostTap: openQuotedPost,
                        onAuthorTap: onQuotedAuthorTap,
                        onReveal: onRevealQuotedPost,
                      ),
                    ],
                    SizedBox(height: spacing.sp2),
                    if (!isFlat) const CraftskyDivider(),
                    Row(
                      children: [
                        Row(
                          children: [
                            _PostCardAction(
                              icon: post.viewerHasLiked
                                  ? CraftskyIcons.liked
                                  : CraftskyIconsBold.like,
                              count: post.likeCount,
                              isSelected: post.viewerHasLiked,
                              selectedColor: semanticColors.error,
                              tooltip: post.viewerHasLiked
                                  ? l10n.postUnlikeAction
                                  : l10n.postLikeAction,
                              onPressed: guest ? requireAccount : onLike,
                            ),
                            _PostCardAction(
                              icon: CraftskyIconsBold.comment,
                              count: showReplyCount ? post.replyCount : 0,
                              isSelected: post.viewerHasReplied,
                              selectedColor: replyAccent,
                              tooltip: replyTooltip ?? responseAction,
                              label: showReplyLabel ? responseAction : null,
                              onPressed: guest
                                  ? post.reply != null ||
                                            showReplyLabel ||
                                            replyRequiresAccount
                                        ? requireAccount
                                        : () => PostThreadRoute(
                                            did: post.author.did,
                                            rkey: post.rkey,
                                            showComments: true,
                                          ).push<void>(context)
                                  : onReply,
                            ),
                            if (canShowShareAction)
                              _PostCardShareAction(
                                count: post.repostCount + post.quoteCount,
                                isSelected: post.viewerHasReposted,
                                selectedColor: semanticColors.success,
                                tooltip: l10n.postShareAction,
                                repostLabel: post.viewerHasReposted
                                    ? l10n.postUnrepostAction
                                    : l10n.postRepostAction,
                                quoteLabel: l10n.postQuoteAction,
                                quoteImageLabel: () =>
                                    (post.images?.length ?? 0) > 1
                                    ? l10n.postQuoteUseCurrentImage(
                                        imageSelection.value.clamp(
                                              0,
                                              post.images!.length - 1,
                                            ) +
                                            1,
                                        post.images!.length,
                                      )
                                    : null,
                                onRepost: guest ? requireAccount : onRepost,
                                onQuote: guest
                                    ? (_) => requireAccount()
                                    : onQuote == null
                                    ? null
                                    : (useCurrentImage) => onQuote!(
                                        useCurrentImage
                                            ? imageSelection.value
                                            : null,
                                      ),
                              ),
                          ],
                        ),
                        const Spacer(),
                        if (guest)
                          SizedBox.square(
                            dimension: 48,
                            child: IconButton(
                              icon: const Icon(CraftskyIconsBold.unsaved),
                              tooltip: l10n.savedPostSaveAction,
                              onPressed: requireAccount,
                            ),
                          )
                        else if (account != null)
                          SavedPostBookmarkButton(account: account, post: post),
                        _PostCardMenu(
                          canSendViaChat: true,
                          onRequestSignIn: guest ? requireAccount : null,
                          url: RecordLinks.post(post),
                          onViewLikes:
                              post.reply != null &&
                                  post.likeCount > 0 &&
                                  onViewLikes != null
                              ? guest
                                    ? requireAccount
                                    : onViewLikes
                              : null,
                          pinLabel: !showPinAction
                              ? null
                              : isCurrentPin
                              ? l10n.postUnpinAction
                              : l10n.postPinAction,
                          isPinned: isCurrentPin,
                          isPinPending: isPinPending,
                          pinLocked: !pinEligible,
                          onPinToggle:
                              activeLease == null ||
                                  pinProvider == null ||
                                  pinSlot == null ||
                                  !showPinAction ||
                                  isPinPending
                              ? null
                              : () => unawaited(
                                  _mutateProfilePin(
                                    context,
                                    ref,
                                    activeLease,
                                    pinProvider,
                                    pinSlot,
                                    unpinRkey,
                                  ),
                                ),
                          onEdit:
                              isViewerOwned &&
                                  ownerLease != null &&
                                  ownerLease.session.account.did ==
                                      post.author.did
                              ? () => unawaited(
                                  showPublishedPostEditor(
                                    context,
                                    post: post,
                                    ownership: ownerLease,
                                  ),
                                )
                              : null,
                          onAddToCollections: isViewerOwned && !guest
                              ? onAddToCollections
                              : null,
                          onDelete: guest ? null : onDelete,
                          sharePost: isViewerOwned && post.project != null
                              ? post
                              : null,
                          imageSelection: imageSelection,
                          onProjectUpdate:
                              isViewerOwned &&
                                  post.project != null &&
                                  ownerLease != null &&
                                  ownerLease.session.account.did ==
                                      post.author.did
                              ? () => unawaited(
                                  showProjectUpdateFromPost(
                                    context,
                                    (
                                      uri: post.uri,
                                      did: post.author.did,
                                      rkey: post.rkey,
                                    ),
                                    owner: ownerLease,
                                  ),
                                )
                              : null,
                          onReport: guest
                              ? () => showPostReportSheet(
                                  context,
                                  ref,
                                  post,
                                  subjectType: switch (contentKind) {
                                    PostCardContentKind.comment =>
                                      ReportSubjectType.comment,
                                    PostCardContentKind.reply =>
                                      ReportSubjectType.reply,
                                    _ => null,
                                  },
                                )
                              : onReport,
                          tooltip: deleteTooltip,
                          label: deleteLabel,
                          reportLabel: effectiveReportLabel,
                          isMuted: effectiveRelationship.muted,
                          isBlocking: effectiveRelationship.blocking,
                          isRelationshipBusy:
                              blockState.isLoading ||
                              effectiveRelationship.pendingAction != null,
                          onMuteToggle: guest
                              ? requireAccount
                              : relationshipProvider == null
                              ? null
                              : () => unawaited(
                                  _mutateAuthorRelationship(
                                    context,
                                    ref,
                                    effectiveRelationship,
                                    effectiveRelationship.muted
                                        ? ProfileRelationshipAction.unmute
                                        : ProfileRelationshipAction.mute,
                                  ),
                                ),
                          onBlockToggle: guest
                              ? requireAccount
                              : relationshipProvider == null
                              ? null
                              : () => unawaited(
                                  _confirmBlockAuthor(
                                    context,
                                    ref,
                                    effectiveRelationship.blocking,
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (isFlat) return content;

    return CraftskyCard(
      margin: EdgeInsets.fromLTRB(
        spacing.sp4,
        spacing.sp3,
        spacing.sp4,
        spacing.sp2,
      ),
      child: content,
    );
  }

  Future<void> _mutateProfilePin(
    BuildContext context,
    WidgetRef ref,
    ActiveAccountLease lease,
    ProfilePinsProvider provider,
    ProfilePinSlot slot,
    RecordKey? unpinRkey,
  ) async {
    if (!context.mounted ||
        ref.read(sessionRegistryProvider).value?.activeLease != lease) {
      return;
    }
    final accessProvider = subscriptionAccessProvider(lease.session);
    final access = _confirmedPinAccess(ref.read(accessProvider));
    if (access?.allowsPlus != true) {
      await showPlusFeaturePrompt(
        context,
        AppLocalizations.of(context).postPinAction,
        free: access != null,
        onRetry: () {
          if (context.mounted) ref.invalidate(accessProvider);
        },
      );
      return;
    }
    final notifier = ref.read(provider.notifier);
    final outcome = unpinRkey != null
        ? await notifier.unpin(
            did: post.author.did,
            rkey: unpinRkey,
            slot: slot,
          )
        : await notifier.pin(
            did: post.author.did,
            rkey: post.rkey,
            slot: slot,
          );
    if (!context.mounted) return;
    final l10n = AppLocalizations.of(context);
    switch (outcome) {
      case ProfilePinMutationOutcome.pinned:
        context.showInfo(l10n.postPinSuccess);
      case ProfilePinMutationOutcome.unpinned:
        context.showInfo(l10n.postUnpinSuccess);
      case ProfilePinMutationOutcome.pinFailed:
        context.showError(l10n.postPinError);
      case ProfilePinMutationOutcome.unpinFailed:
        context.showError(l10n.postUnpinError);
      case ProfilePinMutationOutcome.staleCompletion || null:
        return;
    }
  }

  Future<void> _confirmBlockAuthor(
    BuildContext context,
    WidgetRef ref,
    bool isBlocking,
  ) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          isBlocking
              ? l10n.profileUnblockConfirmTitle
              : l10n.profileBlockConfirmTitle,
        ),
        content: Text(
          isBlocking
              ? l10n.profileUnblockConfirmBody
              : l10n.profileBlockConfirmBody,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.actionCancel),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(
              isBlocking ? l10n.profileUnblockAction : l10n.profileBlockAction,
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await ref
        .read(toggleBlockProfileProvider.notifier)
        .toggle(targetDid: post.author.did, isBlocking: isBlocking);
    if (!context.mounted) return;
    final result = ref.read(toggleBlockProfileProvider);
    if (result.hasError || result.value == isBlocking) {
      context.showError(l10n.profileRelationshipError);
      return;
    }
    context.showInfo(
      isBlocking ? l10n.profileUnblockSuccess : l10n.profileBlockSuccess,
    );
  }

  Future<void> _mutateAuthorRelationship(
    BuildContext context,
    WidgetRef ref,
    ProfileRelationship baseline,
    ProfileRelationshipAction action,
  ) async {
    final auth = ref.read(authSessionProvider).value;
    if (auth is! SignedIn) return;
    final provider = profileRelationshipProvider(
      AccountKey(auth.did.toString()),
      post.author.did,
    );
    await ref.read(provider.notifier).mutate(action, baseline: baseline);
    if (!context.mounted) return;
    final failed = ref.read(provider).lastError != null;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          failed
              ? AppLocalizations.of(context).profileRelationshipError
              : switch (action) {
                  ProfileRelationshipAction.mute => AppLocalizations.of(
                    context,
                  ).profileMuteSuccess,
                  ProfileRelationshipAction.unmute => AppLocalizations.of(
                    context,
                  ).profileUnmuteSuccess,
                  ProfileRelationshipAction.block => AppLocalizations.of(
                    context,
                  ).profileBlockSuccess,
                  ProfileRelationshipAction.unblock => AppLocalizations.of(
                    context,
                  ).profileUnblockSuccess,
                },
        ),
      ),
    );
  }
}

class _ExpandablePostBody extends StatefulWidget {
  const new({
    required this.postIdentity,
    required this.text,
    required this.facets,
    required this.style,
    required this.collapse,
    required this.showMoreLabel,
    required this.showLessLabel,
    required this.onTap,
    required this.onDoubleTap,
  });

  final String postIdentity;
  final String text;
  final List<Map<String, dynamic>>? facets;
  final TextStyle? style;
  final bool collapse;
  final String showMoreLabel;
  final String showLessLabel;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;

  @override
  State<_ExpandablePostBody> createState() => _ExpandablePostBodyState();
}

class _ExpandablePostBodyState extends State<_ExpandablePostBody> {
  static const _collapsedLength = 300;

  bool _expanded = false;
  final GlobalKey _visibleBodyKey = GlobalKey();
  final GlobalKey _collapsedBodyKey = GlobalKey();

  @override
  void didUpdateWidget(covariant _ExpandablePostBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.postIdentity != widget.postIdentity) {
      _expanded = false;
    }
  }

  void _toggleExpanded() {
    final scrollable = _expanded
        ? Scrollable.maybeOf(context, axis: Axis.vertical)
        : null;
    final position = scrollable?.position;
    final visible = _visibleBodyKey.currentContext?.findRenderObject();
    final collapsed = _collapsedBodyKey.currentContext?.findRenderObject();
    final removedHeight =
        visible is RenderBox &&
            visible.hasSize &&
            collapsed is RenderBox &&
            collapsed.hasSize
        ? visible.size.height - collapsed.size.height
        : 0.0;
    setState(() => _expanded = !_expanded);
    if (_expanded ||
        position == null ||
        !position.hasContentDimensions ||
        position.axisDirection != AxisDirection.down ||
        removedHeight <= 0) {
      return;
    }
    // Both changes take effect before the next layout/paint. Correcting after
    // the frame would briefly paint the shortened post at the old offset.
    final target = (position.pixels - removedHeight).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (target != position.pixels) position.jumpTo(target);
  }

  @override
  Widget build(BuildContext context) {
    final canCollapse =
        widget.collapse && widget.text.characters.length > _collapsedLength;
    final shouldCollapse = canCollapse && !_expanded;
    var collapsedText = widget.text.characters
        .take(_collapsedLength)
        .toString();
    if (canCollapse) {
      final cutoff = collapsedText.length;
      final crossingFacets = FacetedTextModel.fromRaw(
        text: widget.text,
        rawFacets: widget.facets,
      ).where((range) => range.charStart < cutoff && range.charEnd > cutoff);
      if (crossingFacets.isNotEmpty) {
        collapsedText = widget.text.substring(
          0,
          crossingFacets.first.charStart,
        );
      }
    }
    Widget textBody({required bool collapsed, required Key key}) => FacetedText(
      key: key,
      text: collapsed ? collapsedText : widget.text,
      facets: widget.facets,
      style: widget.style,
      showProjectLinkIcon: true,
      suffixText: canCollapse ? (collapsed ? '… ' : ' ') : null,
      actionLabel: canCollapse
          ? (collapsed ? widget.showMoreLabel : widget.showLessLabel)
          : null,
      onAction: canCollapse ? _toggleExpanded : null,
    );
    final body = textBody(collapsed: shouldCollapse, key: _visibleBodyKey);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: widget.onTap,
      onDoubleTap: widget.facets?.isNotEmpty ?? false
          ? null
          : widget.onDoubleTap,
      child: canCollapse && _expanded
          ? Stack(
              children: [
                // Keep an exact, non-interactive collapsed layout ready so
                // shrinking and its scroll correction can happen atomically.
                ExcludeFocus(
                  child: Offstage(
                    child: textBody(collapsed: true, key: _collapsedBodyKey),
                  ),
                ),
                body,
              ],
            )
          : body,
    );
  }
}

class _NetworkAttribution extends StatelessWidget {
  const new({required this.author});

  final PostAuthor author;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final name = ProfileHandle(author.handle).displayLabel(
      displayName: author.displayName,
      unavailableLabel: l10n.handleUnavailable,
    );
    return Row(
      children: [
        Icon(CraftskyIcons.people, size: 16, color: theme.colorScheme.outline),
        const SizedBox(width: 8),
        Expanded(
          child: _PostCardAuthorTapTarget(
            onTap: () => UserProfileRoute(did: author.did).push<void>(context),
            child: Text(
              l10n.postFollowedBy(name),
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.outline,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );
  }
}

class _RepostAttribution extends StatelessWidget {
  const new({required this.reason, required this.onTap});

  final RepostReason reason;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final displayName = ProfileHandle(reason.by.handle).displayLabel(
      displayName: reason.by.displayName,
      unavailableLabel: l10n.handleUnavailable,
    );
    return Row(
      children: [
        Icon(CraftskyIcons.repost, size: 16, color: theme.colorScheme.outline),
        const SizedBox(width: 8),
        Expanded(
          child: _PostCardAuthorTapTarget(
            onTap: onTap,
            child: Text(
              l10n.postRepostedBy(displayName),
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.outline,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );
  }
}

class _PinnedPostAttribution extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    return Semantics(
      label: l10n.postPinnedAnnotation,
      child: ExcludeSemantics(
        child: Row(
          children: [
            Icon(CraftskyIcons.pin, size: 16, color: theme.colorScheme.outline),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                l10n.postPinnedAnnotation,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PostCardHeader extends StatelessWidget {
  const new({
    required this.displayName,
    required this.handle,
    required this.crafts,
    required this.isBusiness,
    required this.customisation,
    required this.onTap,
  });

  final String displayName;
  final String handle;
  final List<String> crafts;
  final bool isBusiness;
  final ProfileCustomisation customisation;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => _PostCardAuthorTapTarget(
    onTap: onTap,
    child: CompactProfileIdentity(
      handle: handle,
      displayName: displayName,
      crafts: crafts,
      isBusiness: isBusiness,
      customisation: customisation,
    ),
  );
}

class _PostCardAuthorTapTarget extends StatelessWidget {
  const new({required this.onTap, required this.child});

  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: child,
      ),
    );
  }
}

class _PostCardMenu extends StatelessWidget {
  const new({
    required this.canSendViaChat,
    required this.url,
    required this.onViewLikes,
    required this.pinLabel,
    required this.isPinned,
    required this.pinLocked,
    required this.onPinToggle,
    required this.onDelete,
    required this.onAddToCollections,
    required this.onEdit,
    required this.sharePost,
    required this.imageSelection,
    required this.onProjectUpdate,
    required this.onReport,
    required this.isMuted,
    required this.isBlocking,
    required this.isRelationshipBusy,
    required this.isPinPending,
    required this.onMuteToggle,
    required this.onBlockToggle,
    this.tooltip,
    this.label,
    this.reportLabel,
    this.onRequestSignIn,
  });

  final VoidCallback? onRequestSignIn;
  final bool canSendViaChat;
  final String url;
  final VoidCallback? onViewLikes;
  final String? pinLabel;
  final bool isPinned;
  final bool pinLocked;
  final VoidCallback? onPinToggle;
  final VoidCallback? onDelete;
  final VoidCallback? onAddToCollections;
  final VoidCallback? onEdit;
  final Post? sharePost;
  final ValueNotifier<int> imageSelection;
  final VoidCallback? onProjectUpdate;
  final VoidCallback? onReport;
  final String? tooltip;
  final String? label;
  final String? reportLabel;
  final bool isMuted;
  final bool isBlocking;
  final bool isRelationshipBusy;
  final bool isPinPending;
  final VoidCallback? onMuteToggle;
  final VoidCallback? onBlockToggle;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (sharePost == null) return _menu(context, l10n, 0);
    return ValueListenableBuilder(
      valueListenable: imageSelection,
      builder: (context, index, _) => _menu(context, l10n, index),
    );
  }

  Widget _menu(BuildContext context, AppLocalizations l10n, int index) {
    final post = sharePost;
    final photo = post?.images?.elementAtOrNull(index)?.fullsize;
    return SizedBox(
      width: _postCardMenuWidth,
      child: CraftskyContextMenuButton(
        key: keys.feed.menu,
        tooltip: tooltip ?? l10n.postMoreActions,
        isLoading: isPinPending,
        enabled: !isRelationshipBusy && !isPinPending,
        groups: [
          if (onViewLikes != null)
            CraftskyContextMenuGroup(
              items: [
                CraftskyContextMenuItem(
                  text: l10n.postInteractionViewLikesAction,
                  icon: CraftskyIcons.people,
                  onPressed: onViewLikes,
                ),
              ],
            ),
          CraftskyContextMenuGroup(
            items: [
              if (post != null && photo != null && photo.isNotEmpty)
                CraftskyContextMenuItem(
                  text: l10n.projectShareGraphicAction,
                  icon: CraftskyIconsBold.chooseImage,
                  onPressed: () => unawaited(
                    showProjectShareCard(context, (
                      common: post.project!.common,
                      handle: post.author.handle.value,
                      url: photo,
                    ), link: url),
                  ),
                ),
              ...linkSharingMenuItems(
                context,
                url,
                canSendViaChat: canSendViaChat,
                onSendViaChat: onRequestSignIn,
              ),
            ],
          ),
          CraftskyContextMenuGroup(
            items: [
              if (onEdit != null)
                CraftskyContextMenuItem(
                  key: keys.feed.edit,
                  text: l10n.postEditAction,
                  icon: CraftskyIcons.edit,
                  onPressed: onEdit,
                ),
              if (onProjectUpdate != null)
                CraftskyContextMenuItem(
                  text: l10n.projectUpdateLabel,
                  icon: CraftskyIcons.projectUpdate,
                  onPressed: onProjectUpdate,
                ),
              if (onAddToCollections != null)
                CraftskyContextMenuItem(
                  text: l10n.collectionAddToCollections,
                  icon: CraftskyIcons.collections,
                  onPressed: onAddToCollections,
                ),
              if (pinLabel != null)
                CraftskyContextMenuItem(
                  text: pinLabel!,
                  icon: isPinned ? CraftskyIcons.pinned : CraftskyIconsBold.pin,
                  locked: pinLocked,
                  onPressed: onPinToggle,
                  isSelected: isPinned,
                ),
              if (onMuteToggle != null)
                CraftskyContextMenuItem(
                  text: isMuted
                      ? l10n.profileUnmuteAction
                      : l10n.profileMuteAction,
                  icon: CraftskyIconsBold.muted,
                  onPressed: isRelationshipBusy ? null : onMuteToggle,
                ),
              if (onBlockToggle != null)
                CraftskyContextMenuItem(
                  text: isBlocking
                      ? l10n.profileUnblockAction
                      : l10n.profileBlockAction,
                  icon: CraftskyIconsBold.block,
                  onPressed: isRelationshipBusy ? null : onBlockToggle,
                  style: CraftskyContextMenuItemStyle.destructive,
                  semanticHint: isBlocking ? null : l10n.destructiveActionHint,
                ),
              if (onReport != null)
                CraftskyContextMenuItem(
                  text: reportLabel ?? l10n.postReportAction,
                  icon: CraftskyIconsBold.report,
                  onPressed: onReport,
                ),
              if (onDelete != null)
                CraftskyContextMenuItem(
                  key: keys.feed.delete,
                  text: label ?? l10n.postDeleteAction,
                  icon: CraftskyIconsBold.delete,
                  onPressed: onDelete,
                  style: CraftskyContextMenuItemStyle.destructive,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuotePreviewCard extends StatelessWidget {
  const new({
    required this.quoteView,
    required this.onPostTap,
    required this.onAuthorTap,
    required this.onReveal,
  });

  final QuoteView quoteView;
  final VoidCallback? onPostTap;
  final VoidCallback? onAuthorTap;
  final VoidCallback? onReveal;

  @override
  Widget build(BuildContext context) {
    return QuoteEmbedSurface(
      child: PostSummary(
        data: PostSummaryData.fromQuoteView(quoteView),
        onTap: onPostTap,
        onAuthorTap: onAuthorTap,
        enableAuthorNavigation: true,
        onReveal: onReveal,
      ),
    );
  }
}

class _ProtectedPostCard extends StatelessWidget {
  const new({
    required this.post,
    required this.onReveal,
    required this.style,
    required this.contentKind,
  });

  final Post post;
  final VoidCallback? onReveal;
  final PostCardStyle style;
  final PostCardContentKind contentKind;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final muted = post.availability == 'muted';
    final label = muted
        ? switch (contentKind) {
            PostCardContentKind.post => l10n.postMutedPlaceholder,
            PostCardContentKind.comment => l10n.commentMutedPlaceholder,
            PostCardContentKind.reply => l10n.replyMutedPlaceholder,
          }
        : l10n.postUnavailablePlaceholder;
    final canReveal =
        muted && post.relationship?.revealable == true && onReveal != null;
    final revealLabel = switch (contentKind) {
      PostCardContentKind.post => l10n.postRevealAction,
      PostCardContentKind.comment => l10n.commentRevealAction,
      PostCardContentKind.reply => l10n.replyRevealAction,
    };
    if (style == PostCardStyle.flat) {
      final theme = Theme.of(context);
      final spacing = theme.extension<SpacingTheme>()!;
      return Semantics(
        label: label,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: spacing.sp3,
            vertical: spacing.sp2,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (canReveal)
                TextButton(
                  onPressed: onReveal,
                  child: Text(revealLabel),
                ),
            ],
          ),
        ),
      );
    }
    return Semantics(
      label: label,
      child: CraftskyCard(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label),
              if (canReveal)
                TextButton(
                  onPressed: onReveal,
                  child: Text(revealLabel),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PostCardShareAction extends StatelessWidget {
  const new({
    required this.count,
    required this.selectedColor,
    required this.tooltip,
    required this.repostLabel,
    required this.quoteLabel,
    this.isSelected = false,
    this.quoteImageLabel,
    this.onRepost,
    this.onQuote,
  });

  final int count;
  final Color selectedColor;
  final String tooltip;
  final String repostLabel;
  final String quoteLabel;
  final String? Function()? quoteImageLabel;
  final bool isSelected;
  final VoidCallback? onRepost;
  final ValueChanged<bool>? onQuote;

  bool get _isEnabled => onRepost != null || onQuote != null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spacing = theme.extension<SpacingTheme>()!;
    final color = isSelected
        ? selectedColor
        : theme.colorScheme.onSurfaceVariant;
    final countLabel = _compactCountLabel(context, count);

    return Builder(
      builder: (buttonContext) {
        void openMenu() {
          if (!_isEnabled) return;
          unawaited(_showMenu(buttonContext));
        }

        return Semantics(
          label: tooltip,
          button: true,
          enabled: _isEnabled,
          onTap: _isEnabled ? openMenu : null,
          child: ExcludeSemantics(
            child: Tooltip(
              message: tooltip,
              excludeFromSemantics: true,
              child: TextButton.icon(
                icon: Icon(
                  CraftskyIconsBold.repost,
                  color: color,
                  size: _postCardActionIconSize,
                ),
                onPressed: _isEnabled ? openMenu : null,
                style: TextButton.styleFrom(
                  foregroundColor: color,
                  disabledForegroundColor: color,
                  padding: EdgeInsets.symmetric(horizontal: spacing.sp1),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  alignment: Alignment.centerLeft,
                ),
                label: countLabel != null
                    ? Text(
                        countLabel,
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: color,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _showMenu(BuildContext context) {
    var useCurrentImage = false;
    final quoteImageLabel = this.quoteImageLabel?.call();
    return showCraftskyContextMenu(
      context,
      position: craftskyContextMenuAnchorPosition(context),
      groups: [
        CraftskyContextMenuGroup(
          items: [
            if (onRepost != null)
              CraftskyContextMenuItem(
                text: repostLabel,
                icon: CraftskyIconsBold.repost,
                onPressed: onRepost,
                isSelected: isSelected,
              ),
            if (onQuote != null)
              CraftskyContextMenuItem(
                text: quoteLabel,
                icon: CraftskyIconsBold.quote,
                description: quoteImageLabel,
                switchValue: quoteImageLabel == null ? null : false,
                onSwitchChanged: quoteImageLabel == null
                    ? null
                    : (value) => useCurrentImage = value,
                onPressed: () => onQuote!(useCurrentImage),
              ),
          ],
        ),
      ],
    );
  }
}

class _PostCardAction extends StatelessWidget {
  const new({
    required this.icon,
    required this.count,
    required this.selectedColor,
    required this.tooltip,
    this.label,
    this.isSelected = false,
    this.onPressed,
  });

  final IconData icon;
  final int count;
  final Color selectedColor;
  final String tooltip;
  final String? label;
  final bool isSelected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spacing = theme.extension<SpacingTheme>()!;
    final color = isSelected
        ? selectedColor
        : theme.colorScheme.onSurfaceVariant;
    final countLabel = _compactCountLabel(context, count);
    return Semantics(
      key: keys.feed.action(tooltip),
      label: tooltip,
      button: true,
      enabled: onPressed != null,
      onTap: onPressed,
      child: ExcludeSemantics(
        child: Tooltip(
          message: tooltip,
          excludeFromSemantics: true,
          child: TextButton.icon(
            icon: Icon(icon, color: color, size: _postCardActionIconSize),
            onPressed: onPressed,
            style: TextButton.styleFrom(
              foregroundColor: color,
              disabledForegroundColor: color,
              padding: EdgeInsets.symmetric(horizontal: spacing.sp1),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              alignment: Alignment.centerLeft,
            ),
            label: label != null
                ? Text(
                    label!,
                    style: theme.textTheme.labelLarge?.copyWith(color: color),
                  )
                : countLabel != null
                ? Text(
                    countLabel,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: color,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}

String? _compactCountLabel(BuildContext context, int count) {
  if (count == 0) return null;
  final locale = Localizations.localeOf(context).toLanguageTag();
  final formatter = NumberFormat.compact(locale: locale)..significantDigits = 2;
  return formatter.format(count).toLowerCase();
}

class _PostCardImageSelection extends StatefulWidget {
  const new({required this.builder, this.initialIndex = 0, super.key});
  final int initialIndex;
  final Widget Function(ValueNotifier<int>) builder;

  @override
  State<_PostCardImageSelection> createState() =>
      _PostCardImageSelectionState();
}

class _PostCardImageSelectionState extends State<_PostCardImageSelection> {
  late final ValueNotifier<int> _selection = ValueNotifier(widget.initialIndex);

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_selection);
}
