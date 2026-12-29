import 'package:craftsky_app/collections/collection_api.dart';
import 'package:craftsky_app/collections/cover.dart';
import 'package:craftsky_app/collections/editor.dart';
import 'package:craftsky_app/collections/report.dart';
import 'package:craftsky_app/collections/share_card.dart';
import 'package:craftsky_app/profile/widgets/profile_bio.dart';
import 'package:craftsky_app/router/router.dart';
import 'package:craftsky_app/shared/atproto/identifiers.dart';
import 'package:craftsky_app/shared/sharing/copy_link_menu_item.dart';
import 'package:craftsky_app/shared/sharing/record_links.dart';
import 'package:craftsky_app/theme/craftsky_context_menu.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:flutter/semantics.dart' show OrdinalSortKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class CollectionImage extends StatelessWidget {
  const new(this.media, {this.cover, this.onTap, super.key});
  final Json media;
  final Json? cover;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final image = media['image'] as Json;
    final dimensions = image['aspectRatio'] as Json?;
    final ratio =
        ((dimensions?['width'] as num?) ?? 1) /
        ((dimensions?['height'] as num?) ?? 1);
    double focal(double size, String axis) => size <= 1
        ? 0
        : 2 *
                  coverOffset(size, 1, (cover?[axis] as int?) ?? 5000) /
                  (size - 1) -
              1;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: AspectRatio(
        aspectRatio: cover == null ? ratio : 1,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Image.network(
              image['thumb'] as String,
              fit: BoxFit.cover,
              alignment: Alignment(focal(ratio, 'x'), focal(1 / ratio, 'y')),
              semanticLabel: image['alt'] as String?,
              errorBuilder: (_, _, _) =>
                  const Icon(Icons.broken_image_outlined),
            ),
            if (media['video'] == true)
              const Align(
                alignment: Alignment.bottomLeft,
                child: Icon(
                  Icons.play_circle_fill,
                  color: Colors.white,
                  semanticLabel: 'Video',
                ),
              ),
            if (onTap != null)
              Material(
                type: MaterialType.transparency,
                child: InkWell(onTap: onTap),
              ),
          ],
        ),
      ),
    );
  }
}

class CollectionGrid extends StatelessWidget {
  const new({required this.tiles, this.did, super.key});
  final List<Json> tiles;
  final String? did;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final count = constraints.maxWidth >= 900
          ? 4
          : constraints.maxWidth >= 600
          ? 3
          : 2;
      final heights = List<double>.filled(count, 0);
      final columns = List.generate(count, (_) => <Widget>[]);
      for (final (i, tile) in tiles.indexed) {
        final media = tile['media'] as Json?;
        if (media == null) continue;
        final index = heights.indexOf(heights.reduce((a, b) => a < b ? a : b));
        final ratio = (media['image'] as Json)['aspectRatio'] as Json?;
        heights[index] +=
            ((ratio?['height'] as num?) ?? 1) /
                ((ratio?['width'] as num?) ?? 1) +
            12 * count / constraints.maxWidth;
        columns[index].add(
          Padding(
            padding: const EdgeInsets.all(5),
            child: Semantics(
              sortKey: OrdinalSortKey(i.toDouble()),
              label: tile['title'] as String?,
              child: CollectionImage(
                media,
                onTap: did == null
                    ? null
                    : () => PostThreadRoute(
                        did: did!,
                        rkey: recordKey(tile['postUri'] as String),
                      ).push<void>(context),
              ),
            ),
          ),
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final list in columns) Expanded(child: Column(children: list)),
        ],
      );
    },
  );
}

class CollectionGallery extends ConsumerWidget {
  const new({required this.did, required this.rkey, super.key});
  final String did;
  final String rkey;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = collectionProvider((did: did, rkey: rkey));
    final gallery = ref.watch(provider);
    final url = RecordLinks.collection(did, rkey);
    void viewMaker() =>
        UserProfileRoute(did: Did.parse(did)).push<void>(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Collection'),
        actions: [
          if (gallery.asData?.value case final data?)
            CraftskyContextMenuButton(
              tooltip: 'More collection actions',
              groups: [
                CraftskyContextMenuGroup(
                  items: [
                    CraftskyContextMenuItem(
                      text: 'View maker profile',
                      icon: CraftskyIcons.profile,
                      onPressed: viewMaker,
                    ),
                    if (data['record'] != null)
                      CraftskyContextMenuItem(
                        text: 'Edit collection',
                        icon: CraftskyIcons.edit,
                        onPressed: () =>
                            editCollection(context, did, old: data),
                      ),
                  ],
                ),
                if ((data['count'] as int? ?? 0) > 0)
                  CraftskyContextMenuGroup(
                    items: linkSharingMenuItems(
                      context,
                      url,
                      canSendViaChat: false,
                    ),
                  ),
                if (data['record'] == null)
                  CraftskyContextMenuGroup(
                    items: [
                      CraftskyContextMenuItem(
                        text: 'Report collection',
                        icon: CraftskyIcons.report,
                        onPressed: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) =>
                                CollectionReport(id: (did: did, rkey: rkey)),
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
        ],
      ),
      body: gallery.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(
          child: TextButton(
            onPressed: () => ref.invalidate(provider),
            child: const Text('Collection unavailable. Try again'),
          ),
        ),
        data: (data) => RefreshIndicator(
          onRefresh: () => ref.refresh(provider.future),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(12),
            children: [
              Text(
                data['name'] as String,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              if (data['handle'] case final String handle
                  when handle.isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(onPressed: viewMaker, child: Text(handle)),
                ),
              if (data['description'] case final String description
                  when description.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ProfileBio(description: description),
                ),
              if (data['record'] != null && data['count'] != 0)
                TextButton(
                  onPressed: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CollectionCard(view: data),
                    ),
                  ),
                  child: const Text('Create a share image'),
                ),
              if (data['count'] == 0)
                const Text(
                  'Only you can see this empty collection. '
                  'Add a project to show it on your profile.',
                ),
              CollectionGrid(tiles: rows(data), did: did),
            ],
          ),
        ),
      ),
    );
  }
}
