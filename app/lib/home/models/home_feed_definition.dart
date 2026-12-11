import 'package:craftsky_app/projects/options/project_option.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';

enum HomeFeedSource { following, extendedNetwork, projects }

/// Stable identity and capabilities, independent of tab order and presentation.
/// Additional built-in sources and saved queries can join this catalog later.
class HomeFeedDefinition {
  const new allCrafts()
    : id = 'projects:all',
      source = HomeFeedSource.projects,
      craftType = '',
      label = 'All crafts';
  const new following()
    : id = followingId,
      source = HomeFeedSource.following,
      craftType = null,
      label = null;

  const new extendedNetwork()
    : id = extendedNetworkId,
      source = HomeFeedSource.extendedNetwork,
      craftType = null,
      label = null;

  new project(ProjectOption craft)
    : id = projectId(craft.value),
      source = HomeFeedSource.projects,
      craftType = craft.value,
      label = craft.label;

  static const followingId = 'following';
  static const extendedNetworkId = 'extended-network';

  static String projectId(String craft) =>
      'projects:${ProjectOptionCatalogs.profileIdForCraftToken(craft)}';

  final String id;
  final HomeFeedSource source;
  final String? craftType;
  final String? label;

  bool get supportsFilters =>
      source == HomeFeedSource.projects && craftType != '';
  bool get supportsSort => source == HomeFeedSource.projects;
}
