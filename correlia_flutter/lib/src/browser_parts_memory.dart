import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:flutter/foundation.dart' show visibleForTesting;

import 'console_session.dart';

/// Storage kept in memory, for platforms without a browser.
final class MemoryConsoleStorage implements ConsoleStorage {
  final _values = <String, String>{};
  @override
  String? read(String key) => _values[key];
  @override
  void write(String key, String value) => _values[key] = value;
  @override
  void remove(String key) => _values.remove(key);
  @override
  List<String> keys() => _values.keys.toList();
  @override
  Stream<String?> get changes => const Stream.empty();
}

/// The browser's shared storage for this origin.
ConsoleStorage browserStorage() => MemoryConsoleStorage();

/// Calls [onResume] when the page becomes visible again or returns from
/// the back-forward cache. Nothing to watch without a browser.
void watchPageResume(void Function() onResume) {}

final _leaveWatchers = <void Function()>[];

/// Calls [onLeave] when the page is left; see the browser version. Without a
/// browser, [leavePage] stands in for leaving it.
void Function() watchPageLeave(
  void Function() onLeave,
  Set<String> secretLabels,
) {
  _leaveWatchers.add(onLeave);
  return () => _leaveWatchers.remove(onLeave);
}

/// Leaves the page, as a navigation away does in a browser.
@visibleForTesting
void leavePage() {
  for (final watcher in [..._leaveWatchers]) {
    watcher();
  }
}

/// An HTTP client for the console's API calls; see the browser version.
http.Client sessionHttpClient(String? Function() handle) => http.Client();

/// Fetches the console's config file; see the browser version.
Future<String> fetchConsoleConfig({required Future<void> abort}) =>
    Future.error(UnsupportedError('no browser'));

/// Keeps the one-time-code hints on the inputs of fields labelled [label];
/// see the browser version. Nothing to keep without a browser.
void keepCodeHints(String label) {}
