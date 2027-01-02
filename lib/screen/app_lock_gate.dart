import 'package:core_environment/core_environment.dart';
import 'package:flutter/services.dart';
import 'package:ui_common/ui_common.dart';

import '../app_theme.dart';

/// Shows the lock page instead of [child] while the app is locked, and the
/// icon alone while it is only covered (#301).
///
/// Use it as the outermost widget in the `builder` of `MaterialApp.router`:
/// there it is above every page and dialog, and it hears the back button
/// before the router does. [child] keeps its state. It starts the questions of
/// the app lock, so no question opens where this widget is missing (#366).
class AppLockGate extends StatefulWidget {
  const AppLockGate({
    super.key,
    required this.listenAppLockUseCase,
    required this.unlockAppUseCase,
    required this.child,
  });

  final ListenAppLockUseCase listenAppLockUseCase;

  final UnlockAppUseCase unlockAppUseCase;

  final Widget child;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.unlockAppUseCase.start();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back while locked leaves the app. Else it would close a hidden page.
  @override
  Future<bool> didPopRoute() async {
    if (!widget.listenAppLockUseCase.appLockStream.value.isLocked) return false;
    await SystemNavigator.pop();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final stream = widget.listenAppLockUseCase.appLockStream;
    return StreamBuilder<AppLock>(
      stream: stream,
      initialData: stream.value,
      builder: (context, snapshot) {
        final appLock = snapshot.data ?? const AppLock();
        final isHidden = appLock.isLocked || appLock.isCovered;
        return Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: appLock.isLocked,
              child: Offstage(offstage: isHidden, child: widget.child),
            ),
            if (isHidden)
              _LockPage(
                appLock: appLock,
                onTapUnlock: widget.unlockAppUseCase.unlockApp,
              ),
          ],
        );
      },
    );
  }
}

/// Looks like the launch screen, which covers the app on an iPhone: the change
/// between the two must not be visible. So the icon is in the exact centre,
/// and the texts are below it.
class _LockPage extends StatelessWidget {
  const _LockPage({required this.appLock, required this.onTapUnlock});

  final AppLock appLock;

  final VoidCallback onTapUnlock;

  /// Logical size of the mark in the launch screen (see
  /// `assets/branding/render.sh`).
  static const double _markSize = 132;

  static final ThemeData _theme = appDarkTheme();

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: _theme,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.light,
        // Without its own messenger, the Scaffold shows the messages of the app,
        // and they can name a title.
        child: ScaffoldMessenger(
          child: Scaffold(
            backgroundColor: BrandColors.navy,
            resizeToAvoidBottomInset: false,
            body: Center(
              child: Column(
                children: [
                  const Spacer(),
                  const Image(
                    image: AssetImage('assets/branding/splash_mark.png'),
                    width: _markSize,
                    height: _markSize,
                  ),
                  Expanded(
                    // A Builder, or the texts get the theme of the app, which
                    // is dark text in light mode.
                    child: appLock.isLocked
                        ? Builder(builder: _texts)
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Scrolls, because large text does not fit below the icon.
  Widget _texts(BuildContext context) {
    final message = switch (appLock.failure) {
      AppLockFailure.tooManyTries => 'Too many tries. Try again later.',
      AppLockFailure.other => 'Could not unlock. Try again.',
      null => null,
    };
    return SingleChildScrollView(
      padding:
          const EdgeInsets.all(24) +
          MediaQuery.paddingOf(context).copyWith(top: 0),
      child: Column(
        children: [
          Text(
            'Mangastash is locked',
            style: Theme.of(context).textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
          if (message != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(message, textAlign: TextAlign.center),
            ),
          const SizedBox(height: 16),
          FilledButton(onPressed: onTapUnlock, child: const Text('Unlock')),
        ],
      ),
    );
  }
}
