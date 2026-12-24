import 'package:domain_manga/domain_manga.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:service_locator/service_locator.dart';
import 'package:ui_common/ui_common.dart';

import 'library_screen_cubit.dart';
import 'library_screen_state.dart';

/// Settings → Library: the automatic update of the library titles (#299).
/// Build it with [create].
class LibraryScreen extends StatelessWidget {
  const LibraryScreen({
    super.key,
  });

  static Widget create({
    required ServiceLocator locator,
  }) {
    return BlocProvider(
      create: (_) => LibraryScreenCubit(
        listenLibraryUpdateUseCase: locator(),
        updateLibraryUpdateUseCase: locator(),
      ),
      child: const LibraryScreen(),
    );
  }

  Widget _buildSwitch(BuildContext context, LibraryUpdateSetting setting) {
    return SwitchListTile(
      title: const Text('Update automatically'),
      subtitle: const Text(
        'Looks for new chapters when you open the app. Also uses mobile data.',
      ),
      value: setting.isEnabled,
      onChanged: context.read<LibraryScreenCubit>().changeAutomaticUpdate,
    );
  }

  Widget _buildInterval(BuildContext context, LibraryUpdateSetting setting) {
    return ListTile(
      enabled: setting.isEnabled,
      title: const Text('Update every'),
      // A ListTile fails when the trailing widget fills it, which large text
      // on a narrow screen does.
      trailing: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width / 2,
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: DropdownButton<LibraryUpdateInterval>(
            value: setting.interval,
            // As high as the text; the default cuts large text.
            itemHeight: null,
            items: [
              for (final interval in LibraryUpdateInterval.values)
                DropdownMenuItem(value: interval, child: Text(interval.label)),
            ],
            onChanged: !setting.isEnabled
                ? null
                : (value) {
                    if (value == null) return;
                    context.read<LibraryScreenCubit>().changeInterval(value);
                  },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ScaffoldScreen(
      appBar: AppBar(title: const Text('Library')),
      body: CustomScrollView(
        slivers: [
          MultiSliver(
            pushPinnedChildren: true,
            children: [
              SliverPinnedHeader(
                child: Container(
                  padding: const EdgeInsets.all(16),
                  color: Theme.of(context).cardColor,
                  child: Text(
                    'Global Update',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: BlocBuilder<LibraryScreenCubit, LibraryScreenState>(
                  builder: (context, state) => Column(
                    children: [
                      _buildSwitch(context, state.setting),
                      _buildInterval(context, state.setting),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
