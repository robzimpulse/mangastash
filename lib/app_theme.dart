import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter/material.dart';

/// Brand palette, sampled from the app mark.
///
/// [navy] is the background of the mark and the dark theme's canvas, [cyan]
/// the mark itself, and [teal] a darkened cyan that keeps light-mode text
/// readable on white surfaces.
abstract final class BrandColors {
  /// Dark background of the brand mark; the dark theme's canvas.
  static const Color navy = Color(0xFF0B1527);

  /// Bright mark colour; the dark theme's primary.
  static const Color cyan = Color(0xFF01DEF9);

  /// Darkened cyan for light mode (6.4:1 on white).
  static const Color teal = Color(0xFF00677F);

  /// Soft cyan; the dark theme's secondary, readable on [navy].
  static const Color lightTeal = Color(0xFF6FC3DA);

  /// Deep cyan; the dark theme's tonal pill, under white text.
  static const Color deepTeal = Color(0xFF00485A);

  /// Pale navy; the light theme's tonal pill, under [navy] text.
  static const Color mist = Color(0xFFBFD0DF);
}

/// The light theme, built on [BrandColors.teal] with a navy secondary.
///
/// Every text-on-colour pair passes WCAG AA (see `test/app_theme_test.dart`).
ThemeData appLightTheme() {
  // taken from https://rydmike.com/flexcolorscheme/themesplayground-latest/
  return FlexThemeData.light(
    colors: FlexSchemeColor.from(
      primary: BrandColors.teal,
      secondary: BrandColors.navy,
      secondaryContainer: BrandColors.mist,
      brightness: Brightness.light,
    ),
    onSecondaryContainer: BrandColors.navy,
    surfaceMode: FlexSurfaceMode.levelSurfacesLowScaffold,
    blendLevel: 7,
    subThemesData: const FlexSubThemesData(
      blendOnLevel: 10,
      blendOnColors: false,
      useMaterial3Typography: true,
      useM2StyleDividerInM3: true,
      alignedDropdown: true,
      useInputDecoratorThemeInDialogs: true,
      inputDecoratorUnfocusedHasBorder: false,
      inputDecoratorFocusedHasBorder: false,
      appBarBackgroundSchemeColor: SchemeColor.primary,
      outlinedButtonRadius: 8,
    ),
    visualDensity: FlexColorScheme.comfortablePlatformDensity,
    useMaterial3: true,
    swapLegacyOnMaterial3: true,
  );
}

/// The dark theme, built on [BrandColors.cyan] over [BrandColors.navy].
///
/// Every text-on-colour pair passes WCAG AA (see `test/app_theme_test.dart`).
ThemeData appDarkTheme() {
  // FlexColorScheme raises surfaces from neutral greys, which the cyan blend
  // turns green-black against the navy canvas; raise them from navy instead.
  final colorScheme = FlexColorScheme.dark(
    colors: FlexSchemeColor.from(
      primary: BrandColors.cyan,
      secondary: BrandColors.lightTeal,
      secondaryContainer: BrandColors.deepTeal,
      brightness: Brightness.dark,
    ),
    onSecondaryContainer: Colors.white,
    useMaterial3: true,
    swapLegacyOnMaterial3: true,
  ).toScheme.copyWith(
        surface: BrandColors.navy,
        surfaceContainerLowest: BrandColors.navy,
        surfaceContainerLow: _raisedNavy(0.03),
        surfaceContainer: _raisedNavy(0.06),
        surfaceContainerHigh: _raisedNavy(0.09),
        surfaceContainerHighest: _raisedNavy(0.13),
      );
  // taken from https://rydmike.com/flexcolorscheme/themesplayground-latest/
  return FlexThemeData.dark(
    colorScheme: colorScheme,
    // Exempts the bars and canvas from the blend below.
    surface: BrandColors.navy,
    scaffoldBackground: BrandColors.navy,
    surfaceMode: FlexSurfaceMode.levelSurfacesLowScaffold,
    blendLevel: 13,
    tabBarStyle: FlexTabBarStyle.forAppBar,
    subThemesData: const FlexSubThemesData(
      blendOnLevel: 20,
      useMaterial3Typography: true,
      useM2StyleDividerInM3: true,
      alignedDropdown: true,
      useInputDecoratorThemeInDialogs: true,
      inputDecoratorUnfocusedHasBorder: false,
      inputDecoratorFocusedHasBorder: false,
      outlinedButtonRadius: 8,
    ),
    visualDensity: FlexColorScheme.comfortablePlatformDensity,
    useMaterial3: true,
    swapLegacyOnMaterial3: true,
  );
}

/// [BrandColors.navy] lightened by [amount] (0 to 1) for a raised surface.
Color _raisedNavy(double amount) {
  return Color.lerp(BrandColors.navy, Colors.white, amount)!;
}
