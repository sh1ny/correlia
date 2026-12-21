import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:test/test.dart';

void main() {
  group('SI20b the browser label is derived', () {
    const ios =
        'Mozilla/5.0 (iPhone; CPU iPhone OS 17_4 like Mac OS X) '
        'AppleWebKit/605.1.15 (KHTML, like Gecko)';
    const android =
        'Mozilla/5.0 (Linux; Android 14; Pixel 8) '
        'AppleWebKit/537.36 (KHTML, like Gecko)';
    final cases = {
      '$ios CriOS/124.0.6367.111 Mobile/15E148 Safari/604.1': 'Chrome on iOS',
      '$ios EdgiOS/124.0.2478.50 Version/17.0 Mobile/15E148 Safari/604.1':
          'Edge on iOS',
      '$ios FxiOS/125.0 Mobile/15E148 Safari/605.1.15': 'Firefox on iOS',
      '$ios Version/17.4 Mobile/15E148 Safari/604.1': 'Safari on iOS',
      '$android Chrome/124.0.0.0 Mobile Safari/537.36 EdgA/124.0.2478.62':
          'Edge on Android',
      '$android Chrome/124.0.0.0 Mobile Safari/537.36': 'Chrome on Android',
      'Mozilla/5.0 (X11; Linux x86_64; rv:125.0) Gecko/20100101 '
              'Firefox/125.0':
          'Firefox on Linux',
      'curl/8.5.0': 'Other on Other',
    };
    for (final MapEntry(key: agent, value: label) in cases.entries) {
      test('names $label', () => expect(browserLabel(agent), label));
    }
  });
}
