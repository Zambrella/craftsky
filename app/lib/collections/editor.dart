import 'dart:async';
import 'dart:convert';

import 'package:craftsky_app/collections/collection_api.dart';
import 'package:craftsky_app/collections/cover.dart';
import 'package:craftsky_app/collections/gallery.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';
import 'package:craftsky_app/projects/widgets/project_composer_detail_page.dart';
import 'package:craftsky_app/router/responsive_modal_navigation.dart';
import 'package:craftsky_app/search/widgets/search_input_row.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/api/pds_mutation_contract.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/shared/text/record_text_limits.dart';
import 'package:craftsky_app/shared/widgets/form_action_layout.dart';
import 'package:craftsky_app/theme/craftsky_dialog.dart';
import 'package:craftsky_app/theme/craftsky_divider.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/craftsky_text_inputs.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

part 'collection_mutation.dart';
part 'photo_picker.dart';
part 'project_picker.dart';

// Keep saved covers while the first project supplies the cover.
bool get _manualCovers => false;

Future<void> editCollection(
  BuildContext context,
  String did, {
  Json? old,
  Json? seed,
}) async {
  final deleted = await responsiveModalNavigator(context).push<bool>(
    FullscreenModalRoute<bool>(
      builder: (_) => _Editor(did: did, old: old, seed: seed),
    ),
  );
  if (deleted == true && context.mounted) {
    await Navigator.of(context).maybePop();
  }
}

class _Editor extends ConsumerStatefulWidget {
  const new({required this.did, this.old, this.seed});
  final String did;
  final Json? old;
  final Json? seed;
  @override
  ConsumerState<_Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<_Editor> {
  final scroll = ScrollController();
  final name = TextEditingController();
  final description = TextEditingController();
  final projectsFocus = FocusNode();
  final projects = _Projects();
  Map<String, Json> get pool => projects.pool;
  List<Json> get entries => projects.entries;
  Json? get cover => projects.cover;
  set cover(Json? value) => projects.cover = value;
  String? error;
  bool busy = false;
  bool deleting = false;
  bool? retry;
  bool conflict = false;
  bool preview = false;
  final mutation = _CollectionMutation();
  late final CollectionApi api = ref.read(collectionApiProvider);
  late final int position;
  @override
  void initState() {
    super.initState();
    final old = widget.old;
    final record = old?['record'] as Json?;
    name.text = record?['name'] as String? ?? '';
    description.text = record?['description'] as String? ?? '';
    position =
        record?['position'] as int? ?? DateTime.now().millisecondsSinceEpoch;
    if (record?['cover'] case final Json value) cover = {...value};
    for (final item in rows(record)) {
      entries.add({...item});
    }
    for (final tile in rows(old)) {
      pool[recordKey(tile['makeUri'] as String)] = tile;
    }
    if (widget.seed case final Json tile) {
      final key = recordKey(tile['makeUri'] as String);
      entries.add({'make': key});
      pool[key] = tile;
    }
    initialDraft = draftSnapshot;
  }

  String? initialDraft;
  bool confirming = false;

  String get draftSnapshot {
    List<Object?> item(Json entry) {
      final value = CollectionEntry(entry);
      return [value.make, value.photo?.source, value.photo?.image];
    }

    return jsonEncode([
      name.text,
      description.text,
      entries.map(item).toList(),
      if (cover case final Json selected)
        [item(selected), selected['x'], selected['y']],
    ]);
  }

  Future<void> _onPop(bool didPop, bool? result) async {
    if (didPop || busy || confirming) return;
    confirming = true;
    try {
      final pending = retry != null;
      final discard = await showCraftskyDestructiveConfirmDialog(
        context,
        title: pending
            ? AppLocalizations.of(context).collectionLeaveCollectionPrompt
            : AppLocalizations.of(context).collectionDiscardChangesPrompt,
        message: pending
            ? AppLocalizations.of(context).collectionPendingExitMessage
            : AppLocalizations.of(context).collectionDiscardMessage,
        confirmLabel: pending
            ? AppLocalizations.of(context).collectionLeave
            : AppLocalizations.of(context).collectionDiscard,
        cancelLabel: pending
            ? AppLocalizations.of(context).collectionStay
            : AppLocalizations.of(context).collectionKeepEditing,
      );
      if (discard && mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    } finally {
      confirming = false;
    }
  }

  @override
  void dispose() {
    scroll.dispose();
    name.dispose();
    description.dispose();
    projectsFocus.dispose();
    super.dispose();
  }

  Future<void> openProjects() async {
    FocusScope.of(context).unfocus();
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _ProjectPicker(did: widget.did, projects: projects),
      ),
    );
    if (!mounted) return;
    setState(() {});
    projectsFocus.requestFocus();
  }

  Future<void> save({bool remove = false}) async {
    if (busy) return;
    if (remove) {
      final confirmed = await showCraftskyDestructiveConfirmDialog(
        context,
        title: AppLocalizations.of(context).collectionDeleteCollectionPrompt,
        message: AppLocalizations.of(context).collectionDeleteMessage,
        confirmLabel: AppLocalizations.of(context).collectionDelete,
      );
      if (!mounted || !confirmed) return;
    }
    if (!identical(api, ref.read(collectionApiProvider))) return;
    final record = remove
        ? null
        : <String, dynamic>{
            'name': name.text.trim(),
            if (description.text.isNotEmpty) 'description': description.text,
            'items': entries,
            'position': position,
            'cover': ?cover,
          };
    setState(() {
      busy = true;
      deleting = remove;
      error = null;
    });
    try {
      await mutation.submit(api, widget.old, record, replay: retry != null);
      if (!mounted) return;
      ref.invalidate(collectionListProvider(widget.did));
      if (widget.old case final Json old when !remove) {
        ref.invalidate(
          collectionProvider((did: widget.did, rkey: old['rkey'] as String)),
        );
      }
      Navigator.pop(context, remove);
    } on PdsMutationAmbiguousException {
      if (mounted) setState(() => retry = remove);
    } on PdsMutationUnresolvedException {
      if (mounted) setState(() => retry = remove);
    } on ApiUnauthorized {
      if (mounted) {
        setState(
          () => error = AppLocalizations.of(context).collectionPermissionError,
        );
      }
    } on ApiBadRequest catch (e) {
      retry = null;
      conflict = widget.old != null && e.details.statusCode == 409;
      if (mounted) {
        setState(
          () => error = e.code == 'collection_limit'
              ? AppLocalizations.of(context).collectionLimitError
              : e.details.statusCode == 403
              ? AppLocalizations.of(context).collectionPermissionError
              : e.details.statusCode == 409
              ? AppLocalizations.of(context).collectionRevisionConflict
              : AppLocalizations.of(context).collectionValidationError,
        );
      }
    } on Object {
      if (mounted) {
        setState(
          () => error = AppLocalizations.of(context).collectionSaveError,
        );
      }
    } finally {
      if (mounted) {
        if (error != null && scroll.hasClients) scroll.jumpTo(0);
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(browsingContextProvider).viewerDid != widget.did) {
      return Scaffold(
        body: Center(
          child: Text(AppLocalizations.of(context).collectionAccountChanged),
        ),
      );
    }
    return PopScope<bool>(
      canPop: !busy && draftSnapshot == initialDraft,
      onPopInvokedWithResult: _onPop,
      child: _buildEditor(context),
    );
  }

  Widget _buildEditor(BuildContext context) {
    if (retry case final bool deletion) {
      return Scaffold(
        appBar: AppBar(
          title: Text(AppLocalizations.of(context).collectionConfirmChange),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                AppLocalizations.of(context).collectionUnknownOutcome,
              ),
              TextButton(
                onPressed: busy ? null : () => save(remove: deletion),
                child: Text(
                  busy
                      ? (deletion
                            ? AppLocalizations.of(context).collectionDeleting
                            : AppLocalizations.of(context).collectionSaving)
                      : deletion
                      ? AppLocalizations.of(context).collectionRetrySameDeletion
                      : AppLocalizations.of(context).collectionRetrySameSave,
                ),
              ),
            ],
          ),
        ),
      );
    }
    final canSave =
        !busy &&
        name.text.trim().isNotEmpty &&
        (widget.old != null || entries.isNotEmpty);
    final selectedCover = exactPhoto(
      rows(pool[cover?['make']], 'choices'),
      cover?['photo'] as Json?,
    );
    final theme = Theme.of(context);
    final spacing = theme.extension<SpacingTheme>()!;
    return Scaffold(
      backgroundColor: theme.extension<BrandSwatchTheme>()!.paper,
      appBar: AppBar(
        title: Text(
          widget.old == null
              ? AppLocalizations.of(context).collectionNewCollection
              : AppLocalizations.of(context).collectionEditCollection,
          style: theme.textTheme.titleLarge,
        ),
        actions: [
          TextButton(
            onPressed: busy
                ? null
                : () {
                    FocusScope.of(context).unfocus();
                    if (scroll.hasClients) scroll.jumpTo(0);
                    setState(() => preview = !preview);
                  },
            child: Text(
              preview
                  ? AppLocalizations.of(context).collectionEdit
                  : AppLocalizations.of(context).collectionPreview,
            ),
          ),
        ],
      ),
      body: FormActionLayout(
        keyboardVisible: MediaQuery.viewInsetsOf(context).bottom > 0,
        label: busy && !deleting
            ? AppLocalizations.of(context).collectionSaving
            : AppLocalizations.of(context).collectionSave,
        actionKey: const Key('collection-save'),
        onPressed: canSave ? save : null,
        contentBuilder: (_, clearance) => SafeArea(
          top: false,
          bottom: false,
          child: AbsorbPointer(
            absorbing: busy,
            child: ListView(
              controller: scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(
                spacing.sp4,
                spacing.sp5,
                spacing.sp4,
                clearance + spacing.sp4,
              ),
              children: [
                if (conflict)
                  TextButton(
                    onPressed: () {
                      ref
                        ..invalidate(
                          collectionProvider((
                            did: widget.did,
                            rkey: widget.old!['rkey'] as String,
                          )),
                        )
                        ..invalidate(collectionListProvider(widget.did));
                      Navigator.pop(context, false);
                    },
                    child: Text(
                      AppLocalizations.of(context)
                          .collectionDiscardEditsAndReload,
                    ),
                  ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (preview) ...[
                  Text(
                    name.text,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  Text(description.text),
                  CollectionGrid(
                    tiles: [
                      for (final entry in entries)
                        {'media': projects.media(entry)},
                    ],
                  ),
                ] else ...[
                  if (widget.old == null) ...[
                    Text(
                      AppLocalizations.of(context).collectionIntroduction,
                      style: theme.textTheme.bodyMedium,
                    ),
                    SizedBox(height: spacing.sp4),
                  ],
                  CraftskyTextInput(
                    label: AppLocalizations.of(context).collectionName,
                    controller: name,
                    required: true,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    maxLength: RecordTextLimits.collectionName.graphemes,
                    maxBytes: RecordTextLimits.collectionName.bytes,
                    onChanged: (_) => setState(() {}),
                  ),
                  SizedBox(height: spacing.sp4),
                  CraftskyMultilineTextInput(
                    label: AppLocalizations.of(context).collectionDescription,
                    controller: description,
                    onChanged: (_) => setState(() {}),
                    maxLength: RecordTextLimits.collectionDescription.graphemes,
                    maxBytes: RecordTextLimits.collectionDescription.bytes,
                  ),
                  SizedBox(height: spacing.sp5),
                  ProjectDetailActionTile(
                    focusNode: projectsFocus,
                    icon: CraftskyIcons.projects,
                    title: AppLocalizations.of(context).collectionProjects,
                    subtitle: switch (entries.length) {
                      0 => AppLocalizations.of(
                        context,
                      ).collectionChooseProjectsForYourCollection,
                      1 => AppLocalizations.of(context).collectionOneSelected,
                      final count => AppLocalizations.of(
                        context,
                      ).collectionProjectCount(count),
                    },
                    enabled: !busy,
                    onTap: openProjects,
                  ),
                  if (_manualCovers && cover != null) ...[
                    if (selectedCover == null)
                      Text(
                        AppLocalizations.of(context).collectionCoverFallback,
                      )
                    else
                      for (final axis in ['x', 'y'])
                        Semantics(
                          label: axis == 'x'
                              ? AppLocalizations.of(context)
                                    .collectionHorizontalFocus
                              : AppLocalizations.of(context)
                                    .collectionVerticalFocus,
                          child: Slider(
                            value: (cover![axis] as num).toDouble(),
                            max: 10000,
                            onChanged: (v) =>
                                setState(() => cover![axis] = v.round()),
                          ),
                        ),
                    TextButton(
                      onPressed: () => setState(() => cover = null),
                      child: Text(
                        AppLocalizations.of(context).collectionAutomaticCover,
                      ),
                    ),
                  ],
                  if (widget.old != null)
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: theme.colorScheme.error,
                      ),
                      onPressed: () => save(remove: true),
                      child: Text(
                        busy && deleting
                            ? AppLocalizations.of(context).collectionDeleting
                            : AppLocalizations.of(context)
                                  .collectionDeleteCollection,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
