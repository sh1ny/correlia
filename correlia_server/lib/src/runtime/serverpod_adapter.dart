import 'dart:async';
import 'dart:io';

import 'package:serverpod/serverpod.dart';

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
    this.listenAddress,
  });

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

  /// The IPv4 address for Serverpod's listeners, or null for its own default.
  final String? listenAddress;

  static int _taskCounter = 0;

  @override
  void mountRoutes(Subsystem subsystem) =>
      subsystem.mountRoutes(_WebServerRoutes(pod.webServer));

  /// Starts Serverpod.
  ///
  /// Serverpod opens the web port only when a route is mounted. A role whose
  /// subsystems mount none (the `worker` role) gets a catch-all route that
  /// answers 404, so its web port still listens and a console request is
  /// answered with 404 rather than refused (D11).
  ///
  /// Serverpod 4.1 has no setting for its listening address, so [listenAddress]
  /// works through `dart:io`. A native HTTP adapter, the default from Serverpod
  /// 4.2, ignores it. Before you change the adapter or the Serverpod version,
  /// check the sockets of the compiled server again
  /// (`tool/packaging/test/native_image.py`).
  @override
  Future<void> start() async {
    if (!pod.webServer.hasApp) {
      pod.webServer.addRoute(_NotFoundRoute(), '/**');
    }
    if (startGateForTest case final gate?) await gate();
    Future<void> startPod() => pod.start(runInGuardedZone: startInGuardedZone);
    await switch (listenAddress) {
      final address? => _bindingTo(InternetAddress(address), startPod),
      null => startPod(),
    };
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

  /// Runs [action] so that its wildcard listeners bind to [address] instead.
  static Future<void> _bindingTo(
    InternetAddress address,
    Future<void> Function() action,
  ) {
    final parent = Zone.current;
    return IOOverrides.runZoned(
      action,
      serverSocketBind:
          (requested, port, {backlog = 0, v6Only = false, shared = false}) =>
              parent.run(
                () => ServerSocket.bind(
                  requested == InternetAddress.anyIPv6 ||
                          requested == InternetAddress.anyIPv4
                      ? address
                      : requested,
                  port,
                  backlog: backlog,
                  v6Only: v6Only,
                  shared: shared,
                ),
              ),
    );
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
