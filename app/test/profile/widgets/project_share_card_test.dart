import 'dart:ui' as ui;

import 'package:craftsky_app/l10n/app_localizations.dart';
import 'package:craftsky_app/profile/sharing/profile_share_card_image.dart';
import 'package:craftsky_app/projects/models/project.dart';
import 'package:craftsky_app/projects/options/project_option_catalogs.dart';
import 'package:craftsky_app/projects/widgets/project_share_card.dart';
import 'package:craftsky_app/shared/widgets/craft_icon.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as raster;
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'project cover exports a full bleed 4:5 PNG with optional pattern credit',
    (tester) async {
      final recorder = ui.PictureRecorder();
      // Leave the top half transparent, including the gradient's clear stop.
      Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 5, 20, 5),
        Paint()..color = const Color(0xffcc2200),
      );
      final picture = recorder.endRecording();
      final photo = picture.toImageSync(20, 10);
      addTearDown(photo.dispose);
      addTearDown(picture.dispose);
      final key = GlobalKey();
      Future<void> show(ProjectCommon common) => tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Center(
            child: SizedBox(
              width: 320,
              child: ProjectShareCard(
                cover: (
                  common: common,
                  handle: 'nell.knits',
                  url: 'https://example.com',
                ),
                photo: photo,
                artworkKey: key,
              ),
            ),
          ),
        ),
      );
      await show(
        const ProjectCommon(
          craftType: ProjectOptionCatalogs.knittingCraftToken,
          title: 'Seaside Cardigan',
          status: ProjectOptionCatalogs.finishedStatusToken,
          patterns: [
            ProjectPattern(name: ' '),
            ProjectPattern(name: 'Seaside', designer: 'M. Ellis'),
          ],
        ),
      );
      expect(find.text('by @nell.knits'), findsOneWidget);
      expect(find.text('Finished knit'), findsOneWidget);
      expect(
        tester.widget<CraftIcon>(find.byType(CraftIcon)).craft,
        ProjectOptionCatalogs.knittingCraftToken,
      );
      expect(find.text('Pattern · Seaside by M. Ellis'), findsOneWidget);
      final bytes = await tester.runAsync(() async {
        final result = captureShareCard(key, width: 1080);
        await tester.pump();
        return await result;
      });
      final png = raster.decodePng(bytes!)!;
      expect([png.width, png.height], [1080, 1350]);
      expect(png.getPixel(540, 486).a, 255);
      expect(png.getPixel(540, 486).b, greaterThan(200));
      expect(png.getPixel(540, 800).r, greaterThan(120));
      expect(png.getPixel(0, 0).a, 255);
      expect(png.getPixel(1079, 1349).a, 255);
      await show(
        const ProjectCommon(
          craftType: ProjectOptionCatalogs.sewingCraftToken,
          title: 'Shirt',
        ),
      );
      expect(find.textContaining('Pattern ·'), findsNothing);
      expect(find.text('Sewing'), findsOneWidget);
      expect(
        tester.widget<CraftIcon>(find.byType(CraftIcon)).craft,
        ProjectOptionCatalogs.sewingCraftToken,
      );
    },
  );
}
