import 'dart:ui' as ui;

import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/profile/sharing/profile_share_card.dart';
import 'package:craftsky_app/projects/models/project.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';
import 'package:craftsky_app/shared/widgets/craft_icon.dart';
import 'package:craftsky_app/theme/brand_colors.dart';
import 'package:material_ui/material_ui.dart';

typedef ProjectCover = ({ProjectCommon common, String handle, String url});

class ProjectShareCard extends StatelessWidget {
  const new({
    required this.cover,
    required this.photo,
    required this.artworkKey,
    super.key,
  });

  final ProjectCover cover;
  final ui.Image photo;
  final GlobalKey artworkKey;

  static const _cream = Color(0xfffff8e6);
  static const _serif = TextStyle(
    fontFamily: 'DMSerifDisplay',
    fontSize: 62,
    height: .9,
    letterSpacing: -2.1,
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final common = cover.common;
    final pattern = common.effectivePatterns
        .where((p) => p.name?.trim().isNotEmpty ?? false)
        .firstOrNull;
    final designer = pattern?.designer?.trim();
    final craft = ProjectOptionCatalogs.projectValueLabel(common.craftType);
    final status = common.status;
    final badge =
        status == ProjectOptionCatalogs.finishedStatusToken &&
            common.craftType == ProjectOptionCatalogs.knittingCraftToken
        ? l10n.projectCardFinishedKnit
        : status == null || status.isEmpty
        ? craft
        : ProjectOptionCatalogs.projectValueLabel(status);
    final title = common.title?.trim();
    final words = (title == null || title.isEmpty ? craft : title).split(
      RegExp(r'\s+'),
    );
    final middle = words.join(' ').length / 2;
    var split = 1;
    for (var i = 2; i < words.length; i++) {
      if ((words.take(i).join(' ').length - middle).abs() <
          (words.take(split).join(' ').length - middle).abs()) {
        split = i;
      }
    }
    return AspectRatio(
      aspectRatio: 4 / 5,
      child: FittedBox(
        child: MediaQuery.withNoTextScaling(
          child: DefaultTextStyle(
            style: const TextStyle(
              inherit: false,
              fontFamily: 'Outfit',
              color: _cream,
              fontSize: 17,
              height: 1.2,
            ),
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.ellipsis,
            child: RepaintBoundary(
              key: artworkKey,
              child: SizedBox.fromSize(
                size: shareCardCanvasSize,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(
                      color: BrandColors.cobalt,
                      child: RawImage(image: photo, fit: BoxFit.cover),
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: [0, .36, 1],
                          colors: [
                            Color(0x55240a03),
                            Color(0x00240a03),
                            Color(0xc9240a03),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(25, 23, 25, 26),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'CraftSky',
                                style: TextStyle(
                                  fontFamily: 'DMSerifDisplay',
                                  fontSize: 24,
                                  letterSpacing: -.8,
                                ),
                              ),
                              Flexible(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: _cream,
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 5,
                                    ),
                                    child: CraftIconLabel(
                                      craft: common.craftType,
                                      label: badge,
                                      iconSize: 16,
                                      gap: 5,
                                      flexibleLabel: true,
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xff651906),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const Spacer(),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  words.take(split).join(' '),
                                  style: _serif,
                                ),
                                if (words.length > 1)
                                  Text(
                                    words.skip(split).join(' '),
                                    style: _serif.copyWith(
                                      fontStyle: FontStyle.italic,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 14),
                          Text(l10n.projectCardMaker(cover.handle)),
                          if (pattern != null) ...[
                            const SizedBox(height: 5),
                            Text(
                              designer == null || designer.isEmpty
                                  ? l10n.projectCardPattern(
                                      pattern.name!.trim(),
                                    )
                                  : l10n.projectCardDesignedPattern(
                                      pattern.name!.trim(),
                                      designer,
                                    ),
                              style: const TextStyle(fontSize: 14.25),
                            ),
                          ],
                        ],
                      ),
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
}
