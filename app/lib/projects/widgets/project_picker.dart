import 'dart:async';

import 'package:craftsky_app/auth/models/account_session_lease.dart';
import 'package:craftsky_app/auth/providers/session_registry_provider.dart';
import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/projects/data/project_relationships_api.dart';
import 'package:craftsky_app/projects/models/project_relationships.dart';
import 'package:craftsky_app/projects/widgets/project_composer_sheet.dart';
import 'package:craftsky_app/router/responsive_modal_navigation.dart';
import 'package:craftsky_app/shared/messaging/context_messenger_extension.dart';
import 'package:craftsky_app/shared/widgets/post_summary.dart';
import 'package:craftsky_app/theme/brand_text_field.dart';
import 'package:craftsky_app/theme/craftsky_dialog.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/stitch_progress_indicator.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

Future<Post?> showProjectUpdatePicker(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final owner = container.read(sessionRegistryProvider).value?.activeLease;
  if (owner == null) return null;
  final seed = await responsiveModalNavigator(context).push<ProjectUpdateSeed>(
    FullscreenModalRoute<ProjectUpdateSeed>(
      builder: (_) => _ProjectPicker(owner: owner),
    ),
  );
  if (!context.mounted ||
      seed == null ||
      container.read(sessionRegistryProvider).value?.activeLease != owner) {
    return null;
  }
  return await showProjectComposerSheet(
    context,
    updateSeed: seed,
    updateOwner: owner,
  );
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
  ProjectTarget? _selecting;
  ProjectTarget? _failedSelection;
  CancelToken? _selectionCancellation;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _selectionCancellation?.cancel();
    super.dispose();
  }

  bool get _isCurrent =>
      mounted &&
      ref.read(sessionRegistryProvider).value?.activeLease == widget.owner;

  void _search(String query) {
    if (_selecting != null) return;
    _debounce?.cancel();
    setState(() {
      _query = query.trim();
      _generation++;
      _cursor = null;
      _items = const [];
      _loading = true;
      _failed = false;
      _failedSelection = null;
    });
    _debounce = Timer(const Duration(milliseconds: 250), _load);
  }

  Future<void> _select(ProjectTarget target) async {
    if (_selecting != null ||
        !_isCurrent ||
        target.post.did != widget.owner.session.account.did) {
      return;
    }
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    final cancellation = CancelToken();
    _selectionCancellation = cancellation;
    setState(() {
      _selecting = target;
      _failedSelection = null;
    });
    FocusScope.of(context).unfocus();
    ProjectUpdateSeed? seed;
    try {
      seed = await ref
          .read(projectRelationshipsApiProvider)
          .updateSource(target.post, cancelToken: cancellation);
    } on Object {
      seed = null;
    } finally {
      _selectionCancellation = null;
    }
    if (!_isCurrent || !route.isActive) return;
    if (route.isCurrent &&
        seed?.source.post.did == widget.owner.session.account.did) {
      route.navigator?.pop(seed);
      return;
    }
    setState(() {
      _selecting = null;
      _failedSelection = target;
    });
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
            includePost: true,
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
    final theme = Theme.of(context);
    final spacing = theme.extension<SpacingTheme>()!;
    final swatches = theme.extension<BrandSwatchTheme>()!;
    final selecting = _selecting != null;
    final footer = switch ((_loading, _failed, _items.isEmpty, _cursor)) {
      (true, _, _, _) => const LinearProgressIndicator(),
      (_, true, _, _) => ListTile(
        title: Text(l10n.projectSearchFailed),
        trailing: TextButton(
          onPressed: selecting ? null : () => _load(append: _items.isNotEmpty),
          child: Text(l10n.retryButton),
        ),
      ),
      (_, _, true, _) => ListTile(title: Text(l10n.projectSearchEmpty)),
      (_, _, _, _?) => TextButton(
        onPressed: selecting ? null : () => _load(append: true),
        child: Text(l10n.projectLoadMore),
      ),
      _ => null,
    };
    return Scaffold(
      backgroundColor: swatches.paper,
      appBar: AppBar(
        title: Text(l10n.projectUpdateLabel, style: theme.textTheme.titleLarge),
      ),
      body: SafeArea(
        top: false,
        child: active != widget.owner
            ? ListTile(title: Text(l10n.projectUpdateUnavailable))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: spacing.sp4,
                      vertical: spacing.sp2,
                    ),
                    child: BrandTextField(
                      label: l10n.projectSearchHint,
                      showLabel: false,
                      hintText: l10n.projectSearchHint,
                      prefixIcon: const Icon(CraftskyIcons.search),
                      textInputAction: TextInputAction.search,
                      enabled: !selecting,
                      onChanged: _search,
                    ),
                  ),
                  if (_failedSelection case final target?)
                    ListTile(
                      title: Semantics(
                        liveRegion: true,
                        child: Text(l10n.projectUpdateUnavailable),
                      ),
                      trailing: TextButton(
                        onPressed: () => _select(target),
                        child: Text(l10n.retryButton),
                      ),
                    ),
                  Expanded(
                    child: ListView.separated(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: EdgeInsets.symmetric(horizontal: spacing.sp2),
                      itemCount: _items.length + (footer == null ? 0 : 1),
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (_, index) {
                        if (index == _items.length) return footer!;
                        final item = _items[index];
                        final summaryPost = item.summaryPost;
                        return Semantics(
                          button: true,
                          enabled: !selecting,
                          child: PostSummary(
                            data: summaryPost == null
                                ? PostSummaryData(
                                    state: PostSummaryState.visible,
                                    projectTitle: item.displayName,
                                  )
                                : PostSummaryData.savedPost(
                                    summaryPost,
                                  ).copyWith(
                                    author: null,
                                    projectTitle: item.displayName,
                                  ),
                            projectTitleTrailing:
                                _selecting?.makeUri == item.makeUri
                                ? const StitchProgressIndicator(size: 18)
                                : null,
                            onTap: selecting ? null : () => _select(item),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
      ),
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
