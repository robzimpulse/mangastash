import 'package:safe_bloc/safe_bloc.dart';
import 'package:service_locator/service_locator.dart';
import 'package:ui_common/ui_common.dart';

import 'security_screen_cubit.dart';
import 'security_screen_state.dart';

/// Settings → Security: the app lock (#301). Build it with [create], and only
/// where `AppLock.isSupported` is true.
class SecurityScreen extends StatelessWidget {
  const SecurityScreen({super.key});

  static Widget create({required ServiceLocator locator}) {
    return BlocProvider(
      create: (_) => SecurityScreenCubit(
        listenAppLockUseCase: locator(),
        updateAppLockUseCase: locator(),
      ),
      child: const SecurityScreen(),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ScaffoldScreen(
      appBar: AppBar(title: const Text('Security')),
      body: BlocBuilder<SecurityScreenCubit, SecurityScreenState>(
        builder: (context, state) => AdaptivePhysicListView(
          children: [
            SwitchListTile(
              title: const Text('App lock'),
              subtitle: Text(
                state.canLock
                    ? 'Asks for fingerprint, face or phone passcode when you '
                          'open Mangastash, and hides it in the app switcher.'
                    : 'Set a passcode on this device first.',
              ),
              value: state.isEnabled,
              // Without a passcode it can only be turned off.
              onChanged: state.canLock || state.isEnabled
                  ? context.read<SecurityScreenCubit>().changeAppLock
                  : null,
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                "The lock hides the app's screens. It does not encrypt the "
                'library or the backups.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
