import 'dart:io';

import 'package:correlia_server/src/runtime/process_options.dart';
import 'package:path/path.dart' as p;

import '../../tool/demo/private_server.dart';
import '../../tool/demo/run_directory.dart';

Future<void> main(List<String> arguments) async {
  final [base, serverRoot, breadcrumb] = arguments;
  final source = Directory(serverRoot);
  final helper = File(p.join(serverRoot, 'tool', 'demo', 'demo_os.py'));
  final run = await DemoRun.reserve(Directory(base), helper: helper);
  final server = DemoServer(run, source);
  final ports = [
    for (var index = 0; index < 3; index++)
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
  ];
  final [api, web, insights] = ports.map((socket) => socket.port).toList();
  await Future.wait([ports[1].close(), ports[2].close()]);
  final child = await server.launch('candidate', (
    api: api,
    web: web,
    insights: insights,
  ), ProcessRole.api);
  if (await child.exited == 0 ||
      !File(
        p.join(run.directory.path, 'attempts', 'candidate.rollback'),
      ).existsSync()) {
    throw StateError('Expected the real bind rollback candidate');
  }
  await ports[0].close();
  // The actual run lock stays held until the test kills this process. Do not
  // verify or publish the candidate here.
  File('$breadcrumb.tmp').writeAsStringSync(run.id, flush: true);
  File('$breadcrumb.tmp').renameSync(breadcrumb);
  await stdin.drain<void>();
}
