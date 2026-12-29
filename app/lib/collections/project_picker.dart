part of 'editor.dart';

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
        setState(
          () => error = AppLocalizations.of(context).collectionSearchError,
        );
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
    if (token.isEmpty) return AppLocalizations.of(context).collectionOther;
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
    final title =
        tile?['title'] as String? ??
        AppLocalizations.of(context).collectionUnavailableProject;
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
                                AppLocalizations.of(context)
                                    .collectionChoosePhoto,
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
        if (open)
          _PhotoPicker(
            make: make,
            item: entry,
            photos: photos,
            projects: widget.projects,
            onPhoto: (photo) => setState(() => entry['photo'] = photo),
            onCover: (value) => setState(() => widget.projects.cover = value),
          ),
        const CraftskyDivider(),
      ],
    );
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
      title: AppLocalizations.of(context).collectionProjects,
      errorText: error,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListenableBuilder(
            listenable: searchFocus,
            builder: (context, _) => SearchInputRow(
              label: AppLocalizations.of(context).collectionFindYourProjects,
              hint: AppLocalizations.of(context).collectionFindYourProjects,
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
            AppLocalizations.of(context)
                .collectionSelectedCount(entries.length),
            style: theme.textTheme.labelLarge,
          ),
          if (!_manualCovers && entries.isNotEmpty)
            Text(
              AppLocalizations.of(context).collectionCoverHelp,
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
                child: Text(
                  AppLocalizations.of(context).collectionMoreProjects,
                ),
              )
            else if (pinned.isEmpty && available.isEmpty && error == null)
              Text(
                AppLocalizations.of(context).collectionNoMatchingProjectsFound,
              ),
          ],
        ),
      ),
    );
  }
}
