import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/languages/data/language_catalogue.dart';
import 'package:craftsky_app/languages/models/post_language_selection.dart';
import 'package:craftsky_app/languages/providers/language_preferences_provider.dart';
import 'package:craftsky_app/languages/widgets/post_language_selector.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/subscriptions/models/subscription_access.dart';
import 'package:craftsky_app/subscriptions/widgets/plus_action_icon.dart';
import 'package:craftsky_app/subscriptions/widgets/plus_feature_lock.dart';
import 'package:craftsky_app/theme/craftsky_context_menu.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

// An open composer can rebuild while the router is leaving an expired session.
final Provider<String?> composerPrimaryLanguageProvider = Provider.autoDispose(
  (ref) {
    try {
      return ref.watch(activeLanguagePreferencesProvider).primaryLanguage;
    } on ProviderException catch (error) {
      if (error.exception is! ApiCanceled) rethrow;
      return null;
    }
  },
);

class ComposerMetadataControls extends StatelessWidget {
  const new({
    required this.languages,
    required this.onLanguagesChanged,
    required this.sponsored,
    required this.onSponsoredChanged,
    required this.scheduledAtLocal,
    required this.onSchedulePressed,
    this.scheduleAccess,
    this.onScheduleAccessRetry,
    this.showSponsored = true,
    this.showSchedule = true,
    this.showBluesky = false,
    this.blueskySelected = false,
    this.onBlueskyPressed,
    this.collectionControl,
    this.onLinkProject,
    super.key,
  });

  final PostLanguageSelection languages;
  final ValueChanged<PostLanguageSelection>? onLanguagesChanged;
  final bool sponsored;
  final ValueChanged<bool>? onSponsoredChanged;
  final DateTime? scheduledAtLocal;
  final ValueChanged<BuildContext>? onSchedulePressed;
  final AsyncValue<SubscriptionAccess>? scheduleAccess;
  final VoidCallback? onScheduleAccessRetry;
  final bool showSponsored;
  final bool showSchedule;
  final bool showBluesky;
  final bool blueskySelected;
  final VoidCallback? onBlueskyPressed;
  final Widget? collectionControl;
  final VoidCallback? onLinkProject;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final spacing = theme.extension<SpacingTheme>()!;
    return Padding(
      padding: EdgeInsets.only(bottom: spacing.sp2),
      child: Wrap(
        key: const Key('composer-metadata-controls'),
        spacing: 4,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Builder(
            builder: (menuContext) => Semantics(
              label: l10n.postLanguagesSemantics,
              value: languages.values.map(languageLabel).join(', '),
              button: true,
              enabled: onLanguagesChanged != null,
              excludeSemantics: true,
              child: IconButton(
                key: const Key('composer-language-control'),
                tooltip: l10n.postLanguagesSemantics,
                color: colors.onSurface,
                onPressed: onLanguagesChanged == null
                    ? null
                    : () => _showLanguageContext(menuContext),
                icon: Badge.count(
                  count: languages.values.length,
                  backgroundColor: colors.onSurface,
                  textColor: colors.surface,
                  child: const Icon(CraftskyIcons.translate),
                ),
              ),
            ),
          ),
          if (showSponsored)
            Builder(
              builder: (menuContext) => Semantics(
                label: l10n.postSponsoredToggleTitle,
                button: true,
                enabled: onSponsoredChanged != null,
                selected: sponsored,
                excludeSemantics: true,
                child: IconButton(
                  key: const Key('composer-sponsored-control'),
                  tooltip: l10n.postSponsoredToggleTitle,
                  color: sponsored ? colors.primary : colors.onSurface,
                  onPressed: onSponsoredChanged == null
                      ? null
                      : () => _showSponsoredContext(menuContext),
                  icon: const Icon(CraftskyIcons.sponsored),
                ),
              ),
            ),
          if (onLinkProject != null)
            IconButton(
              key: const Key('composer-project-link-control'),
              tooltip: l10n.projectLinkLabel,
              onPressed: onLinkProject,
              icon: const Icon(CraftskyIcons.projectPost),
            ),
          if (showSchedule)
            Builder(
              builder: (menuContext) {
                final compactLabel = switch (scheduledAtLocal) {
                  final value? => _compactScheduleLabel(context, value),
                  _ => l10n.scheduledPostNow,
                };
                final control = Semantics(
                  label: l10n.scheduledPostWhenTitle,
                  value: compactLabel,
                  button: true,
                  enabled: onSchedulePressed != null,
                  selected: scheduledAtLocal != null,
                  excludeSemantics: true,
                  child: switch (scheduledAtLocal) {
                    final scheduledAt? => TextButton.icon(
                      key: const Key('composer-schedule-control'),
                      style: TextButton.styleFrom(
                        foregroundColor: colors.primary,
                        minimumSize: const Size(0, 48),
                      ),
                      onPressed: onSchedulePressed == null
                          ? null
                          : () => onSchedulePressed!(menuContext),
                      icon:
                          scheduleAccess != null &&
                              scheduleAccess?.value?.allowsPlus != true
                          ? const PlusActionIcon(icon: CraftskyIcons.schedule)
                          : Icon(CraftskyIcons.schedule, color: colors.primary),
                      label: Text(_compactScheduleLabel(context, scheduledAt)),
                    ),
                    _ => IconButton(
                      key: const Key('composer-schedule-control'),
                      tooltip: l10n.scheduledPostWhenTitle,
                      color: colors.onSurface,
                      onPressed: onSchedulePressed == null
                          ? null
                          : () => onSchedulePressed!(menuContext),
                      icon:
                          scheduleAccess != null &&
                              scheduleAccess?.value?.allowsPlus != true
                          ? const PlusActionIcon(icon: CraftskyIcons.schedule)
                          : const Icon(CraftskyIcons.schedule),
                    ),
                  },
                );
                if (scheduleAccess == null) return control;
                return PlusFeatureLock(
                  feature: l10n.scheduledPostsTitle,
                  access: scheduleAccess,
                  showPlusBadge: false,
                  onUnlocked: () => onSchedulePressed?.call(menuContext),
                  onRetry: onScheduleAccessRetry,
                  child: control,
                );
              },
            ),
          if (showBluesky)
            Semantics(
              label: l10n.projectBlueskyShare,
              button: true,
              selected: blueskySelected,
              enabled: onBlueskyPressed != null,
              onTap: onBlueskyPressed,
              excludeSemantics: true,
              child: IconButton(
                key: const Key('composer-bluesky-control'),
                tooltip: l10n.projectBlueskyShare,
                onPressed: onBlueskyPressed,
                style: blueskySelected
                    ? IconButton.styleFrom(
                        backgroundColor: colors.primaryContainer,
                        side: BorderSide(color: colors.primary),
                      )
                    : null,
                icon: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    SvgPicture.asset(
                      'assets/atmosphere/bluesky-outline.svg',
                      width: 22,
                      height: 22,
                      colorFilter: ColorFilter.mode(
                        blueskySelected
                            ? colors.onPrimaryContainer
                            : colors.onSurface,
                        BlendMode.srcIn,
                      ),
                    ),
                    if (blueskySelected)
                      PositionedDirectional(
                        top: -7,
                        end: -7,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: colors.primary,
                            shape: BoxShape.circle,
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(2),
                            child: Icon(
                              CraftskyIconsBold.check,
                              size: 12,
                              color: colors.onPrimary,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ?collectionControl,
        ],
      ),
    );
  }

  Future<void> _showLanguageContext(BuildContext context) =>
      showCraftskyContextMenu(
        context,
        position: craftskyContextMenuAnchorPosition(context),
        groups: [
          CraftskyContextMenuGroup(
            items: [
              for (final language in languages.values)
                CraftskyContextMenuItem(
                  text: languageLabel(language),
                  icon: CraftskyIcons.translate,
                  isSelected: true,
                  onPressed: languages.values.length == 1
                      ? null
                      : () => onLanguagesChanged?.call(
                          languages.remove(language),
                        ),
                ),
            ],
          ),
          CraftskyContextMenuGroup(
            items: [
              CraftskyContextMenuItem(
                text: AppLocalizations.of(context).postLanguageAdd,
                icon: CraftskyIconsBold.add,
                onPressed: languages.values.length == 3
                    ? null
                    : () async {
                        final language = await showPostLanguagePicker(
                          context,
                          excluded: languages.values.toSet(),
                        );
                        if (language != null) {
                          onLanguagesChanged?.call(languages.add(language));
                        }
                      },
              ),
            ],
          ),
        ],
      );

  Future<void> _showSponsoredContext(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return showCraftskyContextMenu(
      context,
      position: craftskyContextMenuAnchorPosition(context),
      groups: [
        CraftskyContextMenuGroup(
          items: [
            CraftskyContextMenuItem(
              text: l10n.postSponsoredToggleTitle,
              description: l10n.postSponsoredToggleDescription,
              icon: CraftskyIcons.sponsored,
              switchValue: sponsored,
              onPressed: () => onSponsoredChanged?.call(!sponsored),
            ),
          ],
        ),
      ],
    );
  }

  String _compactScheduleLabel(BuildContext context, DateTime value) {
    final localizations = MaterialLocalizations.of(context);
    return AppLocalizations.of(context).scheduledPostCompactTime(
      localizations.formatShortMonthDay(value),
      localizations.formatTimeOfDay(TimeOfDay.fromDateTime(value)),
    );
  }
}
