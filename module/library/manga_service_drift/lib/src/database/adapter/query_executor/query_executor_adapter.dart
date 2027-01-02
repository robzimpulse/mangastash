import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

QueryExecutor queryExecutor({
  required String name,
  required DriftNativeOptions ioOptions,
  Uint8List? Function()? restoredDb,
  void Function()? onRestored,
}) {
  throw UnimplementedError('Query executor is not supported');
}
