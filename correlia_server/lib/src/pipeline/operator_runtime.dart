import 'package:serverpod/serverpod.dart';

import '../generated/protocol.dart' show PersonRole;
import '../incident/incident_writer.dart' show IncidentOperatorProbe;
import '../people/people.dart';
import '../people/sign_in_runtime.dart';
import '../people/team_access.dart';
import '../runtime/process_options.dart';
import '../runtime/subsystem.dart';
import '../secrets/secret_store.dart';

/// Admits people to the queue calls of one server and holds what the queue and
/// incident calls share.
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

  /// Replaces the access rules of [accessOf] in tests.
  TeamAccess? teamAccessForTest;

  @override
  String get name => 'dead-letter-operators';

  @override
  Set<ProcessRole> get roles => const {ProcessRole.api, ProcessRole.all};

  @override
  Future<void> start() async => _instances[pod] = this;

  @override
  Future<void> stop() async => _instances[pod] = null;

  /// Admits the admin behind this one queue call and returns the name records
  /// give them, with the runtime of the server that got the call.
  ///
  /// Await it before anything else in a call. It reads the role again every
  /// time, so a change counts from the person's next call, retries included.
  /// Throws [denied] for anyone else who is signed in.
  static Future<(String, OperatorRuntime)> admitToQueue(
    Session session, {
    required SerializableException denied,
  }) async {
    final person = await People.admitOperator(session, denied: denied);
    if (person.role != PersonRole.admin) throw denied;
    // The colon keeps people apart from every machine name in old records.
    return ('person:${person.id!}', _of(session) ?? (throw denied));
  }

  /// The runtime for one incident call to a ready local server.
  ///
  /// This does not decide what the person may do. The incident repository does
  /// that in its first statement. Throws [denied] when nothing runs here.
  static OperatorRuntime forIncidents(
    Session session, {
    required SerializableException denied,
  }) {
    SignInRuntime.check(session);
    return _of(session) ?? (throw denied);
  }

  /// The access rules of the server that got this call.
  static TeamAccess accessOf(Session session) =>
      (session.serverpod.runMode == 'test'
          ? _of(session)?.teamAccessForTest
          : null) ??
      const TeamAccess();

  /// The person behind this call, for a read that teams limit.
  static TeamReader readerOf(Session session) =>
      TeamReader.of(session, accessOf(session));

  static OperatorRuntime? _of(Session session) => _instances[session.serverpod];
}
