import 'dart:async';

import 'package:craftsky_app/theme/craftsky_context_menu.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:material_ui/material_ui.dart';

class SortMenuOption<T> {
  const new({
    required this.value,
    required this.label,
    this.enabled = true,
    this.description,
    this.icon,
  });

  final T value;
  final bool enabled;
  final String label;
  final String? description;
  final IconData? icon;
}

class SortMenuButton<T> extends StatelessWidget {
  const new({
    required this.selectedValue,
    required this.options,
    required this.onChanged,
    this.enabled = true,
    super.key,
  });

  final T selectedValue;
  final bool enabled;
  final List<SortMenuOption<T>> options;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spacing = theme.extension<SpacingTheme>() ?? const SpacingTheme();
    final selected = options.firstWhere(
      (option) => option.value == selectedValue,
      orElse: () => options.first,
    );

    return OutlinedButton.icon(
      onPressed: enabled ? () => _showMenu(context) : null,
      icon: const Icon(CraftskyIconsBold.filter, size: 18),
      label: Text(selected.label),
      style: OutlinedButton.styleFrom(
        foregroundColor: theme.colorScheme.onSurface,
        side: BorderSide(
          color: theme.colorScheme.outlineVariant,
          width: 1.5,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(spacing.sp2),
        ),
        padding: EdgeInsets.symmetric(
          horizontal: spacing.sp3,
          vertical: spacing.sp2,
        ),
      ),
    );
  }

  void _showMenu(BuildContext context) {
    final rect = craftskyContextMenuAnchorPosition(context);

    unawaited(
      showCraftskyContextMenu(
        context,
        position: rect,
        groups: [
          CraftskyContextMenuGroup(
            items: [
              for (final option in options)
                CraftskyContextMenuItem(
                  text: option.label,
                  description: option.description,
                  icon: option.icon ?? CraftskyIcons.unselectedOption,
                  showSelectionCheckmark: option.icon != null,
                  isSelected: selectedValue == option.value,
                  onPressed: !option.enabled
                      ? null
                      : selectedValue == option.value
                      ? () {}
                      : () => onChanged(option.value),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
