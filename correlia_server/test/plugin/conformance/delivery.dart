part of 'conformance_suite.dart';

final class _Delivery {
  _Delivery(this.session);
  final ConformanceSession session;
  CheckReport get report => session.report;
  final pending = <int, Map<String, v1.Event>>{};
  final requests = StreamController<v1.DeliverRequest>();
  final done = Completer<void>();
  bool closed = false;
  late Completer<void> answered;

  Future<void> exercise(v1.DeliveryLimits limits) async {
    final profile = session.profile;
    final events = {for (final event in profile.events) event.eventId: event};
    final bytes = profile.events.fold(
      0,
      (n, event) => n + event.payload.length,
    );
    final issue = switch (events.length) {
      _
          when events.length != profile.events.length ||
              events.containsKey('') ||
              !events.containsKey(profile.mustReject) ||
              events.length < 2 =>
        'invalid event ids',
      _ when events.length > min(64, limits.maxEventsPerBatch) =>
        'max_events_per_batch',
      _ when bytes > min(1 << 20, limits.maxBytesPerBatch.toInt()) =>
        'max_bytes_per_batch',
      _ => null,
    };
    if (issue != null) {
      report.failures.add('profile error: $issue');
      return;
    }
    final responses = v1.OutputServiceClient(
      session.host.channel,
    ).deliver(requests.stream);
    responses.listen(
      _answer,
      onError: (Object error) {
        report.failures.add('Deliver RPC failed');
      },
      onDone: _end,
    );
    session.triggers.onDeliver?.call(session);
    for (var sequence = 1; sequence <= 2 && !done.isCompleted; sequence++) {
      answered = Completer();
      pending[sequence] = events;
      requests.add(
        v1.DeliverRequest(sequence: Int64(sequence), events: events.values),
      );
      try {
        await session.wait(
          WaitStage.answer,
          Future.any([answered.future, done.future]),
        );
      } on TimeoutException {
        report.failures.add('no answer while the stream is open');
        break;
      }
      if (report.failures.isNotEmpty) break;
    }
    closed = true;
    unawaited(requests.close());
    try {
      await session.wait(WaitStage.halfClose, done.future);
    } on TimeoutException {
      report.failures.add('no Deliver completion after half-close');
      await responses.cancel();
    }
  }

  void _answer(v1.DeliverResponse answer) {
    session.scanner.answer(answer);
    final sequence = answer.sequence.toInt();
    final batch = pending.remove(sequence);
    final error = validateDeliverAnswer(answer, batch);
    if (error != null) {
      final position = error.position;
      final where = position == null
          ? ''
          : ' for ${_label(answer.results[position].eventId, position)}';
      report.failures.add('Deliver ${error.rule.label}$where');
    } else {
      report.sequences.add(sequence);
      for (final (index, result) in answer.results.indexed) {
        final required = result.eventId == session.profile.mustReject;
        final rejected =
            result.outcome == v1.DeliveryOutcome.DELIVERY_OUTCOME_REJECTED;
        if (rejected != required) {
          report.failures.add(
            'Deliver ${required ? 'missing' : 'unexpected'} rejection ${_label(result.eventId, index)}',
          );
          break;
        }
      }
    }
    if (!answered.isCompleted) answered.complete();
  }

  String _label(String id, int index) =>
      session.profile.events.any((e) => e.eventId == id) &&
          RegExp(r'^[A-Za-z0-9._-]{1,128}$').hasMatch(id) &&
          !session.scanner.contains(id)
      ? id
      : 'result ${index + 1}';
  void _end() {
    if (!closed) {
      report.failures.add(
        'Deliver completed before half-close${pending.isEmpty ? '' : ': unanswered ${pending.keys.join(', ')}'}',
      );
    } else if (pending.isNotEmpty) {
      report.failures.add(
        'Deliver completed with unanswered sequences: ${pending.keys.join(', ')}',
      );
    }
    report.completed = true;
    done.complete();
  }
}
