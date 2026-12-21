import 'dart:io';

import 'package:correlia_server/src/plugin/install/install_fs.dart';
import 'package:correlia_tool/correlia_tool.dart';
import 'package:test/test.dart';

Directory privateRoot() {
  final root = createPrivateTree();
  addTearDown(() => root.deleteSync(recursive: true));
  return root;
}

void chmod(FileSystemEntity entity, int mode) => InstallFs.directory(
  entity.parent.path,
  search: true,
).use((parent) => parent.chmodAt(entity.path.split('/').last, mode));

Directory directory(String path) {
  final dir = Directory(path)..createSync();
  chmod(dir, 0x1c0);
  return dir;
}

File file(String path, [String text = 'fixture', int mode = 0x1c0]) {
  final result = File(path)..writeAsStringSync(text);
  chmod(result, mode);
  return result;
}

void command(String name, List<String> args) {
  final result = Process.runSync('/usr/bin/$name', args);
  expect(result.exitCode, 0, reason: '${result.stderr}');
}
