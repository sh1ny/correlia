import 'dart:async';
import 'dart:io';

/// Subscribe before checking the marker so a rename between them cannot be lost.
Future<void> waitForMarker(File marker) async {
  final found = Completer<void>();
  final subscription = marker.parent.watch().listen((_) {
    if (!found.isCompleted && marker.existsSync()) found.complete();
  });
  try {
    if (!marker.existsSync()) {
      await found.future.timeout(const Duration(minutes: 2));
    }
  } finally {
    await subscription.cancel();
  }
}
