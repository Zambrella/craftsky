import 'package:craftsky_app/settings/models/settings_row.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('canonical Settings sections and rows remain in the agreed order', () {
    expect(
      settingsSections.map((section) => section.id),
      [
        SettingsSectionId.preferences,
        SettingsSectionId.connections,
        SettingsSectionId.discovery,
        SettingsSectionId.general,
      ],
    );
    expect(settingsSections[0].rows.map((row) => row.id), [
      SettingsRowId.appearance,
      SettingsRowId.customisation,
      SettingsRowId.languages,
      SettingsRowId.manageFeeds,
      SettingsRowId.notifications,
      SettingsRowId.messaging,
      SettingsRowId.privacy,
    ]);
    expect(settingsSections[1].rows.map((row) => row.id), [
      SettingsRowId.growth,
      SettingsRowId.followers,
      SettingsRowId.following,
      SettingsRowId.mutedAccounts,
      SettingsRowId.blockedAccounts,
    ]);
    expect(settingsSections[2].rows.map((row) => row.id), [
      SettingsRowId.findPeopleFromInstagram,
    ]);
    expect(settingsSections[3].rows.map((row) => row.id), [
      SettingsRowId.helpCentre,
      SettingsRowId.safety,
      SettingsRowId.accountStanding,
      SettingsRowId.account,
      SettingsRowId.about,
      SettingsRowId.feedback,
    ]);
  });

  test('row kinds expose only their truthful trailing icon', () {
    const disclosure = SettingsRowDescriptor(
      id: SettingsRowId.account,
      kind: SettingsRowKind.disclosure,
    );
    const external = SettingsRowDescriptor(
      id: SettingsRowId.terms,
      kind: SettingsRowKind.externalLink,
    );

    expect(disclosure.trailingIcon(TextDirection.ltr), CraftskyIconsBold.next);
    expect(
      disclosure.trailingIcon(TextDirection.rtl),
      CraftskyIconsBold.previous,
    );
    expect(
      external.trailingIcon(TextDirection.ltr),
      CraftskyIconsBold.externalLink,
    );
    expect(
      external.trailingIcon(TextDirection.rtl),
      CraftskyIconsBold.externalLink,
    );

    for (final kind in [
      SettingsRowKind.action,
      SettingsRowKind.destructiveAction,
      SettingsRowKind.readOnly,
    ]) {
      final row = SettingsRowDescriptor(id: SettingsRowId.version, kind: kind);
      expect(row.trailingIcon(TextDirection.ltr), isNull);
      expect(row.trailingIcon(TextDirection.rtl), isNull);
    }
  });
}
