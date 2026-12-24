import 'package:serverpod/serverpod.dart';

import '../generated/protocol.dart';
import '../ingest/mapping_preview.dart';
import '../people/people.dart';

/// Read-only preview of an active or draft generic mapping, for signed-in
/// operators and admins.
class MappingPreviewEndpoint extends Endpoint {
  @override
  bool get requireLogin => true;

  @override
  bool get logSessions => false;

  /// Maps [sample] against the active generic source or the supplied draft.
  Future<MappingPreviewResult> preview(
    Session session,
    String sourceId,
    String sample, {
    String? draftMapping,
  }) async {
    await People.admitOperator(
      session,
      denied: ConsoleAccessDeniedException(message: 'Console access denied'),
    );
    return previewMapping(
      session,
      sourceId,
      sample,
      draftMapping: draftMapping,
      now: DateTime.now().toUtc(),
    );
  }
}
