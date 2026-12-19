import 'package:correlia_server/src/plugin/plugin_rpc_connection.dart';
import 'package:test/test.dart';

void main() {
  for (final channel in StdioChannel.values) {
    test('forwarded ${channel.name} with extensions', () {
      final data = decodeStdioData([
        24,
        127,
        33,
        ...List.filled(8, 0),
        42,
        1,
        1,
        53,
        0,
        0,
        0,
        0,
        8,
        channel.index + 1,
        18,
        3,
        111,
        107,
        10,
      ]);
      expect(data.channel, channel);
      expect(data.payload, [111, 107, 10]);
    });
  }
  for (final bytes in [
    [8, 128],
    [8, 1, 18, 128],
    [8, 1, 18, 2, 1],
    [10, 1, 1],
    [8, 1, 16, 2],
    [8, 1, 0],
    [8, 1, 33, 1],
    [8, 1, 18, ...List.filled(10, 255), 1],
  ]) {
    test('reject malformed envelope $bytes', () {
      expect(
        () => decodeStdioData(bytes),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'reason',
            'malformed forwarded stdio message',
          ),
        ),
      );
    });
  }
  for (final number in [0, 3, 123]) {
    test('reject channel $number', () {
      expect(
        () => decodeStdioData([8, number]),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'reason',
            'unknown forwarded stdio channel $number',
          ),
        ),
      );
    });
  }
}
