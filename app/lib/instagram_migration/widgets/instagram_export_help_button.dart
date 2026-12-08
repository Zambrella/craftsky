import 'dart:async';

import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/shared/link/external_link.dart';
import 'package:craftsky_app/theme/chunky_button.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

final instagramHelpLauncherProvider = Provider<ExternalLinkLauncher>(
  (_) => launchExternalLink,
);

class InstagramExportHelpButton extends ConsumerWidget {
  const new({
    required this.path,
    required this.label,
    required this.buttonKey,
    super.key,
  });

  final String path;
  final String label;
  final Key buttonKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final spacing = theme.extension<SpacingTheme>()!;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: ChunkyButton(
        key: buttonKey,
        backgroundColor: theme.extension<BrandSwatchTheme>()!.lilac,
        foregroundColor: theme.colorScheme.onSurface,
        onPressed: () => unawaited(
          confirmAndLaunchExternalLink(
            context,
            uri: Uri.https('craftsky.social', path),
            launchUrl: ref.read(instagramHelpLauncherProvider),
            confirmOpenLink: (_, _) async => true,
          ),
        ),
        child: Semantics(
          label: label,
          excludeSemantics: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: spacing.sp2,
            children: [
              const Icon(CraftskyIcons.help, size: 20),
              Flexible(
                child: Text(
                  AppLocalizations.of(context).instagramImportHelpShort,
                ),
              ),
              const Icon(CraftskyIcons.externalLink, size: 16),
            ],
          ),
        ),
      ),
    );
  }
}
