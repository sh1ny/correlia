import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:meta/meta.dart';

final _whitespace = RegExp(r'\s+');

/// The Linux process generation acknowledged by the demo launch guard.
final class LinuxProcess {
  /// Uses the kernel's PID and start ticks, not the PID alone.
  const LinuxProcess(this.pid, this.started);

  /// Captures the current generation of [pid].
  factory LinuxProcess.capture(int pid) => LinuxProcess(pid, _readStart(pid));

  /// The attempt's PID.
  final int pid;

  /// The `/proc/<pid>/stat` start tick of this generation.
  final int started;

  static int _readStart(int pid) {
    final stat = File('/proc/$pid/stat').readAsStringSync();
    final fields = stat
        .substring(stat.lastIndexOf(')') + 1)
        .trim()
        .split(_whitespace);
    return int.parse(fields[19]);
  }

  /// Whether the process still has the recorded start ticks.
  bool get isCurrent {
    try {
      return _readStart(pid) == started;
    } on FileSystemException {
      return false;
    }
  }

  /// Checks the current generation's listener without connecting to it.
  bool ownsListener(int port) => _ownsSocket(
    (local, _, state) => state == '0A' && local.endsWith(':${_hexPort(port)}'),
  );

  /// Checks the exact server-side socket after a loopback connection.
  bool ownsAccept(Socket socket) {
    final server = socket.remoteAddress;
    final client = socket.address;
    final localPort = _hexPort(socket.remotePort);
    final remotePort = _hexPort(socket.port);
    final v6Server = '${_procAddress(server, mapped: true)}:$localPort';
    final v6Client = '${_procAddress(client, mapped: true)}:$remotePort';
    final v4Server = '${_procAddress(server)}:$localPort';
    final v4Client = '${_procAddress(client)}:$remotePort';
    return _ownsSocket(
      (local, remote, state) =>
          state == '01' &&
          ((local == v6Server && remote == v6Client) ||
              (local == v4Server && remote == v4Client)),
    );
  }

  bool _ownsSocket(
    bool Function(String local, String remote, String state) match,
  ) {
    try {
      final inodes = <String>{};
      for (final table in const ['/proc/net/tcp', '/proc/net/tcp6']) {
        for (final line in File(table).readAsLinesSync()) {
          final fields = line.trim().split(_whitespace);
          if (fields.length < 10 || fields[9] == '0') continue;
          if (match(fields[1], fields[2], fields[3])) {
            inodes.add('socket:[${fields[9]}]');
          }
        }
      }
      if (inodes.isEmpty) return false;
      for (final entry in Directory(
        '/proc/$pid/fd',
      ).listSync(followLinks: false)) {
        if (entry is! Link) continue;
        try {
          if (inodes.contains(entry.targetSync())) return isCurrent;
        } on FileSystemException {
          // Unrelated FDs can close during enumeration. They cannot prove an accept.
        }
      }
    } on FileSystemException {
      return false;
    }
    return false;
  }
}

String _hexPort(int number) => _hex(number, 4);
String _hex(int number, int width) =>
    number.toRadixString(16).padLeft(width, '0').toUpperCase();

String _procAddress(InternetAddress address, {bool mapped = false}) {
  final bytes = address.rawAddress;
  final addressHex = StringBuffer();
  if (mapped && bytes.length == 4) {
    addressHex.write(
      Endian.host == Endian.little
          ? '0000000000000000FFFF0000'
          : '00000000000000000000FFFF',
    );
  }
  for (var base = 0; base < bytes.length; base += 4) {
    for (var i = 0; i < 4; i++) {
      addressHex.write(
        _hex(bytes[base + (Endian.host == Endian.little ? 3 - i : i)], 2),
      );
    }
  }
  return addressHex.toString();
}

/// A loopback HTTP client that sends only on an owned accepted socket.
///
/// Every request has one bounded connection and will never follow a redirect
/// or proxy. The deadline covers connect, verification, headers and body.
final class OwnedHttpClient extends http.BaseClient {
  /// Allows only [origins] owned by [owner], with the given per-call bounds.
  OwnedHttpClient(
    this._owner,
    Set<Uri> origins, {
    this.timeout = const Duration(seconds: 5),
    this.maxResponseBytes = 4 << 20,
    @visibleForTesting Future<void> Function()? beforeConnectForTest,
  }) : _origins = {for (final uri in origins) uri.origin},
       _beforeConnect = beforeConnectForTest;

  final LinuxProcess _owner;
  final Set<String> _origins;

  /// Deadline for one request, including connection ownership and body reads.
  final Duration timeout;
  final Future<void> Function()? _beforeConnect;
  final _active = <_Transfer>{};
  bool _closed = false;

  /// Maximum body bytes delivered to the caller, including decompression.
  final int maxResponseBytes;

  /// Reads only the status; body content cannot delay readiness.
  Future<int> status(Uri url) async =>
      (await _send(http.Request('GET', url), statusOnly: true)).statusCode;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      _send(request);

  Future<http.StreamedResponse> _send(
    http.BaseRequest request, {
    bool statusOnly = false,
  }) async {
    final url = request.url;
    if (_closed ||
        url.scheme != 'http' ||
        url.userInfo.isNotEmpty ||
        (url.host != '127.0.0.1' && url.host != '::1') ||
        !_origins.contains(url.origin)) {
      throw http.ClientException('Not an open, owned loopback origin', url);
    }
    final transfer = _Transfer(
      url,
      _owner,
      timeout,
      _beforeConnect,
      _active.remove,
    );
    _active.add(transfer);
    try {
      request.followRedirects = false;
      request.persistentConnection = false;
      final response = await transfer.client.send(request).timeout(timeout);
      transfer.requireOpen();
      if (!statusOnly && (response.contentLength ?? 0) > maxResponseBytes) {
        throw http.ClientException(
          'Owned response exceeded $maxResponseBytes bytes',
          url,
        );
      }
      if (statusOnly) transfer.close();
      return http.StreamedResponse(
        statusOnly ? const Stream.empty() : _body(response.stream, transfer),
        response.statusCode,
        contentLength: statusOnly ? 0 : response.contentLength,
        request: request,
        headers: response.headers,
        isRedirect: response.isRedirect,
        persistentConnection: false,
        reasonPhrase: response.reasonPhrase,
      );
    } on Object catch (error) {
      transfer.close();
      if (error is http.ClientException) rethrow;
      throw http.ClientException('Owned connection failed: $error', url);
    }
  }

  Stream<List<int>> _body(Stream<List<int>> source, _Transfer transfer) async* {
    var bytes = 0;
    try {
      await for (final block in source) {
        transfer.requireOpen();
        bytes += block.length;
        if (bytes > maxResponseBytes) {
          throw http.ClientException(
            'Owned response exceeded $maxResponseBytes bytes',
            transfer.url,
          );
        }
        yield block;
      }
      transfer.requireOpen();
    } finally {
      transfer.close();
    }
  }

  @override
  void close() {
    _closed = true;
    while (_active.isNotEmpty) {
      _active.first.close();
    }
  }
}

final class _Transfer {
  _Transfer(
    this.url,
    this._owner,
    this._timeout,
    this._beforeConnect,
    this._finished,
  ) {
    final io = HttpClient()..findProxy = (_) => 'DIRECT';
    io.connectionFactory = _connect;
    client = IOClient(io);
    _deadline = Timer(_timeout, close);
  }

  final Uri url;
  final LinuxProcess _owner;
  final Duration _timeout;
  final Future<void> Function()? _beforeConnect;
  final void Function(_Transfer) _finished;
  final _clock = Stopwatch()..start();
  late final IOClient client;
  late final Timer _deadline;
  ConnectionTask<Socket>? _connecting;
  Socket? _connected;
  bool _closed = false;

  void requireOpen() {
    if (_closed || _clock.elapsed >= _timeout) {
      throw http.ClientException(
        'Deadline or close during owned connection',
        url,
      );
    }
  }

  Future<ConnectionTask<Socket>> _connect(
    Uri uri,
    String? proxyHost,
    int? proxyPort,
  ) async {
    if (proxyHost != null || uri.origin != url.origin) {
      throw http.ClientException(
        'Unexpected destination for owned connection',
        uri,
      );
    }
    await _beforeConnect?.call();
    requireOpen();
    if (!_owner.isCurrent) {
      throw http.ClientException('Owned process exited before connect', uri);
    }
    final connection = await Socket.startConnect(uri.host, uri.port);
    if (_closed) {
      // Starting a connection can race with the timer or caller cancellation.
      unawaited(
        connection.socket.then(
          (socket) => socket.destroy(),
          onError: (Object _) {},
        ),
      );
      connection.cancel();
      requireOpen();
    }
    _connecting = connection;
    return ConnectionTask.fromSocket(_verified(connection), () {
      connection.cancel();
      _connected?.destroy();
    });
  }

  Future<Socket> _verified(ConnectionTask<Socket> connection) async {
    final socket = await connection.socket;
    _connecting = null;
    _connected = socket;
    try {
      while (true) {
        requireOpen();
        if (!_owner.isCurrent) break;
        if (_owner.ownsAccept(socket)) return socket;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      throw http.ClientException(
        'No owned accept for the connected socket',
        url,
      );
    } on Object {
      socket.destroy();
      rethrow;
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _deadline.cancel();
    _connecting?.cancel();
    _connected?.destroy();
    client.close();
    _finished(this);
  }
}
