import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:material_ui/material_ui.dart';

enum SettingsSectionId {
  preferences,
  connections,
  discovery,
  business,
  general,
}

enum SettingsRowId {
  helpCentre,
  safety,
  switchAccount,
  appearance,
  customisation,
  languages,
  manageFeeds,
  notifications,
  messaging,
  privacy,
  growth,
  followers,
  following,
  mutedAccounts,
  blockedAccounts,
  findPeopleFromInstagram,
  businessDetails,
  businessEvents,
  businessProducts,
  accountStanding,
  account,
  about,
  feedback,
  terms,
  privacyPolicy,
  clearImageCache,
  version,
  manageProvider,
  changeProviderPassword,
  deleteAccount,
  signOut,
}

enum SettingsRowKind {
  disclosure,
  externalLink,
  action,
  destructiveAction,
  readOnly,
}

final class SettingsRowDescriptor {
  const new({required this.id, required this.kind});

  final SettingsRowId id;
  final SettingsRowKind kind;

  IconData? trailingIcon(TextDirection direction) => switch (kind) {
    SettingsRowKind.disclosure =>
      direction == TextDirection.ltr
          ? CraftskyIconsBold.next
          : CraftskyIconsBold.previous,
    SettingsRowKind.externalLink => CraftskyIconsBold.externalLink,
    SettingsRowKind.action ||
    SettingsRowKind.destructiveAction ||
    SettingsRowKind.readOnly => null,
  };
}

final class SettingsSectionDescriptor {
  const new({required this.id, required this.rows});

  final SettingsSectionId id;
  final List<SettingsRowDescriptor> rows;
}

const settingsSections = <SettingsSectionDescriptor>[
  SettingsSectionDescriptor(
    id: SettingsSectionId.preferences,
    rows: [
      SettingsRowDescriptor(
        id: SettingsRowId.appearance,
        kind: SettingsRowKind.disclosure,
      ),
      SettingsRowDescriptor(
        id: SettingsRowId.customisation,
        kind: SettingsRowKind.disclosure,
      ),
      SettingsRowDescriptor(
        id: SettingsRowId.languages,
        kind: SettingsRowKind.disclosure,
      ),
      SettingsRowDescriptor(
        id: SettingsRowId.manageFeeds,
        kind: SettingsRowKind.disclosure,
      ),
      SettingsRowDescriptor(
        id: SettingsRowId.notifications,
        kind: SettingsRowKind.disclosure,
      ),
      SettingsRowDescriptor(
        id: SettingsRowId.messaging,
        kind: SettingsRowKind.disclosure,
      ),
      SettingsRowDescriptor(
        id: SettingsRowId.privacy,
        kind: SettingsRowKind.disclosure,
      ),
    ],
  ),
  SettingsSectionDescriptor(
    id: SettingsSectionId.connections,
    rows: [
      SettingsRowDescriptor(
        id: SettingsRowId.growth,
        kind: SettingsRowKind.disclosure,
      ),
      SettingsRowDescriptor(
        id: SettingsRowId.followers,
        kind: SettingsRowKind.disclosure,
      ),
      SettingsRowDescriptor(
        id: SettingsRowId.following,
        kind: SettingsRowKind.disclosure,
      ),
      SettingsRowDescriptor(
        id: SettingsRowId.mutedAccounts,
        kind: SettingsRowKind.disclosure,
      ),
      SettingsRowDescriptor(
        id: SettingsRowId.blockedAccounts,
        kind: SettingsRowKind.disclosure,
      ),
    ],
  ),
  SettingsSectionDescriptor(
    id: SettingsSectionId.discovery,
    rows: [
      SettingsRowDescriptor(
        id: SettingsRowId.findPeopleFromInstagram,
        kind: SettingsRowKind.disclosure,
      ),
    ],
  ),
  SettingsSectionDescriptor(
    id: SettingsSectionId.general,
    rows: [
      SettingsRowDescriptor(
        id: SettingsRowId.helpCentre,
        kind: SettingsRowKind.externalLink,
      ),
      SettingsRowDescriptor(
        id: SettingsRowId.safety,
        kind: SettingsRowKind.disclosure,
      ),
      SettingsRowDescriptor(
        id: SettingsRowId.accountStanding,
        kind: SettingsRowKind.disclosure,
      ),
      SettingsRowDescriptor(
        id: SettingsRowId.account,
        kind: SettingsRowKind.disclosure,
      ),
      SettingsRowDescriptor(
        id: SettingsRowId.about,
        kind: SettingsRowKind.disclosure,
      ),
      SettingsRowDescriptor(
        id: SettingsRowId.feedback,
        kind: SettingsRowKind.externalLink,
      ),
    ],
  ),
];
