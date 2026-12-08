import 'package:craftsky_app/projects/models/project_relationships.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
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
    final theme = Theme.of(context);
    final status = ProjectOptionCatalogs.statuses
        .where((option) => option.value == project.status)
        .firstOrNull;
    final image = project.thumbnailUrl;
    final icon = Icon(
      CraftskyIcons.projectPost,
      color: theme.colorScheme.primary,
    );
    final radius = theme.extension<RadiusTheme>()?.r2 ?? 6;
    return Semantics(
      selected: selected,
      child: InkWell(
        onTap: onTap,
        child: Ink(
          color: selected ? theme.hoverColor : null,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: SizedBox.square(
                    dimension: 40,
                    child: image == null
                        ? icon
                        : ClipRRect(
                            borderRadius: BorderRadius.circular(radius),
                            child: Image.network(
                              image,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => icon,
                            ),
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(project.displayName),
                      if (status != null)
                        Text(
                          status.label,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
