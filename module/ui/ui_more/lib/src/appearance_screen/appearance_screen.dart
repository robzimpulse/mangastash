import 'package:core_environment/core_environment.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:service_locator/service_locator.dart';
import 'package:ui_common/ui_common.dart';

import 'appearance_screen_cubit.dart';
import 'appearance_screen_state.dart';

class AppearanceScreen extends StatelessWidget {
  const AppearanceScreen({super.key});

  static Widget create({required ServiceLocator locator}) {
    return BlocProvider(
      create: (_) {
        return AppearanceScreenCubit(
          updateThemeUseCase: locator(),
          listenThemeUseCase: locator(),
          updateDateDisplayUseCase: locator(),
          listenDateDisplayUseCase: locator(),
        );
      },
      child: const AppearanceScreen(),
    );
  }

  AppearanceScreenCubit? _cubit(BuildContext context) {
    return context.mounted ? context.read() : null;
  }

  BlocBuilder _builder({
    required BlocWidgetBuilder<AppearanceScreenState> builder,
    BlocBuilderCondition<AppearanceScreenState>? buildWhen,
  }) {
    return BlocBuilder<AppearanceScreenCubit, AppearanceScreenState>(
      buildWhen: buildWhen,
      builder: builder,
    );
  }

  Widget _buildThemeMenu(BuildContext context) {
    return MultiSliver(
      pushPinnedChildren: true,
      children: [
        SliverPinnedHeader(
          child: Container(
            padding: const EdgeInsets.all(16),
            color: Theme.of(context).cardColor,
            child: Text(
              'Theme',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: _builder(
            buildWhen: (prev, curr) => prev.isDarkMode != curr.isDarkMode,
            builder: (_, state) {
              return SwitchListTile(
                title: Text('${state.isDarkMode ? 'Lights' : 'Dark'} Mode'),
                value: state.isDarkMode,
                onChanged: (value) => _cubit(context)?.changeDarkMode(value),
                secondary: SizedBox(
                  height: double.infinity,
                  child: Icon(
                    state.isDarkMode
                        ? Icons.lightbulb_outline
                        : Icons.lightbulb_sharp,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildTimestampMenu(BuildContext context) {
    return MultiSliver(
      pushPinnedChildren: true,
      children: [
        SliverPinnedHeader(
          child: Container(
            padding: const EdgeInsets.all(16),
            color: Theme.of(context).cardColor,
            child: Text(
              'Timestamp Format',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: _builder(
            buildWhen: (prev, curr) => prev.dateDisplay != curr.dateDisplay,
            builder: (_, state) {
              return SwitchListTile(
                title: const Text('Relative timestamps'),
                value: state.dateDisplay.isRelative,
                onChanged: (value) {
                  _cubit(context)?.changeRelativeTimestamps(value);
                },
              );
            },
          ),
        ),
        SliverToBoxAdapter(
          child: _builder(
            buildWhen: (prev, curr) => prev.dateDisplay != curr.dateDisplay,
            builder: (_, state) {
              final today = DateTime.now();
              final isRelative = state.dateDisplay.isRelative;
              return ListTile(
                enabled: !isRelative,
                title: const Text('Date format'),
                // A ListTile fails when the trailing widget fills it, which
                // large text on a narrow screen does.
                trailing: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width / 2,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: DropdownButton<DateDisplayFormat>(
                      value: state.dateDisplay.format,
                      // As high as the text; the default cuts large text.
                      itemHeight: null,
                      items: [
                        for (final format in DateDisplayFormat.values)
                          DropdownMenuItem(
                            value: format,
                            child: Text(format.format(today)),
                          ),
                      ],
                      onChanged: isRelative
                          ? null
                          : (value) {
                              if (value == null) return;
                              _cubit(context)?.changeDateFormat(value);
                            },
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildDisplayMenu(BuildContext context) {
    final resolution = MediaQuery.sizeOf(context);
    final breakpoint = ResponsiveBreakpoints.of(context).breakpoint;
    return MultiSliver(
      pushPinnedChildren: true,
      children: [
        SliverPinnedHeader(
          child: Container(
            padding: const EdgeInsets.all(16),
            color: Theme.of(context).cardColor,
            child: Text(
              'Display',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: ListTile(
            title: const Text('Current Resolution'),
            subtitle: Text('${breakpoint.name}'),
            trailing: Text('${resolution.width} x ${resolution.height}'),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ScaffoldScreen(
      appBar: AppBar(title: const Text('Appearance Screen')),
      body: CustomScrollView(
        slivers: [
          _buildThemeMenu(context),
          _buildDisplayMenu(context),
          _buildTimestampMenu(context),
        ],
      ),
    );
  }
}
