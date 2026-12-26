@Tags(['e2e'])
library;

import 'dart:async';
import 'dart:io';

import 'package:correlia_client/correlia_client.dart';
import 'package:test/test.dart';

import '../../tool/demo/evidence.dart';
import '../support/child_server.dart';
import '../support/output_process.dart';
import '../support/smtp_receiver.dart';
import '../support/test_people.dart';

const _hangGuard = Duration(seconds: 45);

void main() {
  test(
    'Demo replay does not report recovery until the reserved delivery commits',
    () async {
      await withOutputProcess((db, env, receiver, children) async {
        final gate = env['TEST_GATE_PATH']!;
        final release = File(gate);
        final acknowledged = Completer<void>();
        var recovering = false;
        final subscription = receiver.listen((request) async {
          final accept = recovering;
          await request.drain<void>();
          request.response.statusCode = accept ? 204 : 422;
          await request.response.close();
          if (accept && !acknowledged.isCompleted) acknowledged.complete();
        });
        final people = TestPeople(await SmtpReceiver.start());
        addTearDown(people.close);
        final occupiedApi = await HttpServer.bind(InternetAddress.anyIPv6, 0);
        addTearDown(() => occupiedApi.close(force: true));
        occupiedApi.listen((request) {
          request.response.statusCode = HttpStatus.serviceUnavailable;
          unawaited(request.response.close());
        });
        // The forced collision must not depend on how fast the first VM reaches
        // bind; the test timeout is the hang guard.
        final readyAt = DateTime.now();
        var firstPick = true;
        final server = await ChildServer.startOnSharedCluster(
          serverDir: Directory.current,
          database: db,
          readyClock: () => readyAt,
          vmArgs: const ['-Dcorrelia.testHooks=true'],
          portPicker: () async {
            if (firstPick) {
              firstPick = false;
              return occupiedApi.port;
            }
            final socket = await ServerSocket.bind(
              InternetAddress.loopbackIPv4,
              0,
            );
            final port = socket.port;
            await socket.close();
            return port;
          },
          environment: {
            ...env,
            ...people.smtp,
            'CORRELIA_TEST_RELAY_COMPLETION_GATE': gate,
          },
        );
        children.add(server);
        await server.waitForReadyEvent();
        expect(server.attempts, greaterThan(1));
        expect(server.apiPort, isNot(occupiedApi.port));
        final client = people.client(
          server,
          (await people.join(server, 'admin-too', PersonRole.admin)).token,
        );
        final dbConnection = await outputConnection(db);
        final changes = StreamIterator(
          dbConnection.channels.all.where(
            (event) => event.channel == 'demo_delivery',
          ),
        );
        final filter = QueueFailureFilter(
          kind: QueueFailureKind.delivery,
          scopeId: outputId,
        );
        Future<List<QueueFailure>> failures() async =>
            (await client.deadLetter.list(filter, limit: 3)).failures;
        Future<QueueOutputStatus> lane() async =>
            (await client.deadLetter.status()).outputs.singleWhere(
              (lane) => lane.outputId == outputId,
            );
        try {
          await dbConnection.execute('''
          CREATE FUNCTION demo_delivery_notify() RETURNS trigger AS \$\$
            BEGIN
              PERFORM pg_notify('demo_delivery', NEW.status);
              RETURN NEW;
            END
          \$\$ LANGUAGE plpgsql
        ''');
          await dbConnection.execute('''
          CREATE TRIGGER demo_delivery AFTER UPDATE OF status ON outbox
          FOR EACH ROW EXECUTE FUNCTION demo_delivery_notify()
        ''');
          await dbConnection.execute('LISTEN demo_delivery');
          var next = changes.moveNext();
          Future<void> waitFor(String state) async {
            while (await next.timeout(_hangGuard)) {
              final matched = changes.current.payload == state;
              next = changes.moveNext();
              if (matched) return;
            }
            fail('outbox did not reach $state');
          }

          await postOutputAlert(server);
          await waitFor('dead');
          final dead = (await failures()).single;
          recovering = true;
          final reported = <String>[];
          final sawPendingCommit = Completer<void>();
          var probes = 0;
          final replay = replayDemoDelivery(
            client.deadLetter,
            dead,
            acknowledged: () {
              if (!acknowledged.isCompleted) return false;
              if (++probes == 2) sawPendingCommit.complete();
              return true;
            },
            verifyRecovered: () async {
              final committed = await lane();
              expect((committed.usedRows, committed.usedBytes), (0, 0));
              expect(await failures(), isEmpty);
            },
            report: reported.add,
            limit: _hangGuard,
          );
          await acknowledged.future.timeout(_hangGuard);
          await waitForFile(File('$gate.entered'));
          final reserved = await lane();
          expect(reserved.usedRows, 1);
          expect(reserved.usedBytes, greaterThan(0));
          await Future.any([
            sawPendingCommit.future,
            replay,
          ]).timeout(_hangGuard);
          expect(
            sawPendingCommit.isCompleted,
            isTrue,
            reason: 'the replay must check the reserved lane',
          );
          expect(reported, isEmpty);
          await release.writeAsString('release');
          await waitFor('delivered');
          await replay;
          expect(reported, [
            'Delivery replay $outputId #${dead.occurrence}: committed; JetStream unchanged.',
          ]);
        } finally {
          await release.writeAsString('release');
          await changes.cancel();
          await dbConnection.close();
          client.close();
          await subscription.cancel();
        }
      });
    },
    timeout: const Timeout(Duration(minutes: 4)),
  );
}

Future<void> waitForFile(File file) async {
  if (file.existsSync()) return;
  final events = StreamIterator(file.parent.watch());
  try {
    var next = events.moveNext();
    final clock = Stopwatch()..start();
    while (!file.existsSync()) {
      if (!await next.timeout(_hangGuard - clock.elapsed)) {
        fail('Filesystem watch closed before the completion gate');
      }
      next = events.moveNext();
    }
  } finally {
    await events.cancel();
  }
}
