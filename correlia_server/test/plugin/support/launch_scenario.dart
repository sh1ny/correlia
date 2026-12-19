import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:correlia_server/src/ingest/bootstrap.dart';
import 'package:correlia_server/src/ingest/config_repository.dart';
import 'package:correlia_server/src/output/relay_subsystem.dart';
import 'package:correlia_server/src/plugin/install/layout.dart';
import 'package:correlia_server/src/plugin/install/lockfile.dart';
import 'package:correlia_server/src/plugin/install/installer.dart';
import 'package:correlia_server/src/plugin/plugin_supervisor.dart';
import 'package:correlia_server/src/plugin/slot_scheduler.dart';
import 'package:correlia_tool/correlia_tool.dart';
import 'package:crypto/crypto.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';
import '../../support/secret_fixture.dart';
import '../../support/storage_budget.dart';
import '../../unit/plugin/install/fixture.dart';

const outputId = '22222222-2222-4222-8222-222222222222';
const launchGuard = Duration(minutes: 2);

final class LaunchScenario {
  LaunchScenario(this.session, this.source, this.log) {
    addTearDown(() => parent.deleteSync(recursive: true));
  }
  final Session session;
  final File source;
  final List<String> log;
  final parent = createPrivateTree();
  late final root = directory('${parent.path}/plugins');
  String get path => root.path;
  File get flat => File('$path/output-nats');
  File get manifest => File('$path/$lockfileName');
  File version(String v) =>
      File('$path/$installedName/output-nats/$v/$hostPlatform/output-nats');
  int revision = 1;
  void install(String v) {
    const PluginInstaller().install(path, 'output-nats', v, {
      hostPlatform: source.path,
    });
  }

  Future<String> queue(String? v, {bool append = false, String? opaque}) async {
    final input =
        await IngestConfigRepository(
          session,
          secretStore: testSecretStore,
        ).publishConfig(
          {
            'format_version': v == null ? 2 : 3,
            'revision': ++revision,
            'sources': <Object>[],
            'outputs': [
              {
                'id': outputId,
                'kind': 'plugin',
                'plugin': 'output-nats',
                if (v == null)
                  'sha256': (await sha256.bind(flat.openRead()).first)
                      .toString()
                else
                  'version': v,
                'config': {
                  'subject': 'alerts',
                  'opaque': ?opaque,
                },
                'secret_refs': {'token': 'token'},
              },
            ],
          },
          {
            'token': {
              'bytes': base64Url
                  .encode(utf8.encode('fixture-secret'))
                  .replaceAll('=', ''),
            },
          },
          runMode: 'test',
          lockfile: v == null ? null : readPluginLockfile(path),
        );
    final digest =
        (input.outputs.single as PluginIngestOutput).definitionDigest;
    if (!append) await session.db.deleteFixtureRows('outbox');
    await session.db.seedStorageExecute(
      """INSERT INTO outbox (created_at,delivery_id,event_observed_at,event_id,event_disposition,output_id,config_snapshot_id,payload,output_kind,definition_digest)
        SELECT now(),gen_random_uuid(),now(),id,'ready',CAST(@output AS uuid),@snapshot,
          convert_to('bytes-' || id::text,'UTF8'),'plugin',@digest FROM (SELECT gen_random_uuid() id) event""",
      parameters: QueryParameters.named({
        'output': outputId,
        'snapshot': input.snapshotId,
        'digest': digest,
      }),
    );
    return digest;
  }

  Future<PluginSupervisor> start({
    Future<void> Function()? afterVerify,
    Future<void> Function(Future<void>)? beforeLaunch,
    List<String> args = const [],
    Future<void> Function(PluginKey?)? onWrite,
    DateTime Function()? clock,
    bool autoStop = true,
    Future<void> Function()? grace,
    void Function()? beforeRemovalWrite,
    String host = 'launch',
  }) async {
    final supervisor = PluginSupervisor(
      runMode: 'test',
      connectionDeadlinesForTest: (start: launchGuard, health: launchGuard),
      openSession: () => session.serverpod.createSession(enableLogging: false),
      resolveSecret: testSecretResolver(session).resolve,
      pluginDirectory: path,
      hostInstanceId: host,
      log: log.add,
      afterVerify: afterVerify,
      beforeLaunch: beforeLaunch,
      launchArguments: args,
      onStatusWrite: onWrite,
      shutdownGraceTriggerForTest: grace,
      beforeRemovalWriteForTest: beforeRemovalWrite,
      clock: clock,
    );
    await supervisor.start();
    if (autoStop) addTearDown(supervisor.stop);
    return supervisor;
  }

  Future<void> deliver(PluginSupervisor supervisor) async {
    final relay = RelaySubsystem(
      pod: session.serverpod,
      resolveKey: testSecretResolver(session).resolve,
      runMode: 'test',
      pluginRouter: supervisor,
    );
    await relay.start();
    addTearDown(relay.stop);
  }

  Future<List<Object?>> status(
    String digest, {
    String host = 'launch',
    Set<String> states = const {'ready', 'backoff'},
  }) async {
    final watch = Stopwatch()..start();
    while (watch.elapsed < launchGuard) {
      final rows = await session.db.unsafeQuery(
        'SELECT state,"pluginName","pluginVersion",pid,"lastErrorClass" FROM plugin_instance_status WHERE "definitionDigest"=@digest AND "hostInstanceId"=@host',
        parameters: QueryParameters.named({'digest': digest, 'host': host}),
      );
      if (rows.isNotEmpty && states.contains(rows.single.first)) {
        return rows.single.toList();
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('No $states: $log');
  }

  Future<int> ready(String digest, File file) async {
    final row = await status(digest);
    expect(row.first, 'ready', reason: '$row $log');
    final pid = row[3] as int;
    expect(Link('/proc/$pid/exe').targetSync(), file.path);
    return pid;
  }

  Future<List<Object?>> rejected(
    String digest,
    String rule, {
    String? component,
    String? version = '1.0.0',
    String host = 'launch',
  }) async {
    final row = await status(digest, host: host);
    expect(row.first, 'backoff', reason: '$row $log');
    expect(row[3], isNull);
    expect(row[4], 'plugin_executable_rejected');
    expect(
      log,
      contains(
        allOf(
          contains(outputId),
          contains('output-nats'),
          contains(version ?? ''),
          contains(rule),
          contains(component ?? ''),
        ),
      ),
    );
    expect(log.join('\n'), isNot(matches(RegExp('[0-9a-f]{64}'))));
    final pending = (await session.db.unsafeQuery(
      'SELECT status,attempt_count FROM outbox WHERE definition_digest=@digest',
      parameters: QueryParameters.named({'digest': digest}),
    )).single;
    expect(pending.toList(), ['queued', 0]);
    return row;
  }
}
