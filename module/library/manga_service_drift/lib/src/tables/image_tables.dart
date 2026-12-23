import 'package:drift/drift.dart';

import '../mixin/auto_id.dart';
import '../mixin/auto_timestamp_table.dart';

@DataClassName('ImageDrift')
class ImageTables extends Table with AutoTimestampTable, AutoTextIdTable {
  IntColumn get order => integer().named('order')();

  TextColumn get chapterId => text().named('chapter_id')();

  TextColumn get webUrl => text().named('web_url')();

  @override
  Set<Column<Object>>? get primaryKey => {id};

  @override
  List<Set<Column<Object>>>? get uniqueKeys => [
    // A page is its position in a chapter: the same url may repeat, within a
    // chapter or across chapters (#258).
    {chapterId, order},
  ];

  @override
  List<String> get customConstraints => [
    'FOREIGN KEY (chapter_id) REFERENCES chapter_tables (id) ON DELETE CASCADE',
  ];
}
