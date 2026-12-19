import 'package:correlia_server/src/plugin/bounded_channel.dart';
import 'package:correlia_server/src/plugin_generated/correlia/plugin/v1/plugin.pb.dart'
    as v1;
import 'package:test/test.dart';
import '../../plugin/conformance/secret_scanner.dart';

void main() {
  const canary = 'private-canary';
  test('scan before truncation, across chunks but never between streams', () {
    final scan = SecretScanner([canary.codeUnits]);
    scan.output('stderr pipe', [
      ...List.filled(1024 * 1024 - 7, 65),
      10,
      10,
      ...'private-'.codeUnits,
    ]);
    scan.output('stderr forwarded', 'canary'.codeUnits);
    expect(scan.findings, isEmpty);
    scan.output('stderr pipe', 'canary\n'.codeUnits);
    expect(scan.findings.single, contains('stderr pipe line 3'));
    expect(scan.findings.join(), isNot(contains(canary)));
  });
  for (final call in ['CheckHealth', 'Configure']) {
    test('$call scan the overwritten encoded field before decoding', () {
      List<int> encoded(String text) => call == 'CheckHealth'
          ? v1.CheckHealthResponse(reason: text).writeToBuffer()
          : v1.ConfigureResponse(
              configurationInfo: {'stream': text}.entries,
            ).writeToBuffer();
      final payload = [...encoded(canary), ...encoded('clean')];
      final scan = SecretScanner([canary.codeUnits]);
      final guard = GrpcFrameGuard(
        onPayload: (data) => scan.encoded('/example/$call', data),
      );
      final frame = [0, 0, 0, 0, payload.length, ...payload];
      for (final byte in frame) {
        guard.add([byte]);
      }
      guard.finish();
      final clean = call == 'CheckHealth'
          ? v1.CheckHealthResponse.fromBuffer(payload).reason
          : v1.ConfigureResponse.fromBuffer(
              payload,
            ).configurationInfo['stream'];
      expect(clean, 'clean');
      expect(scan.findings.single, contains('$call encoded answer'));
      expect(scan.findings.join(), isNot(contains(canary)));
    });
  }
  test('report raw field positions and never untrusted values', () {
    final scan = SecretScanner([canary.codeUnits]);
    scan.answer(
      v1.ConfigureResponse(
        fieldErrors: [v1.FieldError(field_1: canary, message: canary)],
        configurationInfo: {canary: 'secret'}.entries,
      ),
    );
    scan.answer(
      v1.DeliverResponse(
        results: [
          v1.EventResult(),
          v1.EventResult(eventId: canary),
        ],
      ),
    );
    expect(
      scan.findings.join(),
      allOf(
        contains('field error 1'),
        contains('result 2'),
        isNot(contains(canary)),
      ),
    );
  });
}
