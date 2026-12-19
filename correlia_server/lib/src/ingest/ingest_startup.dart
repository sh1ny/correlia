import 'dart:io';

import 'package:meta/meta.dart';
import 'package:serverpod/serverpod.dart';

import '../matcher/query_client.dart';
import '../plugin/install/lockfile.dart';
import '../secrets/key_file.dart';
import '../secrets/secret_store.dart';
import '../runtime/process_options.dart';
import '../runtime/subsystem.dart';
import '../simulator/rule_simulator.dart';
import 'bootstrap.dart';
import 'config_repository.dart';

/// Publishes ingest configuration after schema readiness and before worker start.
final class IngestStartup extends Subsystem {
  IngestStartup({
    required this.pod,
    required this.role,
    required this.runMode,
    required this.environment,
    this.log = _logToStderr,
    this.queryElapsedForTest,
    this.onLockfileAccessForTest,
    this.onReportScheduledForTest,
    this.onReportReadForTest,
    this.querySecurityContextForTest,
  });
  final Serverpod pod;
  final ProcessRole role;
  final String runMode;
  final Map<String, String> environment;
  final void Function(String) log;
  @visibleForTesting
  final void Function(String)? onLockfileAccessForTest;
  final void Function(Future<void>)? onReportScheduledForTest;
  final Future<void> Function(String)? onReportReadForTest;

  /// The lockfile generation used to publish the active definitions.
  PluginLockfile? pluginLockfile;

  /// The validated process-local startup material, absent when unconfigured.
  IngestBootstrap? bootstrap;

  /// The process-local resolver shared by runtime consumers.
  SecretResolver? resolver;

  /// The query and simulator budget clock, ignored outside test mode.
  @visibleForTesting
  final Duration Function()? queryElapsedForTest;

  /// Trust roots for local HTTPS fixtures, ignored outside test mode.
  @visibleForTesting
  final SecurityContext? querySecurityContextForTest;

  static final _simulators = Expando<RuleSimulator>();

  /// The running server's query client, shared by pipeline and simulator.
  static MatcherQueryClient? queryClientFor(Serverpod pod) =>
      _simulators[pod]?.queryClient;

  /// The local simulator. A server without ingest startup has no query client.
  static RuleSimulator simulatorFor(Serverpod pod) =>
      _simulators[pod] ?? RuleSimulator();

  /// The encrypted store used inside operator replay transactions.
  SecretStore? secretStore;

  /// The lookup limit shared by ingress and the secret store.
  final lookupGate = SecretLookupGate();

  /// Whether admission may run after startup publication.
  bool ready = false;

  @override
  String get name => 'ingest-bootstrap';
  @override
  Set<ProcessRole> get roles => ProcessRole.values.toSet();

  @override
  Future<void> start() async {
    ready = false;
    pluginLockfile = null;
    final keyPath = environment['CORRELIA_SECRET_KEY_FILE'];
    final configured = environment['CORRELIA_INGEST_CONFIG'] != null;
    final store = configured || (role == ProcessRole.api && keyPath != null)
        ? SecretStore(
            await loadSecretKey(
              keyPath ??
                  (throw const BootstrapError(
                    'secret_key',
                    r'$',
                    'regular_file',
                  )),
            ),
          )
        : null;
    final session = await pod.createSession(enableLogging: false);
    try {
      final repository = IngestConfigRepository(session, secretStore: store);
      final input = await IngestBootstrap.load(
        environment,
        runMode: runMode,
        requirePluginDirectory: role != ProcessRole.api,
        onLockfileAccessForTest: onLockfileAccessForTest,
        publish: store == null
            ? null
            : (config, secrets, lockfile) async {
                final published = await repository.publishConfig(
                  config,
                  secrets,
                  runMode: runMode,
                  requireLiveSecrets: role != ProcessRole.api,
                  lockfile: lockfile,
                );
                pluginLockfile = lockfile;
                return published;
              },
      );
      if (input == null && role != ProcessRole.api) {
        await repository.validateWithoutBootstrap();
      }
      resolver = store == null
          ? null
          : SecretResolver(
              store: store,
              openSession: () => pod.createSession(enableLogging: false),
              log: log,
              gate: lookupGate,
            );
      if (input != null) {
        await resolver!.prefill(session, [
          for (final source in input.sources)
            for (final credential in source.credentials) credential.reference,
          for (final output in input.outputs) ...output.commitments.keys,
          for (final target in input.matcher.queryTargets.values)
            ?target.bearer?.reference,
        ]);
      }
      bootstrap = input?.withoutImport();
      secretStore = store;
      final elapsed = runMode == 'test' ? queryElapsedForTest : null;
      _simulators[pod] = RuleSimulator(
        elapsed: elapsed,
        queryClient: MatcherQueryClient(
          resolveBearer: resolver?.resolve,
          arm: elapsed == null ? null : (_, _) => () {},
          securityContext: runMode == 'test'
              ? querySecurityContextForTest
              : null,
        ),
      );
      ready = true;
    } finally {
      await session.close();
    }
  }

  @override
  Future<void> stop() async {
    ready = false;
    secretStore = null;
    queryClientFor(pod)?.close();
    _simulators[pod] = null;
    resolver = null;
  }
}

void _logToStderr(String message) => stderr.writeln(message);
