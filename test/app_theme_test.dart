// Contrast (WCAG AA) checks for the brand theme.
//
// Run with: fvm flutter test test/app_theme_test.dart
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mangastash/app_theme.dart';

/// WCAG 2.x contrast ratio between two opaque colours.
double contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  return (max(la, lb) + 0.05) / (min(la, lb) + 0.05);
}

void main() {
  group('light theme', () {
    test('uses brand teal', () {
      expect(appLightTheme().colorScheme.primary, BrandColors.teal);
    });

    test('text pairs pass AA', () {
      final scheme = appLightTheme().colorScheme;
      expect(
        contrast(scheme.onPrimary, scheme.primary),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(scheme.primary, scheme.surface),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(scheme.onSurface, scheme.surface),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('outlined buttons, secondary and tonal pills are readable', () {
      final theme = appLightTheme();
      final scheme = theme.colorScheme;
      final outlined =
          theme.outlinedButtonTheme.style?.foregroundColor?.resolve({}) ??
          scheme.primary;
      expect(contrast(outlined, scheme.surface), greaterThanOrEqualTo(4.5));
      expect(contrast(outlined, theme.cardColor), greaterThanOrEqualTo(4.5));
      expect(
        contrast(scheme.secondary, scheme.surface),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(scheme.onSecondary, scheme.secondary),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(scheme.onSecondaryContainer, scheme.secondaryContainer),
        greaterThanOrEqualTo(4.5),
      );
      // The pill itself must stand out; its text alone passed on a black pill.
      expect(
        contrast(scheme.secondaryContainer, scheme.surface),
        greaterThanOrEqualTo(1.4),
      );
    });
  });

  group('dark theme', () {
    test('uses brand cyan on navy', () {
      final theme = appDarkTheme();
      expect(theme.colorScheme.primary, BrandColors.cyan);
      expect(theme.scaffoldBackgroundColor, BrandColors.navy);
    });

    test('bars match the navy canvas and raised surfaces keep its hue', () {
      final theme = appDarkTheme();
      final scheme = theme.colorScheme;
      expect(theme.appBarTheme.backgroundColor, BrandColors.navy);
      expect(theme.bottomNavigationBarTheme.backgroundColor, BrandColors.navy);
      final surfaces = {
        'containerLow': scheme.surfaceContainerLow,
        'container': scheme.surfaceContainer,
        'containerHigh': scheme.surfaceContainerHigh,
        'containerHighest': scheme.surfaceContainerHighest,
        'card': theme.cardColor,
      };
      for (final MapEntry(:key, :value) in surfaces.entries) {
        final hue = HSLColor.fromColor(value).hue;
        final navyHue = HSLColor.fromColor(BrandColors.navy).hue;
        expect(hue, closeTo(navyHue, 15), reason: '$key $value');
        expect(
          contrast(scheme.onSurface, value),
          greaterThanOrEqualTo(4.5),
          reason: '$key $value',
        );
      }
    });

    test('text pairs pass AA', () {
      final scheme = appDarkTheme().colorScheme;
      expect(
        contrast(scheme.onPrimary, scheme.primary),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(scheme.primary, scheme.surface),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(scheme.onSurface, scheme.surface),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('outlined buttons, secondary and tonal pills are readable', () {
      final theme = appDarkTheme();
      final scheme = theme.colorScheme;
      final outlined =
          theme.outlinedButtonTheme.style?.foregroundColor?.resolve({}) ??
          scheme.primary;
      expect(contrast(outlined, scheme.surface), greaterThanOrEqualTo(4.5));
      expect(contrast(outlined, theme.cardColor), greaterThanOrEqualTo(4.5));
      expect(
        contrast(scheme.secondary, scheme.surface),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(scheme.onSecondary, scheme.secondary),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(scheme.onSecondaryContainer, scheme.secondaryContainer),
        greaterThanOrEqualTo(4.5),
      );
      // The pill itself must stand out; its text alone passed on a black pill.
      expect(
        contrast(scheme.secondaryContainer, scheme.surface),
        greaterThanOrEqualTo(1.4),
      );
    });
  });
}
