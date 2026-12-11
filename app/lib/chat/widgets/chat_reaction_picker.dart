import 'package:craftsky_app/chat/models/text_validation.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/theme/brand_text_field.dart';
import 'package:craftsky_app/theme/craftsky_dialog.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:material_ui/material_ui.dart';

Future<String?> showChatReactionPicker(BuildContext context) =>
    showCraftskyModal<String>(
      context,
      builder: (_) => const _ChatReactionPicker(),
    );

class _ChatReactionPicker extends StatefulWidget {
  const new();

  @override
  State<_ChatReactionPicker> createState() => _ChatReactionPickerState();
}

class _ChatReactionPickerState extends State<_ChatReactionPicker> {
  static const _quickReactions = ['👍', '❤️', '😂', '😮', '😢', '🎉'];
  String _value = '';

  void _choose(String value) {
    if (isEmojiReaction(value)) Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final spacing = Theme.of(context).extension<SpacingTheme>()!;
    final valid = isEmojiReaction(_value);
    return CraftskyDialog(
      title: l10n.chatReactAction,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: spacing.sp2,
            runSpacing: spacing.sp2,
            children: [
              for (final value in _quickReactions)
                OutlinedButton(
                  onPressed: () => _choose(value),
                  child: Text(value),
                ),
            ],
          ),
          SizedBox(height: spacing.sp3),
          BrandTextField(
            label: l10n.chatReactionInput,
            textFieldKey: const Key('chat-reaction-input'),
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            onChanged: (value) => setState(() => _value = value),
            onSubmitted: _choose,
            errorText: _value.isEmpty || valid
                ? null
                : l10n.chatReactionInvalid,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.actionCancel),
        ),
      ],
      primaryAction: CraftskyDialogPrimaryAction(
        label: l10n.chatReactAction,
        onPressed: valid ? () => _choose(_value) : null,
      ),
    );
  }
}
