import 'package:craftsky_app/collections/collection_api.dart';
import 'package:craftsky_app/collections/cover.dart';
import 'package:craftsky_app/collections/editor.dart';
import 'package:craftsky_app/collections/report.dart';
import 'package:craftsky_app/collections/share_card.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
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
    final asset = CollectionMedia(media);
    final ratio = asset.ratio;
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
              asset.thumbnail,
              fit: BoxFit.cover,
              alignment: Alignment(focal(ratio, 'x'), focal(1 / ratio, 'y')),
              semanticLabel: asset.alt,
              errorBuilder: (_, _, _) =>
                  const Icon(Icons.broken_image_outlined),
            ),
            if (asset.video)
              Align(
                alignment: Alignment.bottomLeft,
                child: Icon(
                  Icons.play_circle_fill,
                  color: Colors.white,
                  semanticLabel: AppLocalizations.of(context).collectionVideo,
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
      for (final (i, tile) in tiles.map(CollectionTile.new).indexed) {
        final media = tile.media;
        if (media == null) continue;
        final index = heights.indexOf(heights.reduce((a, b) => a < b ? a : b));
        heights[index] += 1 / media.ratio + 12 * count / constraints.maxWidth;
        columns[index].add(
          Padding(
            padding: const EdgeInsets.all(5),
            child: Semantics(
              sortKey: OrdinalSortKey(i.toDouble()),
              label: tile.title,
              child: CollectionImage(
                media.json,
                onTap: did == null
                    ? null
                    : () => PostThreadRoute(
                        did: did!,
                        rkey: recordKey(tile.postUri),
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
    final view = gallery.asData?.value;
    final url = RecordLinks.collection(did, rkey);
    void viewMaker() =>
        UserProfileRoute(did: Did.parse(did)).push<void>(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context).collectionTitle),
        actions: [
          if (view != null)
            CraftskyContextMenuButton(
              tooltip: AppLocalizations.of(context)
                  .collectionMoreCollectionActions,
              groups: [
                CraftskyContextMenuGroup(
                  items: [
                    CraftskyContextMenuItem(
                      text: AppLocalizations.of(context)
                          .collectionViewMakerProfile,
                      icon: CraftskyIcons.profile,
                      onPressed: viewMaker,
                    ),
                    if (ProjectCollection(view).editable)
                      CraftskyContextMenuItem(
                        text: AppLocalizations.of(context)
                            .collectionEditCollection,
                        icon: CraftskyIcons.edit,
                        onPressed: () async {
                          final api = ref.read(collectionApiProvider);
                          try {
                            final latest = await api.editView((
                              did: did,
                              rkey: rkey,
                            ));
                            if (!context.mounted ||
                                !identical(
                                  api,
                                  ref.read(collectionApiProvider),
                                )) {
                              return;
                            }
                            if (latest['record'] == null) {
                              ref.invalidate(provider);
                              return;
                            }
                            await editCollection(context, did, old: latest);
                          } on Object {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    AppLocalizations.of(context)
                                        .collectionEditorLoadError,
                                  ),
                                ),
                              );
                            }
                          }
                        },
                      ),
                  ],
                ),
                if (ProjectCollection(view).count > 0)
                  CraftskyContextMenuGroup(
                    items: linkSharingMenuItems(
                      context,
                      url,
                      canSendViaChat: false,
                    ),
                  ),
                if (!ProjectCollection(view).editable)
                  CraftskyContextMenuGroup(
                    items: [
                      CraftskyContextMenuItem(
                        text: AppLocalizations.of(context)
                            .collectionReportCollection,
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
            child: Text(
              AppLocalizations.of(context).collectionGalleryLoadError,
            ),
          ),
        ),
        data: (data) => RefreshIndicator(
          onRefresh: () => ref.refresh(provider.future),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(12),
            children: [
              Text(
                ProjectCollection(data).summary.name,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              if (ProjectCollection(data).handle case final String handle
                  when handle.isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(onPressed: viewMaker, child: Text(handle)),
                ),
              if (ProjectCollection(data).description
                  case final String description when description.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ProfileBio(description: description),
                ),
              if (ProjectCollection(data).editable &&
                  ProjectCollection(data).count > 0)
                TextButton(
                  onPressed: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CollectionCard(view: data),
                    ),
                  ),
                  child: Text(
                    AppLocalizations.of(context).collectionCreateAShareImage,
                  ),
                ),
              if (ProjectCollection(data).count == 0)
                Text(
                  AppLocalizations.of(context).collectionEmptyGallery,
                ),
              CollectionGrid(tiles: rows(data), did: did),
            ],
          ),
        ),
      ),
    );
  }
}
