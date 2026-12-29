import 'package:craftsky_app/collections/collection_api.dart';
import 'package:craftsky_app/collections/editor.dart';
import 'package:craftsky_app/collections/gallery.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/shared/api/pds_mutation_contract.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class CollectionStrip extends ConsumerStatefulWidget {
  const new({required this.did, required this.owner, super.key});
  final String did;
  final bool owner;
  @override
  ConsumerState<CollectionStrip> createState() => _CollectionStripState();
}

class _CollectionStripState extends ConsumerState<CollectionStrip> {
  bool arranging = false;
  bool busy = false;
  Future<void> move(List<Json> list, int from, int to) async {
    setState(() => busy = true);
    final api = ref.read(collectionApiProvider);
    final sorted = [...list]
      ..removeAt(from)
      ..insert(to, list[from]);
    try {
      for (final (i, row) in sorted.indexed) {
        final old = await api.get((
          did: widget.did,
          rkey: row['rkey'] as String,
        ));
        if (old['cid'] != row['cid']) throw StateError('Changed');
        final data = old['record'] as Json;
        if (data['position'] != i) {
          await api.write(
            operation: newPdsMutationOperationKey(),
            old: old,
            record: {...data, 'position': i},
          );
        }
      }
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Check the saved order and try again.')),
        );
      }
    } finally {
      if (mounted) {
        ref.invalidate(collectionListProvider(widget.did));
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = collectionListProvider(widget.did);
    return ref
        .watch(provider)
        .when(
          loading: () => const SizedBox.shrink(),
          error: (_, _) => widget.owner
              ? TextButton(
                  onPressed: () => ref.invalidate(provider),
                  child: const Text('Retry collections'),
                )
              : const SizedBox.shrink(),
          data: (list) {
            if (list.isEmpty && !widget.owner) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (widget.owner && list.length > 1)
                  TextButton(
                    onPressed: busy
                        ? null
                        : () => setState(() => arranging = !arranging),
                    child: Text(arranging ? 'Done' : 'Arrange collections'),
                  ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (widget.owner)
                        _CollectionTile(
                          onTap: () => editCollection(context, widget.did),
                          cover: const Icon(Icons.add_circle_outline, size: 36),
                          title: 'New collection',
                          isNew: true,
                        ),
                      for (final (i, row) in list.indexed)
                        SizedBox(
                          width: 108,
                          child: Column(
                            children: [
                              _CollectionTile(
                                onTap: () => CollectionRoute(
                                  did: widget.did,
                                  rkey: row['rkey'] as String,
                                ).push<void>(context),
                                cover: row['cover'] == null
                                    ? const Center(child: Text('Empty'))
                                    : CollectionImage(
                                        row['cover'] as Json,
                                        cover: row,
                                      ),
                                title: row['name'] as String,
                              ),
                              if (arranging)
                                Row(
                                  children: [
                                    IconButton(
                                      tooltip: 'Move earlier',
                                      onPressed: busy || i == 0
                                          ? null
                                          : () => move(list, i, i - 1),
                                      icon: const Icon(Icons.arrow_back),
                                    ),
                                    IconButton(
                                      tooltip: 'Move later',
                                      onPressed: busy || i == list.length - 1
                                          ? null
                                          : () => move(list, i, i + 1),
                                      icon: const Icon(Icons.arrow_forward),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
  }
}

class _CollectionTile extends StatelessWidget {
  const _CollectionTile({
    required this.onTap,
    required this.cover,
    required this.title,
    this.isNew = false,
  });

  final VoidCallback onTap;
  final Widget cover;
  final String title;
  final bool isNew;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    return Semantics(
      button: true,
      container: true,
      child: SizedBox(
        width: 108,
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                children: [
                  SizedBox.square(
                    dimension: 84,
                    child: isNew
                        ? IconTheme.merge(
                            data: IconThemeData(color: primary),
                            child: cover,
                          )
                        : cover,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    title,
                    style: isNew
                        ? theme.textTheme.labelLarge?.copyWith(color: primary)
                        : theme.textTheme.bodyMedium?.copyWith(height: 1.2),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Positioned.fill(
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: onTap,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
