import 'dart:async';
import 'dart:io';

import 'package:correlia_server/src/access/access_command.dart';
import 'package:test/test.dart';

const _dataDir = '/srv/correlia/.serverpod/data';

void main() {
  group('AC21b the embedded identity check within the admission time', () {
    test(
      'a reply that never comes ends the check once the time is spent',
      () async {
        final never = Completer<List<List<Object?>>>();
        var asked = 0;
        final refusal =
            await checkEmbeddedIdentity(
              () {
                asked++;
                return never.future;
              },
              _dataDir,
              const Duration(milliseconds: 50),
            ).timeout(
              const Duration(seconds: 10),
              onTimeout: () => fail('the check waited past its time'),
            );
        expect(asked, 1);
        expect(refusal, contains('took longer than 5 seconds'));
        expect(refusal, contains('Nothing changed.'));
      },
    );

    test('no time left: refused without asking', () async {
      var asked = 0;
      final refusal = await checkEmbeddedIdentity(
        () async {
          asked++;
          return [
            [_dataDir, true],
          ];
        },
        _dataDir,
        Duration.zero,
      );
      expect(asked, 0);
      expect(refusal, contains('took longer than 5 seconds'));
    });

    test('a failed query is refused with nothing changed', () async {
      for (final failing in <Future<List<List<Object?>>> Function()>[
        () async => throw const SocketException('the cluster went away'),
        () => throw StateError('the query was rejected'),
      ]) {
        final refusal = await checkEmbeddedIdentity(
          failing,
          _dataDir,
          const Duration(seconds: 1),
        );
        expect(
          refusal,
          'Refused: the database checks could not read the database behind '
          'the socket. Nothing changed.',
        );
      }
    });

    test('the cluster at the data path over the socket passes', () async {
      expect(
        await checkEmbeddedIdentity(
          () async => [
            [_dataDir, true],
          ],
          _dataDir,
          const Duration(seconds: 1),
        ),
        isNull,
      );
    });

    for (final (name, rows) in [
      (
        'another data directory',
        [
          ['/srv/other/data', true],
        ],
      ),
      (
        'a TCP connection',
        [
          [_dataDir, false],
        ],
      ),
      ('no row', <List<Object?>>[]),
    ]) {
      test('$name is refused', () async {
        expect(
          await checkEmbeddedIdentity(
            () async => rows,
            _dataDir,
            const Duration(seconds: 1),
          ),
          'Refused: the database behind the socket is not the cluster at '
          '$_dataDir. Nothing changed.',
        );
      });
    }
  });
}
