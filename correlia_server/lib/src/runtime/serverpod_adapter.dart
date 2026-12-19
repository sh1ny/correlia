import 'package:serverpod/serverpod.dart';

import '../access/loopback_bind.dart';
import '../schema/schema_steps.dart';
import 'role_runtime.dart';
import 'subsystem.dart';

/// The thin real [ServerpodPort] over a [Serverpod] instance.
final class ServerpodAdapter implements ServerpodPort {
  /// Wraps [pod].
  ServerpodAdapter(
    this.pod, {
    this.schemaLockTimeout = defaultSchemaLockTimeout,
    this.partitionCutoverTimeoutSeconds = defaultPartitionCutoverTimeoutSeconds,
    this.startGateForTest,
    this.startInGuardedZone = true,
    this.bindGuard,
    this.afterListeners,
  });

  /// Runs once every listener is bound, before the schema step; it may
  /// throw to fail the start.
  final void Function()? afterListeners;

  /// The hook every listener binds through (D14), when set.
  final LoopbackBindGuard? bindGuard;

  /// The wrapped server.
  final Serverpod pod;

  /// How long each schema transaction waits for a lock.
  final Duration schemaLockTimeout;

  /// Maximum client wait in seconds for the offline partition script.
  final int partitionCutoverTimeoutSeconds;

  /// An optional test-only gate once the runtime has entered the port start.
  final Future<void> Function()? startGateForTest;

  /// Whether Serverpod should exit inside its own startup error handler.
  ///
  /// The stdin lease opts out so Correlia can handle failed starts and await
  /// teardown, just as it does when a ready server stops.
  final bool startInGuardedZone;

  static int _taskCounter = 0;

  @override
  void mountRoutes(Subsystem subsystem) {
    // An api process without a `webServer` block serves no web route (D14).
    if (pod.config.webServer == null) return;
    subsystem.mountRoutes(_WebServerRoutes(pod.webServer));
  }

  /// Starts Serverpod.
  ///
  /// Serverpod opens the web port only when a route is mounted. A role whose
  /// subsystems mount none (the `worker` role) gets a catch-all route that
  /// answers 404, so its web port still listens and a console request is
  /// answered with 404 rather than refused (D11).
  @override
  Future<void> start() async {
    if (pod.config.webServer != null && !pod.webServer.hasApp) {
      pod.webServer.addRoute(_NotFoundRoute(), '/**');
    }
    if (startGateForTest case final gate?) await gate();
    final guard = bindGuard;
    if (guard == null) {
      await pod.start(runInGuardedZone: startInGuardedZone);
    } else {
      await guard.run(() => pod.start(runInGuardedZone: startInGuardedZone));
      // The hook decided every bind; this reads what was bound.
      for (final listener in guard.notLoopback()) {
        guard.log(
          'listener bind refused: ${listener.name} address not loopback',
        );
        throw ListenerNotLoopback(listener);
      }
    }
    afterListeners?.call();
    final session = await pod.createSession(enableLogging: false);
    try {
      await initializeSchema(
        session,
        lockTimeout: schemaLockTimeout,
        partitionCutoverTimeoutSeconds: partitionCutoverTimeoutSeconds,
      );
    } finally {
      await session.close();
    }
  }

  @override
  void addShutdownTask(Future<void> Function() task) =>
      pod.experimental.shutdownTasks.addTask(
        'correlia-subsystems-${_taskCounter++}',
        task,
      );
}

final class _WebServerRoutes implements RouteHost {
  _WebServerRoutes(this._server);

  final WebServer _server;

  @override
  void addRoute(Route route, String path) => _server.addRoute(route, path);
}

/// Answers every request with 404.
final class _NotFoundRoute extends Route {
  _NotFoundRoute() : super(methods: Method.values.toSet());

  // A 404 needs no session, so skip the session lookup of [Route.call].
  @override
  Future<Result> call(Request req) async => Response.notFound();

  @override
  Result handleCall(Session session, Request request) => Response.notFound();
}
