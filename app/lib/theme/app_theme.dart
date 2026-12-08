import 'package:craftsky_app/theme/brand_colors.dart';
import 'package:craftsky_app/theme/craftsky_icons.dart';
import 'package:craftsky_app/theme/theme_extensions.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:material_ui/material_ui.dart';

/// CraftSky theme — paper-cutout direction. Warm cream paper, ink-black rules,
/// cobalt + electric red accents. See `docs/design/design-system.md` and
/// `docs/design/colors_and_type.css` for the source of truth.
///
/// Dark mode translates the same paper-cutout system onto warm charcoal paper.
class AppTheme {
  new _();

  static final ThemeData lightThemeData = _buildLight();
  static final ThemeData darkThemeData = _buildDark();

  // Predictive-back transitions on nested navigator pages can claim a swipe
  // while a fullscreen dialog or sheet is covering them on another navigator.
  // Use the same Android forward transition without its gesture observer so
  // system Back is dispatched to the topmost route instead.
  static const _pageTransitions = PageTransitionsTheme(
    builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.windows: ZoomPageTransitionsBuilder(),
      TargetPlatform.linux: ZoomPageTransitionsBuilder(),
    },
  );

  static const _lightColors = FlexSchemeColor(
    primary: BrandColors.cobalt,
    primaryContainer: BrandColors.cobaltSoft,
    secondary: BrandColors.red,
    secondaryContainer: BrandColors.redSoft,
    tertiary: BrandColors.butter,
    tertiaryContainer: BrandColors.clay,
    appBarColor: BrandColors.paper,
    error: BrandColors.red,
  );

  // Matches the light placeholder color (--ink-3) in web-client/src/style.css.
  static const _lightHint = Color(0xFF736A64);
  static const _darkPage = Color(0xFF171513);
  static const _darkSunken = Color(0xFF12100F);
  static const _darkSurface = Color(0xFF24201D);
  static const _darkSurfaceHigh = Color(0xFF2D2925);
  static const _darkInk2 = Color(0xFFCFC6BB);
  static const _darkInk3 = Color(0xFF968D84);
  static const _darkInk4 = Color(0xFF6F6862);
  static const _darkCobalt = Color(0xFF7890FF);

  static const _darkSwatches = BrandSwatchTheme(
    paper: _darkPage,
    paper2: _darkSunken,
    paper3: _darkSurface,
    butter: Color(0xFF5A4815),
    clay: Color(0xFF6A2F1A),
    moss: Color(0xFF425626),
    onMoss: BrandColors.paper,
    sky: Color(0xFF274964),
    lilac: Color(0xFF493B63),
    wip: Color(0xFF5A4815),
    done: Color(0xFF425626),
    borderHair: Color(0x3DF5EFE4),
  );

  static const _darkColors = FlexSchemeColor(
    primary: _darkCobalt,
    primaryContainer: BrandColors.cobalt,
    secondary: BrandColors.red,
    secondaryContainer: Color(0xFF5A211D),
    tertiary: BrandColors.butter,
    tertiaryContainer: BrandColors.clay,
    appBarColor: _darkPage,
    error: BrandColors.red,
  );

  static ThemeData _buildLight() {
    final base0 = FlexThemeData.light(
      colors: _lightColors,
      scaffoldBackground: BrandColors.paper,
      surface: BrandColors.paper3,
      subThemesData: const FlexSubThemesData(
        interactionEffects: true,
        tintedDisabledControls: true,
        // Cards get the chunky 14px corner from the design system.
        cardRadius: 14,
        // Primary pill buttons.
        elevatedButtonRadius: 999,
        filledButtonRadius: 999,
        outlinedButtonRadius: 999,
        textButtonRadius: 999,
        // Chunky paper-cutout input: thick ink border, 14px corners, white
        // fill on paper background. Labels render outside the field per the
        // design — see `BrandTextField`.
        inputDecoratorRadius: 14,
        inputDecoratorIsFilled: true,
        inputDecoratorFillColor: BrandColors.paper3,
        inputDecoratorBorderType: FlexInputBorderType.outline,
        inputDecoratorBorderWidth: 1.5,
        inputDecoratorFocusedBorderWidth: 2,
        inputDecoratorBorderSchemeColor: SchemeColor.onSurface,
        inputDecoratorUnfocusedBorderIsColored: true,
        // Chips are pills.
        chipRadius: 999,
      ),
      visualDensity: FlexColorScheme.comfortablePlatformDensity,
      textTheme: _textTheme(ink: BrandColors.ink, ink2: BrandColors.ink2),
    );
    // Pin the `on-surface` family to the brand's four ink levels so callers
    // can read brand text strengths directly from `colorScheme` in standard
    // Material vocabulary, no `BrandColors.X` import needed:
    //   ink  → onSurface          (full-strength text, primary surface)
    //   ink2 → onSurfaceVariant   (M3's canonical secondary text)
    //   ink3 → outline            (tertiary text + decorative borders)
    //   ink4 → outlineVariant     (faintest tier; dividers, disabled lines)
    // M3 only has two text strengths officially — using outline/outlineVariant
    // for ink3/ink4 is a deliberate departure that lets the brand's four-level
    // hierarchy live inside the standard ColorScheme surface.
    final base = base0.copyWith(
      colorScheme: base0.colorScheme.copyWith(
        onSurface: BrandColors.ink,
        onSurfaceVariant: BrandColors.ink2,
        outline: BrandColors.ink3,
        outlineVariant: BrandColors.ink4,
      ),
    );
    return base.copyWith(
      pageTransitionsTheme: _pageTransitions,
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: base.colorScheme.primary.withValues(alpha: 0.12),
      hoverColor: base.colorScheme.primary.withValues(alpha: 0.08),
      focusColor: base.colorScheme.primary.withValues(alpha: 0.10),
      extensions: _extensions(base.colorScheme),
      actionIconTheme: _actionIconTheme,
      appBarTheme: _appBarTheme(base),
      inputDecorationTheme: _inputDecorationTheme(base, _lightHint),
      navigationBarTheme: _navigationBarTheme(base),
      navigationRailTheme: _navigationRailTheme(base),
      tabBarTheme: _tabBarTheme(base),
      chipTheme: _chipTheme(base, swatches: const BrandSwatchTheme()),
      segmentedButtonTheme: _segmentedButtonTheme(base.colorScheme),
      floatingActionButtonTheme: _floatingActionButtonTheme(base),
      progressIndicatorTheme: _progressIndicatorTheme(base),
      snackBarTheme: _snackBarTheme(base, swatches: const BrandSwatchTheme()),
      timePickerTheme: _timePickerTheme(base),
    );
  }

  static ThemeData _buildDark() {
    final base0 = FlexThemeData.dark(
      colors: _darkColors,
      scaffoldBackground: _darkPage,
      surface: _darkSurface,
      subThemesData: const FlexSubThemesData(
        interactionEffects: true,
        tintedDisabledControls: true,
        cardRadius: 14,
        elevatedButtonRadius: 999,
        filledButtonRadius: 999,
        outlinedButtonRadius: 999,
        textButtonRadius: 999,
        inputDecoratorRadius: 14,
        inputDecoratorIsFilled: true,
        inputDecoratorFillColor: _darkSurface,
        inputDecoratorBorderType: FlexInputBorderType.outline,
        inputDecoratorBorderWidth: 1.5,
        inputDecoratorFocusedBorderWidth: 2,
        inputDecoratorBorderSchemeColor: SchemeColor.onSurface,
        inputDecoratorUnfocusedBorderIsColored: true,
        chipRadius: 999,
      ),
      visualDensity: FlexColorScheme.comfortablePlatformDensity,
      textTheme: _textTheme(ink: BrandColors.paper, ink2: _darkInk2),
    );
    final base = base0.copyWith(
      colorScheme: base0.colorScheme.copyWith(
        primary: _darkCobalt,
        onPrimary: _darkPage,
        primaryContainer: BrandColors.cobalt,
        onPrimaryContainer: BrandColors.paper3,
        secondary: BrandColors.red,
        onSecondary: _darkPage,
        surface: _darkSurface,
        onSurface: BrandColors.paper,
        onSurfaceVariant: _darkInk2,
        outline: _darkInk3,
        outlineVariant: _darkInk4,
        surfaceContainerLowest: _darkSunken,
        surfaceContainerLow: _darkPage,
        surfaceContainer: const Color(0xFF1D1A17),
        surfaceContainerHigh: _darkSurface,
        surfaceContainerHighest: _darkSurfaceHigh,
      ),
    );
    return base.copyWith(
      pageTransitionsTheme: _pageTransitions,
      splashFactory: NoSplash.splashFactory,
      splashColor: Colors.transparent,
      highlightColor: base.colorScheme.primary.withValues(alpha: 0.12),
      hoverColor: base.colorScheme.primary.withValues(alpha: 0.08),
      focusColor: base.colorScheme.primary.withValues(alpha: 0.10),
      extensions: _extensions(base.colorScheme, dark: true),
      actionIconTheme: _actionIconTheme,
      appBarTheme: _appBarTheme(base),
      inputDecorationTheme: _inputDecorationTheme(base, _darkInk3),
      navigationBarTheme: _navigationBarTheme(base),
      navigationRailTheme: _navigationRailTheme(base),
      tabBarTheme: _tabBarTheme(base),
      chipTheme: _chipTheme(base, swatches: _darkSwatches),
      segmentedButtonTheme: _segmentedButtonTheme(base.colorScheme),
      floatingActionButtonTheme: _floatingActionButtonTheme(base),
      progressIndicatorTheme: _progressIndicatorTheme(base),
      snackBarTheme: _snackBarTheme(base, swatches: _darkSwatches),
      timePickerTheme: _timePickerTheme(base),
    );
  }

  static final _actionIconTheme = ActionIconThemeData(
    backButtonIconBuilder: (_) => const Icon(CraftskyIconsBold.back),
    closeButtonIconBuilder: (_) => const Icon(CraftskyIconsBold.close),
    drawerButtonIconBuilder: (_) => const Icon(CraftskyIconsBold.menu),
    endDrawerButtonIconBuilder: (_) => const Icon(CraftskyIconsBold.menu),
  );

  static InputDecorationThemeData _inputDecorationTheme(
    ThemeData base,
    Color hintColor,
  ) {
    return base.inputDecorationTheme.copyWith(
      hintStyle: WidgetStateTextStyle.resolveWith(
        (states) => TextStyle(
          color: states.contains(WidgetState.disabled)
              ? base.colorScheme.onSurface.withValues(alpha: 0.38)
              : hintColor,
        ),
      ),
    );
  }

  static TimePickerThemeData _timePickerTheme(ThemeData base) {
    final selectorStyle = base.textTheme.headlineLarge?.copyWith(
      fontSize: 42,
      height: 1,
    );
    return base.timePickerTheme.copyWith(
      hourMinuteTextStyle: selectorStyle,
      timeSelectorSeparatorTextStyle: WidgetStatePropertyAll(selectorStyle),
    );
  }

  static FloatingActionButtonThemeData _floatingActionButtonTheme(
    ThemeData base,
  ) {
    final colors = base.colorScheme;
    return FloatingActionButtonThemeData(
      backgroundColor: colors.primary,
      foregroundColor: colors.onPrimary,
      elevation: 3,
      focusElevation: 3,
      hoverElevation: 4,
      highlightElevation: 0,
      shape: StadiumBorder(
        side: BorderSide(color: colors.onSurface, width: 1.5),
      ),
      extendedTextStyle: base.textTheme.labelLarge?.copyWith(
        color: colors.onPrimary,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
      ),
    );
  }

  static ProgressIndicatorThemeData _progressIndicatorTheme(ThemeData base) {
    final swatches = base.brightness == Brightness.dark
        ? _darkSwatches
        : const BrandSwatchTheme();
    return ProgressIndicatorThemeData(
      color: base.colorScheme.primary,
      refreshBackgroundColor: swatches.paper3,
    );
  }

  static SnackBarThemeData _snackBarTheme(
    ThemeData base, {
    required BrandSwatchTheme swatches,
  }) {
    final colors = base.colorScheme;
    return SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: swatches.paper3,
      contentTextStyle: base.textTheme.bodyMedium?.copyWith(
        color: colors.onSurface,
      ),
      actionTextColor: colors.primary,
      disabledActionTextColor: colors.outline,
      closeIconColor: colors.onSurface,
      elevation: 3,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(const RadiusTheme().r3),
        side: BorderSide(color: colors.onSurface, width: 1.5),
      ),
    );
  }

  static SegmentedButtonThemeData _segmentedButtonTheme(ColorScheme colors) {
    final swatches = colors.brightness == Brightness.dark
        ? _darkSwatches
        : const BrandSwatchTheme();
    return SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return null;
          return states.contains(WidgetState.selected) ? swatches.moss : null;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return null;
          return states.contains(WidgetState.selected)
              ? swatches.onMoss
              : colors.onSurface;
        }),
        overlayColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return Colors.transparent;
          }
          final interactionColor = states.contains(WidgetState.selected)
              ? swatches.onMoss
              : swatches.moss;
          if (states.contains(WidgetState.pressed)) {
            return interactionColor.withValues(alpha: 0.12);
          }
          if (states.contains(WidgetState.focused)) {
            return interactionColor.withValues(alpha: 0.10);
          }
          if (states.contains(WidgetState.hovered)) {
            return interactionColor.withValues(alpha: 0.08);
          }
          return Colors.transparent;
        }),
      ),
    );
  }

  static ChipThemeData _chipTheme(
    ThemeData base, {
    required BrandSwatchTheme swatches,
  }) {
    final colors = base.colorScheme;
    Color foreground(Set<WidgetState> states) {
      final color = states.contains(WidgetState.selected)
          ? colors.onPrimary
          : colors.onSurface;
      return states.contains(WidgetState.disabled)
          ? color.withValues(alpha: 0.38)
          : color;
    }

    Color fill(Set<WidgetState> states) {
      final selected = states.contains(WidgetState.selected);
      final background = selected ? colors.primary : swatches.paper3;
      if (states.contains(WidgetState.disabled)) {
        return background.withValues(alpha: 0.38);
      }
      final interactionColor = selected ? colors.onPrimary : colors.primary;
      if (states.contains(WidgetState.pressed)) {
        return Color.alphaBlend(
          interactionColor.withValues(alpha: 0.12),
          background,
        );
      }
      if (states.contains(WidgetState.focused)) {
        return Color.alphaBlend(
          interactionColor.withValues(alpha: 0.10),
          background,
        );
      }
      if (states.contains(WidgetState.hovered)) {
        return Color.alphaBlend(
          interactionColor.withValues(alpha: 0.08),
          background,
        );
      }
      return background;
    }

    final foregroundColor = WidgetStateColor.resolveWith(foreground);
    return ChipThemeData(
      color: WidgetStateProperty.resolveWith(fill),
      deleteIconColor: foregroundColor,
      showCheckmark: false,
      labelPadding: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      side: WidgetStateBorderSide.resolveWith(
        (states) => BorderSide(
          color: states.contains(WidgetState.disabled)
              ? colors.onSurface.withValues(alpha: 0.38)
              : colors.onSurface,
          width: 1.5,
        ),
      ),
      shape: const StadiumBorder(),
      labelStyle: base.textTheme.labelMedium?.copyWith(color: foregroundColor),
      secondaryLabelStyle: base.textTheme.labelMedium?.copyWith(
        color: foregroundColor,
      ),
      elevation: 0,
      pressElevation: 0,
      surfaceTintColor: Colors.transparent,
      iconTheme: IconThemeData(color: foregroundColor, size: 18),
    );
  }

  /// Outfit for UI, DM Serif Display for editorial display, JetBrains Mono
  /// for code-ish content. Weight, size, and letter-spacing follow the rhythm
  /// notes in `docs/design/design-system.md` ("Typography").
  static TextTheme _textTheme({required Color ink, required Color ink2}) {
    // Fonts ship with the app; building the theme must also work offline.
    final baseline = ThemeData.light().textTheme;
    final display = baseline.apply(fontFamily: 'DMSerifDisplay');
    final ui = baseline.apply(fontFamily: 'Outfit');

    return TextTheme(
      // Display — chunky serif with tight line-height, editorial scale.
      displayLarge: display.displayLarge?.copyWith(
        fontSize: 96,
        height: 0.95,
        letterSpacing: -0.025 * 96,
        color: ink,
      ),
      displayMedium: display.displayMedium?.copyWith(
        fontSize: 64,
        height: 1.02,
        letterSpacing: -0.02 * 64,
        color: ink,
      ),
      displaySmall: display.displaySmall?.copyWith(
        fontSize: 42,
        height: 1.05,
        letterSpacing: -0.02 * 42,
        color: ink,
      ),

      // Headlines — Outfit, heavy, tight tracking.
      headlineLarge: ui.headlineLarge?.copyWith(
        fontSize: 42,
        fontWeight: FontWeight.w700,
        height: 1.1,
        letterSpacing: -0.03 * 42,
        color: ink,
      ),
      headlineMedium: ui.headlineMedium?.copyWith(
        fontSize: 30,
        fontWeight: FontWeight.w600,
        height: 1.15,
        letterSpacing: -0.02 * 30,
        color: ink,
      ),
      headlineSmall: ui.headlineSmall?.copyWith(
        fontSize: 22,
        fontWeight: FontWeight.w600,
        height: 1.2,
        letterSpacing: -0.015 * 22,
        color: ink,
      ),

      // Titles — for card titles, list section heads. Outfit, heavy.
      titleLarge: ui.titleLarge?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w600,
        height: 1.25,
        color: ink,
      ),
      titleMedium: ui.titleMedium?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.3,
        color: ink,
      ),
      titleSmall: ui.titleSmall?.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        height: 1.3,
        color: ink,
      ),

      // Body — Outfit 400, roomy line-height.
      bodyLarge: ui.bodyLarge?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: ink,
      ),
      bodyMedium: ui.bodyMedium?.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: ink,
      ),
      bodySmall: ui.bodySmall?.copyWith(
        fontSize: 13,
        fontWeight: FontWeight.w400,
        height: 1.45,
        color: ink2,
      ),

      // Labels — buttons (heavy) and eyebrow labels (uppercase, tracked).
      labelLarge: ui.labelLarge?.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        height: 1.2,
        color: ink,
      ),
      labelMedium: ui.labelMedium?.copyWith(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        height: 1.3,
        color: ink,
      ),
      labelSmall: ui.labelSmall?.copyWith(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        height: 1.2,
        letterSpacing: 0.14 * 12,
        color: ink2,
      ),
    );
  }

  /// AppBar: paper background matching the scaffold, no elevation/tint, and a
  /// chunky ink rule along the bottom edge so it reads as a hand-cut
  /// paper-cutout boundary rather than a raised Material surface.
  static AppBarTheme _appBarTheme(ThemeData base) {
    return AppBarTheme(
      backgroundColor: base.scaffoldBackgroundColor,
      surfaceTintColor: Colors.transparent,
      foregroundColor: base.colorScheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: base.textTheme.titleLarge,
      shape: Border(
        bottom: BorderSide(color: base.colorScheme.onSurface, width: 1.5),
      ),
    );
  }

  static TabBarThemeData _tabBarTheme(ThemeData base) {
    final muted = base.colorScheme.outline;
    final onSurface = base.colorScheme.onSurface;
    return TabBarThemeData(
      labelStyle: base.textTheme.labelMedium,
      unselectedLabelStyle: base.textTheme.labelMedium?.copyWith(color: muted),
      labelColor: onSurface,
      unselectedLabelColor: muted,
      indicatorColor: onSurface,
      dividerColor: Colors.transparent,
    );
  }

  /// NavigationBar: paper background matching the scaffold, chunky ink rule
  /// along the top edge (mirroring the AppBar), primary-coloured indicator +
  /// label for the selected destination, and faded ink for unselected tabs.
  /// The Material 3 tap-highlight is suppressed — the paper-cutout look
  /// prefers a clean surface without ripple/tint overlays.
  static NavigationBarThemeData _navigationBarTheme(ThemeData base) {
    final colors = base.colorScheme;
    // `outline` carries ink3 after the ColorScheme override in _buildLight.
    final unselected = colors.outline;
    return NavigationBarThemeData(
      backgroundColor: base.scaffoldBackgroundColor,
      surfaceTintColor: Colors.transparent,
      // No pill behind the selected icon — the primary-coloured icon + label
      // carry the selected state on their own.
      indicatorColor: Colors.transparent,
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      elevation: 0,
      height: 64,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        const base0 = TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
        );
        if (states.contains(WidgetState.selected)) {
          return base0.copyWith(color: colors.primary);
        }
        return base0.copyWith(color: unselected);
      }),
      iconTheme: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return IconThemeData(color: colors.primary);
        }
        return IconThemeData(color: unselected);
      }),
      // Top hairline rule: the NavigationBar ships as a Material with its own
      // shape, so we wrap with a decoration — but NavigationBarThemeData
      // doesn't expose shape. The AppShell adds a Border on the wrapper
      // Container instead (see app_shell.dart).
    );
  }

  /// NavigationRail: use the primary brand colour for the selected route,
  /// with sufficient contrast inside the selected indicator.
  static NavigationRailThemeData _navigationRailTheme(ThemeData base) {
    final colors = base.colorScheme;
    return NavigationRailThemeData(
      indicatorColor: colors.primary,
      selectedIconTheme: IconThemeData(color: colors.onPrimary),
      selectedLabelTextStyle: base.textTheme.labelLarge?.copyWith(
        color: colors.primary,
      ),
    );
  }

  static List<ThemeExtension<dynamic>> _extensions(
    ColorScheme scheme, {
    bool dark = false,
  }) {
    if (dark) {
      return <ThemeExtension<dynamic>>[
        const SpacingTheme(),
        const RadiusTheme(),
        const DurationTheme(),
        const BrandShadowTheme(
          drop: [BoxShadow(color: Color(0xFF090807), offset: Offset(6, 6))],
          dropSm: [
            BoxShadow(color: Color(0xFF090807), offset: Offset(3, 3)),
          ],
          dropLg: [
            BoxShadow(color: Color(0xFF090807), offset: Offset(10, 10)),
          ],
          paper1: [
            BoxShadow(color: Color(0x52090807), offset: Offset(0, 2)),
            BoxShadow(
              color: Color(0x3D090807),
              offset: Offset(0, 8),
              blurRadius: 20,
            ),
          ],
          paper2: [
            BoxShadow(
              color: Color(0x66090807),
              offset: Offset(0, 20),
              blurRadius: 40,
            ),
          ],
        ),
        _darkSwatches,
        const SemanticColorsTheme(
          error: BrandColors.red,
          warning: BrandColors.butter,
          success: Color(0xFF9EBC68),
          info: _darkCobalt,
          errorSurface: Color(0xFF491B18),
          warningSurface: Color(0xFF493D19),
          successSurface: Color(0xFF253318),
          infoSurface: Color(0xFF18285D),
        ),
      ];
    }
    return <ThemeExtension<dynamic>>[
      const SpacingTheme(),
      const RadiusTheme(),
      const DurationTheme(),
      const BrandShadowTheme(),
      const BrandSwatchTheme(),
      const SemanticColorsTheme(
        error: BrandColors.red,
        warning: BrandColors.butter,
        success: BrandColors.moss,
        info: BrandColors.cobalt,
        errorSurface: BrandColors.redSoft,
        warningSurface: BrandColors.butter,
        successSurface: BrandColors.moss,
        infoSurface: BrandColors.cobaltSoft,
      ),
    ];
  }
}
