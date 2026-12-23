import 'package:flutter/material.dart';

import '../dao/diagnostic_dao.dart';
import '../database/database.dart';
import '../extension/nullable_generic.dart';
import '../model/diagnostic_model.dart';
import '../util/typedef.dart';

class DiagnosticScreen extends StatefulWidget {
  const DiagnosticScreen({
    super.key,
    required this.database,
    this.mangaBuilder,
    this.chapterBuilder,
    this.tagBuilder,
    this.orphanChapterBuilder,
    this.orphanImageBuilder,
    this.chapterGapBuilder,
  });

  final AppDatabase database;

  final DiagnosticWidgetBuilder<DuplicatedMangaKey, MangaDrift>? mangaBuilder;
  final DiagnosticWidgetBuilder<DuplicatedChapterKey, ChapterDrift>?
  chapterBuilder;
  final DiagnosticWidgetBuilder<DuplicatedTagKey, TagDrift>? tagBuilder;
  final DriftWidgetBuilder<ChapterDrift>? orphanChapterBuilder;
  final DriftWidgetBuilder<ImageDrift>? orphanImageBuilder;
  final DriftWidgetBuilder<IncompleteManga>? chapterGapBuilder;

  @override
  State<DiagnosticScreen> createState() => _DiagnosticScreenState();
}

class _DiagnosticScreenState extends State<DiagnosticScreen> {
  late final DiagnosticDao _diagnosticDao = DiagnosticDao(widget.database);

  late final _menus = <String, WidgetBuilder>{
    'Chapter Gap': (context) {
      return StreamBuilder(
        stream: _diagnosticDao.chapterGapStream,
        builder: (context, snapshot) {
          final data = snapshot.data;
          final error = snapshot.error;

          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (error != null) {
            return Center(child: Text(error.toString()));
          }

          if (data == null || data.isEmpty) {
            return const Center(child: Text('No Data'));
          }

          return ListView.builder(
            itemCount: data.length,
            itemBuilder: (context, index) {
              final value = data.elementAtOrNull(index);
              if (value == null) return null;
              final view = widget.chapterGapBuilder?.call(value);
              return view.or(
                ExpansionTile(
                  title: Text('${value.manga?.title}'),
                  subtitle: Text('${value.manga?.source}'),
                  children: [
                    for (final range in value.ranges)
                      ListTile(
                        title: Text(
                          'Range: ${range.chapterStart} - ${range.chapterEnd}',
                        ),
                        subtitle: Text(
                          'Estimated Missing Count: ${range.estimatedMissingCount}',
                        ),
                      ),
                  ],
                ),
              );
            },
          );
        },
      );
    },
    'Duplicated Manga': (context) {
      return StreamBuilder(
        stream: _diagnosticDao.duplicateMangaStream,
        builder: (context, snapshot) {
          final data = snapshot.data?.entries;
          final error = snapshot.error;

          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (error != null) {
            return Center(child: Text(error.toString()));
          }

          if (data == null || data.isEmpty) {
            return const Center(child: Text('No Data'));
          }

          return ListView.builder(
            itemCount: data.length,
            itemBuilder: (context, index) {
              final value = data.elementAtOrNull(index);
              if (value == null) return null;
              final view = widget.mangaBuilder?.call(value);
              return view.or(
                ExpansionTile(
                  title: Text('${value.key.title}'),
                  subtitle: Text('${value.key.source}'),
                  children: [
                    for (final child in value.value)
                      ListTile(title: Text(child.webUrl ?? '-')),
                  ],
                ),
              );
            },
          );
        },
      );
    },
    'Duplicated Chapter': (context) {
      return StreamBuilder(
        stream: _diagnosticDao.duplicateChapterStream,
        builder: (context, snapshot) {
          final data = snapshot.data?.entries;
          final error = snapshot.error;

          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (error != null) {
            return Center(child: Text(error.toString()));
          }

          if (data == null || data.isEmpty) {
            return const Center(child: Text('No Data'));
          }

          return ListView.builder(
            itemCount: data.length,
            itemBuilder: (context, index) {
              final value = data.elementAtOrNull(index);
              if (value == null) return null;
              final view = widget.chapterBuilder?.call(value);
              return view.or(
                ExpansionTile(
                  title: Text('${value.key.manga?.title}'),
                  subtitle: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Chapter: ${value.key.chapter}'),
                      Text('Volume: ${value.key.volume ?? '-'}'),
                      Text('Language: ${value.key.translatedLanguage ?? '-'}'),
                      Text('Group: ${value.key.scanlationGroup ?? '-'}'),
                      Text('Source: ${value.key.manga?.source}'),
                    ],
                  ),
                  children: [
                    for (final child in value.value)
                      ListTile(title: Text(child.id)),
                  ],
                ),
              );
            },
          );
        },
      );
    },
    'Duplicated Tag': (context) {
      return StreamBuilder(
        stream: _diagnosticDao.duplicateTagStream,
        builder: (context, snapshot) {
          final data = snapshot.data?.entries;
          final error = snapshot.error;

          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (error != null) {
            return Center(child: Text(error.toString()));
          }

          if (data == null || data.isEmpty) {
            return const Center(child: Text('No Data'));
          }

          return ListView.builder(
            itemCount: data.length,
            itemBuilder: (context, index) {
              final value = data.elementAtOrNull(index);
              if (value == null) return null;
              final view = widget.tagBuilder?.call(value);
              return view.or(
                ExpansionTile(
                  title: Text('Name: ${value.key.name}'),
                  subtitle: Text('Source: ${value.key.source}'),
                  children: [
                    for (final child in value.value)
                      ListTile(title: Text(child.tagId ?? '-')),
                  ],
                ),
              );
            },
          );
        },
      );
    },
    'Orphaned Chapter': (context) {
      return StreamBuilder(
        stream: _diagnosticDao.orphanChapterStream,
        builder: (context, snapshot) {
          final data = snapshot.data;
          final error = snapshot.error;

          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (error != null) {
            return Center(child: Text(error.toString()));
          }

          if (data == null || data.isEmpty) {
            return const Center(child: Text('No Data'));
          }

          return ListView.builder(
            itemCount: data.length,
            itemBuilder: (context, index) {
              final value = data.elementAtOrNull(index);
              if (value == null) return null;
              final view = widget.orphanChapterBuilder?.call(value);
              return view.or(
                ListTile(
                  title: Text('Chapter: ${value.chapter}'),
                  subtitle: Text('Url: ${value.webUrl}'),
                ),
              );
            },
          );
        },
      );
    },
    'Orphaned Image': (context) {
      return StreamBuilder(
        stream: _diagnosticDao.orphanImageStream,
        builder: (context, snapshot) {
          final data = snapshot.data;
          final error = snapshot.error;

          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }

          if (error != null) {
            return Center(child: Text(error.toString()));
          }

          if (data == null || data.isEmpty) {
            return const Center(child: Text('No Data'));
          }

          return ListView.builder(
            itemCount: data.length,
            itemBuilder: (context, index) {
              final value = data.elementAtOrNull(index);
              if (value == null) return null;
              final view = widget.orphanImageBuilder?.call(value);
              return view.or(
                ListTile(
                  title: Text('Chapter ID: ${value.chapterId}'),
                  subtitle: Text('Source: ${value.webUrl}'),
                ),
              );
            },
          );
        },
      );
    },
  };

  /// Shows what the cleanup deletes and runs it when the user agrees.
  /// A failure is shown as a message; nothing is deleted then.
  Future<void> _cleanUp() async {
    try {
      final summary = await _diagnosticDao.cleanupSummary;
      if (!mounted) return;

      if (summary.isEmpty) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Nothing to delete')));
        return;
      }

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) {
          return AlertDialog(
            title: const Text('Clean up database'),
            content: Text(
              'Delete ${summary.duplicateChapters} duplicate chapters, '
              '${summary.duplicateTags} duplicate tags, '
              '${summary.orphanChapters} chapters without a manga and '
              '${summary.orphanImages} images without a chapter? '
              'The best copy of each duplicate stays. '
              'Duplicate manga are not deleted.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Delete'),
              ),
            ],
          );
        },
      );
      if (!mounted || confirmed != true) return;

      await _diagnosticDao.cleanup();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Failed to clean up: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return DefaultTabController(
      length: _menus.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Database Diagnostic'),
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: theme.appBarTheme.foregroundColor,
            unselectedLabelColor: theme.appBarTheme.foregroundColor,
            tabs: [..._menus.entries.map((e) => Tab(text: e.key))],
          ),
          actions: [
            IconButton(
              onPressed: _cleanUp,
              icon: const Icon(Icons.delete),
            ),
          ],
        ),
        body: TabBarView(
          children: [..._menus.entries.map((e) => e.value(context))],
        ),
      ),
    );
  }
}
