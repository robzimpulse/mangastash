import 'dart:developer';

import 'package:core_environment/core_environment.dart';
import 'package:core_storage/core_storage.dart';
import 'package:domain_manga/domain_manga.dart';
import 'package:file/file.dart';
import 'package:flutter/foundation.dart';
import 'package:safe_bloc/safe_bloc.dart';
import 'package:service_locator/service_locator.dart';
import 'package:ui_common/ui_common.dart';

import 'data_storage_screen_cubit.dart';
import 'data_storage_screen_state.dart';

class DataStorageScreen extends StatelessWidget {
  const DataStorageScreen({
    super.key,
    required this.imageCacheManager,
    required this.fileSaverUseCase,
    required this.filePickerUseCase,
    required this.runOwnWindowUseCase,
    required this.getImageStorageSizeUseCase,
    required this.syncImageStorageUseCase,
    required this.clearImageStorageUseCase,
    this.onUpdateRootPathConfirmation,
    this.onRestoreBackupConfirmation,
    this.onDeleteBackupConfirmation,
    this.onClearImageCacheConfirmation,
    this.onClearImageStorageConfirmation,
  });

  final ImagesCacheManager imageCacheManager;

  final FileSaverUseCase fileSaverUseCase;

  final FilePickerUseCase filePickerUseCase;

  /// For the share and file windows, so that they do not lock the app (#301).
  final RunOwnWindowUseCase runOwnWindowUseCase;

  final GetImageStorageSizeUseCase getImageStorageSizeUseCase;

  final SyncImageStorageUseCase syncImageStorageUseCase;

  final ClearImageStorageUseCase clearImageStorageUseCase;

  final AsyncValueGetter<bool?>? onUpdateRootPathConfirmation;

  final AsyncValueGetter<bool?>? onRestoreBackupConfirmation;

  final AsyncValueGetter<bool?>? onDeleteBackupConfirmation;

  final AsyncValueGetter<bool?>? onClearImageCacheConfirmation;

  final AsyncValueGetter<bool?>? onClearImageStorageConfirmation;

  static Widget create({
    required ServiceLocator locator,
    required AsyncValueGetter<bool?>? onUpdateRootPathConfirmation,
    required AsyncValueGetter<bool?>? onRestoreBackupConfirmation,
    required AsyncValueGetter<bool?>? onDeleteBackupConfirmation,
    required AsyncValueGetter<bool?>? onClearImageCacheConfirmation,
    required AsyncValueGetter<bool?>? onClearImageStorageConfirmation,
  }) {
    return BlocProvider(
      create: (context) {
        return DataStorageScreenCubit(
          backupDatabaseUseCase: locator(),
          restoreDatabaseUseCase: locator(),
          getBackupPathUseCase: locator(),
        )..refreshListBackup();
      },
      child: DataStorageScreen(
        getImageStorageSizeUseCase: locator(),
        syncImageStorageUseCase: locator(),
        clearImageStorageUseCase: locator(),
        fileSaverUseCase: locator(),
        filePickerUseCase: locator(),
        runOwnWindowUseCase: locator(),
        imageCacheManager: locator(),
        onUpdateRootPathConfirmation: onUpdateRootPathConfirmation,
        onRestoreBackupConfirmation: onRestoreBackupConfirmation,
        onDeleteBackupConfirmation: onDeleteBackupConfirmation,
        onClearImageCacheConfirmation: onClearImageCacheConfirmation,
        onClearImageStorageConfirmation: onClearImageStorageConfirmation,
      ),
    );
  }

  DataStorageScreenCubit? _cubit(BuildContext context) {
    return context.mounted ? context.read() : null;
  }

  BlocBuilder _builder({
    required BlocWidgetBuilder<DataStorageScreenState> builder,
    BlocBuilderCondition<DataStorageScreenState>? buildWhen,
  }) {
    return BlocBuilder<DataStorageScreenCubit, DataStorageScreenState>(
      buildWhen: buildWhen,
      builder: builder,
    );
  }

  @override
  Widget build(BuildContext context) {
    return _builder(
      buildWhen: (prev, curr) => prev.isRestoring != curr.isRestoring,
      builder: (context, state) {
        return ScaffoldScreen(
          appBar: AppBar(title: const Text('Data and Storage')),
          canPop: !state.isRestoring,
          body: Stack(
            children: [
              ListView(
                children: [
                  _buildImageCacheSize(context),
                  _buildImageStorageSize(context),
                  _buildBackupRestoreSection(context),
                ],
              ),
              if (state.isRestoring) _buildRestoringOverlay(),
            ],
          ),
        );
      },
    );
  }

  /// Covers the body and blocks back navigation ([ScaffoldScreen.canPop]) while
  /// a restore is running, so the user cannot leave the screen or trigger
  /// other storage actions mid-restore.
  Widget _buildRestoringOverlay() {
    return const Stack(
      children: [
        ModalBarrier(color: Colors.black54),
        Center(
          child: Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('Restoring backup data...'),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildImageCacheSize(BuildContext context) {
    return StatefulBuilder(
      builder: (context, setState) {
        return ListTile(
          title: const Text('Image Cache Size'),
          subtitle: FutureBuilder(
            future: imageCacheManager.getSize(),
            builder: (context, snapshot) {
              return Text('Size: ${snapshot.data?.formattedSize}');
            },
          ),
          trailing: IconButton(
            tooltip: 'Clear image cache',
            onPressed: () async {
              final confirm = await onClearImageCacheConfirmation?.call();
              if (!context.mounted || confirm != true) return;
              await imageCacheManager.emptyCache();
              if (!context.mounted) return;
              setState(() {});
            },
            icon: const Icon(Icons.delete),
          ),
        );
      },
    );
  }

  Widget _buildImageStorageSize(BuildContext context) {
    return StatefulBuilder(
      builder: (context, setState) {
        return ListTile(
          title: const Text('Image Storage Size'),
          subtitle: FutureBuilder(
            future: getImageStorageSizeUseCase.execute(),
            builder: (context, snapshot) {
              return Text('Size: ${snapshot.data?.formattedSize}');
            },
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Refresh image storage',
                onPressed: () async {
                  await syncImageStorageUseCase.execute();
                  if (!context.mounted) return;
                  setState(() {});
                },
                icon: const Icon(Icons.refresh),
              ),
              IconButton(
                tooltip: 'Delete image storage',
                onPressed: () async {
                  final confirm = await onClearImageStorageConfirmation?.call();
                  if (!context.mounted || confirm != true) return;
                  await clearImageStorageUseCase.execute();
                  if (!context.mounted) return;
                  setState(() {});
                },
                icon: const Icon(Icons.delete),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBackupRestoreSection(BuildContext context) {
    return ExpansionTile(
      title: const Text('Backup and Restore'),
      subtitle: const Text(
        'You should keep copies of backups in other places as well.',
      ),
      leading: const Icon(Icons.restore),
      children: [
        _builder(
          buildWhen: (prev, curr) {
            return prev.isLoadingBackup != curr.isLoadingBackup;
          },
          builder: (context, state) {
            Widget trailing;

            if (state.isLoadingBackup) {
              trailing = const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(),
              );
            } else {
              trailing = PopupMenuButton<_AddBackupMenuOption>(
                icon: const Icon(Icons.add),
                onSelected: (value) {
                  switch (value) {
                    case _AddBackupMenuOption.fromExternalFile:
                      _onTapAddBackupFromExternal(context);
                    case _AddBackupMenuOption.fromDatabase:
                      _onTapBackupNow(context);
                  }
                },
                itemBuilder: (context) {
                  return [
                    const PopupMenuItem<_AddBackupMenuOption>(
                      value: _AddBackupMenuOption.fromDatabase,
                      child: Text('From Database'),
                    ),
                    const PopupMenuItem<_AddBackupMenuOption>(
                      value: _AddBackupMenuOption.fromExternalFile,
                      child: Text('From File'),
                    ),
                  ];
                },
              );
            }

            return ListTile(
              title: const Text('List of Backup Data'),
              trailing: trailing,
            );
          },
        ),
        _builder(
          buildWhen: (prev, curr) => prev.listBackup != curr.listBackup,
          builder: (context, state) {
            if (state.listBackup.isEmpty) {
              return const SizedBox(
                height: 50,
                child: Center(child: Text('No backup data')),
              );
            }

            return Column(
              children: [
                for (final file in state.listBackup.reversed)
                  ListTile(
                    title: Text(file.name ?? 'Unknown'),
                    subtitle: FutureBuilder(
                      future: file.stat(),
                      builder: (context, snapshot) {
                        final data = snapshot.data;
                        if (data == null) return const SizedBox.shrink();

                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Last Modified: ${data.modified.toString()}'),
                            Text('Size: ${data.formattedSize}'),
                          ],
                        );
                      },
                    ),
                    trailing: PopupMenuButton<_MenuOption>(
                      icon: const Icon(Icons.more_vert),
                      onSelected: (value) {
                        switch (value) {
                          case _MenuOption.share:
                            _onTapShareBackup(context, file);
                          case _MenuOption.restore:
                            _onTapRestoreBackup(context, file);
                          case _MenuOption.delete:
                            _onTapDeleteBackup(context, file);
                          case _MenuOption.save:
                            _onTapSaveBackup(context, file);
                        }
                      },
                      itemBuilder: (context) {
                        return [
                          const PopupMenuItem<_MenuOption>(
                            value: _MenuOption.restore,
                            child: Text('Restore'),
                          ),
                          if (!kIsWeb)
                            const PopupMenuItem<_MenuOption>(
                              value: _MenuOption.share,
                              child: Text('Share'),
                            ),
                          const PopupMenuItem<_MenuOption>(
                            value: _MenuOption.delete,
                            child: Text('Delete'),
                          ),
                          const PopupMenuItem<_MenuOption>(
                            value: _MenuOption.save,
                            child: Text('Save to File'),
                          ),
                        ];
                      },
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  void _onTapDeleteBackup(BuildContext context, File file) async {
    final confirm = await onDeleteBackupConfirmation?.call();
    if (!context.mounted || confirm != true) return;
    try {
      await _cubit(context)?.deleteBackup(file);
    } catch (error) {
      log('delete backup failed', error: error);
      if (!context.mounted) return;
      context.showSnackBar(message: 'Failed delete backup');
      return;
    }
    if (!context.mounted) return;
    context.showSnackBar(message: 'Success delete backup');
  }

  void _onTapShareBackup(BuildContext context, File file) async {
    /// share_plus requires iPad users to provide the [sharePositionOrigin]
    /// parameter. Without it, share_plus will not work on iPads and may cause
    /// a crash or leave the UI unresponsive.
    final sharePositionOrigin = context
        .findRenderObject()
        .castOrNull<RenderBox>()
        .let((box) => box.localToGlobal(Offset.zero) & box.size);

    final ShareResult result;
    try {
      final params = ShareParams(
        sharePositionOrigin: sharePositionOrigin,
        files: [
          XFile.fromData(
            await file.readAsBytes(),
            name: file.name,
            mimeType: 'text/plain',
            path: file.path,
            length: await file.length(),
            lastModified: await file.lastModified(),
          ),
        ],
      );
      result = await runOwnWindowUseCase.runOwnWindow(
        () => SharePlus.instance.share(params),
      );
    } catch (error) {
      log('share backup failed', error: error);
      if (!context.mounted) return;
      context.showSnackBar(message: 'Failed share backup database');
      return;
    }

    if (!context.mounted) return;
    switch (result.status) {
      case ShareResultStatus.success:
        context.showSnackBar(message: 'Success share backup database');
      case ShareResultStatus.dismissed:
        context.showSnackBar(message: 'Cancel share backup database');
      case ShareResultStatus.unavailable:
        context.showSnackBar(message: 'Failed share backup database');
    }
  }

  void _onTapSaveBackup(BuildContext context, File file) async {
    final bool saved;
    try {
      final data = await file.readAsBytes();
      saved = await runOwnWindowUseCase.runOwnWindow(
        () => fileSaverUseCase.execute(filename: file.filename, data: data),
      );
    } catch (error) {
      log('save backup failed', error: error);
      if (!context.mounted) return;
      context.showSnackBar(message: 'Failed save backup to file');
      return;
    }
    if (!context.mounted) return;
    context.showSnackBar(
      message: saved
          ? 'Success save backup to file'
          : 'Cancel save backup to file',
    );
  }

  /// Restores [file] after confirmation: failure shows a snackbar and the
  /// session keeps running; success shows a snackbar and restarts the app
  /// so the restored database is picked up. Both also happen when the user
  /// left the screen in the meantime.
  void _onTapRestoreBackup(BuildContext context, File file) async {
    final confirm = await onRestoreBackupConfirmation?.call();
    if (!context.mounted || confirm != true) return;
    // The screen can go away during the restore: the browser's Back button and
    // a typed address do not ask PopScope. The root navigator stays.
    final app = Navigator.of(context, rootNavigator: true).context;
    try {
      await _cubit(context)?.restoreBackup(file);
    } catch (error) {
      log('restore backup failed', error: error);
      if (!app.mounted) return;
      app.showSnackBar(
        message: error is RestoreRunningException
            ? 'A restore is already running'
            : 'Failed restore backup',
      );
      return;
    }
    if (!app.mounted) return;
    app.showSnackBar(message: 'Success restore backup');
    WrapperScreen.restart(app);
  }

  /// Imports [filePickerUseCase]-picked bytes as a backup; failure shows a
  /// snackbar instead of leaving a stuck loading state.
  void _onTapAddBackupFromExternal(BuildContext context) async {
    try {
      final data = await runOwnWindowUseCase.runOwnWindow(
        () => filePickerUseCase.execute(allowedExtensions: ['sqlite']),
      );
      if (!context.mounted || data == null) return;
      final added = await _cubit(context)?.addBackupFromData(data: data);
      if (!context.mounted || added != false) return;
      context.showSnackBar(message: 'A backup is already running');
    } catch (error) {
      log('adding backup from external file failed', error: error);
      if (!context.mounted) return;
      context.showSnackBar(message: 'Failed adding backup');
    }
  }

  /// Backs the database up now; failure shows a snackbar instead of
  /// reporting success.
  void _onTapBackupNow(BuildContext context) async {
    try {
      await _cubit(context)?.addBackupFromDatabase();
    } catch (error) {
      log('backup now failed', error: error);
      if (!context.mounted) return;
      context.showSnackBar(message: 'Failed adding backup');
      return;
    }
    if (!context.mounted) return;
    context.showSnackBar(message: 'Success adding backup');
  }
}

enum _MenuOption { share, restore, delete, save }

enum _AddBackupMenuOption { fromExternalFile, fromDatabase }
