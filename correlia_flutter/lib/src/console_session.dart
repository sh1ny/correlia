import 'dart:async';
import 'dart:convert';

import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/foundation.dart';

import 'alert_feed_controller.dart' show TimerFactory;
import 'console_connection.dart';

/// The zone value under which a request finds the future that aborts it.
const requestAbortZoneKey = #correliaRequestAbort;

/// The storage key that announces the current session to other tabs.
const sessionStorageKey = 'correliaSession';

/// The storage key of a pending sign-out of [handle].
String pendingSignOutKey(String handle) => 'pendingSignOut:$handle';

const _pendingPrefix = 'pendingSignOut:';

/// Browser storage shared by every tab of the console's origin.
///
/// Reads and writes may throw when the browser blocks storage.
abstract interface class ConsoleStorage {
  String? read(String key);
  void write(String key, String value);
  void remove(String key);

  /// Every key, in the order the browser lists them.
  List<String> keys();

  /// The key of each change another tab made, or null when it cleared all.
  Stream<String?> get changes;
}

/// The identity, sign-out and address calls of the console session.
abstract interface class SessionApi {
  /// Asks who the browser's cookie names.
  Future<SignedInPerson> whoAmI();

  /// Ends [handle] if the cookie still names it; [abort] cancels the request.
  Future<SignOutOutcome> signOut(
    String handle,
    String installation, {
    required Future<void> abort,
  });

  /// Closes the client's stream connection, so the next one upgrades with
  /// the browser's current cookie.
  Future<void> closeStreams();

  /// Fetches the console's config file again and rebuilds the client when
  /// it names another API address; [abort] cancels the fetch, body
  /// included. Completes normally only when the file was usable.
  Future<void> refreshAddress({required Future<void> abort});
}

/// A note the sign-in page or the console shows about an earlier session.
enum SessionNotice {
  /// A sign-out of the tab's session is pending and unconfirmed.
  notConfirmed(
    'Sign-out is not confirmed yet. Correlia keeps trying, and this browser does not use that session meanwhile.',
  ),

  /// The pending sign-out lives only in this page.
  cannotRemember(
    'Sign-out is not confirmed, and this browser cannot remember it. Keep this page open until Correlia confirms it.',
  ),

  /// Another session replaced the one this browser tried to end.
  mayStillBeOpen(
    'Your earlier session may still be open. An admin can end it, or it ends after 12 hours without use.',
  ),

  /// Browser storage cannot be read.
  storageBlocked(
    'This browser blocks storage for this page. The console cannot be used until storage is allowed.',
  );

  const SessionNotice(this.text);

  /// The sentence the page shows.
  final String text;
}

/// What the console shows for the browser's session.
sealed class ConsoleAccess {
  const ConsoleAccess();
}

/// The console is asking who is signed in.
final class AccessChecking extends ConsoleAccess {
  const AccessChecking();
}

/// A person is signed in; lists of [generation] may load.
final class AccessSignedIn extends ConsoleAccess {
  const AccessSignedIn(this.person, this.generation, {this.notice});
  final SignedInPerson person;
  final int generation;
  final SessionNotice? notice;
}

/// Nobody may use the console here: the sign-in page shows.
final class AccessSignedOut extends ConsoleAccess {
  const AccessSignedOut({this.notice, this.stoppedFor});
  final SessionNotice? notice;

  /// The session whose pending sign-out stopped this tab, if any.
  final String? stoppedFor;
}

/// The identity check answered HTTP 403.
final class AccessDenied extends ConsoleAccess {
  const AccessDenied();
}

/// The identity check got no answer.
final class AccessUnreachable extends ConsoleAccess {
  const AccessUnreachable({required this.offline});

  /// No answer at all, rather than a server failure.
  final bool offline;
}

/// Whether [error] answers that the browser has no usable session: an
/// RPC's HTTP 401, a stream's `authenticationFailed` or
/// `AccessRefused(signedOut)`.
bool signedOutAnswerFrom(Object error) => switch (error) {
  ServerpodClientUnauthorized() => true,
  AccessRefused(reason: AccessRefusedReason.signedOut) => true,
  _ => false,
};

/// Whether [error] answers that the session's person may not do this.
bool forbiddenAnswerFrom(Object error) => switch (error) {
  ServerpodClientForbidden() => true,
  AccessRefused(reason: AccessRefusedReason.forbidden) => true,
  _ => false,
};

/// Thrown instead of a request the session no longer permits.
final class SessionStopped implements Exception {
  const SessionStopped();
}

/// One pending sign-out, from storage or from this page's memory.
final class _Pending {
  _Pending(
    this.handle,
    this.installation,
    this.writtenAt, {
    this.memoryOnly = false,
  });

  /// A key whose value cannot be parsed; never sent until repaired.
  _Pending.damaged(this.handle)
    : installation = null,
      writtenAt = null,
      memoryOnly = false;

  final String handle;
  String? installation;
  int? writtenAt;
  final bool memoryOnly;
  int failures = 0;
  DateTime? eligibleAt;
  bool inFlight = false;
  bool needsAddress = false;
  bool addressTried = false;

  bool get damaged => installation == null;
}

/// The console's view of the browser's session and its sign-outs.
///
/// Every tab has one. It asks `whoAmI` before any list read, carries the
/// session's handle and a generation number for each list request, stops a
/// tab whose session has a pending sign-out, and sends the pending
/// sign-outs this page owns in rounds (D21).
final class ConsoleSession extends ChangeNotifier {
  ConsoleSession({
    required this.api,
    required this.storage,
    DateTime Function()? clock,
    TimerFactory? timerFactory,
  }) : _clock = clock ?? DateTime.now,
       _timers = timerFactory ?? Timer.new;

  final SessionApi api;
  final ConsoleStorage storage;
  final DateTime Function() _clock;
  final TimerFactory _timers;

  static final _installationShape = RegExp(r'^[0-9a-f]{32}$');

  ConsoleAccess _access = const AccessChecking();
  int _generation = 0;
  bool _uncertain = false;
  bool _typing = false;
  bool _disposed = false;
  bool _blocked = false;
  int _identifyFlight = 0;
  bool _identifying = false;

  /// The `whoAmI` flight a stopped tab started on its own to follow the
  /// session key, which typing cancels.
  int? _followFlight;

  /// Handles whose sign-out settled while the current `whoAmI` was out,
  /// and whether one of those replies cleared the browser's cookie.
  final _settledInFlight = <String>{};
  bool _clearedInFlight = false;

  /// A send of this page answered `session_changed`: the next person this
  /// tab admits is told the earlier session may still be open.
  bool _earlierMayBeOpen = false;
  int _identityFailures = 0;
  Timer? _identityRetry;
  Timer? _check;
  StreamSubscription<String?>? _changes;
  String? _lastSessionValue;

  /// Pending sign-outs this page sends, by handle.
  final _owned = <String, _Pending>{};

  /// Pending sign-outs that live only in this page's memory.
  final _memory = <String, _Pending>{};

  /// The keys of the round in progress, in sending order.
  List<String>? _round;
  int _roundNext = 0;
  int _inFlight = 0;
  Timer? _roundTimer;
  int _fetchSequence = 0;
  final _waitingForAddress = <_Pending>[];
  bool _fetching = false;

  /// Each round's members, in the order they were added, for tests.
  @visibleForTesting
  final rounds = <List<String>>[];

  /// Called when the lists of the current generation must reopen their
  /// streams and read once, after an uncertain identity proved unchanged.
  VoidCallback? onResumeLists;

  /// Called when a stream of the current generation ended because the
  /// server is starting: every list stops and shows that it waits, until
  /// [onResumeLists] or a new generation.
  VoidCallback? onHoldLists;

  /// What the console shows now.
  ConsoleAccess get access => _access;

  /// The generation that list requests must carry.
  int get generation => _generation;

  /// The handle list requests carry, when a person is signed in.
  String? get handle => switch (_access) {
    AccessSignedIn(:final person) => person.sessionHandle,
    _ => null,
  };

  /// Starts the tab: sends the pending sign-outs it finds, then asks who
  /// is signed in.
  void start() {
    _changes = storage.changes.listen(_storageChanged);
    if (!_loadPending()) {
      _block();
      return;
    }
    _startRound();
    unawaited(_identify(_generation));
  }

  /// Reads the session key and the pending sign-outs a page load sends.
  /// False when storage cannot be read.
  bool _loadPending() {
    try {
      final keys = storage.keys();
      _lastSessionValue = storage.read(sessionStorageKey);
      for (final key in keys) {
        if (!key.startsWith(_pendingPrefix)) continue;
        final pending = _readPending(key.substring(_pendingPrefix.length));
        if (pending != null) _owned.putIfAbsent(pending.handle, () => pending);
      }
    } on Object {
      return false;
    }
    return true;
  }

  /// Whether storage can be used now. A blocked tab reads it again: once it
  /// can, it loads the page's pending sign-outs as a page load does; while
  /// it cannot, the tab keeps saying storage is blocked (CS9o).
  bool _storageUsable() {
    if (!_blocked) return true;
    if (!_loadPending()) {
      _setAccess(const AccessSignedOut(notice: SessionNotice.storageBlocked));
      return false;
    }
    _blocked = false;
    // A round that blocked storage interrupted resumes where it stopped;
    // its sends and fetch may have ended meanwhile (CS9p).
    if (_round != null) {
      _pump();
    } else {
      _startRound();
    }
    return true;
  }

  /// Whether a request of [generation] may go out now. Reads the pending
  /// key of the tab's session first; on finding one it stops the tab.
  bool permits(int generation) {
    if (_disposed || generation != _generation || _uncertain) return false;
    final current = _access;
    if (current is! AccessSignedIn) return false;
    return _stillUsable(current.person.sessionHandle);
  }

  /// Whether a reply of [generation] may still change what the tab shows.
  /// False while a starting answer leaves the session uncertain, so no
  /// reply restores a list before `whoAmI` confirms the session (CS9k).
  bool current(int generation) =>
      !_disposed &&
      generation == _generation &&
      !_uncertain &&
      _access is AccessSignedIn;

  /// A list request or stream of [generation] was answered as signed out.
  void signedOutAnswer(int generation) {
    if (generation != _generation) return;
    final current = _access;
    if (current is! AccessSignedIn) return;
    if (!_stillUsable(current.person.sessionHandle)) return;
    _reset();
    _setAccess(const AccessChecking());
    unawaited(_identify(_generation));
  }

  /// A stream of [generation] ended because the server is starting: the
  /// session is uncertain until `whoAmI` answers.
  void startingAnswer(int generation) {
    if (generation != _generation || _uncertain) return;
    if (_access is! AccessSignedIn) return;
    _uncertain = true;
    _identityFailures = 0;
    onHoldLists?.call();
    _scheduleUncertainCheck();
  }

  void _scheduleUncertainCheck() {
    _identityRetry?.cancel();
    final seconds = [10, 20, 40, 60][_identityFailures.clamp(0, 3)];
    _identityRetry = _timers(Duration(seconds: seconds), () {
      if (_disposed || !_uncertain) return;
      unawaited(_checkUncertain(_generation));
    });
  }

  Future<void> _checkUncertain(int generation) async {
    final current = _access;
    if (current is! AccessSignedIn) return;
    final handle = current.person.sessionHandle;
    if (!_stillUsable(handle)) return;
    final Object? answer;
    try {
      answer = await api.whoAmI();
    } on Exception catch (error) {
      if (_disposed || generation != _generation || !_uncertain) return;
      if (signedOutAnswerFrom(error)) {
        _uncertain = false;
        _reset();
        _setAccess(const AccessSignedOut());
      } else if (forbiddenAnswerFrom(error)) {
        _uncertain = false;
        _reset();
        _setAccess(const AccessDenied());
      } else {
        _identityFailures++;
        _scheduleUncertainCheck();
      }
      return;
    }
    if (_disposed || generation != _generation || !_uncertain) return;
    _uncertain = false;
    final person = answer as SignedInPerson;
    if (person.sessionHandle == handle && _stillUsable(handle)) {
      // The same session, perhaps with a new role: show the person as the
      // server has them now, keeping the generation and the notice.
      if (_access case AccessSignedIn(:final generation, :final notice)) {
        _setAccess(AccessSignedIn(person, generation, notice: notice));
      }
      onResumeLists?.call();
      return;
    }
    if (_disposed || generation != _generation) return;
    _reset();
    _admit(person, _generation);
  }

  /// The sign-in page reports whether the person has typed anything.
  /// Typing that starts while an automatic follow check is out cancels
  /// it, so the person keeps their step and text (CS9i).
  set typing(bool value) {
    _typing = value;
    if (value && _followFlight == _identifyFlight && _identifying) {
      _identifyFlight++;
      _identifying = false;
      _followFlight = null;
    }
  }

  /// A sign-in or first-admin entry signed [person] in. The tab announces
  /// the new handle and then asks `whoAmI`, because the browser keeps
  /// whichever cookie arrived last.
  void entered(SignedInPerson person) {
    if (!_storageUsable()) return;
    try {
      storage.write(sessionStorageKey, person.sessionHandle);
      _lastSessionValue = person.sessionHandle;
    } on Object {
      // Other tabs learn of it from their next 401.
    }
    _reset();
    _setAccess(const AccessChecking());
    unawaited(_identify(_generation));
  }

  /// After an entry whose reply was lost: asks who is signed in and loads
  /// that person. True when a live session now opens the console.
  Future<bool> confirmEntry() async {
    if (!_storageUsable()) return false;
    _reset();
    await _identify(_generation, quiet: true);
    final current = _access;
    if (current is! AccessSignedIn) return false;
    // The entry's own announcement was lost with its reply: the other tabs
    // learn of the confirmed session here (CS7d).
    _announce(current.person.sessionHandle);
    return true;
  }

  /// Writes [value] to the session key, so other tabs get a storage event.
  void _announce(String value) {
    try {
      if (storage.read(sessionStorageKey) != value) {
        storage.write(sessionStorageKey, value);
      }
      _lastSessionValue = value;
    } on Object {
      // Other tabs learn of it from their next 401.
    }
  }

  /// "Try again" on the denied state: asks `whoAmI` once.
  void retryIdentity() {
    _reset();
    _setAccess(const AccessChecking());
    unawaited(_identify(_generation));
  }

  /// "Use another address" on the denied state: shows the sign-in page.
  void useAnotherAddress() {
    _reset();
    _setAccess(const AccessSignedOut());
  }

  /// The page became visible again or returned from the back-forward cache.
  void resumed() {
    if (_disposed || _blocked) return;
    _checkStorage();
  }

  /// Signs the current person out: remembers the sign-out first, stops
  /// the tab and sends it.
  void signOut() {
    final current = _access;
    if (current is! AccessSignedIn) return;
    _earlierMayBeOpen = false;
    final person = current.person;
    final handle = person.sessionHandle;
    final writtenAt = _clock().millisecondsSinceEpoch;
    final value = jsonEncode({
      'installation': person.installationId,
      'writtenAt': writtenAt,
    });
    var remembered = true;
    try {
      storage.write(pendingSignOutKey(handle), value);
    } on Object {
      remembered = false;
    }
    try {
      storage.write(sessionStorageKey, '');
      _lastSessionValue = '';
    } on Object {
      // The pending key, or this page's memory, stops the other tabs.
    }
    final pending = _Pending(
      handle,
      person.installationId,
      writtenAt,
      memoryOnly: !remembered,
    );
    if (!remembered) _memory[handle] = pending;
    _owned[handle] = pending;
    _reset();
    _setAccess(
      AccessSignedOut(
        stoppedFor: handle,
        notice: remembered ? null : SessionNotice.cannotRemember,
      ),
    );
    _addToRound(handle);
  }

  // ---------------------------------------------------------------------
  // Identity

  Future<void> _identify(
    int generation, {
    bool quiet = false,
    bool follow = false,
  }) async {
    if (_disposed || _blocked) return;
    if (_identifying) return;
    _identifying = true;
    _identityRetry?.cancel();
    final flight = ++_identifyFlight;
    _followFlight = follow ? flight : null;
    _settledInFlight.clear();
    _clearedInFlight = false;
    try {
      final person = await api.whoAmI();
      if (_disposed || flight != _identifyFlight) return;
      _identityFailures = 0;
      if (generation != _generation) return;
      if (_clearedInFlight || _settledInFlight.contains(person.sessionHandle)) {
        // The answer may predate a sign-out that settled while it was out,
        // or a reply that cleared the cookie: it proves nothing now (CS9q).
        _identifying = false;
        await _identify(generation, quiet: quiet, follow: follow);
        return;
      }
      _admit(person, generation);
    } on Exception catch (error) {
      if (_disposed || flight != _identifyFlight || generation != _generation) {
        return;
      }
      if (signedOutAnswerFrom(error)) {
        _identityFailures = 0;
        final (notice, stoppedFor) = switch (_access) {
          AccessSignedIn(:final notice) => (notice, null),
          AccessSignedOut(:final notice, :final stoppedFor) => (
            notice,
            stoppedFor,
          ),
          _ => (null, null),
        };
        // A tab leaving the stopped state drops the note; a page whose own
        // sends of an earlier page's keys are unconfirmed keeps it.
        final keep = stoppedFor == null && _anyUnconfirmed;
        _setAccess(
          AccessSignedOut(
            notice: switch (notice) {
              SessionNotice.notConfirmed ||
              null when keep => SessionNotice.notConfirmed,
              SessionNotice.notConfirmed => null,
              _ => notice,
            },
          ),
        );
      } else if (forbiddenAnswerFrom(error)) {
        _identityFailures = 0;
        _setAccess(const AccessDenied());
      } else if (quiet) {
        _setAccess(const AccessSignedOut());
      } else {
        _setAccess(AccessUnreachable(offline: consoleOffline(error)));
        final delay = consoleBackoff(_identityFailures++);
        _identityRetry = _timers(delay, () {
          if (!_disposed && _access is AccessUnreachable) {
            unawaited(_identify(_generation));
          }
        });
      }
    } finally {
      if (flight == _identifyFlight) _identifying = false;
    }
  }

  void _admit(SignedInPerson person, int generation) {
    // A signed-in tab shows no form, and a form going away does not report
    // that it is empty: what it typed must not hold the next blank form.
    _typing = false;
    final handle = person.sessionHandle;
    final _Pending? pending;
    try {
      pending = _pendingFor(handle);
    } on Object {
      _block();
      return;
    }
    if (pending != null) {
      if (pending.damaged) _repair(pending, person.installationId);
      _setAccess(
        AccessSignedOut(stoppedFor: handle, notice: _stoppedNotice(handle)),
      );
      _armCheck();
      return;
    }
    final carried = switch (_access) {
      AccessSignedOut(notice: SessionNotice.mayStillBeOpen) ||
      AccessSignedIn(notice: SessionNotice.mayStillBeOpen) => true,
      _ => false,
    };
    final notice = carried || _earlierMayBeOpen
        ? SessionNotice.mayStillBeOpen
        : null;
    _earlierMayBeOpen = false;
    // The tab now follows this person's session: a later change of the key
    // away from it, to empty included, is news (CS9e).
    _lastSessionValue = handle;
    _setAccess(AccessSignedIn(person, generation, notice: notice));
    _armCheck();
  }

  SessionNotice _stoppedNotice(String handle) => _memory.containsKey(handle)
      ? SessionNotice.cannotRemember
      : SessionNotice.notConfirmed;

  void _repair(_Pending pending, String installation) {
    if (!_installationShape.hasMatch(installation)) return;
    final writtenAt = _clock().millisecondsSinceEpoch;
    try {
      storage.write(
        pendingSignOutKey(pending.handle),
        jsonEncode({'installation': installation, 'writtenAt': writtenAt}),
      );
    } on Object {
      return;
    }
    final repaired = _Pending(pending.handle, installation, writtenAt);
    _owned[pending.handle] = repaired;
    _addToRound(pending.handle);
  }

  // ---------------------------------------------------------------------
  // Stopping and following

  /// Whether the tab may keep using [handle]; stops the tab otherwise.
  bool _stillUsable(String handle) {
    final _Pending? pending;
    try {
      pending = _pendingFor(handle);
    } on Object {
      _block();
      return false;
    }
    if (pending == null) return true;
    _stop(handle);
    return false;
  }

  void _stop(String handle) {
    _reset();
    _setAccess(
      AccessSignedOut(stoppedFor: handle, notice: _stoppedNotice(handle)),
    );
    _armCheck();
  }

  void _block() {
    if (_blocked) return;
    _blocked = true;
    _reset();
    _check?.cancel();
    _roundTimer?.cancel();
    _setAccess(const AccessSignedOut(notice: SessionNotice.storageBlocked));
  }

  /// Raises the generation, so every older reply is dropped, and closes
  /// the stream connection.
  void _reset() {
    _generation++;
    _uncertain = false;
    _identifyFlight++;
    _identifying = false;
    _identityRetry?.cancel();
    unawaited(api.closeStreams());
  }

  void _armCheck() {
    _check?.cancel();
    _check = _timers(const Duration(seconds: 2), () {
      if (_disposed || _blocked) return;
      _checkStorage();
      _armCheck();
    });
  }

  void _checkStorage() {
    switch (_access) {
      case AccessSignedIn(:final person):
        _stillUsable(person.sessionHandle);
      case AccessSignedOut(:final stoppedFor?):
        _leaveStopped(stoppedFor);
      case _:
        break;
    }
  }

  void _leaveStopped(String handle) {
    if (_typing || _identifying) return;
    final String? session;
    final _Pending? pending;
    try {
      session = storage.read(sessionStorageKey);
      pending = _pendingFor(handle);
    } on Object {
      _block();
      return;
    }
    final other = session != null && session.isNotEmpty && session != handle;
    if (!other && pending != null) return;
    // What the tab follows is what it last saw: a later change of the key,
    // to empty included, is news (CS9e).
    _lastSessionValue = session;
    final notice = switch (_access) {
      AccessSignedOut(notice: SessionNotice.mayStillBeOpen) =>
        SessionNotice.mayStillBeOpen,
      _ => null,
    };
    _generation++;
    _setAccess(AccessSignedOut(notice: notice));
    unawaited(_identify(_generation, follow: true));
  }

  void _storageChanged(String? key) {
    if (_disposed || _blocked) return;
    switch (_access) {
      case AccessSignedIn(:final person):
        final handle = person.sessionHandle;
        if (!_stillUsable(handle)) return;
        if (key != null && key != sessionStorageKey) return;
        final String? session;
        try {
          session = storage.read(sessionStorageKey);
        } on Object {
          _block();
          return;
        }
        final known = session == _lastSessionValue || session == handle;
        // What the tab follows is what it last saw, its own handle included,
        // so a later empty key is news (CS9e).
        _lastSessionValue = session;
        if (known) return;
        _reset();
        _setAccess(const AccessChecking());
        unawaited(_identify(_generation));
      case AccessSignedOut(:final stoppedFor?):
        _leaveStopped(stoppedFor);
      case _:
        break;
    }
  }

  // ---------------------------------------------------------------------
  // Pending sign-outs

  _Pending? _pendingFor(String handle) {
    if (_memory[handle] case final pending?) return pending;
    final raw = storage.read(pendingSignOutKey(handle));
    if (raw == null) return null;
    return _parsePending(handle, raw);
  }

  _Pending? _readPending(String handle) {
    final raw = storage.read(pendingSignOutKey(handle));
    if (raw == null) return null;
    return _parsePending(handle, raw);
  }

  _Pending _parsePending(String handle, String raw) {
    try {
      if (jsonDecode(raw) case {
        'installation': final String installation,
        'writtenAt': final int writtenAt,
      } when _installationShape.hasMatch(installation)) {
        return _Pending(handle, installation, writtenAt);
      }
    } on FormatException {
      // Damaged below.
    }
    return _Pending.damaged(handle);
  }

  bool _eligible(_Pending pending) {
    if (pending.damaged || pending.inFlight) return false;
    final at = pending.eligibleAt;
    return at == null || !_clock().isBefore(at);
  }

  void _startRound() {
    if (_disposed || _blocked || _round != null) return;
    if (!_reconcileOwned()) return;
    final members = _owned.values.where(_eligible).toList()
      ..sort((a, b) {
        final time = a.writtenAt!.compareTo(b.writtenAt!);
        return time != 0 ? time : a.handle.compareTo(b.handle);
      });
    if (members.isEmpty) {
      _scheduleNextRound();
      return;
    }
    _roundTimer?.cancel();
    _round = [for (final pending in members) pending.handle];
    rounds.add(List.of(_round!));
    _roundNext = 0;
    _pump();
  }

  void _addToRound(String handle) {
    final round = _round;
    if (round == null) {
      _startRound();
      return;
    }
    if (round.contains(handle)) return;
    round.add(handle);
    rounds.last.add(handle);
    _pump();
  }

  void _scheduleNextRound() {
    _roundTimer?.cancel();
    final waiting = _owned.values
        .where((pending) => !pending.damaged && !pending.inFlight)
        .map((pending) => pending.eligibleAt)
        .whereType<DateTime>()
        .toList();
    if (waiting.isEmpty) return;
    final next = waiting.reduce((a, b) => a.isBefore(b) ? a : b);
    final delay = next.difference(_clock());
    _roundTimer = _timers(delay.isNegative ? Duration.zero : delay, () {
      if (_round == null) _startRound();
    });
  }

  /// Sends the round's keys in order, at most 2 at a time. A key whose
  /// previous send needs the API address checked waits, outside the send
  /// slots, for one config fetch to finish, and keeps its place meanwhile.
  void _pump() {
    final round = _round;
    if (round == null || _disposed || _blocked) return;
    while (_inFlight < 2) {
      final _Pending? next = _nextToSend(round);
      if (next == null) break;
      _send(next);
    }
    if (_inFlight == 0 &&
        _roundNext >= round.length &&
        _waitingForAddress.isEmpty) {
      _round = null;
      _startRound();
    }
  }

  _Pending? _nextToSend(List<String> round) {
    while (true) {
      final ready = _waitingForAddress
          .where((p) => !p.needsAddress || p.addressTried)
          .firstOrNull;
      if (ready == null) break;
      _waitingForAddress.remove(ready);
      if (_stillPending(ready)) return ready;
    }
    while (_roundNext < round.length) {
      final pending = _owned[round[_roundNext++]];
      if (pending == null || pending.damaged || pending.inFlight) continue;
      if (!_stillPending(pending)) continue;
      if (pending.needsAddress) {
        pending.addressTried = false;
        _waitingForAddress.add(pending);
        _refreshAddress();
        continue;
      }
      return pending;
    }
    return null;
  }

  void _send(_Pending pending) {
    _inFlight++;
    pending.inFlight = true;
    pending.addressTried = false;
    final abort = Completer<void>();
    final timer = _timers(const Duration(seconds: 15), () {
      if (!abort.isCompleted) abort.complete();
    });
    var finished = false;
    void finish(SignOutOutcome? outcome) {
      if (finished) return;
      finished = true;
      timer.cancel();
      if (!abort.isCompleted) abort.complete();
      _inFlight--;
      pending.inFlight = false;
      if (_disposed) return;
      _answered(pending, outcome);
      _pump();
    }

    unawaited(abort.future.then((_) => finish(null)));
    api
        .signOut(pending.handle, pending.installation!, abort: abort.future)
        .then(finish, onError: (Object _) => finish(null));
  }

  void _answered(_Pending pending, SignOutOutcome? outcome) {
    switch (outcome) {
      case SignOutOutcome.signedOut ||
          SignOutOutcome.notSignedIn ||
          SignOutOutcome.sessionChanged:
        _settle(pending, outcome!);
      case SignOutOutcome.otherInstallation || null:
        // Unsettled: the key waits out its backoff and joins a later round.
        pending.failures++;
        pending.eligibleAt = _clock().add(_backoff(pending.failures - 1));
        pending.needsAddress = true;
        _refreshAddress();
        _unconfirmed(pending.handle);
    }
  }

  Duration _backoff(int failures) =>
      Duration(seconds: [10, 20, 40, 60][failures.clamp(0, 3)]);

  void _unconfirmed(String handle) {
    final current = _access;
    // The tab stopped for this handle, or a signed-out page that sends an
    // earlier page's key, shows that the sign-out is not confirmed.
    if (current is AccessSignedOut &&
        (current.stoppedFor == handle || current.stoppedFor == null) &&
        current.notice == null) {
      _setAccess(
        AccessSignedOut(
          stoppedFor: current.stoppedFor,
          notice: SessionNotice.notConfirmed,
        ),
      );
    }
  }

  /// Drops the stored sign-outs another page settled since this page took
  /// them: their keys are gone. Memory-only sign-outs and sends under way
  /// stay. False when storage cannot be read.
  bool _reconcileOwned() {
    try {
      for (final pending in _owned.values.toList()) {
        _stillPending(pending, read: true);
      }
    } on Object {
      _block();
      return false;
    }
    return true;
  }

  /// Whether [pending] is still this page's to send; forgets it when its
  /// stored key was removed by another page. With [read] a storage error is
  /// thrown; otherwise it blocks the tab.
  bool _stillPending(_Pending pending, {bool read = false}) {
    if (pending.memoryOnly || pending.inFlight) return true;
    final String? raw;
    try {
      raw = storage.read(pendingSignOutKey(pending.handle));
    } on Object {
      if (read) rethrow;
      _block();
      return false;
    }
    if (raw != null) return true;
    _owned.remove(pending.handle);
    _waitingForAddress.remove(pending);
    // A signed-out page whose last unconfirmed key was settled elsewhere
    // drops its note.
    if (_access case AccessSignedOut(
      stoppedFor: null,
      notice: SessionNotice.notConfirmed,
    ) when !_anyUnconfirmed) {
      _setAccess(const AccessSignedOut());
    }
    return false;
  }

  /// Whether a sign-out this page sends had an answer that left it open.
  bool get _anyUnconfirmed => _owned.values.any((p) => p.failures > 0);

  void _settle(_Pending pending, SignOutOutcome outcome) {
    final handle = pending.handle;
    _owned.remove(handle);
    _memory.remove(handle);
    if (!pending.memoryOnly) {
      try {
        storage.remove(pendingSignOutKey(handle));
      } on Object {
        // The next page load sends it again; every send is safe to repeat.
      }
    }
    final cleared = outcome == SignOutOutcome.signedOut;
    if (_identifying) {
      _settledInFlight.add(handle);
      if (cleared) _clearedInFlight = true;
    }
    if (cleared) _cookieCleared(handle);
    final changed = outcome == SignOutOutcome.sessionChanged;
    switch (_access) {
      case AccessSignedOut(:final stoppedFor) when stoppedFor == handle:
        _setAccess(
          AccessSignedOut(
            stoppedFor: handle,
            notice: changed ? SessionNotice.mayStillBeOpen : null,
          ),
        );
        _leaveStopped(handle);
      case AccessSignedOut(
            stoppedFor: null,
            notice: SessionNotice.notConfirmed,
          )
          when !_anyUnconfirmed:
        // The last unconfirmed key of an earlier page is settled.
        _setAccess(
          AccessSignedOut(
            notice: changed ? SessionNotice.mayStillBeOpen : null,
          ),
        );
      case AccessSignedOut(:final stoppedFor, notice: null) when changed:
        // The tab already left the stopped state, for example on another
        // tab's sign-in: the note still belongs on what it shows next.
        _setAccess(
          AccessSignedOut(
            stoppedFor: stoppedFor,
            notice: SessionNotice.mayStillBeOpen,
          ),
        );
      case AccessSignedIn(:final person) when person.sessionHandle != handle:
        // The browser's cookie is not the settled session: it may hold
        // none, or another one. Ask who is signed in, dropping every reply
        // of the session shown now; a session_changed note carries over.
        if (changed) _earlierMayBeOpen = true;
        _reset();
        _setAccess(const AccessChecking());
        unawaited(_identify(_generation));
      case AccessSignedIn(:final person, :final generation) when changed:
        _setAccess(
          AccessSignedIn(
            person,
            generation,
            notice: SessionNotice.mayStillBeOpen,
          ),
        );
      case _ when changed:
        _earlierMayBeOpen = true;
      case _:
        break;
    }
  }

  /// A `signedOut` reply for [handle] cleared the browser's cookie, whichever
  /// session it held by then: a sign-in that landed between the request and
  /// this reply lost its cookie too. The tab announces an empty session, so
  /// the other tabs ask `whoAmI`, and asks it itself when it shows another
  /// session (D21).
  void _cookieCleared(String handle) {
    _announce('');
    if (_access case AccessSignedIn(
      :final person,
    ) when person.sessionHandle != handle) {
      _reset();
      _setAccess(const AccessChecking());
      unawaited(_identify(_generation));
    }
  }

  /// Fetches the console's config again, one fetch at a time, with its own
  /// 5-second abort. A usable answer clears every key's address check; any
  /// end lets the keys that waited for it be sent.
  void _refreshAddress() {
    if (_fetching || _disposed) return;
    _fetching = true;
    final sequence = ++_fetchSequence;
    final abort = Completer<void>();
    final timer = _timers(const Duration(seconds: 5), () {
      if (!abort.isCompleted) abort.complete();
    });
    var done = false;
    void finish(bool usable) {
      if (done) return;
      done = true;
      timer.cancel();
      if (!abort.isCompleted) abort.complete();
      if (sequence != _fetchSequence) return;
      _fetching = false;
      if (_disposed) return;
      for (final pending in _owned.values) {
        if (usable) pending.needsAddress = false;
      }
      for (final pending in _waitingForAddress) {
        pending.addressTried = true;
      }
      _pump();
    }

    unawaited(abort.future.then((_) => finish(false)));
    api
        .refreshAddress(abort: abort.future)
        .then((_) => finish(true), onError: (Object _) => finish(false));
  }

  void _setAccess(ConsoleAccess value) {
    if (_disposed) return;
    _access = value;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _check?.cancel();
    _roundTimer?.cancel();
    _identityRetry?.cancel();
    unawaited(_changes?.cancel());
    super.dispose();
  }
}
