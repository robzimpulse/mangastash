// QueueScreen: the jobs, and a page that says that there are none (#372).
//
// Run with: fvm flutter test test/src/queue_screen/queue_screen_test.dart
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:rxdart/rxdart.dart';
import 'package:ui_common/ui_common.dart';
import 'package:ui_more/src/queue_screen/queue_screen.dart';

class _MockListenJobUseCase extends Mock implements ListenJobUseCase {}

class _MockCancelJobUseCase extends Mock implements CancelJobUseCase {}

void main() {
  testWidgets('shows the jobs, then the empty page', (tester) async {
    final jobs = BehaviorSubject.seeded([
      const JobModel(id: 1, type: JobTypeEnum.downloadChapter),
      const JobModel(id: 2, type: JobTypeEnum.downloadChapter),
    ]);
    final listenJobUseCase = _MockListenJobUseCase();
    when(() => listenJobUseCase.jobs).thenAnswer((_) => jobs);
    when(
      () => listenJobUseCase.ongoingJobId,
    ).thenAnswer((_) => BehaviorSubject.seeded(1));
    when(
      () => listenJobUseCase.upcomingJobLength,
    ).thenAnswer((_) => BehaviorSubject.seeded(1));
    final cancelJobUseCase = _MockCancelJobUseCase();
    await tester.pumpWidget(
      MaterialApp(
        home: QueueScreen(
          listenJobUseCase: listenJobUseCase,
          cancelJobUseCase: cancelJobUseCase,
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(ListTile), findsNWidgets(2));
    expect(find.text('Empty Data'), findsNothing);

    // The running job cannot be cancelled.
    await tester.tap(find.byIcon(Icons.cancel_outlined));
    verify(() => cancelJobUseCase.cancelJob(id: 2)).called(1);

    jobs.add(const []);
    await tester.idle();
    await tester.pump();
    expect(find.byType(ListTile), findsNothing);
    expect(find.text('Empty Data'), findsOneWidget);
  });
}
