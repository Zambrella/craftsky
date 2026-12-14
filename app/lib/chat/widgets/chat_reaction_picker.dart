import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/theme/craftsky_dialog.dart';
import 'package:material_ui/material_ui.dart';

const _quickReactions = ['❤️', '😂', '😮', '😢', '👍', '🎉'];

Future<String?> showChatReactionPicker(BuildContext context) =>
    showCraftskyModal<String>(
      context,
      builder: (context) => SafeArea(
        minimum: const EdgeInsets.all(8),
        child: Center(
          child: Material(
            color: Theme.of(context).colorScheme.surface,
            elevation: 6,
            borderRadius: BorderRadius.circular(30),
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Wrap(
                alignment: WrapAlignment.center,
                children: [
                  for (final value in _quickReactions)
                    IconButton(
                      tooltip: AppLocalizations.of(context)
                          .chatAddReaction(value),
                      onPressed: () => Navigator.of(context).pop(value),
                      icon: Text(value, style: const TextStyle(fontSize: 24)),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
