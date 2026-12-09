import 'package:file/file.dart';

import 'package:persistent_file_system/web.dart';

Future<Directory> databaseDirectory() async =>
    persistentFileSystem.directory('/database');
