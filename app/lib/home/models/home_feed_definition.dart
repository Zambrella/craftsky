import 'package:craftsky_app/projects/options/project_option.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';

enum HomeFeedSource { following, extendedNetwork, challenges, projects }

/// Stable identity and capabilities, independent of tab order and presentation.
/// Additional built-in sources and saved queries can join this catalog later.
class HomeFeedDefinition {
  const new challenges({String? slug, String? name, this.iconSvg})
    : id = slug == null ? 'challenges' : 'challenge:$slug',
      source = HomeFeedSource.challenges,
      craftType = null,
      label = name ?? 'CraftSky Challenges';
  const new allCrafts()
    : iconSvg = null,
      id = 'projects:all',
      source = HomeFeedSource.projects,
      craftType = '',
      label = 'All crafts';
  const new following()
    : iconSvg = null,
      id = followingId,
      source = HomeFeedSource.following,
      craftType = null,
      label = null;

  const new extendedNetwork()
    : iconSvg = null,
      id = extendedNetworkId,
      source = HomeFeedSource.extendedNetwork,
      craftType = null,
      label = null;

  new project(ProjectOption craft)
    : iconSvg = null,
      id = projectId(craft.value),
      source = HomeFeedSource.projects,
      craftType = craft.value,
      label = craft.label;

  static const followingId = 'following';
  static const extendedNetworkId = 'extended-network';

  static String projectId(String craft) =>
      'projects:${ProjectOptionCatalogs.profileIdForCraftToken(craft)}';

  final String? iconSvg;
  String? get slug => id.startsWith('challenge:') ? id.substring(10) : null;

  final String id;
  final HomeFeedSource source;
  final String? craftType;
  final String? label;

  bool get supportsFilters =>
      source == HomeFeedSource.projects && craftType != '';
  bool get supportsSort => source == HomeFeedSource.projects;
}

List<HomeFeedDefinition> expandChallenges(
  List<HomeFeedDefinition> groups,
  List<HomeFeedDefinition> tabs,
) {
  final result = <HomeFeedDefinition>[
    for (final group in groups)
      if (group.id == 'challenges') ...tabs else group,
  ];
  return result.isEmpty ? const [HomeFeedDefinition.following()] : result;
}
