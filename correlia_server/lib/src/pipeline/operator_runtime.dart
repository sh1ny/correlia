import 'package:serverpod/serverpod.dart';

import '../generated/protocol.dart' show PersonRole;
import '../incident/incident_writer.dart' show IncidentOperatorProbe;
import '../people/people.dart';
import '../runtime/process_options.dart';
import '../runtime/subsystem.dart';
import '../secrets/secret_store.dart';

/// The work a call does, which decides the roles it admits.
enum OperatorArea {
  /// Failed work and its replay, for admins only.
  queue,

  /// Incident work, for operators and admins.
  incident,
}

/// Admits people to the queue and incident operator calls of one server, and
/// holds what those calls share.
final class OperatorRuntime extends Subsystem {
  OperatorRuntime(
    this.pod, {
    required this.secretStore,
    this.afterIncidentWriteGateForTest,
  });

  static final _instances = Expando<OperatorRuntime>();

  final Serverpod pod;
  final SecretStore? Function() secretStore;

  /// A one-shot barrier at the transaction's last write, only set in tests.
  String? afterIncidentWriteGateForTest;

  /// A test probe at a lock-plan boundary, not configured by runtime startup.
  IncidentOperatorProbe? incidentPhaseForTest;

  /// Extends the hang guard for coordination between deterministic test actors.
  Duration? incidentBudgetForTest;

  /// Supplies the elapsed request time for deterministic expiry tests.
  Duration? Function()? incidentElapsedForTest;

  @override
  String get name => 'dead-letter-operators';

  @override
  Set<ProcessRole> get roles => const {ProcessRole.api, ProcessRole.all};

  @override
  Future<void> start() async => _instances[pod] = this;

  @override
  Future<void> stop() async => _instances[pod] = null;

  /// Admits the person behind this one call and returns the name records give
  /// them, with the runtime of the server that got the call.
  ///
  /// Await it before anything else in a call. It reads the role again every
  /// time, so a change counts from the person's next call, retries included.
  /// Throws [denied] for a person whose role does not allow work in [area].
  static Future<(String, OperatorRuntime)> admit(
    Session session,
    OperatorArea area, {
    required SerializableException denied,
  }) async {
    final person = await People.admitOperator(session, denied: denied);
    if (area == .queue && person.role != PersonRole.admin) throw denied;
    final runtime = _instances[session.serverpod];
    if (runtime == null) throw denied;
    // The colon keeps people apart from every machine name in old records.
    return ('person:${person.id!}', runtime);
  }
}
