import 'package:correlia_server/src/plugin/install/installer.dart';
import 'install_mount_cases.dart';

void main(List<String> args) => scenario(args, (name, sources) {
  PluginInstaller().install(root, 'demo', '1.0.0', sources);
});
