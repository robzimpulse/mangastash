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
      brightness: Brightness.light,
    ),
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
  // taken from https://rydmike.com/flexcolorscheme/themesplayground-latest/
  return FlexThemeData.dark(
    colors: FlexSchemeColor.from(
      primary: BrandColors.cyan,
      secondary: BrandColors.teal,
      brightness: Brightness.dark,
    ),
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
      outlinedButtonSchemeColor: SchemeColor.onPrimary,
      outlinedButtonRadius: 8,
    ),
    visualDensity: FlexColorScheme.comfortablePlatformDensity,
    useMaterial3: true,
    swapLegacyOnMaterial3: true,
  );
}
