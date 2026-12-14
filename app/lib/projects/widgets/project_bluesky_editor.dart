import 'dart:typed_data';

import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/projects/composer/project_bluesky_caption.dart';
import 'package:craftsky_app/projects/widgets/project_composer_detail_page.dart';
import 'package:craftsky_app/shared/rich_text/widgets/facet_autocomplete_editor.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

typedef ProjectBlueskyEdit = ({String caption, bool selected});

Future<ProjectBlueskyEdit?> showProjectBlueskyEditor(
  BuildContext context, {
  required ActiveAccountLease owner,
  required String caption,
  required bool selected,
  required bool sponsored,
  required String title,
  required String description,
  Uint8List? cover,
  String coverAlt = '',
}) {
  FocusManager.instance.primaryFocus?.unfocus();
  return Navigator.of(context).push(
    MaterialPageRoute<ProjectBlueskyEdit>(
      builder: (_) => Consumer(
        builder: (context, ref, child) {
          if (ref.watch(sessionRegistryProvider).value?.activeLease == owner) {
            return child!;
          }
          final route = ModalRoute.of(context);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted && route?.isCurrent == true) {
              Navigator.of(context).pop();
            }
          });
          return const SizedBox.shrink();
        },
        child: ProjectBlueskyEditor(
          caption: caption,
          selected: selected,
          sponsored: sponsored,
          title: title,
          description: description,
          cover: cover,
          coverAlt: coverAlt,
        ),
      ),
    ),
  );
}

class ProjectBlueskyEditor extends StatefulWidget {
  const new({
    required this.caption,
    required this.selected,
    required this.sponsored,
    required this.title,
    required this.description,
    this.cover,
    this.coverAlt = '',
    super.key,
  });

  final String caption;
  final bool selected;
  final bool sponsored;
  final String title;
  final String description;
  final Uint8List? cover;
  final String coverAlt;

  @override
  State<ProjectBlueskyEditor> createState() => _ProjectBlueskyEditorState();
}

class _ProjectBlueskyEditorState extends State<ProjectBlueskyEditor> {
  late final _caption = FacetTextEditingController(text: widget.caption);

  @override
  void dispose() {
    _caption.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final spacing = theme.extension<SpacingTheme>()!;
    final finalText = finalProjectBlueskyCaption(
      _caption.text,
      sponsored: widget.sponsored,
    );
    final valid = projectBlueskyCaptionLimit.accepts(finalText);
    return ProjectComposerDetailPage(
      title: l10n.projectBlueskyShare,
      bottomAction: (
        key: const Key('project-bluesky-confirm'),
        label: l10n.projectBlueskyUseCaption,
        onPressed: valid
            ? () => Navigator.of(context).pop((
                caption: _caption.text,
                selected: true,
              ))
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FacetAutocompleteEditor(
            textFieldKey: const Key('project-bluesky-caption'),
            label: l10n.projectBlueskyCaption,
            controller: _caption,
            onChanged: (_) => setState(() {}),
            minLines: 3,
            maxLines: 8,
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.newline,
            betweenLabelAndField: widget.sponsored
                ? Text(
                    projectBlueskySponsorshipLine,
                    style: theme.textTheme.labelLarge,
                  )
                : null,
            counterText: l10n.projectBlueskyCount(
              finalText.characters.length,
              projectBlueskyCaptionLimit.graphemes,
            ),
            errorText: valid ? null : l10n.projectBlueskyCaptionTooLong,
          ),
          SizedBox(height: spacing.sp4),
          _ProjectBlueskyCardPreview(
            title: widget.title,
            description: widget.description,
            cover: widget.cover,
            coverAlt: widget.coverAlt,
          ),
          if (widget.selected)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const Key('project-bluesky-remove'),
                onPressed: () => Navigator.of(context).pop((
                  caption: valid ? _caption.text : widget.caption,
                  selected: false,
                )),
                child: Text(l10n.projectBlueskyRemove),
              ),
            ),
        ],
      ),
    );
  }
}

class _ProjectBlueskyCardPreview extends StatelessWidget {
  const new({
    required this.title,
    required this.description,
    required this.cover,
    required this.coverAlt,
  });

  final String title;
  final String description;
  final Uint8List? cover;
  final String coverAlt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spacing = theme.extension<SpacingTheme>()!;
    final swatches = theme.extension<BrandSwatchTheme>()!;
    final text = theme.textTheme;
    final muted = WidgetStateProperty.resolveAs(
      theme.inputDecorationTheme.hintStyle,
      const {},
    )?.color;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          AppLocalizations.of(context).projectBlueskyCardPreview,
          style: text.titleSmall?.copyWith(
            fontWeight: FontWeight.w500,
            height: 20 / 14,
          ),
        ),
        SizedBox(height: spacing.sp2),
        Card.outlined(
          margin: EdgeInsets.zero,
          color: swatches.paper2,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: swatches.borderHair),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (cover case final bytes?)
                AspectRatio(
                  aspectRatio: 2,
                  child: Image.memory(
                    bytes,
                    fit: BoxFit.cover,
                    semanticLabel: coverAlt,
                    excludeFromSemantics: coverAlt.trim().isEmpty,
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              Padding(
                padding: EdgeInsets.all(spacing.sp3),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                        height: 20 / 16,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (description.isNotEmpty) ...[
                      SizedBox(height: spacing.sp1),
                      Text(
                        description,
                        style: text.bodyMedium?.copyWith(height: 20 / 14),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    SizedBox(height: spacing.sp1),
                    Text(
                      'app.craftsky.social',
                      style: text.bodySmall?.copyWith(
                        fontSize: 12,
                        color: muted ?? theme.colorScheme.outline,
                        height: 16 / 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
