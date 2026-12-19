/// Every listener binds loopback (D14): a hook on the socket bind decides
/// before the real bind happens.
library;

import 'dart:async';
import 'dart:io';

/// One of the listeners a Correlia process opens.
enum ListenerKind {
  /// The API server.
  api,

  /// The web server.
  web,

  /// The Insights server.
  insights,
}

/// A bind to an address that is not loopback, refused before it happened.
final class ListenerNotLoopback implements Exception {
  /// The refusal of [listener]'s bind.
  const ListenerNotLoopback(this.listener);

  /// The listener whose bind was refused.
  final ListenerKind listener;

  @override
  String toString() => 'ListenerNotLoopback: ${listener.name}';
}

/// The bind hook of D14.
///
/// [run] runs a body with the hook set. A wildcard bind becomes the
/// listener's configured address, or `127.0.0.1`; `127.0.0.1` and `::1`
/// pass; any other address throws [ListenerNotLoopback] without binding.
/// A failed real bind logs one fixed line and rethrows.
final class LoopbackBindGuard {
  /// A guard for listeners on [ports], in the framework's bind [order].
  ///
  /// [addresses] holds each listener's configured address; [log] takes
  /// one line per refused or failed bind.
  LoopbackBindGuard({
    required this.ports,
    required this.log,
    this.addresses = const {},
    this.order = const [
      ListenerKind.insights,
      ListenerKind.api,
      ListenerKind.web,
    ],
  });

  /// Each listener's configured port; 0 asks for an ephemeral one.
  final Map<ListenerKind, int> ports;

  /// Each listener's configured address; absent means the wildcard.
  final Map<ListenerKind, InternetAddress> addresses;

  /// The order the framework binds its listeners in.
  final List<ListenerKind> order;

  /// Writes one line to the process log.
  final void Function(String line) log;

  final _bound = <ListenerKind, ServerSocket>{};

  /// The address each listener is bound to.
  Map<ListenerKind, InternetAddress> get bound => {
    for (final MapEntry(:key, :value) in _bound.entries) key: value.address,
  };

  /// The port each listener is bound to.
  Map<ListenerKind, int> get boundPorts => {
    for (final MapEntry(:key, :value) in _bound.entries) key: value.port,
  };

  /// Runs [body] with every socket bind passing this guard.
  Future<T> run<T>(Future<T> Function() body) =>
      IOOverrides.runZoned(body, serverSocketBind: _bind);

  /// The listeners bound to an address that is not loopback, for the
  /// check after start.
  List<ListenerKind> notLoopback() => [
    for (final MapEntry(:key, :value) in bound.entries)
      if (!isLoopbackAddress(value)) key,
  ];

  ListenerKind _listener(int port) {
    final unbound = order.where((kind) => !_bound.containsKey(kind));
    if (port != 0) {
      final named = ports.entries.where((entry) => entry.value == port);
      if (named.length == 1) return named.single.key;
    }
    return unbound.firstOrNull ?? order.first;
  }

  Future<ServerSocket> _bind(
    Object? address,
    int port, {
    int backlog = 0,
    bool v6Only = false,
    bool shared = false,
  }) async {
    final listener = _listener(port);
    final requested = switch (address) {
      final InternetAddress value => value,
      final String text => InternetAddress.tryParse(text),
      _ => null,
    };
    final target = switch (requested) {
      _ when addresses[listener] != null => addresses[listener]!,
      final InternetAddress value when _isWildcard(value) =>
        InternetAddress.loopbackIPv4,
      final InternetAddress value => value,
      null => null,
    };
    if (target == null || !isLoopbackAddress(target)) {
      log('listener bind refused: ${listener.name} address not loopback');
      throw ListenerNotLoopback(listener);
    }
    try {
      // A bind inside the hooked zone would call this hook again. The
      // completer carries the result back into this zone: a root-zone
      // future's error would not cross into the caller's error zone.
      final bound = Completer<ServerSocket>();
      unawaited(
        Zone.root.run(
          () => ServerSocket.bind(
            target,
            port,
            backlog: backlog,
            v6Only: v6Only,
            shared: shared,
          ).then(bound.complete, onError: bound.completeError),
        ),
      );
      final socket = await bound.future;
      _bound[listener] = socket;
      return socket;
    } on SocketException catch (error) {
      final reason = switch (error.osError?.errorCode) {
        98 => 'address_in_use',
        13 => 'permission_denied',
        _ => 'other',
      };
      log('listener bind failed: ${listener.name} port $port $reason');
      rethrow;
    }
  }
}

bool _isWildcard(InternetAddress address) =>
    address.rawAddress.every((byte) => byte == 0);

/// Whether [address] is `127.0.0.1` or `::1`, the two addresses a
/// listener may bind.
bool isLoopbackAddress(InternetAddress address) =>
    _same(address, InternetAddress.loopbackIPv4) ||
    _same(address, InternetAddress.loopbackIPv6);

bool _same(InternetAddress a, InternetAddress b) {
  final (x, y) = (a.rawAddress, b.rawAddress);
  if (x.length != y.length) return false;
  for (var i = 0; i < x.length; i++) {
    if (x[i] != y[i]) return false;
  }
  return true;
}
