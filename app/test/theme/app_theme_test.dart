import 'dart:convert';

import 'package:craftsky_app/theme/app_theme.dart';
import 'package:craftsky_app/theme/craftsky_text_inputs.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('brand fonts are bundled with every configured weight', (
    tester,
  ) async {
    final manifest =
        jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
    for (final (family, count) in [('Outfit', 9), ('DMSerifDisplay', 2)]) {
      final entry = manifest.cast<Map<String, dynamic>>().singleWhere(
        (font) => font['family'] == family,
      );
      final fonts = entry['fonts'] as List;
      expect(fonts, hasLength(count));
      for (final font in fonts) {
        expect(
          (await rootBundle.load((font as Map)['asset'] as String))
              .lengthInBytes,
          greaterThan(40000),
        );
      }
    }
    expect(AppTheme.lightThemeData.textTheme.bodyLarge!.fontFamily, 'Outfit');
    expect(
      AppTheme.lightThemeData.textTheme.displayLarge!.fontFamily,
      'DMSerifDisplay',
    );
  });

  for (final (:name, :loadTheme, :hintColor) in [
    (
      name: 'light',
      loadTheme: () => AppTheme.lightThemeData,
      hintColor: const Color(0xFF736A64),
    ),
    (
      name: 'dark',
      loadTheme: () => AppTheme.darkThemeData,
      hintColor: const Color(0xFF968D84),
    ),
  ]) {
    testWidgets('$name text input uses the web placeholder color', (
      tester,
    ) async {
      final theme = loadTheme();
      const hint = 'Name this project';
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: const Scaffold(
            body: CraftskyTextInput(label: 'Project name', hintText: hint),
          ),
        ),
      );

      final field = find.byType(TextField);
      final placeholder = find.text(hint);
      expect(tester.widget<Text>(placeholder).style?.color, hintColor);

      await tester.tap(field);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(placeholder).style?.color, hintColor);

      await tester.enterText(field, 'Summer cardigan');
      await tester.pumpAndSettle();
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).style.color,
        theme.colorScheme.onSurface,
      );
    });

    testWidgets('$name theme uses flat color interaction feedback', (
      tester,
    ) async {
      final theme = loadTheme();

      expect(theme.splashFactory, same(NoSplash.splashFactory));
      expect(theme.splashColor, Colors.transparent);
      expect(
        theme.highlightColor,
        theme.colorScheme.primary.withValues(alpha: 0.12),
      );
      expect(
        theme.hoverColor,
        theme.colorScheme.primary.withValues(alpha: 0.08),
      );
      expect(
        theme.focusColor,
        theme.colorScheme.primary.withValues(alpha: 0.10),
      );
    });

    testWidgets('$name theme gives segmented buttons the moss color contract', (
      tester,
    ) async {
      final theme = loadTheme();
      final swatches = theme.extension<BrandSwatchTheme>()!;
      final style = theme.segmentedButtonTheme.style!;

      expect(
        style.backgroundColor?.resolve({WidgetState.selected}),
        swatches.moss,
      );
      expect(
        style.foregroundColor?.resolve({WidgetState.selected}),
        swatches.onMoss,
      );
      expect(style.foregroundColor?.resolve({}), theme.colorScheme.onSurface);
      expect(
        style.overlayColor?.resolve({WidgetState.pressed}),
        swatches.moss.withValues(alpha: 0.12),
      );
      expect(
        style.overlayColor?.resolve({
          WidgetState.selected,
          WidgetState.pressed,
        }),
        swatches.onMoss.withValues(alpha: 0.12),
      );
    });

    testWidgets('$name theme gives chips the global craft picker treatment', (
      tester,
    ) async {
      final theme = loadTheme();
      final swatches = theme.extension<BrandSwatchTheme>()!;
      final chip = theme.chipTheme;
      final side = chip.side! as WidgetStateBorderSide;

      expect(chip.shape, isA<StadiumBorder>());
      expect(chip.showCheckmark, isFalse);
      expect(chip.labelPadding, EdgeInsets.zero);
      expect(chip.padding, const EdgeInsets.symmetric(horizontal: 12));
      expect(chip.color?.resolve({}), swatches.paper3);
      expect(
        chip.color?.resolve({WidgetState.selected}),
        theme.colorScheme.primary,
      );
      expect(
        WidgetStateProperty.resolveAs(chip.labelStyle?.color, {}),
        theme.colorScheme.onSurface,
      );
      expect(
        WidgetStateProperty.resolveAs(chip.labelStyle?.color, {
          WidgetState.selected,
        }),
        theme.colorScheme.onPrimary,
      );
      expect(side.resolve({})!.color, theme.colorScheme.onSurface);
      expect(side.resolve({})!.width, 1.5);
      expect(
        chip.color?.resolve({WidgetState.hovered}),
        Color.alphaBlend(
          theme.colorScheme.primary.withValues(alpha: 0.08),
          swatches.paper3,
        ),
      );
      expect(
        chip.color?.resolve({WidgetState.selected, WidgetState.pressed}),
        Color.alphaBlend(
          theme.colorScheme.onPrimary.withValues(alpha: 0.12),
          theme.colorScheme.primary,
        ),
      );
      expect(
        WidgetStateProperty.resolveAs(chip.iconTheme?.color, {
          WidgetState.disabled,
        }),
        theme.colorScheme.onSurface.withValues(alpha: 0.38),
      );
      expect(
        WidgetStateProperty.resolveAs(chip.deleteIconColor, {
          WidgetState.selected,
        }),
        theme.colorScheme.onPrimary,
      );
      expect(
        side.resolve({WidgetState.disabled})!.color,
        theme.colorScheme.onSurface.withValues(alpha: 0.38),
      );
    });

    testWidgets('$name theme keeps time picker selector typography compact', (
      tester,
    ) async {
      final theme = loadTheme();
      final selectorStyle = theme.timePickerTheme.hourMinuteTextStyle!;
      final separatorStyle = theme
          .timePickerTheme
          .timeSelectorSeparatorTextStyle!
          .resolve({})!;

      expect(
        selectorStyle,
        theme.textTheme.headlineLarge?.copyWith(fontSize: 42, height: 1),
      );
      expect(separatorStyle, selectorStyle);
      expect(selectorStyle.fontSize, 42);
    });

    testWidgets('$name theme gives FABs the primary cutout treatment', (
      tester,
    ) async {
      final theme = loadTheme();
      final fab = theme.floatingActionButtonTheme;
      final shape = fab.shape! as StadiumBorder;

      expect(fab.backgroundColor, theme.colorScheme.primary);
      expect(fab.foregroundColor, theme.colorScheme.onPrimary);
      expect(fab.elevation, 3);
      expect(fab.hoverElevation, 4);
      expect(fab.highlightElevation, 0);
      expect(shape.side.color, theme.colorScheme.onSurface);
      expect(shape.side.width, 1.5);
      expect(fab.extendedTextStyle?.fontWeight, FontWeight.w700);
    });

    testWidgets('$name theme gives refresh indicators a paper treatment', (
      tester,
    ) async {
      final theme = loadTheme();
      final swatches = theme.extension<BrandSwatchTheme>()!;

      expect(theme.progressIndicatorTheme.color, theme.colorScheme.primary);
      expect(
        theme.progressIndicatorTheme.refreshBackgroundColor,
        swatches.paper3,
      );
    });

    testWidgets('$name theme gives snackbars a paper-cutout treatment', (
      tester,
    ) async {
      final theme = loadTheme();
      final swatches = theme.extension<BrandSwatchTheme>()!;
      final snackBar = theme.snackBarTheme;
      final shape = snackBar.shape! as RoundedRectangleBorder;

      expect(snackBar.behavior, SnackBarBehavior.floating);
      expect(snackBar.backgroundColor, swatches.paper3);
      expect(snackBar.contentTextStyle?.color, theme.colorScheme.onSurface);
      expect(snackBar.actionTextColor, theme.colorScheme.primary);
      expect(snackBar.closeIconColor, theme.colorScheme.onSurface);
      expect(snackBar.elevation, 3);
      expect(snackBar.insetPadding, const EdgeInsets.all(16));
      expect(
        shape.borderRadius,
        BorderRadius.circular(const RadiusTheme().r3),
      );
      expect(shape.side.color, theme.colorScheme.onSurface);
      expect(shape.side.width, 1.5);
    });
  }

  test('dark theme uses the Midnight Paper palette', () {
    final theme = AppTheme.darkThemeData;
    final colors = theme.colorScheme;
    final swatches = theme.extension<BrandSwatchTheme>()!;

    expect(theme.brightness, Brightness.dark);
    expect(theme.scaffoldBackgroundColor, const Color(0xFF171513));
    expect(colors.primary, const Color(0xFF7890FF));
    expect(colors.primaryContainer, const Color(0xFF1535D6));
    expect(colors.onSurface, const Color(0xFFF5EFE4));
    expect(colors.onSurfaceVariant, const Color(0xFFCFC6BB));
    expect(colors.outline, const Color(0xFF968D84));
    expect(swatches.paper, const Color(0xFF171513));
    expect(swatches.paper2, const Color(0xFF12100F));
    expect(swatches.paper3, const Color(0xFF24201D));
    expect(swatches.butter, const Color(0xFF5A4815));
    expect(swatches.clay, const Color(0xFF6A2F1A));
    expect(swatches.moss, const Color(0xFF425626));
    expect(swatches.sky, const Color(0xFF274964));
    expect(swatches.lilac, const Color(0xFF493B63));
    expect(swatches.borderHair, const Color(0x3DF5EFE4));
  });

  test('dark theme keeps CraftSky chrome', () {
    final theme = AppTheme.darkThemeData;

    expect(theme.appBarTheme.backgroundColor, const Color(0xFF171513));
    expect(theme.navigationBarTheme.backgroundColor, const Color(0xFF171513));
    expect(theme.cardTheme.shape, isA<RoundedRectangleBorder>());
  });
}
