import 'package:craftsky_app/challenges/challenge_icon.dart';
import 'package:craftsky_app/challenges/challenges.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';
import 'package:craftsky_app/projects/widgets/project_composer_sheet.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/shared/browsing/browsing_context.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/shared/browsing/guest_frame.dart';
import 'package:craftsky_app/shared/browsing/guest_session.dart';
import 'package:craftsky_app/shared/link/external_link.dart';
import 'package:craftsky_app/shared/sharing/copy_link_menu_item.dart';
import 'package:craftsky_app/theme/craftsky_dialog.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

class ChallengeActions extends ConsumerWidget {
  const new({required this.slug, super.key});
  final String slug;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final event = ref.watch(challengeDetailProvider(slug)).asData?.value;
    final viewer = ref.watch(browsingContextProvider);
    if (viewer is MemberBrowsingContext &&
        ref.read(guestSessionProvider).consumeEntry(slug)) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!context.mounted || ref.read(browsingContextProvider) != viewer) {
          return;
        }
        final current = await ref
            .refresh(challengeDetailProvider(slug).future)
            .onError((_, _) => null);
        if (!context.mounted ||
            current == null ||
            ref.read(browsingContextProvider) != viewer) {
          return;
        }
        if (current['status'] == 'active') {
          await showProjectComposerSheet(context, challenge: current);
        } else {
          await showDialog<bool>(
            context: context,
            builder: (_) => ChallengeInfo(slug: slug),
          );
        }
      });
    }
    if (event == null) return const SizedBox.shrink();
    final tag = event['hashtag'] as String;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: l10n.challengeInfo,
          icon: const Icon(CraftskyIcons.info),
          onPressed: () => showChallengeInfo(context, ref, slug),
        ),
        IconButton(
          tooltip: l10n.challengeSearch,
          icon: const Icon(CraftskyIcons.search),
          onPressed: () =>
              AdvancedSearchRoute(challengeTag: tag).push<void>(context),
        ),
      ],
    );
  }
}

Future<void> showChallengeInfo(
  BuildContext context,
  WidgetRef ref,
  String slug,
) async {
  final viewer = ref.read(browsingContextProvider);
  final enter = await showDialog<bool>(
    context: context,
    builder: (_) => ChallengeInfo(slug: slug),
  );
  if (enter != true ||
      !context.mounted ||
      ref.read(browsingContextProvider) != viewer) {
    return;
  }
  if (ref.read(isGuestBrowsingProvider)) {
    await showGuestSignIn(context, ref, challenge: slug);
    return;
  }
  final latest = ref.read(challengeDetailProvider(slug)).asData?.value;
  if (viewer is MemberBrowsingContext && latest?['status'] == 'active') {
    await showProjectComposerSheet(context, challenge: latest);
  }
}

class ChallengeInfo extends ConsumerWidget {
  const new({required this.slug, super.key});
  final String slug;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final event = ref.watch(challengeDetailProvider(slug)).asData?.value;
    if (event == null) {
      return CraftskyDialog(
        title: l10n.challengeUnavailable,
        body: const SizedBox.shrink(),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.challengeClose),
          ),
        ],
      );
    }
    final active = event['status'] == 'active';
    final crafts = (event['crafts'] as List).cast<String>();
    final craftLabels = {
      for (final option in ProjectOptionCatalogs.craftTypes)
        ProjectOptionCatalogs.profileIdForCraftToken(option.value):
            option.label,
    };
    String date(String key) => DateFormat.yMMMd().add_jm().format(
      DateTime.parse(event[key] as String).toLocal(),
    );
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final swatches = theme.extension<BrandSwatchTheme>()!;
    final style = theme.textTheme.titleMedium;
    Widget fact(IconData icon, String value) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: colors.primary),
        const SizedBox(width: 10),
        Expanded(child: Text(value)),
      ],
    );
    Widget formatted(String key) => Text.rich(
      TextSpan(
        children: [
          for (final run in (event[key] as List).cast<ChallengeData>())
            if (run['href'] case final String href)
              WidgetSpan(
                child: TextButton(
                  onPressed: () => confirmAndLaunchExternalLink(
                    context,
                    uri: Uri.parse(href),
                    launchUrl: launchExternalLink,
                  ),
                  child: Text(run['text'] as String),
                ),
              )
            else
              TextSpan(
                text: run['text'] as String,
                style: TextStyle(
                  fontWeight: run['strong'] == true ? FontWeight.bold : null,
                  fontStyle: run['emphasis'] == true ? FontStyle.italic : null,
                ),
              ),
        ],
      ),
    );
    return CraftskyDialog(
      title: event['name'] as String,
      titleActions: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: l10n.challengeShare,
            icon: const Icon(CraftskyIcons.share),
            onPressed: () => shareRecordLink(
              context,
              'https://app.craftsky.social/feed?challenge=$slug',
            ),
          ),
          IconButton(
            tooltip: l10n.challengeClose,
            icon: const Icon(CraftskyIcons.close),
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
      actions: const [],
      primaryAction: active
          ? CraftskyDialogPrimaryAction(
              label: l10n.challengeEnter,
              onPressed: () => Navigator.pop(context, true),
            )
          : null,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (event['coverImageUrl'] case final String url)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                url,
                height: 148,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: swatches.butter,
                  border: Border.all(color: colors.onSurface, width: 1.5),
                ),
                child: ChallengeIcon(
                  svg: event['iconSvg'] as String?,
                  size: 26,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.challengeOfficial,
                      style: theme.textTheme.labelMedium,
                    ),
                    Text(
                      '#${event["hashtag"]}',
                      style: style?.copyWith(color: colors.primary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (event['description'] != null) formatted('description'),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: swatches.paper,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: swatches.borderHair),
            ),
            child: Column(
              spacing: 10,
              children: [
                fact(
                  CraftskyIcons.collections,
                  crafts.isEmpty
                      ? l10n.challengeAll
                      : crafts.map((id) => craftLabels[id] ?? id).join(', '),
                ),
                fact(
                  CraftskyIcons.date,
                  l10n.challengeStarts(date('startsAt')),
                ),
                fact(
                  CraftskyIcons.schedule,
                  active
                      ? l10n.challengeEnds(date('endsAt'))
                      : l10n.challengeEnded(date('endsAt')),
                ),
                if (event['maxEntriesPerPerson'] case final int limit)
                  fact(CraftskyIcons.ticket, l10n.challengeLimit(limit)),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text(l10n.challengeHow, style: style),
          const SizedBox(height: 6),
          Text(l10n.challengeInstructions(event['hashtag'] as String)),
          for (final section in ['rules', 'prizes'])
            if (event[section] != null) ...[
              const SizedBox(height: 16),
              Text(
                section == 'rules' ? l10n.challengeRules : l10n.challengePrizes,
                style: style,
              ),
              const SizedBox(height: 6),
              formatted(section),
            ],
          if (event['terms'] != null)
            // Keep the tile's ink above the dialog's painted paper surface.
            Material(
              type: MaterialType.transparency,
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(l10n.challengeTerms, style: style),
                children: [formatted('terms')],
              ),
            ),
        ],
      ),
    );
  }
}
