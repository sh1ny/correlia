import 'dart:async';

import 'package:correlia_server/src/access/sign_in_codes.dart';
import 'package:correlia_server/src/access/sign_in_mail.dart';
import 'package:test/test.dart';

import '../integration/test_tools/serverpod_test_tools.dart';
import '../support/sign_in_bench.dart';
import '../support/test_smtp_server.dart';

/// A mail clock the test sets; deadlines fire when it passes them.
final class _TestMailClock implements MailClock {
  _TestMailClock(this._now);

  DateTime _now;
  final _timers = <({DateTime due, Completer<void> done})>[];

  @override
  DateTime now() => _now;

  @override
  Future<void> after(Duration duration) {
    final timer = (due: _now.add(duration), done: Completer<void>());
    _timers.add(timer);
    return timer.done.future;
  }

  /// Sets the clock to [instant] and fires every deadline due by then.
  void set(DateTime instant) {
    _now = instant;
    for (final timer in [..._timers]) {
      if (!timer.due.isAfter(instant)) {
        _timers.remove(timer);
        timer.done.complete();
      }
    }
  }
}

/// Records each send's start and how many run at once.
final class _RecordingMailer implements SignInMailer {
  _RecordingMailer(this.inner, this.clock);

  final SignInMailer inner;
  final MailClock clock;
  final starts = <({String address, String code, DateTime at})>[];
  var running = 0;
  var mostRunning = 0;
  final _changes = StreamController<void>.broadcast();

  Future<void> until(bool Function() condition) async {
    if (condition()) return;
    await for (final _ in _changes.stream) {
      if (condition()) return;
    }
  }

  @override
  Future<MailOutcome> send(
    String address,
    String code,
    Future<void> deadline,
  ) async {
    starts.add((address: address, code: code, at: clock.now()));
    running++;
    if (running > mostRunning) mostRunning = running;
    _changes.add(null);
    try {
      return await inner.send(address, code, deadline);
    } finally {
      running--;
      _changes.add(null);
    }
  }
}

void main() {
  withServerpod(
    'sign-in mail queue',
    (builder, _) {
      late SignInBench bench;

      setUp(() async {
        bench = await SignInBench.open(builder.build());
      });

      test('SI12d slow sends and an old queue', () async {
        final smtp = await TestSmtpServer.start(behaviour: SmtpBehaviour.hang);
        addTearDown(smtp.close);
        final t = bench.now;
        final clock = _TestMailClock(t);
        final mailer = _RecordingMailer(
          SmtpSignInMailer(
            SignInMailConfig(
              host: '127.0.0.1',
              port: smtp.port,
              sender: 'correlia@example.test',
              security: MailSecurity.none,
            ),
            command: testMailSendCommand(),
          ),
          clock,
        );
        final queueLines = StreamController<String>.broadcast();
        final queueLog = <String>[];
        final queue = SmtpMailQueue(
          mailer: mailer,
          clock: clock,
          log: (line) {
            bench.lines.add(line);
            queueLog.add(line);
            queueLines.add(line);
          },
        );
        final codes = ScriptedCodes();
        final service = bench.service(queue: queue, codes: codes);

        // Thirty invited people, each with a known earlier code; P and Q
        // already made four requests in a window that opened at T-30 min.
        final addresses = [
          for (var i = 0; i < 30; i++) 'person$i@example.test',
        ];
        final ids = <int>[];
        final earlier = <String>[];
        for (final (i, address) in addresses.indexed) {
          final id = await bench.person(address);
          ids.add(id);
          final code = '9${'$i'.padLeft(5, '0')}';
          earlier.add(code);
          await bench.seedCode(id, code);
        }
        const p = 27, q = 28, r = 29;
        for (final who in [p, q]) {
          await bench.seedHour(
            ids[who],
            count: 4,
            start: t.subtract(const Duration(minutes: 30)),
            last: t.subtract(const Duration(minutes: 5)),
          );
        }

        // All thirty mails are queued at T.
        for (final address in addresses) {
          expect(
            await service.requestCode(address),
            same(const RequestAnswered()),
          );
        }
        expect(codes.drawn, hasLength(30));

        Future<void> step(DateTime at, int connections) async {
          clock.set(at);
          await smtp.until(() => smtp.connections.length == connections);
          await mailer.until(() => mailer.starts.length == connections);
        }

        await smtp.until(() => smtp.connections.length == 4);
        await step(t.add(const Duration(seconds: 30)), 8);

        // At T+30 s, P, Q and R ask again and are held by the minute limit.
        await bench.setClock(t.add(const Duration(seconds: 30)));
        final heldDigests = [
          for (final who in [p, q, r]) (await bench.code(ids[who]))!.digest,
        ];
        for (final who in [p, q, r]) {
          expect(
            await service.requestCode(addresses[who]),
            same(const RequestAnswered()),
          );
        }
        expect(codes.drawn, hasLength(30));
        expect([
          for (final who in [p, q, r]) (await bench.code(ids[who]))!.digest,
        ], heldDigests);

        await step(t.add(const Duration(seconds: 60)), 12);
        await step(t.add(const Duration(seconds: 90)), 16);

        // At T+120 s the freed senders take two-minute-old mails and drop
        // every one of them.
        final dropped = queueLines.stream
            .where((l) => l.startsWith('Sign-in mail dropped'))
            .take(14)
            .toList();
        clock.set(t.add(const Duration(seconds: 120)));
        await dropped;
        await mailer.until(() => mailer.running == 0);

        expect(smtp.connections, hasLength(16));
        expect(mailer.mostRunning, 4);
        expect(smtp.mostOpen, lessThanOrEqualTo(4));
        expect(
          [for (final s in mailer.starts) s.at.difference(t).inSeconds],
          [
            for (final at in [0, 30, 60, 90]) ...List.filled(4, at),
          ],
        );
        expect(
          [for (final s in mailer.starts) s.address],
          addresses.take(16).toList(),
        );
        expect(
          queueLog.where((l) => l.contains('abandoned after 30 seconds')),
          hasLength(16),
        );
        expect(
          queueLog.where((l) => l.startsWith('Sign-in mail dropped')),
          hasLength(14),
        );

        for (var i = 16; i < 30; i++) {
          final stored = (await bench.code(ids[i]))!;
          expect(stored.challenge, 2, reason: addresses[i]);
          expect(
            stored.digest,
            expectedDigest(ids[i], 2, codes.drawn[i]),
            reason: addresses[i],
          );
          expect(
            await bench.hourCount(ids[i]),
            i == p || i == q ? 5 : 1,
            reason: addresses[i],
          );
        }
        expect(await bench.budget(mailBudgetName), 30);
        for (var i = 16; i < 30; i++) {
          expect(
            await service.enterCode(addresses[i], earlier[i]),
            same(const EntryRefused()),
            reason: addresses[i],
          );
        }

        // At T+121 s, P and Q are held by the hourly limit; R gets a new
        // code, and its mail goes out at once.
        final later = t.add(const Duration(seconds: 121));
        await bench.setClock(later);
        clock.set(later);
        for (final who in [p, q, r]) {
          expect(
            await service.requestCode(addresses[who]),
            same(const RequestAnswered()),
          );
        }
        expect(codes.drawn, hasLength(31));
        final rCode = codes.drawn.last;
        final rStored = (await bench.code(ids[r]))!;
        expect(rStored.digest, expectedDigest(ids[r], 3, rCode));
        for (final who in [p, q]) {
          expect(
            (await bench.code(ids[who]))!.digest,
            expectedDigest(ids[who], 2, codes.drawn[who]),
          );
        }
        await mailer.until(() => mailer.starts.length == 17);
        expect(mailer.starts.last.address, addresses[r]);
        expect(mailer.starts.last.code, rCode);
        expect(mailer.starts.last.at, later);
        await smtp.until(() => smtp.connections.length == 17);

        queue.close();
        clock.set(later.add(mailSendDeadline));
        await mailer.until(() => mailer.running == 0);
        bench.expectNoSecretsLogged([
          ...addresses,
          ...codes.drawn,
          ...earlier,
        ]);
        await queueLines.close();
      });
    },
    rollbackDatabase: RollbackDatabase.disabled,
    testGroupTagsOverride: ['db'],
  );
}
