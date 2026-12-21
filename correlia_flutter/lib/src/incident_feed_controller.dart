import 'dart:async';
import 'dart:collection';

import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/foundation.dart';

import 'alert_feed_controller.dart' show TimerFactory;
import 'console_api.dart';
import 'console_connection.dart';
import 'console_session.dart' show SessionStopped;
import 'console_source_ids.dart';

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
  IncidentFeedController({
    required this._api,
    DateTime Function()? clock,
    TimerFactory? timerFactory,
    ValueNotifier<bool>? access,
    ConsoleSourceIds? sourceIds,
  }) : clock = clock ?? DateTime.now,
       sourceIds = sourceIds ?? ConsoleSourceIds(),
       _ownsSourceIds = sourceIds == null,
       _timer = timerFactory ?? Timer.new,
       _access = access ?? ValueNotifier(false),
       _ownsAccess = access == null {
    _access.addListener(_accessChanged);
  }

  static const _safetyInterval = Duration(seconds: 10);
  static const _wakeInterval = Duration(milliseconds: 500);
  final IncidentConsoleApi _api;
  final TimerFactory _timer;
  final ValueNotifier<bool> _access;
  final bool _ownsAccess;
  final bool _ownsSourceIds;

  /// Source presentation shared with the Alerts list for this page.
  final ConsoleSourceIds sourceIds;

  /// The operator console's clock for labels and update timers.
  final DateTime Function() clock;
  final _panels = <String, IncidentPanel>{};
  final _collapsedStale = <String, IncidentPanel>{};
  final _details = Queue<_DetailJob>();

  /// Member reads the session held back while it checked identity; a
  /// resume sends them, a refusal or dispose ends them.
  final _heldDetails = <_DetailJob>[];
  final _refresh = <IncidentPanel>{};
  final _heldRefresh = <IncidentPanel>{};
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
  int _busyStreams = 0;
  Timer? _busyRetry;
  bool _wantSnapshot = true;
  bool _afterList = false;
  int _epoch = 0;
  int _streamEpoch = 0;
  int _failures = 0;
  ConsolePhase _phase = ConsolePhase.loading;
  ConsoleIncidentSnapshot? _window;
  Map<String, ConsoleIncidentView> _current = const {};
  DateTime? _lastRead;
  Duration? _retryDelay;

  /// The last complete window, with all four totals from the same read.
  ConsoleIncidentSnapshot? get window => _window;

  /// The current connection state.
  ConsolePhase get phase => _busyStreams > 0 && _phase == ConsolePhase.live
      ? ConsolePhase.reconnecting
      : _phase;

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

  /// The current canonical window row for [id].
  ConsoleIncidentView? currentRow(String id) => _current[id];

  /// Starts both the wake-up subscription and the first snapshot once.
  Future<void> start() {
    if (_started || _disposed) return _running ?? Future.value();
    _started = true;
    if (_access.value) {
      _accessChanged();
      return Future.value();
    }
    _connect();
    _armSafety();
    _armDelay();
    return pull();
  }

  bool get _enabled => !_disposed && !_access.value;
  bool get _offline => _phase == ConsolePhase.offline;

  /// Coalesces a requested list read into the one incident request queue.
  Future<void> pull() {
    if (!_enabled || _offline) return Future.value();
    _due = true;
    return _pump();
  }

  void _connect() {
    // One subscription per list: a new one replaces the old and any busy
    // retry still waiting (CS9h).
    _busyRetry?.cancel();
    _busyRetry = null;
    _cancelStream();
    final generation = ++_streamEpoch;
    try {
      _stream = _api.wakeUps().listen(
        (_) {
          if (!_enabled || generation != _streamEpoch) return;
          _busyStreams = 0;
          _confirmTransport();
          if (_busy) {
            _retry?.cancel();
            _busy = false;
          }
          _wake ??= _timer(_wakeInterval, () {
            _wake = null;
            unawaited(pull());
          });
        },
        onError: (Object error, StackTrace stack) {
          if (generation != _streamEpoch || !_enabled) return;
          _streamEnded(error);
        },
        onDone: () {
          if (generation == _streamEpoch && _enabled) _lost();
        },
      );
    } catch (error) {
      _streamEnded(error);
    }
  }

  void _streamEnded(Object error) {
    if (error is SessionStopped) {
      // The session holds this list back; it resumes or is replaced.
      _cancelStream();
      _phase = ConsolePhase.reconnecting;
      notifyListeners();
    } else if (consoleDenied(error)) {
      _access.value = true;
    } else if (error case AccessUnavailable(
      reason: AccessUnavailableReason.busy,
    )) {
      _streamBusy();
    } else {
      _lost();
    }
  }

  /// No stream place: the safety reads go on and the stream is tried again
  /// after 10 seconds, doubling to at most 60.
  void _streamBusy() {
    _cancelStream();
    final delay = Duration(
      seconds: const [10, 20, 40, 60][_busyStreams.clamp(0, 3)],
    );
    _busyStreams++;
    _busyRetry?.cancel();
    _busyRetry = _timer(delay, () {
      if (_enabled) _connect();
    });
    notifyListeners();
  }

  /// Holds the list while the session is uncertain: drops the stream and
  /// shows that it waits, until [resume] or a new generation (CS9k).
  void hold() {
    if (!_enabled || !_started) return;
    _streamEnded(const SessionStopped());
  }

  /// Reopens the stream and reads once, after the session proved unchanged.
  void resume() {
    if (!_enabled || !_started) return;
    _connect();
    _details.addAll(_heldDetails);
    _heldDetails.clear();
    _refresh.addAll(_heldRefresh);
    _heldRefresh.clear();
    unawaited(pull());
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
    _cancelStream();
    _busyRetry?.cancel();
    _delay?.cancel();
    _wake?.cancel();
    _wake = null;
    _phase = ConsolePhase.offline;
    _retry?.cancel();
    final delay = _retryDelay = consoleBackoff(_failures++);
    _retry = _timer(delay, () {
      if (!_enabled) return;
      _phase = ConsolePhase.reconnecting;
      notifyListeners();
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
    _retry?.cancel();
    _retry = _timer(_wakeInterval, () {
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

  bool _valid(int generation) => _enabled && generation == _epoch;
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
    final generation = _epoch;
    final snapshot = _wantSnapshot || _window == null;
    try {
      final ConsoleIncidentSnapshot result;
      final List<ConsoleIncidentChange> entries;
      if (snapshot) {
        result = await _api.snapshot();
        entries = const [];
        if (!_valid(generation)) return;
        _wantSnapshot = false;
      } else {
        final page = await _api.feed(_window!.cursor, 200);
        if (!_valid(generation)) return;
        entries = page.entries;
        result = page.window;
        _rememberNamespaces(page.updates);
        _wantSnapshot = page.more;
        _due |= page.more;
      }
      final previous = _current;
      _rememberNamespaces(result.rows);
      _current = {for (final row in result.rows) row.id: row};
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
          _heldRefresh.remove(panel);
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
      if (_valid(generation)) {
        _wantSnapshot = true;
        _due = !snapshot;
        if (snapshot) _serverError();
      }
    } catch (error) {
      if (!_valid(generation)) return;
      if (error is SessionStopped) {
        // Nothing was sent; the session decides what happens next.
      } else if (consoleDenied(error)) {
        _access.value = true;
      } else if (error is IncidentConsoleException &&
          error.code == 'console_read_busy') {
        _confirmTransport();
        _due = true;
        _waitBusy();
      } else if (consoleOffline(error)) {
        _lost();
      } else {
        _serverError();
      }
    }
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
    final generation = _epoch;
    bool active() =>
        _valid(generation) &&
        _hasPanel(panel) &&
        job.revision == panel._revision;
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
        if (page.related case final related?) panel._related = related;
        for (final member in page.rows) {
          sourceIds.remember(member.source);
          panel._shown[member.alertId] = member;
        }
        panel._rendered = null;
        panel._lastRead = clock();
      }
      if (active()) panel._failed = null;
    } catch (error) {
      if (!active()) return;
      if (error is SessionStopped) {
        // Nothing was sent: the read waits for the session's resume, and
        // the panel keeps loading meanwhile.
        _heldDetails.add(job);
        requeued = true;
      } else if (consoleDenied(error)) {
        _access.value = true;
      } else if (error is IncidentConsoleException &&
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
        if (page.related case final related?) panel._related = related;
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
      _mergeRefresh(panel, first.rows, first.related);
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
    _mergeRefresh(panel, update.rows, update.related);
    job.refreshOffset = offset + ids.length;
    if (job.refreshOffset! < panel._shown.length) return false;
    panel._refreshFailed = false;
    return true;
  }

  void _mergeRefresh(
    IncidentPanel panel,
    List<ConsoleIncidentMember> rows,
    List<ConsoleIncidentRelation>? related,
  ) {
    for (final row in rows) {
      if (panel._shown.containsKey(row.alertId)) {
        sourceIds.remember(row.source);
        panel._shown[row.alertId] = row;
      }
    }
    if (related != null) panel._related = related;
    if (rows.isNotEmpty) panel._rendered = null;
    panel._lastRead = clock();
  }

  Future<void> _refreshPanel(IncidentPanel panel) async {
    if (!_hasPanel(panel)) return;
    final generation = _epoch;
    final revision = panel._revision;
    final offset = panel._refreshOffset;
    final ids = panel._shown.keys.skip(offset).take(200).toList();
    try {
      final update = await _api.refresh(
        panel.id,
        ids,
        includeRelated: offset == 0,
      );
      if (!_valid(generation) ||
          !_hasPanel(panel) ||
          revision != panel._revision) {
        return;
      }
      _mergeRefresh(panel, update.rows, update.related);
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
      if (!_valid(generation) ||
          !_hasPanel(panel) ||
          revision != panel._revision) {
        return;
      }
      if (error is SessionStopped) {
        // Nothing was sent: the refresh waits for the session's resume, as
        // the list has already taken the incident's new version.
        _heldRefresh.add(panel);
      } else if (consoleDenied(error)) {
        _access.value = true;
      } else if (error is IncidentConsoleException &&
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
    if (_disposed) return;
    if (_access.value) {
      _epoch++;
      _cancelStream();
      _safety?.cancel();
      _retry?.cancel();
      _delay?.cancel();
      _wake?.cancel();
      _wake = null;
      _busyRetry?.cancel();
      _busyStreams = 0;
      _due = false;
      _busy = false;
      _failures = 0;
      for (final job in [..._details, ..._heldDetails]) {
        job.finished.complete();
      }
      _details.clear();
      _heldDetails.clear();
      _refresh.clear();
      _heldRefresh.clear();
      _panels.clear();
      _collapsedStale.clear();
      sourceIds.clearSeen();
      _current = const {};
      _window = null;
      _lastRead = null;
      _retryDelay = null;
      _wantSnapshot = true;
      _phase = ConsolePhase.denied;
      notifyListeners();
    } else if (_started) {
      _phase = ConsolePhase.loading;
      _connect();
      _armSafety();
      _armDelay();
      unawaited(pull());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    _cancelStream();
    _safety?.cancel();
    _retry?.cancel();
    _busyRetry?.cancel();
    _delay?.cancel();
    _wake?.cancel();
    for (final job in [..._details, ..._heldDetails]) {
      job.finished.complete();
    }
    _details.clear();
    _heldDetails.clear();
    _refresh.clear();
    _heldRefresh.clear();
    _access.removeListener(_accessChanged);
    if (_ownsAccess) _access.dispose();
    if (_ownsSourceIds) sourceIds.dispose();
    super.dispose();
  }
}
