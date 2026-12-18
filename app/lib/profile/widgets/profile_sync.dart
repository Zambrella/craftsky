import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/profile/models/profile.dart';
import 'package:craftsky_app/profile/widgets/profile_framed_avatar.dart';
import 'package:craftsky_app/profile/widgets/profile_header_background.dart';
import 'package:craftsky_app/profile/widgets/profile_identity.dart';
import 'package:craftsky_app/profile/widgets/profile_links.dart';
import 'package:material_ui/material_ui.dart';

class ProfileSyncSwitch extends StatelessWidget {
  const new({required this.value, required this.onChanged, super.key});

  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    return SwitchListTile(
      activeTrackColor: colors.primary,
      activeThumbColor: colors.onPrimary,
      contentPadding: EdgeInsets.zero,
      title: Text(l10n.profileSyncTitle),
      subtitle: Text(
        value ? l10n.profileSyncEnabled : l10n.profileSyncDisabled,
      ),
      value: value,
      onChanged: onChanged,
    );
  }
}

class SyncedProfilePreview extends StatelessWidget {
  const new({required this.profile, super.key});

  final Profile profile;

  @override
  Widget build(BuildContext context) {
    final source = profile.blueskyPreview ?? profile;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Theme.of(context).colorScheme.onSurface,
          width: 1.5,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            alignment: Alignment.topCenter,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 88,
                child: ProfileHeaderBackground(
                  customisation: profile.customisation,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 26),
                child: ProfileFramedAvatar(
                  seed: source.displayName ?? profile.handle.value,
                  avatarUrl: source.avatar,
                  customisation: profile.customisation,
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ProfileIdentity(
              centered: true,
              handle: profile.handle.value,
              displayName: source.displayName,
              pronouns: source.pronouns,
            ),
          ),
          if (source.description?.isNotEmpty ?? false)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(source.description!),
            ),
          if (source.links.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: ProfileLinks(links: source.links),
            ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }
}
