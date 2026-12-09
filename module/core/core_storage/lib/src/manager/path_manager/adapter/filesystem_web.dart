import 'package:file/file.dart';

import 'package:persistent_file_system/web.dart';

Future<Directory> rootDirectory() async =>
    persistentFileSystem.directory('/local');
