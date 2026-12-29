import 'dart:async';
import 'dart:convert';

import 'package:craftsky_app/collections/collection_api.dart';
import 'package:craftsky_app/collections/cover.dart';
import 'package:craftsky_app/collections/gallery.dart';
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
  String operation = '';
  String payload = '';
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
      final photo = entry['photo'] as Json?;
      return [entry['make'], photo?['source'], photo?['image']];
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
        title: pending ? 'Leave collection?' : 'Discard changes?',
        message: pending
            ? 'Your change may already have been saved. '
                  'Leaving will stop you from retrying it here.'
            : 'Your changes to this collection won’t be saved.',
        confirmLabel: pending ? 'Leave' : 'Discard',
        cancelLabel: pending ? 'Stay' : 'Keep editing',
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
        title: 'Delete collection?',
        message:
            'This removes the collection from your public repository. '
            'Your projects will stay.',
        confirmLabel: 'Delete',
      );
      if (!mounted || !confirmed) return;
    }
    if (!identical(api, ref.read(collectionApiProvider))) return;
    final data = retry != null
        ? jsonDecode(payload) as Json?
        : remove
        ? null
        : <String, dynamic>{
            'name': name.text.trim(),
            if (description.text.isNotEmpty) 'description': description.text,
            'items': entries,
            'position': position,
            'cover': ?cover,
          };
    final text = retry != null ? payload : jsonEncode(data);
    if (payload != text) {
      payload = text;
      operation = newPdsMutationOperationKey();
    }
    setState(() {
      busy = true;
      deleting = remove;
      error = null;
    });
    try {
      await api.write(operation: operation, old: widget.old, record: data);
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
    } on ApiBadRequest catch (e) {
      retry = null;
      conflict = widget.old != null && e.details.statusCode == 409;
      if (mounted) {
        setState(
          () => error = e.code == 'collection_limit'
              ? 'Collection limit reached. You can still edit '
                    'existing collections.'
              : e.details.statusCode == 409
              ? 'This collection changed. Reopen it before editing.'
              : 'Check the collection details and selected projects.',
        );
      }
    } on Object {
      if (mounted) {
        setState(
          () => error =
              'Save not confirmed. Retry without changing your choices.',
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
      return const Scaffold(
        body: Center(child: Text('Account changed. Reopen the collection.')),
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
        appBar: AppBar(title: const Text('Confirm change')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'The change could not be confirmed. '
                'Retry the same request to check its outcome.',
              ),
              TextButton(
                onPressed: busy ? null : () => save(remove: deletion),
                child: Text(
                  busy
                      ? (deletion ? 'Deleting…' : 'Saving…')
                      : deletion
                      ? 'Retry same deletion'
                      : 'Retry same save',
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
          widget.old == null ? 'New collection' : 'Edit collection',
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
            child: Text(preview ? 'Edit' : 'Preview'),
          ),
        ],
      ),
      body: FormActionLayout(
        keyboardVisible: MediaQuery.viewInsetsOf(context).bottom > 0,
        label: busy && !deleting ? 'Saving…' : 'Save',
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
                    child: const Text('Discard edits and reload'),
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
                      'A collection groups your projects into a gallery on '
                      'your profile. You can share it with a single link.',
                      style: theme.textTheme.bodyMedium,
                    ),
                    SizedBox(height: spacing.sp4),
                  ],
                  CraftskyTextInput(
                    label: 'Name',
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
                    label: 'Description',
                    controller: description,
                    onChanged: (_) => setState(() {}),
                    maxLength: RecordTextLimits.collectionDescription.graphemes,
                    maxBytes: RecordTextLimits.collectionDescription.bytes,
                  ),
                  SizedBox(height: spacing.sp5),
                  ProjectDetailActionTile(
                    focusNode: projectsFocus,
                    icon: CraftskyIcons.projects,
                    title: 'Projects',
                    subtitle: switch (entries.length) {
                      0 => 'Choose projects for your collection',
                      1 => '1 project selected',
                      final count => '$count projects selected',
                    },
                    enabled: !busy,
                    onTap: openProjects,
                  ),
                  if (_manualCovers && cover != null) ...[
                    if (selectedCover == null)
                      const Text(
                        'Cover unavailable. Showing the automatic cover.',
                      )
                    else
                      for (final axis in ['x', 'y'])
                        Semantics(
                          label: axis == 'x'
                              ? 'Horizontal focus'
                              : 'Vertical focus',
                          child: Slider(
                            value: (cover![axis] as num).toDouble(),
                            max: 10000,
                            onChanged: (v) =>
                                setState(() => cover![axis] = v.round()),
                          ),
                        ),
                    TextButton(
                      onPressed: () => setState(() => cover = null),
                      child: const Text('Automatic cover'),
                    ),
                  ],
                  if (widget.old != null)
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: theme.colorScheme.error,
                      ),
                      onPressed: () => save(remove: true),
                      child: Text(
                        busy && deleting ? 'Deleting…' : 'Delete collection',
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

class _Projects {
  final pool = <String, Json>{};
  final entries = <Json>[];
  Json? cover;

  Json? media(Json entry) {
    final choices = rows(pool[entry['make']], 'choices');
    final photo = entry['photo'] as Json?;
    return exactPhoto(choices, photo) ??
        choices.where((m) => m['video'] != true).firstOrNull ??
        choices.firstOrNull;
  }
}

class _ProjectPicker extends ConsumerStatefulWidget {
  const new({required this.did, required this.projects});
  final String did;
  final _Projects projects;

  @override
  ConsumerState<_ProjectPicker> createState() => _ProjectPickerState();
}

class _ProjectPickerState extends ConsumerState<_ProjectPicker> {
  Map<String, Json> get pool => widget.projects.pool;
  List<Json> get entries => widget.projects.entries;
  String? error;
  final search = TextEditingController();
  final searchFocus = FocusNode();
  final results = <String>{};
  String? cursor;
  String? filter;
  String? expanded;
  String query = '';
  Timer? debounce;
  bool loading = false;
  int request = 0;

  @override
  void initState() {
    super.initState();
    unawaited(find());
  }

  @override
  void dispose() {
    debounce?.cancel();
    searchFocus.dispose();
    search.dispose();
    super.dispose();
  }

  Future<void> find([String? next]) async {
    debounce?.cancel();
    final text = next == null ? search.text.trim() : query;
    final token = ++request;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final page = await ref.read(collectionApiProvider).choices(text, next);
      if (!mounted || request != token) return;
      setState(() {
        if (next == null) {
          results.clear();
          query = text;
          filter = null;
        }
        for (final item in rows(page)) {
          final key = recordKey(item['makeUri'] as String);
          results.add(key);
          pool[key] = {...item, 'title': item['displayName']};
        }
        cursor = page['cursor'] as String?;
      });
    } on Object {
      if (mounted && request == token) {
        setState(() => error = 'Could not load projects. Try searching again.');
      }
    } finally {
      if (mounted && request == token) setState(() => loading = false);
    }
  }

  void toggle(String make) => setState(() {
    final index = entries.indexWhere((e) => e['make'] == make);
    if (index >= 0) {
      if (expanded == make) expanded = null;
      entries.removeAt(index);
      if (widget.projects.cover?['make'] == make) {
        widget.projects.cover = null;
      }
    } else if (entries.length < 200) {
      entries.add({'make': make});
    }
  });

  String craftName(String value) {
    final label = ProjectOptionCatalogs.projectValueLabel(value);
    if (label != value) return label;
    final token = value.split('#').last;
    if (token.isEmpty) return 'Other';
    return token[0].toUpperCase() + token.substring(1);
  }

  void move(String make, String target) => setState(() {
    final from = entries.indexWhere((e) => e['make'] == make);
    final to = entries.indexWhere((e) => e['make'] == target);
    entries.insert(to, entries.removeAt(from));
  });

  Widget projectRow(
    String make,
    Json? entry, {
    int? dragIndex,
  }) {
    final tile = pool[make];
    final image = widget.projects.media(entry ?? {'make': make});
    final title = tile?['title'] as String? ?? 'Unavailable project';
    final checked = entry != null;
    final enabled = checked || entries.length < 200;
    final photos = rows(
      tile,
      'choices',
    ).where((m) => m['video'] != true).toList();
    final canChoose =
        checked && (photos.length > 1 || (_manualCovers && photos.isNotEmpty));
    final open = canChoose && expanded == make;
    final theme = Theme.of(context);
    return Column(
      key: ValueKey(make),
      children: [
        Row(
          children: [
            Checkbox(
              semanticLabel: title,
              value: checked,
              onChanged: enabled ? (_) => toggle(make) : null,
            ),
            Expanded(
              child: InkWell(
                onTap: !enabled
                    ? null
                    : !checked
                    ? () => toggle(make)
                    : canChoose
                    ? () => setState(() => expanded = open ? null : make)
                    : null,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Row(
                    children: [
                      if (image != null) ...[
                        SizedBox.square(
                          dimension: 48,
                          child: CollectionImage(image, cover: const {}),
                        ),
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: theme.textTheme.titleSmall),
                            if (canChoose)
                              Text(
                                'Choose photo',
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: theme.colorScheme.primary,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (canChoose)
                        Icon(
                          open ? Icons.expand_less : Icons.expand_more,
                          size: 20,
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (dragIndex != null)
              ReorderableDragStartListener(
                index: dragIndex,
                child: const SizedBox.square(
                  dimension: 48,
                  child: Icon(Icons.drag_handle),
                ),
              ),
          ],
        ),
        if (open) photoOptions(make, entry, photos),
        const CraftskyDivider(),
      ],
    );
  }

  Widget photoOptions(String make, Json item, List<Json> photos) {
    final colors = Theme.of(context).colorScheme;
    final current = widget.projects.media(item);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GridView.builder(
        shrinkWrap: true,
        primary: false,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 120,
          crossAxisSpacing: 8,
          mainAxisSpacing: 8,
        ),
        itemCount: photos.length,
        itemBuilder: (context, index) {
          final choice = photos[index];
          final active = identical(current, choice);
          final photo = {
            'source': recordKey(choice['source'] as String),
            'image': (choice['image'] as Json)['cid'],
          };
          return Semantics(
            button: true,
            selected: active,
            label: 'Photo ${index + 1} of ${photos.length}',
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => setState(() => item['photo'] = photo),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  CollectionImage(choice, cover: const {}),
                  if (active) ...[
                    DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: colors.primary, width: 3),
                      ),
                    ),
                    PositionedDirectional(
                      top: 6,
                      end: 6,
                      child: CircleAvatar(
                        radius: 12,
                        backgroundColor: colors.primary,
                        child: Icon(
                          CraftskyIconsBold.check,
                          color: colors.onPrimary,
                          size: 16,
                        ),
                      ),
                    ),
                  ],
                  if (_manualCovers)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: TextButton(
                        onPressed: () => setState(
                          () => widget.projects.cover = {
                            'make': make,
                            'photo': photo,
                            'x': 5000,
                            'y': 5000,
                          },
                        ),
                        child: const Text('Use for cover'),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(browsingContextProvider).viewerDid != widget.did) {
      return const Scaffold(
        body: Center(child: Text('Account changed. Reopen the collection.')),
      );
    }
    final theme = Theme.of(context);
    final spacing = theme.extension<SpacingTheme>()!;
    final selected = {for (final item in entries) item['make'] as String: item};
    final crafts = results
        .map((id) => pool[id]?['craftType'])
        .whereType<String>()
        .toSet();
    bool matchesCraft(String id) =>
        filter == null || pool[id]?['craftType'] == filter;
    final pinned = selected.keys
        .where(
          (id) =>
              matchesCraft(id) &&
              (query.isEmpty ||
                  results.contains(id) ||
                  (pool[id]?['title'] as String? ?? '').toLowerCase().contains(
                    query.toLowerCase(),
                  )),
        )
        .toList();
    final available = results.where(
      (id) => !selected.containsKey(id) && matchesCraft(id),
    );
    return ProjectComposerDetailPage(
      title: 'Projects',
      errorText: error,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListenableBuilder(
            listenable: searchFocus,
            builder: (context, _) => SearchInputRow(
              label: 'Find your projects',
              hint: 'Find your projects',
              controller: search,
              focusNode: searchFocus,
              draftQuery: search.text,
              onClear: () {
                search.clear();
                searchFocus.requestFocus();
                unawaited(find());
              },
              onCancel: () {
                searchFocus.unfocus();
                search.clear();
                unawaited(find());
              },
              onChanged: (_) {
                debounce?.cancel();
                request++;
                setState(() => loading = true);
                debounce = Timer(const Duration(milliseconds: 300), find);
              },
              onSubmitted: (_) => find(),
            ),
          ),
          SizedBox(height: spacing.sp2),
          if (crafts.length > 1)
            Wrap(
              spacing: spacing.sp2,
              children: [
                for (final craft in crafts)
                  FilterChip(
                    label: Text(craftName(craft)),
                    selected: filter == craft,
                    onSelected: (yes) =>
                        setState(() => filter = yes ? craft : null),
                  ),
              ],
            ),
          SizedBox(height: spacing.sp2),
          Text(
            '${entries.length} of 200 selected',
            style: theme.textTheme.labelLarge,
          ),
          if (!_manualCovers && entries.isNotEmpty)
            Text(
              'The first project sets the collection cover.',
              style: theme.textTheme.bodySmall,
            ),
        ],
      ),
      scrollBuilder: (padding, header) => ReorderableListView.builder(
        padding: padding,
        header: header,
        buildDefaultDragHandles: false,
        itemCount: pinned.length,
        onReorderItem: (from, to) {
          if (from != to) move(pinned[from], pinned[to]);
        },
        itemBuilder: (_, i) => CallbackShortcuts(
          key: ValueKey(pinned[i]),
          bindings: {
            if (i > 0)
              const SingleActivator(
                LogicalKeyboardKey.arrowUp,
                alt: true,
              ): () =>
                  move(pinned[i], pinned[i - 1]),
            if (i + 1 < pinned.length)
              const SingleActivator(
                LogicalKeyboardKey.arrowDown,
                alt: true,
              ): () =>
                  move(pinned[i], pinned[i + 1]),
          },
          child: projectRow(
            pinned[i],
            selected[pinned[i]],
            dragIndex: pinned.length > 1 ? i : null,
          ),
        ),
        footer: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final make in available) projectRow(make, null),
            if (loading)
              const LinearProgressIndicator()
            else if (cursor != null)
              TextButton(
                onPressed: () => find(cursor),
                child: const Text('More projects'),
              )
            else if (pinned.isEmpty && available.isEmpty && error == null)
              const Text('No matching projects found.'),
          ],
        ),
      ),
    );
  }
}
