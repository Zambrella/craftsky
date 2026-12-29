import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/theme/brand_text_field.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:material_ui/material_ui.dart';

class SearchInputRow extends StatelessWidget {
  const new({
    required this.label,
    required this.hint,
    required this.controller,
    required this.focusNode,
    required this.draftQuery,
    required this.onClear,
    required this.onChanged,
    required this.onSubmitted,
    required this.onCancel,
    super.key,
  });

  final String label;
  final String hint;
  final TextEditingController controller;
  final FocusNode focusNode;
  final String draftQuery;
  final VoidCallback onClear;
  final ValueChanged<String> onChanged;
  final ValueChanged<String> onSubmitted;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final spacing = Theme.of(context).extension<SpacingTheme>()!;
    return Row(
      children: [
        Expanded(
          child: BrandTextField(
            label: label,
            showLabel: false,
            textFieldKey: const ValueKey('search-input'),
            controller: controller,
            focusNode: focusNode,
            hintText: hint,
            prefixIcon: const Icon(CraftskyIcons.search),
            suffixIcon: draftQuery.isEmpty
                ? null
                : IconButton(
                    tooltip: l10n.searchClearAction,
                    icon: const Icon(CraftskyIconsBold.clear),
                    onPressed: onClear,
                  ),
            textInputAction: TextInputAction.search,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
          ),
        ),
        if (focusNode.hasFocus) ...[
          SizedBox(width: spacing.sp2),
          TextButton(
            onPressed: onCancel,
            child: Text(l10n.searchCancelAction),
          ),
        ],
      ],
    );
  }
}
