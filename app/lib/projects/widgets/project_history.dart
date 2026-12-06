import 'dart:async';

import 'package:craftsky_app/feed/models/post.dart';
import 'package:craftsky_app/feed/providers/post_provider.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/moderation/widgets/moderation_warning_banner.dart';
import 'package:craftsky_app/projects/data/project_relationships_api.dart';
import 'package:craftsky_app/projects/models/project_relationships.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/shared/api/api_exception.dart';
import 'package:craftsky_app/shared/browsing/browsing_context.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/theme/craftsky_dialog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class ProjectHistoryActions extends ConsumerWidget {
  const new({required this.post, super.key});

  final Post post;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audience = ref.watch(browsingContextProvider);
    final navigation =
        post.projectNavigation ??
        ref
            .watch(
              postProvider(post.author.did, post.rkey, audience: audience),
            )
            .value
            ?.projectNavigation;
    if (navigation == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final previous = navigation['previousPost'];
    final latest = navigation['latestPost'];
    return Wrap(
      children: [
        if (previous is Map)
          TextButton(
            onPressed: () =>
                unawaited(_open(context, projectPostAddressFromMap(previous))),
            child: Text(l10n.projectPreviousUpdate),
          ),
        if (latest is Map)
          TextButton(
            onPressed: () =>
                unawaited(_open(context, projectPostAddressFromMap(latest))),
            child: Text(l10n.projectLatestUpdate),
          ),
        if (navigation['hasHistory'] == true)
          TextButton(
            onPressed: () async {
              final audience = ref.read(browsingContextProvider);
              final selected = await showCraftskyModal<ProjectPostAddress>(
                context,
                builder: (_) => _ProjectHistory(
                  post: (uri: post.uri, did: post.author.did, rkey: post.rkey),
                  audience: audience,
                ),
              );
              if (context.mounted &&
                  selected != null &&
                  ref.read(browsingContextProvider) == audience) {
                await _open(context, selected);
              }
            },
            child: Text(l10n.projectHistoryLabel),
          ),
      ],
    );
  }

  Future<void> _open(BuildContext context, ProjectPostAddress post) =>
      PostThreadRoute(
        did: post.did.value,
        rkey: post.rkey.value,
      ).push<void>(context);
}

class _ProjectHistory extends ConsumerStatefulWidget {
  const new({required this.post, required this.audience});

  final ProjectPostAddress post;
  final BrowsingContext audience;

  @override
  ConsumerState<_ProjectHistory> createState() => _ProjectHistoryState();
}

class _ProjectHistoryState extends ConsumerState<_ProjectHistory> {
  List<ProjectHistoryItem> _items = const [];
  String? _cursor;
  bool _loading = true;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  bool get _current =>
      mounted && ref.read(browsingContextProvider) == widget.audience;

  Future<void> _load() async {
    if (!_current) return;
    setState(() {
      _loading = true;
      _error = false;
    });
    final api = ref.read(projectRelationshipsApiProvider);
    final cursor = _cursor;
    try {
      final page = await api.history(widget.post, cursor: cursor);
      if (!_current ||
          !identical(api, ref.read(projectRelationshipsApiProvider))) {
        return;
      }
      final seen = {
        widget.post.uri,
        ..._items.map((entry) => entry.post.uri),
      };
      setState(() {
        _items = [
          ..._items,
          ...page.items.where((entry) => seen.add(entry.post.uri)),
        ];
        _cursor = page.cursor;
        _loading = false;
      });
    } on Object catch (error) {
      if (!_current ||
          !identical(api, ref.read(projectRelationshipsApiProvider))) {
        return;
      }
      if (cursor != null &&
          error is ApiBadRequest &&
          error.code == 'invalid_cursor') {
        _items = const [];
        _cursor = null;
        await _load();
        return;
      }
      setState(() {
        _error = true;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final current = ref.watch(browsingContextProvider) == widget.audience;
    return CraftskyDialog(
      title: l10n.projectHistoryLabel,
      body: SizedBox(
        height: 360,
        width: 480,
        child: !current
            ? Text(l10n.projectHistoryUnavailable)
            : Material(
                type: MaterialType.transparency,
                child: ListView(
                  children: [
                    for (final item in _items)
                      ListTile(
                        title: switch (item.post.moderation?.warningKind) {
                          final kind? => ModerationWarningBanner(
                            warningKind: kind,
                          ),
                          null => Text(
                            item.post.text,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                        },
                        subtitle: Text(
                          item.isProjectUpdate
                              ? l10n.projectUpdateLabel
                              : l10n.projectLinkedPost,
                        ),
                        onTap: () {
                          if (!_current) return;
                          Navigator.of(context).pop((
                            uri: item.post.uri,
                            did: item.post.author.did,
                            rkey: item.post.rkey,
                          ));
                        },
                      ),
                    if (_loading) const LinearProgressIndicator(),
                    if (_error)
                      ListTile(
                        title: Text(l10n.projectHistoryUnavailable),
                        trailing: TextButton(
                          onPressed: _load,
                          child: Text(l10n.retryButton),
                        ),
                      )
                    else if (!_loading && _cursor != null)
                      TextButton(
                        onPressed: _load,
                        child: Text(l10n.projectLoadMorePosts),
                      )
                    else if (!_loading && _items.isEmpty)
                      Semantics(
                        liveRegion: true,
                        child: ListTile(title: Text(l10n.projectHistoryEmpty)),
                      ),
                  ],
                ),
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
