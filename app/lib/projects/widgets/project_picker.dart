import 'dart:async';

import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/projects/data/project_relationships_api.dart';
import 'package:craftsky_app/projects/models/project_relationships.dart';
import 'package:craftsky_app/projects/widgets/project_composer_sheet.dart';
import 'package:craftsky_app/projects/widgets/project_suggestion_tile.dart';
import 'package:craftsky_app/shared/messaging/context_messenger_extension.dart';
import 'package:craftsky_app/theme/craftsky_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

Future<Post?> showProjectUpdatePicker(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final owner = container.read(sessionRegistryProvider).value?.activeLease;
  if (owner == null) return null;
  final target = await showCraftskyModal<ProjectTarget>(
    context,
    builder: (_) => _ProjectPicker(owner: owner),
  );
  if (!context.mounted || target == null) return null;
  return await showProjectUpdateFromPost(context, target.post, owner: owner);
}

Future<Post?> showProjectUpdateFromPost(
  BuildContext context,
  ProjectPostAddress post, {
  required ActiveAccountLease owner,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  bool isCurrent() =>
      container.read(sessionRegistryProvider).value?.activeLease == owner;
  if (!context.mounted ||
      !isCurrent() ||
      owner.session.account.did != post.did) {
    return null;
  }
  final l10n = AppLocalizations.of(context);
  final seed = await showCraftskyModal<ProjectUpdateSeed>(
    context,
    builder: (_) => _ProjectUpdateLoader(
      api: container.read(projectRelationshipsApiProvider),
      post: post,
      owner: owner,
    ),
  );
  if (!context.mounted || !isCurrent() || seed == null) return null;
  if (seed.source.post.did != owner.session.account.did) {
    context.showError(l10n.projectUpdateUnavailable);
    return null;
  }
  return await showProjectComposerSheet(
    context,
    updateSeed: seed,
    updateOwner: owner,
  );
}

class _ProjectPicker extends ConsumerStatefulWidget {
  const new({required this.owner});

  final ActiveAccountLease owner;

  @override
  ConsumerState<_ProjectPicker> createState() => _ProjectPickerState();
}

class _ProjectPickerState extends ConsumerState<_ProjectPicker> {
  Timer? _debounce;
  int _generation = 0;
  String _query = '';
  String? _cursor;
  List<ProjectTarget> _items = const [];
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  bool get _isCurrent =>
      mounted &&
      ref.read(sessionRegistryProvider).value?.activeLease == widget.owner;

  void _search(String query) {
    _debounce?.cancel();
    setState(() {
      _query = query.trim();
      _generation++;
      _cursor = null;
      _items = const [];
      _loading = true;
      _failed = false;
    });
    _debounce = Timer(const Duration(milliseconds: 250), _load);
  }

  Future<void> _load({bool append = false}) async {
    final generation = ++_generation;
    if (!_isCurrent) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final page = await ref
          .read(projectRelationshipsApiProvider)
          .suggestions(
            _query,
            cursor: append ? _cursor : null,
          );
      if (!_isCurrent || generation != _generation) return;
      final seen = <String>{
        if (append) ..._items.map((item) => item.makeUri.value),
      };
      setState(() {
        _items = [
          if (append) ..._items,
          ...page.items.where((item) => seen.add(item.makeUri.value)),
        ];
        _cursor = page.cursor;
        _loading = false;
      });
    } on Object {
      if (!_isCurrent || generation != _generation) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final active = ref.watch(sessionRegistryProvider).value?.activeLease;
    return CraftskyDialog(
      title: l10n.projectUpdateLabel,
      body: SizedBox(
        height: 320,
        width: 420,
        child: active != widget.owner
            ? Text(l10n.projectUpdateUnavailable)
            : Column(
                children: [
                  TextField(
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: l10n.projectSearchHint,
                    ),
                    onChanged: _search,
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final item in _items)
                          ProjectSuggestionTile(
                            project: item,
                            onTap: () {
                              if (_isCurrent) Navigator.of(context).pop(item);
                            },
                          ),
                        if (_loading) const LinearProgressIndicator(),
                        if (_failed)
                          ListTile(
                            title: Text(l10n.projectSearchFailed),
                            trailing: TextButton(
                              onPressed: () => _load(append: _items.isNotEmpty),
                              child: Text(l10n.retryButton),
                            ),
                          )
                        else if (!_loading && _items.isEmpty)
                          ListTile(title: Text(l10n.projectSearchEmpty))
                        else if (!_loading && _cursor != null)
                          TextButton(
                            onPressed: () => _load(append: true),
                            child: Text(l10n.projectLoadMore),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.dialogCancelDefault),
        ),
      ],
    );
  }
}

class _ProjectUpdateLoader extends ConsumerStatefulWidget {
  const new({required this.api, required this.post, required this.owner});

  final ProjectRelationshipsApi api;
  final ProjectPostAddress post;
  final ActiveAccountLease owner;

  @override
  ConsumerState<_ProjectUpdateLoader> createState() =>
      _ProjectUpdateLoaderState();
}

class _ProjectUpdateLoaderState extends ConsumerState<_ProjectUpdateLoader> {
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final result = await widget.api.updateSource(widget.post);
      if (!mounted ||
          ref.read(sessionRegistryProvider).value?.activeLease !=
              widget.owner) {
        return;
      }
      Navigator.of(context).pop(result);
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final current =
        ref.watch(sessionRegistryProvider).value?.activeLease == widget.owner;
    return CraftskyDialog(
      title: l10n.projectUpdateLabel,
      body: _failed || !current
          ? Text(l10n.projectUpdateUnavailable)
          : const LinearProgressIndicator(),
      actions: [
        if (_failed && current)
          TextButton(onPressed: _load, child: Text(l10n.retryButton)),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.dialogCancelDefault),
        ),
      ],
    );
  }
}
