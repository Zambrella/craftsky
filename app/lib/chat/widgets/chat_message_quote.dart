import 'package:craftsky_app/chat/models/chat_message.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:material_ui/material_ui.dart';

class ChatMessageQuotePreview extends StatelessWidget {
  const new({
    required this.quote,
    required this.senderLabel,
    this.onCancel,
    this.onOpen,
    super.key,
  });

  final ChatMessageQuote? quote;
  final String? senderLabel;
  final VoidCallback? onCancel;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final spacing = theme.extension<SpacingTheme>()!;
    final colors = theme.colorScheme;
    final body = switch (quote?.kind) {
      ChatMessageKind.text => quote!.text ?? l10n.chatSharedRecord,
      ChatMessageKind.deleted => l10n.chatMessageDeleted,
      ChatMessageKind.unsupported => l10n.chatMessageUnsupported,
      null => l10n.chatReplyUnavailable,
    };
    final composing = onCancel != null;
    final preview = Container(
      constraints: const BoxConstraints(maxWidth: 560),
      padding: EdgeInsets.symmetric(
        horizontal: spacing.sp3,
        vertical: spacing.sp2,
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(theme.extension<RadiusTheme>()!.r2),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  senderLabel == null
                      ? l10n.chatReplyContext
                      : composing
                      ? l10n.chatReplyContextSender(senderLabel!)
                      : senderLabel!,
                  style: theme.textTheme.labelMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  body,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: composing
                      ? theme.textTheme.bodySmall
                      : theme.textTheme.bodyMedium,
                ),
              ],
            ),
          ),
          if (onCancel != null)
            IconButton(
              tooltip: l10n.chatCancelReply,
              onPressed: onCancel,
              icon: const Icon(CraftskyIcons.close),
            ),
        ],
      ),
    );
    if (onOpen == null) return preview;
    return Tooltip(
      message: l10n.chatJumpToReply,
      child: InkWell(onTap: onOpen, child: preview),
    );
  }
}
