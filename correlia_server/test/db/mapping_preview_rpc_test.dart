@Timeout(Duration(minutes: 5))
library;

import 'dart:convert';

import 'package:correlia_server/src/generated/protocol.dart' show PersonRole;
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/generic_pipeline_fixture.dart';
import '../support/generic_webhook_fixture.dart';
import '../support/icinga2_pipeline.dart' show clearPipelineTables;
import '../support/sign_in_fixture.dart';

final _now = DateTime.utc(2026, 11, 24, 12);

String _escapeHeavySample(int size) {
  String body(String padding) => jsonEncode({
    ...genericAlert(_now),
    'padding': padding,
  });
  final available = size - body('').length;
  return body('\\' * (available ~/ 2)).padRight(size);
}

void main() {
  withServerpod(
    'Mapping preview RPC transport',
    (builder, _) {
      test('escape_heavy_sample_and_draft_fit_the_rpc_limit', () async {
        final session = builder.build();
        await clearPipelineTables(session);
        await publishGenericConfig(session, now: _now);
        final client = (await signedInCaller(
          session,
          PersonRole.admin,
        )).client;

        final sample = _escapeHeavySample(1024 * 1024);
        final draft = jsonEncode({
          ...checkMapping(),
          'unmapped_fields': 'count',
        }).padRight(32 * 1024);
        expect(sample.length, 1024 * 1024);
        expect(draft.length, 32 * 1024);
        final result = await client.mappingPreview.preview(
          genericPipelineSource,
          sample,
          draftMapping: draft,
        );
        expect(result.events.single.summary, 'Check status');
        expect(result.diagnostics.single.path, '/padding');
        expect(result.rowWouldFail, isFalse);
        final biggerSample = await client.mappingPreview.preview(
          genericPipelineSource,
          '$sample ',
          draftMapping: draft,
        );
        expect(biggerSample.validationError?.field, 'sample');
        expect(biggerSample.events, isEmpty);
        final biggerDraft = await client.mappingPreview.preview(
          genericPipelineSource,
          sample,
          draftMapping: '$draft ',
        );
        expect(biggerDraft.validationError?.field, 'draftMapping');
        expect(biggerDraft.events, isEmpty);
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
