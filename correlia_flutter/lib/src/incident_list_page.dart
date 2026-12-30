import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart';

import 'console_connection.dart';
import 'console_foundation.dart';
import 'console_reading_position.dart';
import 'incident_feed_controller.dart';
import 'incident_widgets.dart';
import 'incident_words.dart';

/// The current list and its locally held reading order.
final class IncidentListPage extends StatefulWidget {
  const IncidentListPage({super.key, required this.controller});
  final IncidentFeedController controller;

  @override
  State<IncidentListPage> createState() => _IncidentListPageState();
}

final class _Placed {
  _Placed(this.row)
    : open = row.status == 'open',
      sharedValues = grouping(row, expanded: false),
      key = GlobalKey(),
      focus = FocusNode(skipTraversal: true),
      freshBatch = 0;
  _Placed.withFocus(this.row, _Placed old)
    : open = row.status == 'open',
      sharedValues = old.sharedValues,
      key = old.key,
      focus = old.focus,
      height = old.height,
      freshUntil = old.freshUntil,
      tintUntil = old.tintUntil,
      freshBatch = old.freshBatch;
  ConsoleIncidentView row;
  final bool open;
  final String sharedValues;
  final GlobalKey key;
  final FocusNode focus;
  double? height;
  DateTime? freshUntil;
  DateTime? tintUntil;
  int freshBatch;
  bool frozen = false;
}

final class _IncidentListPageState extends State<IncidentListPage> {
  static const _delayedSpeech = 'This list may be out of date.';
  IncidentFeedController get _controller => widget.controller;
  final _scroll = ScrollController();
  final _reading = ConsoleReadingPosition();
  final _selectionFocus = FocusNode(skipTraversal: true);
  final _listFocus = FocusNode();
  final _placed = <String, _Placed>{};
  List<_Placed> _order = [];
  Set<(String, String)> _distinguish = const {};
  ConsoleIncidentSnapshot? _snapshot;
  List<ConsoleIncidentView> _new = [];
  int _moved = 0;
  int _batch = 0;
  bool _hiddenOpen = false;
  bool _hiddenResolved = false;
  bool _selected = false;
  bool _navFocused = false;
  bool _keyboardFocus = false;
  DateTime? _openGroupTintUntil;
  DateTime? _resolvedGroupTintUntil;
  bool _openDebut = false;
  DateTime? _pointerUntil;
  DateTime? _lastSpeech;
  String? _spoken;
  String? _pendingSpeech;
  String? _waitingSpeech;
  String? _lastFocus;
  Timer? _pointerTimer;
  Timer? _speechTimer;
  Timer? _paintTimer;
  ConsolePhase? _observedPhase;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_changed);
    _controller.sourceIds.addListener(_sourceChanged);
    _scroll.addListener(_scrollChanged);
    HardwareKeyboard.instance.addHandler(_keyboardInput);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointerInput);
    _acceptView();
  }

  @override
  void didUpdateWidget(IncidentListPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller == _controller) return;
    oldWidget.controller.removeListener(_changed);
    oldWidget.controller.sourceIds.removeListener(_sourceChanged);
    _controller.addListener(_changed);
    _controller.sourceIds.addListener(_sourceChanged);
    _clear();
    _acceptView();
  }

  void _sourceChanged() {
    _reading.preserve(_scroll);
    setState(() {});
  }

  void _changed() {
    if (!mounted) return;
    // A new name can change the height of a row or a member.
    _reading.preserve(_scroll);
    setState(_acceptView);
  }

  void _scrollChanged() {
    if (_scroll.offset <= 0) _idleChanged();
  }

  void _idleChanged() {
    if (!mounted || _busy) return;
    if (_waiting || _removalWaiting) setState(() => _apply());
  }

  bool get _busy =>
      (_scroll.hasClients && _scroll.offset > 0) ||
      _controller.hasOpenPanels ||
      _navFocused ||
      _selected ||
      (_pointerUntil?.isAfter(_controller.clock()) ?? false);
  bool get _waiting => _new.isNotEmpty || _moved > 0 || _openDebut;
  bool get _removalWaiting =>
      _snapshot != null &&
      ((_hiddenOpen && _snapshot!.hiddenOpen == 0) ||
          (_hiddenResolved && _snapshot!.hiddenResolved == 0));

  bool _keyboardInput(KeyEvent event) {
    if (event is KeyDownEvent && !_keyboardFocus) {
      setState(() => _keyboardFocus = true);
    }
    return false;
  }

  void _pointerInput(PointerEvent event) {
    if (event is PointerDownEvent && _keyboardFocus) {
      setState(() => _keyboardFocus = false);
    }
  }

  void _pointer(PointerEvent event) {
    _pointerUntil = _controller.clock().add(const Duration(seconds: 5));
    _pointerTimer?.cancel();
    _pointerTimer = _controller.schedule(const Duration(seconds: 5), () {
      _pointerUntil = null;
      _idleChanged();
    });
  }

  void _acceptView() {
    final latest = _controller.window;
    final previousPhase = _observedPhase;
    final phase = _observedPhase = _controller.phase;
    if (phase != previousPhase) {
      if (previousPhase == ConsolePhase.delayed) {
        _forgetPendingSpeech(_delayedSpeech);
      }
      switch (phase) {
        case ConsolePhase.offline:
          _speak('Connection lost.');
        case ConsolePhase.catchingUp:
          _speak('Connected again.');
        case ConsolePhase.delayed:
          _speak(_delayedSpeech);
        case ConsolePhase.live:
          if ((previousPhase == ConsolePhase.catchingUp ||
                  previousPhase == ConsolePhase.reconnecting) &&
              latest != null) {
            _speak(_initialSpeech(latest));
          }
        default:
          break;
      }
    }
    if (latest == null) {
      if (_snapshot != null) _clear();
      return;
    }
    final previous = _snapshot;
    _snapshot = latest;
    if (previous == null) {
      _apply();
      _speak(_initialSpeech(latest));
      return;
    }
    if (!identical(previous, latest)) {
      var changed = false;
      for (final placed in _order) {
        final row = _controller.currentRow(placed.row.id);
        final panel = _controller.panel(placed.row.id);
        if (row == null) {
          if (!placed.frozen && panel?.frozenAt != null) {
            placed.frozen = true;
            _speak(
              'Incident ${placed.row.id} is no longer among the 500 listed.',
            );
          }
          continue;
        }
        placed.frozen = false;
        if (identical(placed.row, row)) continue;
        if (panel != null &&
            panel.renderedRows.isNotEmpty &&
            row.members > placed.row.members) {
          final count = panel.arrivals(row.members);
          if (count > 0) {
            _speak(
              'Incident ${row.id}: ${consoleCount(count)} ${count == 1 ? 'alert' : 'alerts'} joined.',
            );
          }
        }
        if (_different(placed.row, row)) {
          placed.tintUntil = _controller.clock().add(
            const Duration(seconds: 2),
          );
          changed = true;
        }
        placed.row = row;
      }
      if (latest.hiddenOpen != previous.hiddenOpen ||
          latest.hiddenResolved != previous.hiddenResolved) {
        final until = _controller.clock().add(const Duration(seconds: 2));
        if (latest.hiddenOpen != previous.hiddenOpen) {
          _openGroupTintUntil = until;
        }
        if (latest.hiddenResolved != previous.hiddenResolved) {
          _resolvedGroupTintUntil = until;
        }
        changed = true;
      }
      if (changed) _armPaintTimer();
      _calculate(latest);
    }
    if (!_busy && (_waiting || _removalWaiting)) _apply();
    final waiting = _waiting ? _waitingText() : null;
    if (waiting != _waitingSpeech) {
      _forgetPendingSpeech(_waitingSpeech);
      _waitingSpeech = waiting;
      if (waiting != null) _speak(waiting);
    }
    if (latest.hiddenResolved > 0) _hiddenResolved = true;
  }

  static bool _different(ConsoleIncidentView left, ConsoleIncidentView right) =>
      left.version != right.version ||
      left.members != right.members ||
      left.firing != right.firing ||
      left.lastChange != right.lastChange ||
      left.ruleState != right.ruleState;

  void _calculate(ConsoleIncidentSnapshot latest) {
    _new = [
      for (final row in latest.rows)
        if (!_placed.containsKey(row.id)) row,
    ];
    final retained = <String, int>{};
    var removed = 0;
    var sectionMoves = 0;
    for (final local in _order) {
      final id = local.row.id;
      final canonical = _controller.currentRow(id);
      if (canonical == null) {
        if (_controller.panel(id) == null) removed++;
      } else if ((canonical.status == 'open') != local.open) {
        sectionMoves++;
      } else {
        retained[id] = retained.length;
      }
    }
    final increasing = <int>[];
    for (final row in latest.rows) {
      final place = retained[row.id];
      if (place == null) continue;
      var low = 0, high = increasing.length;
      while (low < high) {
        final middle = (low + high) >>> 1;
        if (increasing[middle] < place) {
          low = middle + 1;
        } else {
          high = middle;
        }
      }
      if (low == increasing.length) {
        increasing.add(place);
      } else {
        increasing[low] = place;
      }
    }
    _moved = removed + sectionMoves + retained.length - increasing.length;
    _openDebut = !_hiddenOpen && latest.hiddenOpen > 0;
  }

  void _clear() {
    for (final placed in _placed.values) {
      placed.focus.dispose();
    }
    _placed.clear();
    _order = [];
    _distinguish = const {};
    _snapshot = null;
    _new = [];
    _moved = 0;
    _batch = 0;
    _lastFocus = null;
    _navFocused = false;
    _selected = false;
    _hiddenOpen = false;
    _hiddenResolved = false;
    _openGroupTintUntil = null;
    _resolvedGroupTintUntil = null;
    _openDebut = false;
    _pointerUntil = null;
    _paintTimer?.cancel();
    _speechTimer?.cancel();
    _pointerTimer?.cancel();
    _lastSpeech = null;
    _spoken = null;
    _pendingSpeech = null;
    _waitingSpeech = null;
  }

  void _updateNamespaceLabels() {
    final first = <(String, String), String?>{};
    final distinguish = <(String, String)>{};
    for (final item in _order) {
      if (item.row.wasSplitOff) continue;
      final key = (item.row.ruleId, item.sharedValues);
      final namespace = item.row.namespace;
      if (first.putIfAbsent(key, () => namespace) != namespace) {
        distinguish.add(key);
      }
    }
    _distinguish = distinguish;
  }

  void _apply({bool explicit = false}) {
    final latest = _snapshot;
    if (latest == null) return;
    _reading.preserve(_scroll);
    final oldId = _lastFocus;
    final oldIndex = _order.indexWhere((p) => p.row.id == oldId);
    final focusLost =
        oldId != null && (_placed[oldId]?.focus.hasFocus ?? false);
    final first = _new.firstOrNull?.id;
    final additions = _new.length;
    final initial = _placed.isEmpty && _batch == 0;
    _batch++;
    final next = <String, _Placed>{};
    final live = <_Placed>[];
    var openEnd = 0;
    for (final row in latest.rows) {
      final old = _placed[row.id];
      final item = old == null
          ? _Placed(row)
          : old.open == (row.status == 'open')
          ? old
          : _move(old, row);
      item.row = row;
      if (!initial && old == null) {
        item.freshUntil = _controller.clock().add(const Duration(seconds: 60));
        item.freshBatch = _batch;
      }
      next[row.id] = item;
      live.add(item);
      if (item.open) openEnd++;
    }
    for (var i = 0; i < _order.length; i++) {
      final local = _order[i];
      if (!next.containsKey(local.row.id) &&
          _controller.panel(local.row.id) != null) {
        // Frozen rows keep their section even if it shrinks or grows.
        live.insert(
          local.open ? i.clamp(0, openEnd) : i.clamp(openEnd, live.length),
          local,
        );
        if (local.open) openEnd++;
        next[local.row.id] = local;
      }
    }
    final retired = [
      for (final entry in _placed.entries)
        if (!next.containsKey(entry.key)) entry.value,
    ];
    _placed
      ..clear()
      ..addAll(next);
    _order = live;
    _updateNamespaceLabels();
    _forgetPendingSpeech(_waitingSpeech);
    _waitingSpeech = null;
    _new = [];
    _moved = 0;
    _openDebut = false;
    _hiddenOpen = latest.hiddenOpen > 0;
    _hiddenResolved = latest.hiddenResolved > 0;
    final fallback = live.isEmpty
        ? null
        : live[oldIndex.clamp(0, live.length - 1)].row.id;
    final focus = explicit
        ? (first ?? (next.containsKey(oldId) ? oldId : fallback))
        : focusLost && !next.containsKey(oldId)
        ? fallback
        : null;
    _lastFocus =
        focus ?? (next.containsKey(oldId) ? oldId : live.firstOrNull?.row.id);
    if (focus != null || retired.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final placed in retired) {
          placed.focus.dispose();
        }
        if (!mounted) return;
        if (focus != null) _focus(focus, scroll: false);
      });
    }
    if (additions > 0 && !initial) {
      _speak(
        '${consoleCount(additions)} new ${additions == 1 ? 'incident' : 'incidents'} added. ${consoleCount(latest.openTotal)} open.',
      );
    }
    _armPaintTimer();
  }

  _Placed _move(_Placed old, ConsoleIncidentView row) =>
      _Placed.withFocus(row, old);

  void _focus(String id, {bool scroll = true}) {
    final item = _placed[id];
    if (item == null) return;
    _lastFocus = id;
    void request() {
      if (!mounted || _lastFocus != id) return;
      final placed = _placed[id];
      final target = placed?.key.currentContext;
      if (placed == null || target == null) return;
      placed.focus.requestFocus();
      if (scroll) _reveal(placed);
    }

    if (item.key.currentContext != null) {
      request();
    } else {
      // The requested row may have only a placeholder. Mount it before
      // asking for focus. An explicit order change does not also scroll.
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback((_) => request());
    }
  }

  void _reveal(_Placed item) {
    final context = item.key.currentContext;
    if (context == null || !_scroll.hasClients) return;
    final before = _scroll.offset;
    unawaited(Scrollable.ensureVisible(context, alignment: .5));
    final moved = _scroll.offset;
    if (moved == before) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_scroll.hasClients ||
          _scroll.offset != moved ||
          _lastFocus != item.row.id ||
          !item.focus.hasPrimaryFocus) {
        return;
      }
      final row = item.key.currentContext?.findRenderObject();
      final Object? viewport = row == null
          ? null
          : RenderAbstractViewport.maybeOf(row);
      if (row is! RenderBox || viewport is! RenderBox) return;
      final center = row
          .localToGlobal(row.size.center(Offset.zero), ancestor: viewport)
          .dy;
      // Revealing the row can measure previously unbuilt neighbors and change
      // its offset. Reveal again only if the viewport still misses the row.
      if (center < 0 || center > viewport.size.height) _reveal(item);
    });
  }

  void _openLink(String id) {
    if (_controller.currentRow(id) == null) return;
    if (!_placed.containsKey(id)) setState(() => _apply());
    if (_controller.panel(id) == null) unawaited(_controller.open(id));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus(id);
    });
  }

  Future<void> _toggle(String id) async {
    if (_controller.panel(id) != null) {
      final index = _order.indexWhere((p) => p.row.id == id);
      final frozen = _controller.panel(id)!.frozenAt != null;
      if (frozen) _reading.preserve(_scroll);
      _controller.collapse(id);
      if (frozen) {
        final retired = _placed.remove(id);
        setState(() {
          _order.remove(retired);
          _updateNamespaceLabels();
          if (_snapshot case final latest?) _calculate(latest);
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          retired?.focus.dispose();
        });
        if (_order.isNotEmpty) {
          _focus(_order[index.clamp(0, _order.length - 1)].row.id);
        }
      } else {
        _focus(id, scroll: false);
      }
      _idleChanged();
    } else {
      _focus(id, scroll: false);
      await _controller.open(id);
    }
  }

  KeyEventResult _key(_Placed row, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final index = _order.indexOf(row);
    if (key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.home ||
        key == LogicalKeyboardKey.end) {
      final target = key == LogicalKeyboardKey.home
          ? 0
          : key == LogicalKeyboardKey.end
          ? _order.length - 1
          : index + (key == LogicalKeyboardKey.arrowDown ? 1 : -1);
      if (_order.isNotEmpty) {
        _focus(_order[target.clamp(0, _order.length - 1)].row.id);
      }
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.escape &&
            _controller.panel(row.row.id) != null) {
      if (event is KeyDownEvent) unawaited(_toggle(row.row.id));
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _armPaintTimer() {
    _paintTimer?.cancel();
    final now = _controller.clock();
    DateTime? next;
    void consider(DateTime? at) {
      if (at != null &&
          at.isAfter(now) &&
          (next == null || at.isBefore(next!))) {
        next = at;
      }
    }

    consider(_openGroupTintUntil);
    consider(_resolvedGroupTintUntil);
    for (final item in _order) {
      consider(item.tintUntil);
      if (item.freshBatch < _batch) consider(item.freshUntil);
    }
    if (next case final deadline?) {
      _paintTimer = _controller.schedule(deadline.difference(now), () {
        if (mounted) {
          setState(() {});
          _armPaintTimer();
        }
      });
    }
  }

  String _initialSpeech(ConsoleIncidentSnapshot view) {
    final prefix = view.rows.isEmpty
        ? (view.hasRules
              ? 'No incidents yet.'
              : 'No correlation rules are configured.')
        : view.openTotal == 0
        ? 'No incident is open.'
        : '${consoleCount(view.openTotal)} open ${view.openTotal == 1 ? 'incident' : 'incidents'}, highest ${view.rows.first.currentSeverity ?? 'none'}.';
    return [
      prefix,
      if (view.hiddenOpen > 0)
        hiddenGroups(view.hiddenOpen, open: true, hasRows: _hasRows(true)),
      if (view.hiddenResolved > 0)
        hiddenGroups(
          view.hiddenResolved,
          open: false,
          hasRows: _hasRows(false),
        ),
    ].join(' ');
  }

  void _forgetPendingSpeech(String? text) {
    if (text == _pendingSpeech) _pendingSpeech = null;
  }

  void _speak(String text) {
    if (text.isEmpty) return;
    final now = _controller.clock();
    final elapsed = _lastSpeech == null
        ? const Duration(seconds: 10)
        : now.difference(_lastSpeech!);
    if (elapsed >= const Duration(seconds: 10)) {
      _spoken = text;
      _lastSpeech = now;
      _pendingSpeech = null;
      return;
    }
    _pendingSpeech = text;
    if (_speechTimer?.isActive ?? false) return;
    _speechTimer = _controller.schedule(
      const Duration(seconds: 10) - elapsed,
      () {
        if (!mounted || _pendingSpeech == null) return;
        setState(() {
          _spoken = _pendingSpeech;
          _lastSpeech = _controller.clock();
          _pendingSpeech = null;
        });
      },
    );
  }

  String _waitingText() {
    final newRows = _new;
    if (newRows.isEmpty && _moved == 0) {
      final count = _snapshot!.hiddenOpen;
      final line = hiddenGroups(count, open: true, hasRows: _hasRows(true));
      return line.replaceFirst(' and not listed.', '.');
    }
    if (newRows.isEmpty) {
      return '${consoleCount(_moved)} ${_moved == 1 ? 'incident' : 'incidents'} would move.';
    }
    final rank = ['critical', 'error', 'warning', 'unknown', 'info'];
    var severity = rank.length;
    for (final row in newRows) {
      final index = rank.indexOf(row.currentSeverity ?? '');
      if (index >= 0 && index < severity) severity = index;
    }
    final highest = severity == rank.length
        ? ''
        : ', highest ${rank[severity]}';
    return '${consoleCount(newRows.length)} new ${newRows.length == 1 ? 'incident' : 'incidents'}$highest.${_moved == 0 ? '' : ' ${consoleCount(_moved)} ${_moved == 1 ? 'other' : 'others'} would move.'}';
  }

  bool _hasRows(bool open) => _order.any(
    (row) => row.open == open && _controller.currentRow(row.row.id) != null,
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = consoleLayoutWidth(context, constraints.maxWidth);
      final colors = ConsoleColors.of(context);
      final snapshot = _snapshot;
      final now = _controller.clock();
      final minimumRowHeight = incidentRowHeight(context, width);
      final total = (snapshot?.openTotal ?? 0) + (snapshot?.endedTotal ?? 0);
      final openShown =
          snapshot?.rows.where((r) => r.status == 'open').length ?? 0;
      final shown = snapshot?.rows.length ?? 0;
      final omittedOpen = (snapshot?.openTotal ?? 0) - openShown;
      final omittedEnded = (snapshot?.endedTotal ?? 0) - (shown - openShown);
      final partial = omittedOpen > 0 || omittedEnded > 0;
      final status = consoleConnectionText(
        _controller.phase,
        _controller.lastRead,
        _controller.retryDelay,
      );
      final firstError =
          snapshot == null && _controller.phase == ConsolePhase.error;
      // A lost first connection keeps the placeholders until a read answers.
      final waiting =
          snapshot == null &&
          !firstError &&
          _controller.phase != ConsolePhase.denied;
      final slivers = <Widget>[];
      if (snapshot == null) {
        if (firstError) {
          slivers.add(
            SliverFillRemaining(
              hasScrollBody: false,
              child: ConsoleBlank(
                width: width,
                title: 'The incidents did not load',
                body:
                    'The server reported an error. The console tries again by itself every 10 seconds.',
                action: ConsoleAction(
                  width: width,
                  label: 'Try now',
                  onPressed: _controller.pull,
                ),
              ),
            ),
          );
        } else if (waiting) {
          slivers.add(
            SliverToBoxAdapter(
              child: Column(
                children: List.generate(
                  14,
                  (index) => IncidentSkeleton(width: width, index: index),
                ),
              ),
            ),
          );
        }
      } else if (_order.isEmpty) {
        slivers.add(
          SliverToBoxAdapter(
            child: ConsoleBlank(
              width: width,
              title: snapshot.hasRules
                  ? 'No incidents yet'
                  : 'No correlation rules are configured',
              body: snapshot.hasRules
                  ? 'An incident appears here by itself when firing alerts match a correlation rule and reach its threshold.'
                  : 'Without a correlation rule, Correlia records alerts but opens no incidents. Add a rule to the ingest configuration and publish it.',
            ),
          ),
        );
        if (_hiddenOpen) {
          slivers.add(
            _hiddenLine(snapshot.hiddenOpen, true, width, empty: true),
          );
        }
        if (_hiddenResolved) {
          slivers.add(
            _hiddenLine(
              snapshot.hiddenResolved,
              false,
              width,
              empty: true,
              afterOpen: _hiddenOpen,
            ),
          );
        }
      } else {
        for (final open in [true, false]) {
          final rows = _order
              .where((p) => p.open == open)
              .toList(growable: false);
          final count = open ? snapshot.openTotal : snapshot.endedTotal;
          slivers.add(
            SliverToBoxAdapter(
              child: IncidentLine(
                width: width,
                text: open ? 'Open' : 'Resolved and closed',
                count: count,
              ),
            ),
          );
          if (rows.isEmpty && count == 0) {
            slivers.add(
              SliverToBoxAdapter(
                child: _line(
                  width,
                  open
                      ? 'No incident is open.'
                      : 'No incident is resolved or closed.',
                ),
              ),
            );
          }
          for (final placed in rows) {
            final id = placed.row.id;
            final panel = _controller.panel(id);
            Widget row() => IncidentRow(
              width: width,
              row: placed.row,
              values: placed.sharedValues,
              distinguishNamespace:
                  !placed.row.wasSplitOff &&
                  _distinguish.contains((
                    placed.row.ruleId,
                    placed.sharedValues,
                  )),
              sources: _controller.sourceIds,
              now: now,
              open: panel != null,
              tinted: placed.tintUntil?.isAfter(now) ?? false,
              fresh:
                  placed.freshUntil != null &&
                  (placed.freshBatch == _batch ||
                      placed.freshUntil!.isAfter(now)),
              focus: placed.focus,
              keyboardFocus: _keyboardFocus,
              focusChanged: (focused) {
                if (focused) {
                  _navFocused = true;
                  _lastFocus = id;
                } else {
                  _navFocused = _order.any((p) => p.focus.hasFocus);
                  if (!_navFocused) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      _idleChanged();
                    });
                  }
                }
              },
              onKey: (event) => _key(placed, event),
              onToggle: () {
                if (!_selected) unawaited(_toggle(id));
              },
            );
            Widget anchor({required bool pinned}) => ConsoleReadingRow(
              key: placed.key,
              position: _reading,
              coversTop: pinned && panel != null,
              onLayoutHeight: (height) => placed.height = height,
              child: row(),
            );
            slivers.add(
              SliverMainAxisGroup(
                key: ValueKey(id),
                slivers: [
                  SliverLayoutBuilder(
                    builder: (context, constraints) {
                      final extent = placed.height ?? minimumRowHeight;
                      final cached =
                          constraints.remainingCacheExtent > 0 &&
                          constraints.scrollOffset + constraints.cacheOrigin <
                              extent;
                      // A pinned row must leave room to read its details.
                      final pinned =
                          width >= incidentPhoneWidth &&
                          extent <= constraints.viewportMainAxisExtent / 2;
                      final child =
                          panel != null ||
                              cached ||
                              id == _lastFocus ||
                              _reading.retains(placed.key)
                          ? anchor(pinned: pinned)
                          : SizedBox(height: extent);
                      // Keep the row's focus and semantic node when details
                      // open or close. Only the added detail slivers change.
                      return pinned
                          ? PinnedHeaderSliver(child: child)
                          : SliverToBoxAdapter(child: child);
                    },
                  ),
                  if (panel != null)
                    Focus(
                      canRequestFocus: false,
                      includeSemantics: false,
                      onKeyEvent: (_, event) {
                        if (event is! KeyDownEvent ||
                            event.logicalKey != LogicalKeyboardKey.escape) {
                          return KeyEventResult.ignored;
                        }
                        unawaited(_toggle(id));
                        return KeyEventResult.handled;
                      },
                      child: IncidentDetails(
                        row: placed.row,
                        panel: panel,
                        reading: _reading,
                        preserveReading: () => _reading.preserve(_scroll),
                        width: width,
                        controller: _controller,
                        onLink: _openLink,
                        onCollapse: () => _toggle(id),
                        onReturnFocus: () => _focus(id, scroll: false),
                        onSpeech: (text) => setState(() => _speak(text)),
                      ),
                    ),
                ],
              ),
            );
          }
          if (!open && partial) {
            final text = switch ((omittedOpen, omittedEnded)) {
              (1, 0) => '1 open incident is not shown.',
              (_, 0) =>
                '${consoleCount(omittedOpen)} open incidents are not shown.',
              (0, 1) => '1 older resolved or closed incident is not shown.',
              (0, _) =>
                '${consoleCount(omittedEnded)} older resolved and closed incidents are not shown.',
              (_, 1) =>
                '${consoleCount(omittedOpen)} open and 1 resolved or closed incident are not shown.',
              _ =>
                '${consoleCount(omittedOpen)} open and ${consoleCount(omittedEnded)} resolved and closed incidents are not shown.',
            };
            slivers.add(SliverToBoxAdapter(child: _line(width, text)));
          }
          if (open ? _hiddenOpen : _hiddenResolved) {
            slivers.add(
              _hiddenLine(
                open ? snapshot.hiddenOpen : snapshot.hiddenResolved,
                open,
                width,
              ),
            );
          }
        }
      }
      final openOmissions = switch (omittedOpen) {
        0 => 'All open ones are included.',
        1 => '1 open incident is missing.',
        _ => '${consoleCount(omittedOpen)} open ones are missing.',
      };
      final summary = snapshot == null
          ? (firstError ? '' : 'Loading incidents')
          : total == 0
          ? 'No incidents'
          : partial
          ? '${consoleCount(shown)} of ${consoleCount(total)} incidents shown. $openOmissions'
          : '${consoleCount(snapshot.openTotal)} open, ${consoleCount(snapshot.endedTotal)} resolved or closed';
      final hasRows = _order.isNotEmpty;
      return Material(
        color: colors.surface,
        animationDuration: Duration.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!firstError)
              ConsoleStatusLine(
                width: width,
                live: _controller.phase == ConsolePhase.error,
                warning: status != null,
                compactTimestamp: snapshot?.rows.isEmpty ?? false,
                lastRead: status == null && !_waiting
                    ? _controller.lastRead
                    : null,
                tone: switch (_controller.phase) {
                  ConsolePhase.error => ConsoleTone.error,
                  ConsolePhase.offline ||
                  ConsolePhase.reconnecting ||
                  ConsolePhase.catchingUp ||
                  ConsolePhase.delayed => ConsoleTone.warning,
                  _ =>
                    _waiting
                        ? ConsoleTone.held
                        : omittedOpen > 0
                        ? ConsoleTone.warning
                        : ConsoleTone.plain,
                },
                child: status != null
                    ? Text(status)
                    : _waiting
                    ? ConsoleMessageAction(
                        text: _waitingText(),
                        label: 'Show changes',
                        stacked: width < 700,
                        action: TextButton(
                          style: TextButton.styleFrom(
                            backgroundColor: colors.link,
                            foregroundColor: colors.surface,
                            textStyle: consoleActionText(
                              Theme.of(context).textTheme.bodyMedium!,
                            ),
                            minimumSize: Size(0, width < 700 ? 44 : 32),
                            padding: const EdgeInsets.symmetric(horizontal: 13),
                            visualDensity: VisualDensity.standard,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () =>
                              setState(() => _apply(explicit: true)),
                          child: const Text('Show changes'),
                        ),
                      )
                    : Text(summary),
              ),
            if (width >= incidentPhoneWidth && (hasRows || waiting))
              IncidentHeaders(width: width),
            Expanded(
              child: SelectionArea(
                focusNode: _selectionFocus,
                onSelectionChanged: (content) {
                  final before = _selected;
                  _selected = content?.plainText.isNotEmpty ?? false;
                  if (before && !_selected) _idleChanged();
                },
                child: Listener(
                  onPointerHover: _pointer,
                  onPointerMove: _pointer,
                  onPointerDown: _pointer,
                  child: Focus(
                    focusNode: _listFocus,
                    canRequestFocus: hasRows,
                    skipTraversal: _listFocus.hasFocus,
                    onFocusChange: (focused) {
                      // Once inside, Tab traverses from the focused row or
                      // control, not through the list's entry point again.
                      _listFocus.skipTraversal = focused;
                      if (focused &&
                          _listFocus.hasPrimaryFocus &&
                          _lastFocus != null) {
                        _focus(_lastFocus!);
                      }
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        CustomScrollView(controller: _scroll, slivers: slivers),
                        if (_spoken case final speech?)
                          Positioned(
                            left: 0,
                            top: 0,
                            child: Semantics(
                              key: ValueKey(_lastSpeech),
                              container: true,
                              liveRegion: true,
                              label: speech,
                              child: const SizedBox(width: 1, height: 1),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _line(double width, String text) =>
      IncidentLine(width: width, text: text);

  Widget _hiddenLine(
    int count,
    bool open,
    double width, {
    bool empty = false,
    bool afterOpen = false,
  }) => SliverToBoxAdapter(
    child: IncidentLine(
      width: width,
      text: hiddenGroups(count, open: open, hasRows: _hasRows(open)),
      highlighted:
          (open ? _openGroupTintUntil : _resolvedGroupTintUntil)?.isAfter(
            _controller.clock(),
          ) ??
          false,
      padding: empty
          ? EdgeInsets.fromLTRB(
              width < 700 ? 16 : 72,
              width < 700 && !afterOpen ? 12 : 0,
              consoleMargin(width),
              width < 700 ? 12 : 24,
            )
          : null,
    ),
  );

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_keyboardInput);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointerInput);
    _controller.removeListener(_changed);
    _controller.sourceIds.removeListener(_sourceChanged);
    _scroll.dispose();
    _selectionFocus.dispose();
    _listFocus.dispose();
    _clear();
    super.dispose();
  }
}
