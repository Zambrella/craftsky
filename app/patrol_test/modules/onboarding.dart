import 'package:craftsky_app/keys.dart';
import 'package:craftsky_app/onboarding/models/onboarding_action_state.dart';
import 'package:craftsky_app/profile/widgets/profile_sync.dart';
import 'package:craftsky_app/theme/chunky_button.dart';
import 'package:flutter/widgets.dart';
import 'package:patrol/patrol.dart';

final class OnboardingModule {
  new(this.$);

  final PatrolIntegrationTester $;

  Future<void> completeWithBio(String bio) async {
    if ($(keys.onboarding.importBluesky).exists) {
      await $(keys.onboarding.importBluesky).tap();
    }
    final synced = $(keys.onboarding.syncBluesky)
        .which<ProfileSyncSwitch>((toggle) => toggle.value);
    if (synced.exists) await synced.tap();
    await $(keys.onboarding.bio).scrollTo();
    await $(keys.onboarding.bio).enterText(bio);
    FocusManager.instance.primaryFocus?.unfocus();
    await $(keys.onboarding.next(OnboardingActionKind.saveAndNext))
        .$(ChunkyButton)
        .which<ChunkyButton>((button) => button.onPressed != null)
        .tap(settlePolicy: SettlePolicy.noSettle);
    await $(keys.onboarding.next(OnboardingActionKind.next))
        .$(ChunkyButton)
        .which<ChunkyButton>((button) => button.onPressed != null)
        .tap(settlePolicy: SettlePolicy.noSettle);
    await $(keys.onboarding.minimumAge).scrollTo();
    await $(keys.onboarding.minimumAge).tap();
    await $(keys.onboarding.next(OnboardingActionKind.finish))
        .$(ChunkyButton)
        .which<ChunkyButton>((button) => button.onPressed != null)
        .tap(settlePolicy: SettlePolicy.noSettle);
  }
}
