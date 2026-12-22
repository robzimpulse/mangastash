import 'package:flutter/services.dart';
import 'package:ui_common/ui_common.dart';

import '../app_theme.dart';

/// The first frame of the app, matching the native launch screen so there is
/// no visible jump (mark position or colour) between the two.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  /// Logical size of the mark in the native splash (see
  /// `assets/branding/render.sh`).
  static const double _markSize = 132;
  static const double _gap = 32;
  static const double _indicatorSize = 36;

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Manga Stash',
      debugShowCheckedModeBanner: false,
      // The navy canvas has no app bar to set the status bar icons.
      home: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        child: Scaffold(
          backgroundColor: BrandColors.navy,
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Balances the gap and indicator below, so the mark itself is
                // centred as in the native splash.
                SizedBox(height: _gap + _indicatorSize),
                Image(
                  image: AssetImage('assets/branding/splash_mark.png'),
                  width: _markSize,
                  height: _markSize,
                ),
                SizedBox(height: _gap),
                SizedBox.square(
                  dimension: _indicatorSize,
                  child: CircularProgressIndicator(color: BrandColors.cyan),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
