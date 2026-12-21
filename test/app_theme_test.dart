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
  });

  group('dark theme', () {
    test('uses brand cyan on navy', () {
      final theme = appDarkTheme();
      expect(theme.colorScheme.primary, BrandColors.cyan);
      expect(theme.scaffoldBackgroundColor, BrandColors.navy);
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
  });
}
