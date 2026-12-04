import 'package:craftsky_app/projects/models/project_relationships.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';
import 'package:material_ui/material_ui.dart';

class ProjectSuggestionTile extends StatelessWidget {
  const new({
    required this.project,
    required this.onTap,
    this.selected = false,
    super.key,
  });

  final ProjectTarget project;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final status = ProjectOptionCatalogs.statuses
        .where((option) => option.value == project.status)
        .firstOrNull;
    final image = project.thumbnailUrl;
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        dense: true,
        selected: selected,
        leading: image == null
            ? null
            : SizedBox.square(
                dimension: 40,
                child: Image.network(
                  image,
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
        title: Text(project.displayName),
        subtitle: status == null ? null : Text(status.label),
        onTap: onTap,
      ),
    );
  }
}
