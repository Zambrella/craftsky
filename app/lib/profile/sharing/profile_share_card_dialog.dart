import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/profile/models/profile.dart';
import 'package:craftsky_app/profile/sharing/profile_share_card.dart';
import 'package:craftsky_app/profile/sharing/profile_share_card_image.dart';
import 'package:craftsky_app/profile/sharing/profile_share_card_share.dart';
import 'package:craftsky_app/profile/sharing/share_card_motion.dart';
import 'package:craftsky_app/projects/widgets/project_share_card.dart';
import 'package:craftsky_app/shared/image/image_cache_providers.dart';
import 'package:craftsky_app/shared/observability/error_reporter.dart';
import 'package:craftsky_app/shared/observability/error_reporter_provider.dart';
import 'package:craftsky_app/shared/sharing/copy_link_menu_item.dart';
import 'package:craftsky_app/shared/sharing/native_share_origin.dart';
import 'package:craftsky_app/shared/sharing/record_links.dart';
import 'package:craftsky_app/theme/brand_colors.dart';
import 'package:craftsky_app/theme/chunky_button.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

Future<void> showProfileShareCard(BuildContext context, Profile profile) =>
    _showCard(context, ProfileShareCardDialog(profile: profile));

Future<void> showProjectShareCard(
  BuildContext context,
  ProjectCover cover, {
  required String link,
}) => _showCard(context, ProfileShareCardDialog.project(cover, link: link));

Future<void> _showCard(BuildContext context, Widget dialog) =>
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      barrierColor: BrandColors.ink.withValues(alpha: 0.75),
      transitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 320),
      pageBuilder: (_, _, _) => dialog,
      transitionBuilder: (_, animation, _, child) => FadeTransition(
        opacity: animation,
        child: child,
      ),
    );

class ProfileShareCardDialog extends ConsumerStatefulWidget {
  const new({required Profile this.profile, super.key})
    : cover = null,
      link = null;
  const new project(
    ProjectCover this.cover, {
    required String this.link,
    super.key,
  }) : profile = null;

  final Profile? profile;
  final ProjectCover? cover;
  final String? link;

  @override
  ConsumerState<ProfileShareCardDialog> createState() =>
      _ProfileShareCardDialogState();
}

class _ProfileShareCardDialogState
    extends ConsumerState<ProfileShareCardDialog> {
  ImageProvider<Object>? _avatar;
  ImageInfo? _photo;
  Completer<ImageInfo?>? _pending;
  bool _loading = false;
  @override
  void dispose() {
    final pending = _pending;
    if (pending != null && !pending.isCompleted) pending.complete(null);
    _photo?.dispose();
    super.dispose();
  }

  final GlobalKey _artworkKey = GlobalKey();
  Future<void>? _preparation;
  bool _sharing = false;
  bool _copying = false;
  bool _copyFailed = false;
  bool _shareFailed = false;

  Future<void> _copyLink() async {
    setState(() {
      _copying = true;
      _copyFailed = false;
    });
    final copied = await copyLinkToClipboard(
      widget.link ?? RecordLinks.profile(widget.profile!.did),
    );
    if (!mounted) return;
    setState(() {
      _copying = false;
      _copyFailed = !copied;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _preparation ??= _prepare();
  }

  Future<void> _prepare() async {
    final cover = widget.cover;
    final url = cover?.url ?? widget.profile!.avatar;
    if (url == null || url.isEmpty) return;
    final provider = CachedNetworkImageProvider(
      url,
      cacheManager: ref.read(
        cover == null
            ? profileImageCacheManagerProvider
            : feedImageCacheManagerProvider,
      ),
    );
    _loading = true;
    final pending = _pending = Completer<ImageInfo?>();
    final result = await _resolvedImage(
      pending,
      provider,
      createLocalImageConfiguration(context),
    );
    if (!mounted) {
      result?.dispose();
      return;
    }
    setState(() {
      _loading = false;
      if (cover != null) {
        _photo = result;
      } else if (result != null) {
        _avatar = provider;
        result.dispose();
      }
    });
  }

  Future<void> _share(BuildContext buttonContext) async {
    if (_sharing) return;
    final reporter = ref.read(errorReporterProvider);
    setState(() {
      _sharing = true;
      _shareFailed = false;
    });
    try {
      await _preparation;
      if (!mounted) return;
      final project = widget.cover != null;
      if (!project) {
        await Future.wait([
          precacheImage(const AssetImage(shareCardLogo), context),
          precacheImage(const AssetImage(shareCardTransparentLogo), context),
        ]);
      }
      final bytes = project
          ? await captureShareCard(_artworkKey, width: 1080)
          : await captureProfileShareCard(_artworkKey);
      if (!mounted || !buttonContext.mounted) return;
      await shareCardImage(
        bytes,
        project: project,
        origin: nativeShareOrigin(buttonContext),
      );
    } on Object catch (error, stack) {
      if (mounted) setState(() => _shareFailed = true);
      await GuardedErrorReporter(reporter).captureException(
        error,
        stackTrace: stack,
        context: widget.cover != null
            ? const ReportContext(
                feature: 'ProjectShareCard',
                operation: 'project.share_card.share',
                classification: 'project.share_card.share_failed',
              )
            : const ReportContext(
                feature: 'ProfileShareCard',
                operation: 'profile.share_card.share',
                classification: 'profile.share_card.share_failed',
              ),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final needsPhoto = widget.cover != null && _photo == null;
    return PopScope(
      canPop: !_sharing,
      child: Material(
        color: Colors.transparent,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.cover == null
                                ? l10n.profileShareCardTitle
                                : l10n.projectShareGraphic,
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(color: BrandColors.paper),
                          ),
                        ),
                        IconButton.filled(
                          tooltip: MaterialLocalizations.of(context)
                              .closeButtonTooltip,
                          style: IconButton.styleFrom(
                            foregroundColor: BrandColors.ink,
                            backgroundColor: BrandColors.paper,
                          ),
                          onPressed: _sharing
                              ? null
                              : () => Navigator.of(context).pop(),
                          icon: const Icon(CraftskyIcons.close),
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    if (widget.cover case final cover?)
                      if (_photo case final photo?)
                        ProjectShareCard(
                          cover: cover,
                          photo: photo.image,
                          artworkKey: _artworkKey,
                        )
                      else
                        AspectRatio(
                          aspectRatio: 4 / 5,
                          child: Center(
                            child: Text(
                              _loading
                                  ? l10n.profileShareCardLoading
                                  : l10n.projectCardLoadFailed,
                              style: const TextStyle(color: BrandColors.paper),
                              textAlign: TextAlign.center,
                            ),
                          ),
                        )
                    else
                      ShareCardMotion(
                        enabled: !_sharing,
                        builder: (_, frames) => DecoratedBox(
                          decoration: const BoxDecoration(
                            boxShadow: [
                              BoxShadow(
                                color: BrandColors.ink,
                                offset: Offset(6, 7),
                              ),
                            ],
                          ),
                          child: ProfileShareCard(
                            profile: widget.profile!,
                            artworkKey: _artworkKey,
                            avatar: _avatar,
                            frames: frames,
                          ),
                        ),
                      ),
                    const SizedBox(height: 28),
                    Builder(
                      builder: (buttonContext) => ChunkyButton(
                        key: const Key('share-card-share'),
                        backgroundColor: BrandColors.paper,
                        disabledBackgroundColor: BrandColors.paper,
                        foregroundColor: BrandColors.ink,
                        onPressed: _sharing || (needsPhoto && _loading)
                            ? null
                            : needsPhoto
                            ? () {
                                setState(() {
                                  _preparation = _prepare();
                                });
                              }
                            : () => unawaited(_share(buttonContext)),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              CraftskyIconsBold.shareForPlatform(
                                Theme.of(context).platform,
                              ),
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                _sharing || (needsPhoto && _loading)
                                    ? l10n.profileShareCardLoading
                                    : needsPhoto
                                    ? l10n.retryButton
                                    : l10n.profileShareAction,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: BrandColors.paper,
                      ),
                      icon: const Icon(CraftskyIcons.link, size: 20),
                      label: Text(l10n.recordCopyLinkAction),
                      onPressed: _sharing || _copying
                          ? null
                          : () => unawaited(_copyLink()),
                    ),
                    if (_copyFailed)
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          l10n.recordCopyLinkFailed,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: BrandColors.paper),
                        ),
                      ),
                    if (_shareFailed) ...[
                      const SizedBox(height: 12),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          widget.cover == null
                              ? l10n.profileShareCardFailed
                              : l10n.projectShareGraphicFailed,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: BrandColors.paper),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<ImageInfo?> _resolvedImage(
  Completer<ImageInfo?> result,
  ImageProvider<Object> provider,
  ImageConfiguration configuration,
) async {
  final stream = provider.resolve(configuration);
  final listener = ImageStreamListener(
    (info, _) {
      if (result.isCompleted) {
        info.dispose();
      } else {
        result.complete(info);
      }
    },
    onError: (_, _) {
      if (!result.isCompleted) result.complete(null);
    },
  );
  stream.addListener(listener);
  try {
    return await result.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () => null,
    );
  } finally {
    stream.removeListener(listener);
  }
}
