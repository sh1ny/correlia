import 'dart:async';
import 'dart:collection';
import 'dart:math';

import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/foundation.dart';

import 'alert_feed_controller.dart' show TimerFactory;
import 'console_api.dart';
import 'console_connection.dart';
import 'console_source_ids.dart';
import 'incident_name_lookup.dart';
import 'incident_query.dart';

/// The member history already loaded for an expanded incident.
final class IncidentPanel {
  IncidentPanel._(this.id);

  /// The incident's decimal ID.
  final String id;
  final _shown = <String, ConsoleIncidentMember>{};
  final _cohorts = <_Cohort>[];
  _DetailJob? _failed;
  bool _refreshFailed = false;
  bool _announceRefreshFailure = false;
  String? _firstThrough;
  int _revision = 0;
  int _refreshOffset = 0;
  bool _refreshAgain = false;
  bool _loading = false;
  int _acceptedTotal = 0;
  String? _acceptedThrough;
  List<ConsoleIncidentRelation> _related = const [];
  DateTime? _lastRead;
  DateTime? _frozenAt;

  /// Members in the order the reader first saw them.
  Iterable<ConsoleIncidentMember> get rows => _shown.values;

  /// A stable, directly indexed view for lazy member row layout.
  List<ConsoleIncidentMember> get renderedRows =>
      _rendered ??= _shown.values.toList(growable: false);
  List<ConsoleIncidentMember>? _rendered;

  /// The current relationships, separate from the member order.
  List<ConsoleIncidentRelation> get related => _related;

  /// Whether [related] leaves out incidents the person may not see.
  bool get linkedElsewhere => _linkedElsewhere;
  bool _linkedElsewhere = false;

  /// Accepts both facts of one reply. A reply without [related] has neither.
  void _relate(
    List<ConsoleIncidentRelation>? related, {
    required bool elsewhere,
  }) {
    if (related == null) return;
    _related = related;
    _linkedElsewhere = elsewhere;
  }

  /// Whether a first page or explicit continuation is in progress.
  bool get loading => _loading;

  /// Whether a page failed without clearing previously shown members.
  bool get failed => _failed != null;

  /// Whether refreshing already shown alerts failed.
  bool get refreshFailed => _refreshFailed;

  /// Claims the live announcement once, even if the stale panel is reopened.
  bool takeRefreshFailureAnnouncement() {
    final announce = _announceRefreshFailure;
    _announceRefreshFailure = false;
    return announce;
  }

  /// Whether an accepted cohort still has unread alerts.
  bool get hasMore =>
      _cohorts.any((c) => c.cursor != null || c.tail.isNotEmpty);

  /// When the panel last had data before it fell out of the list.
  DateTime? get frozenAt => _frozenAt;

  /// The number of retained members still waiting outside accepted cohorts.
  int arrivals(int currentTotal) =>
      (currentTotal - _acceptedTotal).clamp(0, currentTotal);
}

final class _Cohort {
  _Cohort(this.after, this.through, this.cursor);
  final String? after;
  final String through;
  String? cursor;
  final tail = Queue<ConsoleIncidentMember>();
}

/// How a change of the saved views ended.
enum ViewAnswer {
  done,

  /// Another view has the name.
  duplicate,

  /// The person already has as many views as the server keeps.
  full,

  /// The server refused the name or the address.
  invalid,

  /// Nobody knows. The change may still happen.
  unknown,
}

enum _Page { first, more, accept, refresh }

final class _DetailJob {
  _DetailJob(this.panel, this.mode) : revision = panel._revision;
  final IncidentPanel panel;
  final _Page mode;
  final int revision;
  final finished = Completer<void>();
  bool rebase = false;
  int? refreshOffset;
}

/// Follows one current incident list and serializes its member reads.
final class IncidentFeedController extends ChangeNotifier {
  /// Uses the console's clock and shared access state if supplied.
  ///
  /// Every random wait comes from one call of [nextInt], like [Random.nextInt].
  IncidentFeedController({
    required this._api,
    DateTime Function()? clock,
    TimerFactory? timerFactory,
    int Function(int max)? nextInt,
    ValueNotifier<ConsoleStop?>? access,
    this._recheck,
    this._accepts,
    ConsoleSourceIds? sourceIds,
  }) : clock = clock ?? DateTime.now,
       sourceIds = sourceIds ?? ConsoleSourceIds(),
       _ownsSourceIds = sourceIds == null,
       _timer = timerFactory ?? Timer.new,
       _nextInt = nextInt ?? Random().nextInt,
       _access = access ?? ValueNotifier(null),
       _ownsAccess = access == null {
    _access.addListener(_accessChanged);
  }

  static const _safetyInterval = Duration(seconds: 10);

  /// The longest random wait, in milliseconds.
  static const _maxWait = 1000;
  final IncidentConsoleApi _api;
  final TimerFactory _timer;
  final int Function(int max) _nextInt;
  final ValueNotifier<ConsoleStop?> _access;

  /// Asks who is signed in before a broken stream is opened again.
  final Future<void> Function()? _recheck;

  /// Whether a reply with this access stamp may change the list.
  final bool Function(String stamp)? _accepts;
  final bool _ownsAccess;
  final bool _ownsSourceIds;

  /// Source presentation shared with the Alerts list for this page.
  final ConsoleSourceIds sourceIds;

  /// The operator console's clock for labels and update timers.
  final DateTime Function() clock;
  final _panels = <String, IncidentPanel>{};
  final _collapsedStale = <String, IncidentPanel>{};
  final _details = Queue<_DetailJob>();
  final _refresh = <IncidentPanel>{};
  StreamSubscription<FeedWakeUp>? _stream;
  Timer? _safety;
  Timer? _retry;
  Timer? _delay;
  Timer? _wake;
  Future<void>? _running;
  bool _started = false;
  bool _disposed = false;
  bool _due = false;
  bool _busy = false;
  bool _wantSnapshot = true;
  bool _afterList = false;

  /// Whether the person is still being checked after an outage.
  bool _checking = false;
  int _epoch = 0;

  /// Goes up with each choice, so an answer to an earlier one is dropped.
  int _edit = 0;
  ConsoleIncidentQuery? _query = defaultIncidentQuery;
  int? _openTotal;
  bool _viewsKnown = false;
  List<ConsoleSavedView>? _savedViews;
  bool _changingViews = false;
  int _streamEpoch = 0;
  int _failures = 0;
  ConsolePhase _phase = ConsolePhase.loading;
  ConsoleIncidentSnapshot? _window;
  Map<String, ConsoleIncidentView> _current = const {};
  Map<String, ConsoleIncidentView> _updates = const {};
  DateTime? _lastRead;
  Duration? _retryDelay;

  /// The last complete window, with all four totals from the same read.
  ConsoleIncidentSnapshot? get window => _window;

  /// What the list shows, or null while the address asks for nothing valid.
  ConsoleIncidentQuery? get query => _query;

  /// How many incidents are open, whatever the list shows.
  ///
  /// It stays from the last accepted answer while a new choice loads.
  int? get openTotal => _openTotal;

  /// Whether a server has said which views the person saved.
  bool get viewsKnown => _viewsKnown;

  /// The person's saved views, or null if the server keeps none or has not
  /// answered yet.
  ///
  /// Like [openTotal] they stay while a new choice loads or fails.
  List<ConsoleSavedView>? get savedViews => _savedViews;

  /// Whether a change of the saved views still waits for its answer.
  bool get changingViews => _changingViews;

  /// Whether the saved views can be changed over the present connection.
  bool get canChangeViews => _savedViews != null && _online;

  /// The current connection state.
  ConsolePhase get phase => _phase;

  /// When the last complete list was accepted by this tab.
  DateTime? get lastRead => _lastRead;

  /// The selected retry interval for connection and read errors.
  Duration? get retryDelay => _retryDelay;

  /// The panel kept for [id], or `null` when it is collapsed.
  IncidentPanel? panel(String id) => _panels[id];

  /// Whether any panel is open, including a frozen panel.
  bool get hasOpenPanels => _panels.isNotEmpty;

  /// Runs one UI deadline using the console's injected timer.
  Timer schedule(Duration delay, VoidCallback callback) =>
      _timer(delay, callback);

  /// Looks up the names in the menu of [kind]. It asks beside the list and never moves it.
  ///
  /// The caller disposes of it when the menu closes.
  IncidentNameLookup lookUp(ConsoleChoiceKind kind) => IncidentNameLookup(
    kind: kind,
    ask: (prefix) => _api.choices(kind, prefix),
    timer: _timer,
    list: this,
    offline: () => !_online,
    read: () => _read,
    answers: _answers,
    accepts: _accepted,
    stops: _stopFor,
  );

  /// Saves what the list shows as [name].
  ///
  /// The answer is null if nothing was sent or the person is no longer the
  /// same. A change is never sent twice.
  Future<ViewAnswer?> saveView(String name) => _changeViews(
    () => _api.saveView(name, incidentAddress(_query!).toString()),
  );

  /// Removes the saved view [id]. It answers like [saveView].
  Future<ViewAnswer?> removeView(String id) =>
      _changeViews(() => _api.removeView(id));

  Future<ViewAnswer?> _changeViews(Future<void> Function() send) async {
    if (!_enabled || !canChangeViews || _changingViews) return null;
    _changingViews = true;
    notifyListeners();
    ViewAnswer answer;
    try {
      await send();
      answer = .done;
    } catch (error) {
      if (!_enabled || _stopFor(error)) return null;
      answer = switch (error) {
        IncidentConsoleException(code: 'duplicate_view_name') => .duplicate,
        IncidentConsoleException(code: 'view_limit') => .full,
        IncidentConsoleException(
          code: 'invalid_view_name' || 'invalid_view_description',
        ) =>
          .invalid,
        _ => .unknown,
      };
    }
    if (!_enabled) return null;
    _changingViews = false;
    if (answer != .duplicate && answer != .invalid) unawaited(pull());
    notifyListeners();
    return answer;
  }

  /// The current canonical window row for [id].
  ConsoleIncidentView? currentRow(String id) => _current[id];

  /// The values that the last answer gave for [id], also outside its window.
  ///
  /// They only update a row that is still on screen.
  ConsoleIncidentView? updatedRow(String id) => _updates[id];

  /// Starts the list again with [query], or stops reading it when null.
  ///
  /// The subscriptions, the safety schedule and the known source IDs stay.
  /// A wait for the list does not.
  void show(ConsoleIncidentQuery? query) {
    if (_disposed || query == _query) return;
    _query = query;
    _edit++;
    if (query == null) _openTotal = null;
    if (!_enabled) return;
    _cancelWake();
    if (_busy) {
      // Otherwise [_retry] belongs to a lost connection and has to stay.
      _retry?.cancel();
      _busy = false;
    }
    _forget();
    if (_phase == ConsolePhase.error || _phase == ConsolePhase.delayed) {
      _phase = ConsolePhase.live;
      _retryDelay = null;
    }
    notifyListeners();
    if (_started) unawaited(pull());
  }

  /// Drops the answer, its panels and everything still waiting to be read.
  void _forget() {
    for (final job in _details) {
      job.finished.complete();
    }
    _details.clear();
    _refresh.clear();
    _panels.clear();
    _collapsedStale.clear();
    _current = const {};
    _updates = const {};
    _window = null;
    _lastRead = null;
    _due = false;
    _wantSnapshot = true;
  }

  /// Starts both the wake-up subscription and the first snapshot once.
  Future<void> start() {
    if (_started || _disposed) return _running ?? Future.value();
    _started = true;
    _connect();
    _armSafety();
    _armDelay();
    return pull();
  }

  bool get _enabled => !_disposed && _access.value == null;
  bool get _offline => _phase == ConsolePhase.offline || _checking;
  bool get _online => !_offline && _phase != ConsolePhase.reconnecting;

  /// Coalesces a requested list read into the one incident request queue.
  Future<void> pull() {
    if (!_enabled || _offline || _query == null) return Future.value();
    _cancelWake();
    _due = true;
    return _pump();
  }

  /// Draws a new wait, so that open consoles do not all read together.
  Duration _draw() => Duration(milliseconds: _nextInt(_maxWait + 1));

  void _cancelWake() {
    _wake?.cancel();
    _wake = null;
  }

  void _connect() {
    final generation = ++_streamEpoch;
    try {
      _stream = _api.wakeUps().listen(
        (_) {
          if (!_enabled || generation != _streamEpoch) return;
          _confirmTransport();
          if (_query == null) return;
          if (_busy) {
            _due = true;
            return;
          }
          _wake ??= _timer(_draw(), () {
            _wake = null;
            unawaited(pull());
          });
        },
        onError: (Object error, StackTrace stack) {
          if (generation != _streamEpoch || !_enabled) return;
          if (!_stopFor(error)) _lost();
        },
        onDone: () {
          if (generation == _streamEpoch && _enabled) _lost();
        },
      );
    } catch (error) {
      if (!_stopFor(error)) _lost();
    }
  }

  /// Stops both lists when [error] says that the reader may not go on.
  bool _stopFor(Object error) {
    final stop = consoleStop(error);
    if (stop != null) _access.value = stop;
    return stop != null;
  }

  void _cancelStream() {
    _streamEpoch++;
    final subscription = _stream;
    _stream = null;
    if (subscription != null) unawaited(subscription.cancel());
  }

  void _lost() {
    _epoch++;
    _wantSnapshot = true;
    _busy = false;
    _checking = false;
    _cancelStream();
    _delay?.cancel();
    _cancelWake();
    _phase = ConsolePhase.offline;
    _retry?.cancel();
    final delay = _retryDelay = consoleBackoff(_failures++);
    _retry = _timer(delay, () async {
      if (!_enabled) return;
      _phase = ConsolePhase.reconnecting;
      notifyListeners();
      if (_recheck case final recheck?) {
        final generation = _epoch;
        _checking = true;
        try {
          await recheck();
        } catch (error) {
          if (_valid(generation) && !_stopFor(error)) _lost();
          return;
        }
        if (!_valid(generation)) return;
        _checking = false;
      }
      _connect();
      if (!_offline) unawaited(pull());
    });
    notifyListeners();
  }

  void _armSafety() {
    if (!_enabled) return;
    _safety = _timer(_safetyInterval, () {
      if (!_enabled) return;
      _refresh.addAll(
        _panels.values.where(
          (p) => p.frozenAt == null && p._acceptedThrough != null,
        ),
      );
      unawaited(pull());
      _armSafety();
    });
  }

  void _armDelay() {
    _delay?.cancel();
    if (!_enabled) return;
    _delay = _timer(const Duration(seconds: 30), () {
      if (!_enabled ||
          _offline ||
          _phase == ConsolePhase.error ||
          _window == null) {
        return;
      }
      _phase = ConsolePhase.delayed;
      notifyListeners();
    });
  }

  void _waitBusy() {
    if (_busy) return;
    _busy = true;
    if (_wake != null) {
      _cancelWake();
      _due = true;
    }
    _retry?.cancel();
    _retry = _timer(_draw(), () {
      if (!_enabled) return;
      _busy = false;
      unawaited(_pump());
    });
  }

  bool get _hasWork =>
      _enabled &&
      !_offline &&
      !_busy &&
      (_due || _details.isNotEmpty || _refresh.isNotEmpty);

  Future<void> _pump() {
    if (!_hasWork) return _running ?? Future.value();
    return _running ??= _drain().whenComplete(() {
      _running = null;
      if (_hasWork) unawaited(_pump());
    });
  }

  Future<void> _drain() async {
    while (_hasWork) {
      if (_due && (!_afterList || _details.isEmpty)) {
        _due = false;
        _afterList = true;
        await _readList();
      } else if (_details.isNotEmpty) {
        _afterList = false;
        await _readDetail(_details.removeFirst());
      } else if (_refresh.isNotEmpty) {
        _afterList = false;
        final panel = _refresh.first;
        _refresh.remove(panel);
        await _refreshPanel(panel);
      }
    }
  }

  bool _accepted(String stamp) => _accepts?.call(stamp) ?? true;
  bool _valid(int generation) => _enabled && generation == _epoch;

  /// The connection and the choice that a read belongs to.
  (int, int) get _read => (_epoch, _edit);
  bool _answers((int, int) read) => _enabled && read == _read;
  bool _hasPanel(IncidentPanel panel) =>
      _enabled && identical(_panels[panel.id], panel) && panel.frozenAt == null;

  void _rememberNamespaces(Iterable<ConsoleIncidentView> rows) {
    for (final row in rows) {
      if (row.namespace case final namespace?
          when isSourceNamespace(namespace)) {
        sourceIds.remember(namespace);
      }
    }
  }

  void _confirmTransport() {
    if (_phase != ConsolePhase.reconnecting) return;
    _phase = ConsolePhase.catchingUp;
    notifyListeners();
  }

  Future<void> _readList() async {
    final read = _read;
    final query = _query!;
    final snapshot = _wantSnapshot || _window == null;
    try {
      final ConsoleIncidentSnapshot result;
      final List<ConsoleIncidentChange> entries;
      var updates = const <String, ConsoleIncidentView>{};
      if (snapshot) {
        result = await _api.snapshot(query);
        entries = const [];
        if (!_usable(read, query, result)) return;
        _wantSnapshot = false;
      } else {
        final page = await _api.feed(_window!.cursor, 200, query);
        result = page.window;
        if (!_usable(read, query, result)) return;
        entries = page.entries;
        updates = {for (final row in page.updates) row.id: row};
        _rememberNamespaces(page.updates);
        _wantSnapshot = page.more;
        _due |= page.more;
      }
      final previous = _current;
      _rememberNamespaces(result.rows);
      _current = {for (final row in result.rows) row.id: row};
      _updates = updates;
      _openTotal = result.openTotal;
      _collapsedStale.removeWhere((id, _) => !_current.containsKey(id));
      _window = result;
      for (final panel in _panels.values) {
        final row = _current[panel.id];
        if (row == null) {
          if (panel._frozenAt == null) {
            panel._frozenAt = panel._lastRead ?? _lastRead ?? clock();
            panel._revision++;
            panel._loading = false;
            panel._refreshOffset = 0;
            panel._refreshAgain = false;
          }
          _refresh.remove(panel);
        } else {
          final wasFrozen = panel._frozenAt != null;
          panel._frozenAt = null;
          if ((snapshot || wasFrozen) &&
              panel._acceptedThrough == null &&
              !panel._loading &&
              !panel.failed) {
            unawaited(_enqueue(panel, _Page.first));
          } else if (panel._acceptedThrough != null &&
              (snapshot ||
                  wasFrozen ||
                  row.version != previous[panel.id]?.version ||
                  entries.any(
                    (e) =>
                        e.relatedIncidentId == panel.id ||
                        e.incidentId == panel.id,
                  ) ||
                  panel.related.any(
                    (r) =>
                        previous.containsKey(r.incidentId) !=
                        _current.containsKey(r.incidentId),
                  ))) {
            if (panel._refreshOffset != 0) panel._refreshAgain = true;
            _refresh.add(panel);
          }
        }
      }
      _lastRead = clock();
      _phase = ConsolePhase.live;
      _failures = 0;
      _retryDelay = null;
      _armDelay();
      notifyListeners();
    } on InvalidCursorException {
      if (_answers(read)) {
        _wantSnapshot = true;
        _due = !snapshot;
        if (snapshot) _serverError();
      }
    } catch (error) {
      if (!_answers(read)) return;
      if (_stopFor(error)) {
        return;
      } else if (error is IncidentConsoleException &&
          error.code == 'console_read_busy') {
        _confirmTransport();
        _due = true;
        _waitBusy();
      } else if (consoleOffline(error)) {
        _lost();
      } else {
        if (error is IncidentConsoleException &&
            error.code == 'console_read_failed') {
          // Repeating an old cursor can exceed the server's time limit again.
          _wantSnapshot = true;
        }
        _serverError();
      }
    }
  }

  /// Whether [result] may become the list. A changed access stamp comes first.
  bool _usable(
    (int, int) read,
    ConsoleIncidentQuery query,
    ConsoleIncidentSnapshot result,
  ) {
    if (!_answers(read) || !_accepted(result.accessStamp)) return false;
    _viewsKnown = true;
    _savedViews = result.savedViews;
    final counted = result.matchedOpen != null && result.matchedEnded != null;
    final searched =
        query.q != null || query.from != null || query.until != null;
    final named = ConsoleChoiceKind.values.any(
      (kind) => chosenName(query, kind) != null,
    );
    if ((counted || query == defaultIncidentQuery) &&
        (result.summaryMatches != null || !searched) &&
        (result.groupCounts != null || query.group == null) &&
        (result.selectedNames != null || !named)) {
      return true;
    }
    // A server without the query answered with its own list.
    _wantSnapshot = true;
    _serverError();
    return false;
  }

  void _serverError() {
    _due = false;
    _phase = ConsolePhase.error;
    _delay?.cancel();
    _retryDelay = _safetyInterval;
    notifyListeners();
  }

  /// Opens a panel and requests its first 50 members.
  Future<void> open(String id) {
    if (!_enabled || !_current.containsKey(id) || _panels.containsKey(id)) {
      return Future.value();
    }
    final stale = _collapsedStale.remove(id);
    final panel = _panels[id] = stale ?? IncidentPanel._(id);
    if (stale == null) return _enqueue(panel, _Page.first);
    _refresh.add(panel);
    notifyListeners();
    return _pump();
  }

  /// Releases the member state for a collapsed incident.
  void collapse(String id) {
    final panel = _panels.remove(id);
    if (panel == null) return;
    _refresh.remove(panel);
    if (panel.refreshFailed && _current.containsKey(id)) {
      panel._revision++;
      panel._loading = false;
      panel._refreshOffset = 0;
      panel._refreshAgain = false;
      _collapsedStale[id] = panel;
    }
    notifyListeners();
  }

  /// Requests the next page of an accepted interval.
  Future<void> loadMore(String id) {
    final panel = _panels[id];
    return panel == null || panel.refreshFailed || !panel.hasMore
        ? Future.value()
        : _enqueue(panel, _Page.more);
  }

  /// Accepts the new joins up to the next read's placement ceiling.
  Future<void> showArrivals(String id) {
    final panel = _panels[id];
    return panel == null ||
            panel.refreshFailed ||
            panel._acceptedThrough == null
        ? Future.value()
        : _enqueue(panel, _Page.accept);
  }

  /// Retries a failed refresh or page without dropping already shown rows.
  Future<void> retryMembers(String id) {
    final panel = _panels[id];
    if (panel == null) return Future.value();
    if (panel.refreshFailed) {
      return _enqueue(panel, _Page.refresh, retry: true);
    }
    final previous = panel._failed;
    if (previous == null) return Future.value();
    return _enqueue(panel, previous.mode, rebase: previous.rebase, retry: true);
  }

  Future<void> _enqueue(
    IncidentPanel panel,
    _Page mode, {
    bool rebase = false,
    bool retry = false,
  }) {
    if (!_hasPanel(panel) || panel._loading) return Future.value();
    final job = _DetailJob(panel, mode)..rebase = rebase;
    if (_offline) {
      panel._failed = job;
      notifyListeners();
      return Future.value();
    }
    panel._loading = true;
    if (!retry) panel._failed = null;
    _details.add(job);
    notifyListeners();
    unawaited(_pump());
    return job.finished.future;
  }

  Future<void> _readDetail(_DetailJob job) async {
    final panel = job.panel;
    final read = _read;
    bool active() =>
        _answers(read) && _hasPanel(panel) && job.revision == panel._revision;
    var requeued = false;
    try {
      if (!active()) return;
      if (job.mode == _Page.refresh) {
        final complete = await _retryRefresh(job, active);
        if (!active()) return;
        if (!complete) {
          _details.addLast(job);
          requeued = true;
        }
        return;
      }
      if (job.mode == _Page.more) {
        await _more(job, active);
      } else {
        final after = job.mode == _Page.accept ? panel._acceptedThrough : null;
        final page = await _api.members(panel.id, afterPlacement: after);
        if (!active()) return;
        if (page.nextCursor != null) {
          panel._cohorts.add(
            _Cohort(after, page.throughPlacement, page.nextCursor),
          );
        }
        if (job.mode == _Page.first) {
          panel._firstThrough = page.throughPlacement;
        }
        panel._acceptedThrough = page.throughPlacement;
        panel._acceptedTotal += page.cohortTotal;
        panel._relate(page.related, elsewhere: page.linkedElsewhere);
        for (final member in page.rows) {
          sourceIds.remember(member.source);
          panel._shown[member.alertId] = member;
        }
        panel._rendered = null;
        panel._lastRead = clock();
      }
      if (active()) panel._failed = null;
    } catch (error) {
      // A lost session concerns both lists, even if this panel was collapsed.
      if (!_answers(read) || _stopFor(error) || !active()) return;
      if (error is IncidentConsoleException &&
          error.code == 'console_read_busy') {
        _details.addFirst(job);
        requeued = true;
        _waitBusy();
      } else if (consoleOffline(error)) {
        if (job.mode != _Page.refresh) panel._failed = job;
        _lost();
      } else if (job.mode == _Page.refresh) {
        panel._announceRefreshFailure = true;
      } else {
        panel._failed = job;
      }
    } finally {
      if (!requeued) {
        if (_hasPanel(panel) && job.revision == panel._revision) {
          panel._loading = false;
          notifyListeners();
        }
        job.finished.complete();
      }
    }
  }

  Future<void> _more(_DetailJob job, bool Function() active) async {
    final panel = job.panel;
    final cohort = panel._cohorts.firstWhere(
      (c) => c.cursor != null || c.tail.isNotEmpty,
    );
    final appended = <String, ConsoleIncidentMember>{};
    var cursor = cohort.cursor;
    var rebase = job.rebase;
    var rebased = rebase;
    final pending = Queue<ConsoleIncidentMember>.of(cohort.tail);
    while (active()) {
      while (pending.isNotEmpty && appended.length < 200) {
        final item = pending.removeFirst();
        if (!panel._shown.containsKey(item.alertId)) {
          appended.putIfAbsent(item.alertId, () => item);
        }
      }
      if (appended.length == 200 || (cursor == null && !rebase)) break;
      try {
        final page = rebase
            ? await _api.members(
                panel.id,
                afterPlacement: cohort.after,
                throughPlacement: cohort.through,
                excludedIds: [...panel._shown.keys.take(10000)],
              )
            : await _api.members(panel.id, cursor: cursor);
        if (!active()) return;
        panel._relate(page.related, elsewhere: page.linkedElsewhere);
        cursor = page.nextCursor;
        for (final row in page.rows) {
          sourceIds.remember(row.source);
          pending.add(row);
        }
        rebase = false;
      } on IncidentConsoleException catch (error) {
        if (error.code != 'stale_member_page') rethrow;
        job.rebase = true;
        if (rebased) rethrow;
        rebase = true;
        rebased = true;
        appended.clear();
        pending.clear();
      }
    }
    if (!active()) return;
    panel._shown.addAll(appended);
    panel._rendered = null;
    cohort.cursor = cursor;
    cohort.tail
      ..clear()
      ..addAll(pending);
    if (cursor == null && pending.isEmpty) panel._cohorts.remove(cohort);
    panel._lastRead = clock();
  }

  Future<bool> _retryRefresh(_DetailJob job, bool Function() active) async {
    final panel = job.panel;
    if (job.refreshOffset == null) {
      // Start at the first accepted interval, not at a stale continuation or
      // at a new ceiling. New joins still wait for Show them.
      final first = await _api.members(
        panel.id,
        throughPlacement: panel._firstThrough,
      );
      if (!active()) return false;
      _mergeRefresh(
        panel,
        first.rows,
        first.related,
        elsewhere: first.linkedElsewhere,
      );
      job.refreshOffset = 0;
    }
    final offset = job.refreshOffset!;
    final ids = panel._shown.keys.skip(offset).take(200).toList();
    final update = await _api.refresh(
      panel.id,
      ids,
      includeRelated: offset == 0,
    );
    if (!active()) return false;
    _mergeRefresh(
      panel,
      update.rows,
      update.related,
      elsewhere: update.linkedElsewhere,
    );
    job.refreshOffset = offset + ids.length;
    if (job.refreshOffset! < panel._shown.length) return false;
    panel._refreshFailed = false;
    return true;
  }

  void _mergeRefresh(
    IncidentPanel panel,
    List<ConsoleIncidentMember> rows,
    List<ConsoleIncidentRelation>? related, {
    required bool elsewhere,
  }) {
    for (final row in rows) {
      if (panel._shown.containsKey(row.alertId)) {
        sourceIds.remember(row.source);
        panel._shown[row.alertId] = row;
      }
    }
    panel._relate(related, elsewhere: elsewhere);
    if (rows.isNotEmpty) panel._rendered = null;
    panel._lastRead = clock();
  }

  Future<void> _refreshPanel(IncidentPanel panel) async {
    if (!_hasPanel(panel)) return;
    final read = _read;
    final revision = panel._revision;
    final offset = panel._refreshOffset;
    final ids = panel._shown.keys.skip(offset).take(200).toList();
    try {
      final update = await _api.refresh(
        panel.id,
        ids,
        includeRelated: offset == 0,
      );
      if (!_answers(read) || !_hasPanel(panel) || revision != panel._revision) {
        return;
      }
      _mergeRefresh(
        panel,
        update.rows,
        update.related,
        elsewhere: update.linkedElsewhere,
      );
      if (offset + ids.length < panel._shown.length) {
        panel._refreshOffset = offset + ids.length;
        _refresh.add(panel);
      } else {
        panel._refreshOffset = 0;
        if (panel._refreshAgain) {
          panel._refreshAgain = false;
          _refresh.add(panel);
        } else {
          panel._refreshFailed = false;
        }
      }
      notifyListeners();
    } catch (error) {
      if (!_answers(read) ||
          _stopFor(error) ||
          !_hasPanel(panel) ||
          revision != panel._revision) {
        return;
      }
      if (error is IncidentConsoleException &&
          error.code == 'console_read_busy') {
        _refresh.add(panel);
        _waitBusy();
      } else if (consoleOffline(error)) {
        _lost();
      } else if (panel._shown.isNotEmpty) {
        panel._refreshOffset = 0;
        panel._refreshAgain = false;
        if (!panel._refreshFailed) panel._announceRefreshFailure = true;
        panel._refreshFailed = true;
        notifyListeners();
      }
    }
  }

  void _accessChanged() {
    if (_enabled || _disposed) return;
    _epoch++;
    _cancelStream();
    _safety?.cancel();
    _retry?.cancel();
    _delay?.cancel();
    _cancelWake();
    _busy = false;
    _failures = 0;
    _forget();
    _openTotal = null;
    _viewsKnown = _changingViews = false;
    _savedViews = null;
    sourceIds.clearSeen();
    _retryDelay = null;
    _phase = ConsolePhase.denied;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    _cancelStream();
    _safety?.cancel();
    _retry?.cancel();
    _delay?.cancel();
    _cancelWake();
    for (final job in _details) {
      job.finished.complete();
    }
    _details.clear();
    _access.removeListener(_accessChanged);
    if (_ownsAccess) _access.dispose();
    if (_ownsSourceIds) sourceIds.dispose();
    super.dispose();
  }
}
