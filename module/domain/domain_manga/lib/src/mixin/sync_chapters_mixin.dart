import 'package:core_analytics/core_analytics.dart';
import 'package:core_storage/core_storage.dart';
import 'package:entity_manga/entity_manga.dart';

mixin SyncChaptersMixin {
  Future<List<Chapter>> sync({
    required ChapterDao dao,
    required List<Chapter> values,
    required LogBox logBox,
  }) async {
    final stopwatch = Stopwatch()..start();

    final results = await dao.adds(
      values: {
        for (final value in values) value.toDrift: [...?value.images],
      },
    );

    final data = [...results.map((e) => Chapter.fromDatabase(e)).nonNulls];

    stopwatch.stop();

    logBox.log(
      'Insert & Update Chapter',
      extra: {
        'before count': values.length,
        'after count': data.length,
        'duration': stopwatch.elapsed.toString(),
      },
      name: 'Sync Process',
    );

    return data;
  }
}
