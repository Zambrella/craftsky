import 'dart:ui' as ui;

import 'package:craftsky_app/collections/card_layout.dart';
import 'package:craftsky_app/collections/collection_api.dart';
import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/profile/data/profile_api_client.dart';
import 'package:craftsky_app/profile/models/profile.dart';
import 'package:craftsky_app/profile/sharing/profile_share_card_share.dart';
import 'package:craftsky_app/shared/browsing/browsing_provider.dart';
import 'package:craftsky_app/shared/sharing/copy_link_menu_item.dart';
import 'package:craftsky_app/shared/sharing/native_share_origin.dart';
import 'package:craftsky_app/shared/sharing/record_links.dart';
import 'package:craftsky_app/theme/chunky_button.dart';
import 'package:craftsky_app/theme/craftsky_context_menu.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

class CollectionCard extends ConsumerStatefulWidget {
  const new({required this.view, super.key});
  final Json view;
  @override
  ConsumerState<CollectionCard> createState() => _CardState();
}

class _CardState extends ConsumerState<CollectionCard> {
  final GlobalKey artwork = GlobalKey();
  late final collection = ProjectCollection(widget.view);
  late final List<CollectionTile> available = collection.tiles
      .where((e) => e.media != null)
      .toList();
  late final List<CollectionTile> selection = available.take(4).toList();
  late final CollectionApi api = ref.read(collectionApiProvider);
  late final Future<Profile> maker = ProfileApiClient(api.client)
      .getMyProfile();
  late final GalleryId id = (
    did: widget.view['did'] as String,
    rkey: widget.view['rkey'] as String,
  );
  double height = 450;
  bool busy = false;
  String? message;
  String photo(CollectionTile item) => item.media!.fullsize;
  bool get active =>
      mounted &&
      ref.read(browsingContextProvider).viewerDid == id.did &&
      identical(api, ref.read(collectionApiProvider));
  Future<bool> validate() async {
    if (!active) return false;
    final current = ProjectCollection(await api.get(id));
    final revision = collection.summary.revision;
    if (!active ||
        !current.editable ||
        revision == null ||
        current.summary.revision != revision ||
        current.json['did'] != id.did ||
        current.summary.key != id.rkey) {
      return false;
    }
    final media = {for (final tile in current.tiles) tile.makeUri: tile.media};
    return selection.every((tile) {
      final now = media[tile.makeUri];
      return now != null &&
          now.source == tile.media!.source &&
          now.cid == tile.media!.cid;
    });
  }

  Future<void> copyLink() async {
    if (!active) return;
    await copyRecordLink(context, RecordLinks.collection(id.did, id.rkey));
  }

  Future<void> deliver(Profile profile, BuildContext button) async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final origin = nativeShareOrigin(button);
      if (profile.did != id.did || !await validate() || !mounted) {
        throw StateError('Unavailable');
      }
      var failed = false;
      await Future.wait([
        for (final url in [
          for (final item in selection) photo(item),
        ])
          precacheImage(
            NetworkImage(url),
            context,
            onError: (_, _) => failed = true,
          ),
      ]);
      if (!mounted) return;
      if (profile.avatar case final String url when url.isNotEmpty) {
        await precacheImage(NetworkImage(url), context, onError: (_, _) {});
      }
      await WidgetsBinding.instance.endOfFrame;
      if (failed || !active) throw StateError('Unavailable');
      final boundary =
          artwork.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 3);
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        if (!active || bytes == null) throw StateError('Unavailable');
        await shareCardImage(
          bytes.buffer.asUint8List(),
          origin: origin,
          project: false,
          collectionName: collection.summary.name,
          checkDelivery: validate,
        );
      } finally {
        image.dispose();
      }
    } on Object {
      if (mounted) {
        setState(
          () => message = AppLocalizations.of(context).collectionExportError,
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget canvas(Profile profile) {
    final cells = cardLayout(selection.length, height);
    return MediaQuery.withNoTextScaling(
      child: FittedBox(
        child: RepaintBoundary(
          key: artwork,
          child: SizedBox(
            width: 360,
            height: height,
            child: ColoredBox(
              color: const Color(0xfff8f1e5),
              child: DefaultTextStyle(
                style: const TextStyle(
                  color: Colors.white,
                  fontFamily: 'Outfit',
                ),
                child: Stack(
                  children: [
                    for (final (i, item) in selection.indexed)
                      Positioned.fromRect(
                        rect: cells[i],
                        child: Image.network(
                          photo(item),
                          fit: BoxFit.cover,
                          alignment: i == 0
                              ? const Alignment(0, -.52)
                              : Alignment.center,
                          errorBuilder: (_, _, _) =>
                              const Icon(Icons.broken_image_outlined),
                        ),
                      ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: cells.first.height - 110,
                      height: 110,
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x00111321), Color(0xd9111321)],
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 9),
                          child: Align(
                            alignment: Alignment.bottomLeft,
                            child: Text(
                              collection.summary.name,
                              style: const TextStyle(
                                fontFamily: 'DMSerifDisplay',
                                fontSize: 29,
                                height: 1.05,
                              ),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 14,
                      right: 14,
                      bottom: 0,
                      height: cardFooterHeight,
                      child: makerFooter(profile),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget makerFooter(Profile profile) {
    const serif = TextStyle(
      fontFamily: 'DMSerifDisplay',
      fontSize: 18,
      height: 1.1,
      color: Color(0xff221b1a),
    );
    return Row(
      children: [
        if (profile.avatar case final String url when url.isNotEmpty)
          Image.network(
            url,
            width: 37,
            height: 37,
            fit: BoxFit.cover,
            frameBuilder: (_, child, frame, _) => frame == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: ClipOval(child: child),
                  ),
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                profile.displayName ?? profile.handle.value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: serif,
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '@${profile.handle}',
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.35,
                    color: Color(0xff221b1a),
                  ),
                ),
              ),
            ],
          ),
        ),
        Container(
          width: 1,
          height: 30,
          margin: const EdgeInsets.symmetric(horizontal: 14),
          color: const Color(0xffb9ad99),
        ),
        Text(
          'CraftSky',
          style: serif.copyWith(
            fontSize: 19,
            letterSpacing: -.6,
            color: const Color(0xff443e38),
          ),
        ),
      ],
    );
  }

  Widget thumbnail(CollectionTile tile) => ClipRRect(
    borderRadius: BorderRadius.circular(12),
    child: Image.network(
      photo(tile),
      width: 56,
      height: 56,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
    ),
  );

  Future<void> edit() async {
    final draft = selection.toList();
    final apply = await showCraftskyBottomSheet<bool>(
      context,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) {
          final items = [
            ...draft,
            ...available.where((e) => !draft.contains(e)),
          ];
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    AppLocalizations.of(context).collectionEditProjects,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    AppLocalizations.of(context).collectionChooseImagesHelp,
                  ),
                  const SizedBox(height: 8),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: items.length,
                      itemBuilder: (context, i) {
                        final tile = items[i];
                        void move(int offset) => refresh(
                          () => draft.insert(i + offset, draft.removeAt(i)),
                        );
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              SizedBox.square(
                                dimension: 44,
                                child: thumbnail(tile),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  tile.title ??
                                      AppLocalizations.of(context)
                                          .collectionProject,
                                ),
                              ),
                              if (i < draft.length) ...[
                                IconButton(
                                  tooltip: AppLocalizations.of(context)
                                      .collectionMoveEarlier,
                                  onPressed: i == 0 ? null : () => move(-1),
                                  icon: const Icon(Icons.arrow_upward),
                                ),
                                IconButton(
                                  tooltip: AppLocalizations.of(context)
                                      .collectionMoveLater,
                                  onPressed: i == draft.length - 1
                                      ? null
                                      : () => move(1),
                                  icon: const Icon(Icons.arrow_downward),
                                ),
                                IconButton(
                                  tooltip: AppLocalizations.of(context)
                                      .collectionRemove,
                                  onPressed: draft.length == 1
                                      ? null
                                      : () => refresh(() => draft.removeAt(i)),
                                  icon: const Icon(Icons.close),
                                ),
                              ] else
                                IconButton(
                                  tooltip: AppLocalizations.of(context)
                                      .collectionAdd,
                                  onPressed: draft.length == 4
                                      ? null
                                      : () => refresh(() => draft.add(tile)),
                                  icon: const Icon(Icons.add),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  ChunkyButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(AppLocalizations.of(context).collectionDone),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (apply == true && mounted) {
      setState(() {
        selection
          ..clear()
          ..addAll(draft);
        message = null;
      });
    }
  }

  Widget actions(Profile profile) {
    Widget action(bool copy) => Builder(
      builder: (button) => ChunkyButton(
        style: const ButtonStyle(
          padding: WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          ),
        ),
        variant: copy
            ? ChunkyButtonVariant.secondary
            : ChunkyButtonVariant.primary,
        onPressed: busy
            ? null
            : copy
            ? copyLink
            : () => deliver(profile, button),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              copy
                  ? CraftskyIcons.link
                  : CraftskyIconsBold.shareForPlatform(
                      Theme.of(context).platform,
                    ),
              size: 20,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                copy
                    ? AppLocalizations.of(context).collectionCopyLink
                    : AppLocalizations.of(context).collectionShareImage,
              ),
            ),
          ],
        ),
      ),
    );
    return Row(
      children: [
        Expanded(flex: 11, child: action(false)),
        const SizedBox(width: 12),
        Expanded(flex: 9, child: action(true)),
      ],
    );
  }

  Widget preview(Profile profile, BoxConstraints bounds) => Center(
    child: Semantics(
      image: true,
      label: AppLocalizations.of(context).collectionShareCardPreview,
      child: Container(
        constraints: BoxConstraints(
          maxHeight: (bounds.maxHeight - 350).clamp(
            220,
            490,
          ),
          maxWidth: (bounds.maxWidth * .78).clamp(
            100,
            340,
          ),
        ),
        decoration: const BoxDecoration(
          boxShadow: [
            BoxShadow(
              color: Color(0x24171322),
              blurRadius: 14,
              offset: Offset(0, 4),
            ),
          ],
        ),
        child: canvas(profile),
      ),
    ),
  );
  Widget projectStrip() => Wrap(
    spacing: 10,
    runSpacing: 8,
    children: [
      for (final (i, tile) in selection.indexed)
        Semantics(
          button: true,
          excludeSemantics: true,
          onTap: edit,
          label: AppLocalizations.of(context).collectionEditTile(
            i + 1,
            tile.title ?? AppLocalizations.of(context).collectionProject,
          ),
          child: GestureDetector(
            onTap: edit,
            child: SizedBox.square(
              dimension: 56,
              child: Stack(
                children: [
                  thumbnail(tile),
                  Positioned(
                    left: 3,
                    bottom: 3,
                    child: CircleAvatar(
                      radius: 10,
                      backgroundColor: const Color(
                        0xff132eac,
                      ),
                      child: Text(
                        '${i + 1}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
    ],
  );
  Widget studio(Profile profile, BoxConstraints bounds) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        preview(profile, bounds),
        const SizedBox(height: 18),
        SegmentedButton<double>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(
              value: 450,
              label: Text(AppLocalizations.of(context).collectionPost45),
              icon: const Icon(Icons.crop_portrait),
            ),
            ButtonSegment(
              value: 640,
              label: Text(AppLocalizations.of(context).collectionStory916),
              icon: const Icon(Icons.stay_current_portrait),
            ),
          ],
          selected: {height},
          onSelectionChanged: (v) => setState(() => height = v.first),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                AppLocalizations.of(context)
                    .collectionCardCount(selection.length),
                style: theme.textTheme.titleSmall,
              ),
            ),
            TextButton(
              onPressed: edit,
              child: Text(AppLocalizations.of(context).collectionEditProjects),
            ),
          ],
        ),
        projectStrip(),
        if (message != null) Text(message!),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (ref.watch(browsingContextProvider).viewerDid != id.did ||
        !identical(ref.watch(collectionApiProvider), api)) {
      return const SizedBox.shrink();
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(AppLocalizations.of(context).collectionShareCollection),
      ),
      body: FutureBuilder<Profile>(
        future: maker,
        builder: (context, snapshot) {
          final profile = snapshot.data;
          if (profile == null || profile.did != id.did) {
            return Center(
              child: Text(
                snapshot.hasError
                    ? AppLocalizations.of(context).collectionProfileUnavailable
                    : AppLocalizations.of(context).collectionLoading,
              ),
            );
          }
          if (selection.isEmpty) {
            return Center(
              child: Text(
                AppLocalizations.of(context).collectionNoProjectPhotosAvailable,
              ),
            );
          }
          return SafeArea(
            child: AbsorbPointer(
              absorbing: busy,
              child: LayoutBuilder(
                builder: (context, bounds) {
                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 432),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.all(16),
                              child: studio(profile, bounds),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                            child: actions(profile),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}
