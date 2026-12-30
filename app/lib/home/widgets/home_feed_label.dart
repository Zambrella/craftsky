import 'package:craftsky_app/home/models/home_feed_definition.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';

String homeFeedLabel(HomeFeedDefinition feed, AppLocalizations l10n) =>
    switch (feed.source) {
      HomeFeedSource.following => l10n.homeFollowingTab,
      HomeFeedSource.extendedNetwork => l10n.homeExtendedNetworkTab,
      HomeFeedSource.challenges when feed.slug == null => l10n.challengeGroup,
      HomeFeedSource.challenges || HomeFeedSource.projects => feed.label!,
    };
