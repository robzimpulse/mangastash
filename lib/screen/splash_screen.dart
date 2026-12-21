import 'package:ui_common/ui_common.dart';

import '../app_theme.dart';

/// The first frame of the app, matching the native launch screen so there is
/// no visible jump (mark position or colour) between the two.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      title: 'Manga Stash',
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: BrandColors.navy,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Image(
                image: AssetImage('assets/branding/splash_mark.png'),
                width: 192,
                height: 192,
              ),
              SizedBox(height: 32),
              CircularProgressIndicator(color: BrandColors.cyan),
            ],
          ),
        ),
      ),
    );
  }
}
