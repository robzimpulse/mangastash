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
  });
}
