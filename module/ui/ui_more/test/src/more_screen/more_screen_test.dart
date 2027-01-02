// MoreScreen: the version under the name of the app (#372).
//
// Run with: fvm flutter test test/src/more_screen/more_screen_test.dart
import 'package:core_environment/core_environment.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:ui_common/ui_common.dart';
import 'package:ui_more/src/more_screen/more_screen.dart';
import 'package:ui_more/src/more_screen/more_screen_cubit.dart';
import 'package:ui_more/src/more_screen/more_screen_state.dart';

class _MockCubit extends Mock implements MoreScreenCubit {}

void main() {
  for (final (buildNumber, version) in [
    ('45', '1.2.3 (45)'),
    // The web has no build number.
    ('', '1.2.3'),
  ]) {
    testWidgets('shows the version "$version"', (tester) async {
      PackageInfo.setMockInitialValues(
        appName: 'mangastash',
        packageName: 'com.robzimpulse.mangastash',
        version: '1.2.3',
        buildNumber: buildNumber,
        buildSignature: '',
      );
      final cubit = _MockCubit();
      when(() => cubit.state).thenReturn(const MoreScreenState());
      when(() => cubit.stream).thenAnswer((_) => const Stream.empty());

      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider<MoreScreenCubit>.value(
            value: cubit,
            child: const MoreScreen(),
          ),
        ),
      );
      // The first picture comes before the version is known.
      expect(find.textContaining('null'), findsNothing);

      await tester.pump();
      expect(find.text(version), findsOneWidget);
    });
  }
}
