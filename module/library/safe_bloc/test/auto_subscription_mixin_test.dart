import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:safe_bloc/safe_bloc.dart';

/// A minimal cubit using [AutoSubscriptionMixin].
class _Cubit extends Cubit<int> with AutoSubscriptionMixin {
  _Cubit() : super(0);
}

void main() {
  group('AutoSubscriptionMixin', () {
    test('a subscription added after close is cancelled', () async {
      final cubit = _Cubit();
      final controller = StreamController<int>();
      await cubit.close();

      cubit.addSubscription(controller.stream.listen((_) {}));

      expect(controller.hasListener, isFalse);
    });

    test('a subscription added while closing is cancelled', () async {
      final cubit = _Cubit();
      final controller = StreamController<int>();

      final closed = cubit.close();
      cubit.addSubscription(controller.stream.listen((_) {}));
      await closed;

      expect(controller.hasListener, isFalse);
    });

    test('a cancel that fails still closes the cubit (#380)', () async {
      final cubit = _Cubit();
      final broken = StreamController<int>(
        onCancel: () => throw StateError('no cancel'),
      );
      final other = StreamController<int>();
      cubit.addSubscription(broken.stream.listen((_) {}));
      cubit.addSubscription(other.stream.listen((_) {}));

      await expectLater(cubit.close(), throwsStateError);

      expect(cubit.isClosed, isTrue);
      expect(other.hasListener, isFalse);
    });
  });
}
