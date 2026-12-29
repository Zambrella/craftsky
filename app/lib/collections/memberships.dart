import 'package:craftsky_app/collections/collection_api.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/shared/api/pds_mutation_contract.dart';
import 'package:craftsky_app/theme/chunky_button.dart';
import 'package:craftsky_app/theme/craftsky_context_menu.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:material_ui/material_ui.dart';

final FutureProviderFamily<Json, GalleryId> _memberships = FutureProvider
    .autoDispose
    .family<Json, GalleryId>(
      (ref, id) => ref.watch(collectionApiProvider).memberships(id),
      retry: (_, _) => null,
    );

class ProjectCollections extends ConsumerWidget {
  const new({required this.did, required this.rkey, super.key});
  final String did;
  final String rkey;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = _memberships((did: did, rkey: rkey));
    final state = ref.watch(provider);
    final result = state.isReloading ? null : state.value;
    final list = rows(result).map(CollectionSummary.new).toList();
    final seed = result?['project'] as Json?;
    Future<void> resolve(String key, String action) async {
      try {
        await ref
            .read(collectionApiProvider)
            .resolve(
              (did: did, rkey: key),
              seed == null ? rkey : recordKey(seed['makeUri'] as String),
              action,
            );
        if (context.mounted) ref.invalidate(provider);
      } on Object {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                AppLocalizations.of(context).collectionPublicationRefreshError,
              ),
            ),
          );
        }
      }
    }

    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (state.isLoading) const LinearProgressIndicator(),
        if (state.hasError)
          TextButton(
            onPressed: () => ref.invalidate(provider),
            child: Text(
              AppLocalizations.of(context).collectionRetryLoadingCollections,
            ),
          ),
        for (final job in rows(
          result,
          'pending',
        ).map(CollectionPublicationTarget.new))
          Builder(
            builder: (_) {
              final key = job.key;
              final name =
                  list.where((row) => row.key == key).firstOrNull?.name ??
                  AppLocalizations.of(context).collectionTitle;
              final status = switch (job.state) {
                'pending' => AppLocalizations.of(
                  context,
                ).collectionAddingProject,
                'full' => AppLocalizations.of(context).collectionFull,
                'missing' => AppLocalizations.of(context).collectionUnavailable,
                _ => AppLocalizations.of(
                  context,
                ).collectionAdditionNotConfirmed,
              };
              return Column(
                children: [
                  Text(
                    AppLocalizations.of(context)
                        .collectionPublicationStatus(name, status),
                  ),
                  if (job.state == 'pending')
                    TextButton(
                      onPressed: () => ref.invalidate(provider),
                      child: Text(
                        AppLocalizations.of(context).collectionRefresh,
                      ),
                    )
                  else
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: () => resolve(key, 'retry'),
                          child: Text(
                            AppLocalizations.of(context)
                                .collectionRetryAddition,
                          ),
                        ),
                        TextButton(
                          onPressed: () => resolve(key, 'dismiss'),
                          child: Text(
                            AppLocalizations.of(context).collectionDismiss,
                          ),
                        ),
                      ],
                    ),
                ],
              );
            },
          ),
        if (list.any((row) => row.containsProject))
          Text(AppLocalizations.of(context).collectionPartOf),
        for (final row in list.where((row) => row.containsProject))
          TextButton.icon(
            onPressed: () => CollectionRoute(
              did: did,
              rkey: row.key,
            ).push<void>(context),
            icon: const Icon(CraftskyIcons.collections, size: 18),
            label: Text(row.name),
          ),
      ],
    );
  }

  static VoidCallback? menuAction(
    BuildContext context,
    WidgetRef ref,
    GalleryId project,
  ) {
    final state = ref.watch(_memberships(project));
    final result = state.asData?.value;
    final seed = result?['project'] as Json?;
    if (seed == null || rows(result).isEmpty) return null;
    return () => _editMemberships(
      context,
      ref,
      project,
      seed,
      rows(result).map(CollectionSummary.new).toList(),
    );
  }
}

Future<void> _editMemberships(
  BuildContext context,
  WidgetRef ref,
  GalleryId project,
  Json seed,
  List<CollectionSummary> list,
) async {
  final did = project.did;
  final provider = _memberships(project);
  final api = ref.read(collectionApiProvider);
  final selected = {
    for (final row in list)
      if (row.containsProject) row.key,
  };
  final make = recordKey(seed['makeUri'] as String);
  final confirmed = await showCraftskyBottomSheet<bool>(
    context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final l10n = AppLocalizations.of(context);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.collectionAddToCollections,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final row in list)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(row.name),
                          value: selected.contains(row.key),
                          onChanged: (yes) => update(() {
                            if (yes == true) {
                              selected.add(row.key);
                            } else {
                              selected.remove(row.key);
                            }
                          }),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                ChunkyButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(l10n.collectionSave),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(l10n.collectionCancel),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (!context.mounted ||
      confirmed != true ||
      !identical(api, ref.read(collectionApiProvider))) {
    return;
  }
  try {
    for (final row in list) {
      final add = selected.contains(row.key);
      if (add == row.containsProject) continue;
      final id = (did: did, rkey: row.key);
      final old = ProjectCollection(await api.get(id));
      if (!old.editable || old.summary.revision != row.revision) {
        throw const _MembershipConflict();
      }
      if (add && old.entries.length >= 200) {
        throw const _MembershipFull();
      }
      await api.write(
        operation: newPdsMutationOperationKey(),
        old: old.json,
        record: old.withMembership(make, include: add),
      );
      if (context.mounted) ref.invalidate(collectionProvider(id));
    }
  } on Object catch (cause) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(switch (cause) {
            _MembershipFull() => AppLocalizations.of(
              context,
            ).collectionMembershipFull,
            _MembershipConflict() => AppLocalizations.of(
              context,
            ).collectionMembershipConflict,
            PdsMutationAmbiguousException() ||
            PdsMutationUnresolvedException() => AppLocalizations.of(
              context,
            ).collectionMembershipUnknown,
            _ => AppLocalizations.of(context).collectionPartialSave,
          }),
        ),
      );
    }
  } finally {
    if (context.mounted) {
      ref
        ..invalidate(provider)
        ..invalidate(collectionListProvider(did));
    }
  }
}

class _MembershipConflict implements Exception {
  const new();
}

class _MembershipFull implements Exception {
  const new();
}
