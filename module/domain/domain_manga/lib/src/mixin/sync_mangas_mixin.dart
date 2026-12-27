import 'package:core_analytics/core_analytics.dart';
import 'package:core_storage/core_storage.dart';
import 'package:entity_manga/entity_manga.dart';

import '../extension/data_scrapped_extension.dart';

mixin SyncMangasMixin {
  /// Stores [values] through [dao], and returns the stored titles.
  ///
  /// Set [tagsComplete] when each title carries all of its genres, so that the
  /// genres that its source removed are removed here too (#327).
  Future<List<Manga>> sync({
    required MangaDao dao,
    required List<Manga> values,
    required LogBox logBox,
    bool tagsComplete = false,
  }) async {
    final stopwatch = Stopwatch()..start();

    final results = await dao.adds(
      values: {
        for (final value in values)
          value.adjust().toDrift: [
            ...?value.tags?.map((e) => e.adjust().name).nonNulls,
          ],
      },
      tagsComplete: tagsComplete,
    );

    final data = [...results.map((e) => Manga.fromDatabase(e)).nonNulls];

    stopwatch.stop();

    logBox.log(
      'Insert & Update Manga',
      extra: {
        'before count': values.length,
        'after count': data.length,
        'before data': [...values.map((e) => e.toJson())],
        'after data': [...data.map((e) => e.toJson())],
        'duration': stopwatch.elapsed.toString(),
      },
      name: 'Sync Process',
    );

    return data;
  }
}
