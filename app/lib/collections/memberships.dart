import 'package:craftsky_app/collections/collection_api.dart';
import 'package:craftsky_app/collections/editor.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/shared/api/pds_mutation_contract.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show FutureProviderFamily;
import 'package:material_ui/material_ui.dart';

final FutureProviderFamily<Json, GalleryId> _memberships = FutureProvider
    .autoDispose
    .family<Json, GalleryId>(
      (ref, id) => ref.watch(collectionApiProvider).memberships(id),
    );

class ProjectCollections extends ConsumerWidget {
  const new({required this.did, required this.rkey, super.key});
  final String did;
  final String rkey;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = _memberships((did: did, rkey: rkey));
    final result = ref.watch(provider).asData?.value;
    final list = rows(result);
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
            const SnackBar(
              content: Text('Refresh the project to check the latest status.'),
            ),
          );
        }
      }
    }

    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final job in rows(result, 'pending'))
          Builder(
            builder: (_) {
              final key = job['rkey'] as String;
              final name =
                  list.where((row) => row['rkey'] == key).firstOrNull?['name']
                      as String? ??
                  'Collection';
              final status = switch (job['state']) {
                'pending' => 'Adding project…',
                'full' => 'Collection is full',
                'missing' => 'Collection unavailable',
                _ => 'Addition not confirmed',
              };
              return Column(
                children: [
                  Text('Your project is published. $name · $status'),
                  if (job['state'] == 'pending')
                    TextButton(
                      onPressed: () => ref.invalidate(provider),
                      child: const Text('Refresh'),
                    )
                  else
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: () => resolve(key, 'retry'),
                          child: const Text('Retry addition'),
                        ),
                        TextButton(
                          onPressed: () => resolve(key, 'dismiss'),
                          child: const Text('Dismiss'),
                        ),
                      ],
                    ),
                ],
              );
            },
          ),
        if (list.any((row) => row['contains'] == true)) const Text('Part of'),
        for (final row in list.where((row) => row['contains'] == true))
          TextButton(
            onPressed: () => CollectionRoute(
              did: did,
              rkey: row['rkey'] as String,
            ).push<void>(context),
            child: Text(row['name'] as String),
          ),
        if (seed != null)
          TextButton(
            child: const Text('Add to collections'),
            onPressed: () async {
              final api = ref.read(collectionApiProvider);
              final selected = {
                for (final row in list)
                  if (row['contains'] == true) row['rkey'] as String,
              };
              final make = recordKey(seed['makeUri'] as String);
              final action = await showDialog<String>(
                context: context,
                builder: (context) => StatefulBuilder(
                  builder: (context, update) => AlertDialog(
                    title: const Text('Add to collections'),
                    content: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final row in list)
                            CheckboxListTile(
                              title: Text(row['name'] as String),
                              value: selected.contains(row['rkey']),
                              onChanged: (yes) => update(() {
                                if (yes == true) {
                                  selected.add(row['rkey'] as String);
                                } else {
                                  selected.remove(row['rkey']);
                                }
                              }),
                            ),
                        ],
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, 'create'),
                        child: const Text('New collection'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(context, 'save'),
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                ),
              );
              if (!context.mounted ||
                  action == null ||
                  !identical(api, ref.read(collectionApiProvider))) {
                return;
              }
              try {
                if (action == 'create') {
                  await editCollection(context, did, seed: seed);
                  return;
                }
                for (final row in list) {
                  final add = selected.contains(row['rkey']);
                  if (add == (row['contains'] == true)) continue;
                  final id = (did: did, rkey: row['rkey'] as String);
                  final old = await api.get(id);
                  if (old['cid'] != row['cid']) throw StateError('Changed');
                  final data = old['record'] as Json;
                  data['items'] = [
                    ...rows(data).where((e) => e['make'] != make),
                    if (add) {'make': make},
                  ];
                  if (!add && (data['cover'] as Json?)?['make'] == make) {
                    data.remove('cover');
                  }
                  await api.write(
                    operation: newPdsMutationOperationKey(),
                    old: old,
                    record: data,
                  );
                  if (context.mounted) ref.invalidate(collectionProvider(id));
                }
              } on Object {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Check which collections were saved.',
                      ),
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
            },
          ),
      ],
    );
  }
}
