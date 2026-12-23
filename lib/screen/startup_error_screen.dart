import 'package:ui_common/ui_common.dart';

import '../app_theme.dart';

/// Shown when startup fails, before the app, its router and its theme exist.
///
/// It brings its own [MaterialApp], so it can be the root of the widget tree
/// (#257). Pass it to `WrapperScreen.errorScreenBuilder`, with [onTapRetry]
/// calling `WrapperScreen.restart`.
class StartupErrorScreen extends StatelessWidget {
  /// Creates the screen showing [text] above a "Retry" button.
  const StartupErrorScreen({
    super.key,
    required this.text,
    required this.onTapRetry,
  });

  /// The startup error.
  final String text;

  /// Called to run startup again.
  final VoidCallback onTapRetry;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Manga Stash',
      debugShowCheckedModeBanner: false,
      theme: appLightTheme(),
      darkTheme: appDarkTheme(),
      home: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(text, textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: onTapRetry,
                    child: const Text('Retry'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
