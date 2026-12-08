import 'package:cached_network_image/cached_network_image.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/widgets/external_card.dart';
import 'package:craftsky_app/feed/widgets/post_edit_indicator.dart';
import 'package:craftsky_app/feed/widgets/post_image_carousel.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/profile/models/profile_handle.dart';
import 'package:craftsky_app/profile/widgets/compact_profile_identity.dart';
import 'package:craftsky_app/profile/widgets/profile_avatar.dart';
import 'package:craftsky_app/profile/widgets/profile_avatar_hero.dart';
import 'package:craftsky_app/shared/image/image_cache_providers.dart';
import 'package:craftsky_app/shared/time/relative_time_text.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:dart_mappable/dart_mappable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

part 'post_summary.mapper.dart';

enum PostSummaryState { visible, muted, hidden, blocked, unavailable }

@immutable
@MappableClass(generateMethods: GenerateMethods.copy | GenerateMethods.equals)
final class PostSummaryData with PostSummaryDataMappable {
  const new({
    required this.state,
    this.author,
    this.text,
    this.createdAt,
    this.editedAt,
    this.projectTitle,
    this.image,
    this.isVideo = false,
    this.externalImport,
    this.external,
    this.sponsored = false,
    this.revealable = false,
  });

  factory fromPost(Post post) {
    if (post.availability == 'muted') {
      return PostSummaryData(
        state: PostSummaryState.muted,
        revealable: post.relationship?.revealable ?? false,
      );
    }
    if (post.availability == 'blocked') {
      return const PostSummaryData(state: PostSummaryState.blocked);
    }
    return PostSummaryData._visible(
      author: post.author,
      text: post.text,
      createdAt: post.createdAt,
      editedAt: post.editedAt,
      projectTitle: post.project?.common.title,
      images: post.images,
      video: post.video,
      externalImport: post.externalImport,
      external: post.external,
    );
  }

  factory fromQuoteView(QuoteView quote) => switch ((quote.state, quote.post)) {
    ('visible', final post?) => PostSummaryData._visible(
      author: post.author,
      text: post.text,
      createdAt: post.createdAt,
      editedAt: post.editedAt,
      projectTitle: post.project?.common.title,
      images: post.images,
      video: post.video,
      externalImport: post.externalImport,
      external: post.external,
      sponsored: post.sponsored,
    ),
    ('muted', _) => PostSummaryData(
      state: PostSummaryState.muted,
      revealable: quote.revealable ?? false,
    ),
    ('hidden', _) => const PostSummaryData(state: PostSummaryState.hidden),
    ('blocked', _) => const PostSummaryData(state: PostSummaryState.blocked),
    _ => const PostSummaryData(state: PostSummaryState.unavailable),
  };

  factory notificationSubject(Post post) => PostSummaryData(
    state: PostSummaryState.visible,
    text: post.text,
    editedAt: post.editedAt,
    projectTitle: post.project?.common.title,
  );

  factory savedPost(Post post) {
    if (post.availability == 'muted') {
      return PostSummaryData(
        state: PostSummaryState.muted,
        revealable: post.relationship?.revealable ?? false,
      );
    }
    if (post.availability == 'blocked') {
      return const PostSummaryData(state: PostSummaryState.blocked);
    }
    return PostSummaryData._visible(
      author: post.author,
      text: post.text,
      createdAt: post.createdAt,
      editedAt: post.editedAt,
      projectTitle: post.project?.common.title,
      images: post.images,
      video: post.video,
      externalImport: post.externalImport,
      external: post.external,
    );
  }

  factory _visible({
    required PostAuthor author,
    required String text,
    required String? projectTitle,
    required List<PostImage>? images,
    PostVideo? video,
    DateTime? createdAt,
    DateTime? editedAt,
    ExternalImport? externalImport,
    PostExternal? external,
    bool sponsored = false,
  }) => PostSummaryData(
    state: PostSummaryState.visible,
    author: author,
    text: text,
    createdAt: createdAt,
    editedAt: editedAt,
    projectTitle: switch (projectTitle?.trim()) {
      final title? when title.isNotEmpty => title,
      _ => null,
    },
    image:
        images?.firstOrNull ??
        switch (video) {
          PostVideo() => PostImage(
            cid: video.cid.toString(),
            mime: 'image/jpeg',
            size: 0,
            alt: video.alt ?? '',
            aspectRatio: video.aspectRatio,
            thumb: video.thumbnail,
            fullsize: video.thumbnail,
          ),
          _ => null,
        },
    isVideo: images?.isNotEmpty != true && video != null,
    externalImport: externalImport,
    external: images?.isNotEmpty == true || video != null ? null : external,
    sponsored: sponsored,
  );

  final PostSummaryState state;
  final PostAuthor? author;
  final String? text;
  final DateTime? createdAt;
  final DateTime? editedAt;
  final String? projectTitle;
  final PostImage? image;
  final bool isVideo;
  final ExternalImport? externalImport;
  final PostExternal? external;
  final bool sponsored;
  final bool revealable;

  @override
  String toString() => 'PostSummaryData(<redacted>)';
}

class PostSummary extends StatelessWidget {
  const new({
    required this.data,
    this.onTap,
    this.onAuthorTap,
    this.enableAuthorNavigation = false,
    this.onReveal,
    this.projectTitleTrailing,
    this.padding = const EdgeInsets.all(12),
    this.maxTextLines = 4,
    super.key,
  });

  final PostSummaryData data;
  final VoidCallback? onTap;
  final VoidCallback? onAuthorTap;
  final bool enableAuthorNavigation;
  final VoidCallback? onReveal;
  final Widget? projectTitleTrailing;
  final EdgeInsetsGeometry padding;
  final int maxTextLines;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return switch (data.state) {
      PostSummaryState.visible => InkWell(
        onTap: onTap,
        child: Padding(
          padding: padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (data.author case final author?)
                Row(
                  children: [
                    Expanded(
                      child: _PostSummaryAuthor(
                        author: author,
                        onTap: onAuthorTap,
                        enableNavigation: enableAuthorNavigation,
                      ),
                    ),
                    if (data.createdAt case final createdAt?)
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 48),
                        child: Align(
                          alignment: Alignment.centerRight,
                          widthFactor: 1,
                          child: RelativeTimeText(
                            timestamp: createdAt,
                            editedAt: data.editedAt,
                            textAlign: TextAlign.end,
                          ),
                        ),
                      ),
                  ],
                ),
              if (data.externalImport?.isInstagram ?? false) ...[
                if (data.author != null) const SizedBox(height: 8),
                const ImportedPostLabel(),
              ],
              if (data.sponsored) ...[const SponsoredLabel()],
              if (data.projectTitle case final title?) ...[
                const SizedBox(height: 8),
                if (projectTitleTrailing case final trailing?)
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      const SizedBox(width: 8),
                      trailing,
                    ],
                  )
                else
                  Text(title, style: Theme.of(context).textTheme.titleSmall),
              ],
              if (data.text case final text?) ...[
                if (data.author != null ||
                    data.projectTitle != null ||
                    data.externalImport != null ||
                    data.sponsored)
                  const SizedBox(height: 8),
                Text(
                  text,
                  maxLines: maxTextLines,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              if (data.image case final image?) ...[
                const SizedBox(height: 8),
                Stack(
                  children: [
                    _PostSummaryImage(image: image, isVideo: data.isVideo),
                    if (data.isVideo)
                      Positioned.fill(
                        child: Center(
                          child: Semantics(
                            label: l10n.postVideoPreviewLabel,
                            child: const DecoratedBox(
                              decoration: BoxDecoration(
                                color: Color(0xBF000000),
                                shape: BoxShape.circle,
                              ),
                              child: Padding(
                                padding: EdgeInsets.all(8),
                                child: Icon(
                                  CraftskyIcons.video,
                                  color: Colors.white,
                                  size: 40,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              if (data.external case final external?) ...[
                const SizedBox(height: 8),
                ExternalCard(
                  external: external,
                  variant: ExternalCardVariant.compact,
                ),
              ],
              if (data.editedAt != null && data.createdAt == null)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: PostEditIndicator(
                    editedAt: data.editedAt,
                  ),
                ),
              if (data.createdAt case final createdAt?
                  when data.author == null) ...[
                const SizedBox(height: 4),
                RelativeTimeText(timestamp: createdAt, editedAt: data.editedAt),
              ],
            ],
          ),
        ),
      ),
      PostSummaryState.muted => Padding(
        padding: padding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.postMutedPlaceholder),
            if (data.revealable && onReveal != null)
              TextButton(
                onPressed: onReveal,
                child: Text(l10n.postRevealAction),
              ),
          ],
        ),
      ),
      PostSummaryState.hidden => _PostSummaryPlaceholder(
        l10n.postQuoteHidden,
        padding: padding,
      ),
      PostSummaryState.blocked => _PostSummaryPlaceholder(
        l10n.postUnavailablePlaceholder,
        padding: padding,
      ),
      PostSummaryState.unavailable => _PostSummaryPlaceholder(
        l10n.postQuoteUnavailable,
        padding: padding,
      ),
    };
  }
}

class ImportedPostLabel extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = AppLocalizations.of(context).postImportedFromInstagram;

    return Semantics(
      container: true,
      label: label,
      child: ExcludeSemantics(
        child: Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.outline,
          ),
        ),
      ),
    );
  }
}

class SponsoredLabel extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final label = l10n.postSponsoredLabel;
    final color = theme.colorScheme.outline;
    return Tooltip(
      message: l10n.postSponsoredExplanation,
      triggerMode: TooltipTriggerMode.tap,
      showDuration: const Duration(seconds: 6),
      excludeFromSemantics: true,
      child: Semantics(
        container: true,
        button: true,
        label: label,
        hint: l10n.postSponsoredExplanation,
        child: ExcludeSemantics(
          child: SizedBox(
            key: const Key('sponsored-info-tooltip-trigger'),
            height: 28,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(CraftskyIcons.info, size: 14, color: color),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PostSummaryAuthor extends StatelessWidget {
  const new({required this.author, this.onTap, this.enableNavigation = false});

  final PostAuthor author;
  final VoidCallback? onTap;
  final bool enableNavigation;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final avatar = ProfileAvatar(
      seed: ProfileHandle(author.handle).displayLabel(
        displayName: author.displayName,
        unavailableLabel: l10n.handleUnavailable,
      ),
      avatarUrl: author.avatar,
      size: ProfileAvatarSize.small,
      customisation: author.customisation,
    );
    Widget identity(Widget avatar, VoidCallback? onTap) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Row(
        children: [
          avatar,
          const SizedBox(width: 12),
          Expanded(
            child: CompactProfileIdentity(
              handle: author.handle.toString(),
              displayName: author.displayName,
              crafts: author.crafts,
              isBusiness: author.isBusiness,
              customisation: author.customisation,
            ),
          ),
        ],
      ),
    );
    return enableNavigation
        ? ProfileAvatarHeroSource(
            did: author.did,
            handle: author.handle.toString(),
            displayName: author.displayName,
            crafts: author.crafts,
            isBusiness: author.isBusiness,
            avatar: avatar,
            builder: (context, avatar, openProfile) =>
                identity(avatar, onTap ?? openProfile),
          )
        : identity(avatar, onTap);
  }
}

class _PostSummaryImage extends ConsumerWidget {
  const new({required this.image, this.isVideo = false});

  final PostImage image;
  final bool isVideo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final radii = Theme.of(context).extension<RadiusTheme>()!;
    final imageUrl = image.thumb ?? image.fullsize;
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxHeight = computeResponsiveCarouselMaxHeight(
          MediaQuery.sizeOf(context).height,
        );
        final height = isVideo
            ? constraints.maxWidth * 9 / 16
            : computeBoundedImageHeight(
                availableWidth: constraints.maxWidth,
                aspectRatio: image.aspectRatio,
                maxHeight: maxHeight,
              );
        final fit = isVideo ? BoxFit.cover : BoxFit.contain;
        return ClipRRect(
          key: const Key('post-summary-image'),
          borderRadius: BorderRadius.circular(radii.r2),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border.all(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
              borderRadius: BorderRadius.circular(radii.r2),
            ),
            child: SizedBox(
              width: double.infinity,
              height: height,
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerLow,
                child: Semantics(
                  label: image.alt,
                  image: true,
                  child: imageUrl == null
                      ? const SizedBox.expand()
                      : CachedNetworkImage(
                          imageUrl: imageUrl,
                          cacheManager: ref.watch(
                            feedImageCacheManagerProvider,
                          ),
                          fit: fit,
                        ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PostSummaryPlaceholder extends StatelessWidget {
  const new(this.text, {required this.padding});

  final String text;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodyMedium
          ?.copyWith(color: Theme.of(context).colorScheme.outline),
    ),
  );
}
