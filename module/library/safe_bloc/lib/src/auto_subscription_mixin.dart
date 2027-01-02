import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

/// Cancels the subscriptions of a bloc when it closes. Pass each one to
/// [addSubscription].
mixin AutoSubscriptionMixin<S> on BlocBase<S> {
  final List<StreamSubscription> _subscriptions = [];

  /// Set when [close] starts: [isClosed] stays false while it cancels.
  bool _closing = false;

  @override
  Future<void> close() async {
    _closing = true;
    try {
      await Future.wait(_subscriptions.map((e) => e.cancel()));
    } finally {
      // A cancel that fails must not leave the bloc open (#380).
      _subscriptions.clear();
      await super.close();
    }
  }

  /// Tracks [subscription], or cancels it at once when the bloc is closing or
  /// closed.
  void addSubscription(StreamSubscription subscription) {
    if (_closing || isClosed) {
      subscription.cancel();
      return;
    }
    _subscriptions.add(subscription);
  }
}
