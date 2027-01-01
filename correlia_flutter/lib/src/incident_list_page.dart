import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import 'console_connection.dart';
import 'console_foundation.dart';
import 'console_reading_position.dart';
import 'incident_feed_controller.dart';
import 'incident_query.dart';
import 'incident_widgets.dart';
import 'incident_words.dart';

/// The current list and its locally held reading order.
final class IncidentListPage extends StatefulWidget {
  const IncidentListPage({
    super.key,
    required this.controller,
    this.pending,
    this.onClear,
    this.onLeave,
  });
  final IncidentFeedController controller;

  /// What the reader typed above the list but did not apply.
  final ConsolePending? pending;

  /// Clears the filters when nothing matches them.
  final VoidCallback? onClear;

  /// Takes the focus when no row is left to have it.
  final VoidCallback? onLeave;

  @override
  State<IncidentListPage> createState() => _IncidentListPageState();
}

/// The section and the group of a row. A row outside the open section, and
/// every row without grouping, has no key. An open one without a team or an
/// owner has none either.
typedef _Place = ({bool open, String? key});

final class _Placed {
  _Placed(this.row, this.place)
    : sharedValues = grouping(row, expanded: false),
      key = GlobalKey(),
      focus = FocusNode(skipTraversal: true),
      freshBatch = 0;
  _Placed.withFocus(this.row, this.place, _Placed old)
    : sharedValues = old.sharedValues,
      key = old.key,
      focus = old.focus,
      height = old.height,
      freshUntil = old.freshUntil,
      tintUntil = old.tintUntil,
      freshBatch = old.freshBatch;
  ConsoleIncidentView row;
  final _Place place;
  final String sharedValues;
  final GlobalKey key;
  final FocusNode focus;
  double? height;
  DateTime? freshUntil;
  DateTime? tintUntil;
  int freshBatch;
  bool frozen = false;

  /// Whether the search found only a current alert, or else a past one. Null
  /// when it found something in the row.
  bool? inCurrentAlert;

  bool get open => place.open;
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
  int _leaving = 0;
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

  /// What to say before [_pendingSpeech] about incidents that are still frozen.
  final _pendingFreezes = <String, String>{};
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
  bool get _waiting =>
      _new.isNotEmpty || _moved > 0 || _leaving > 0 || _openDebut;
  bool get _removalWaiting =>
      _snapshot != null &&
      ((_hiddenOpen && _hidden(_snapshot!, open: true) == 0) ||
          (_hiddenResolved && _hidden(_snapshot!, open: false) == 0));

  ConsoleIncidentQuery get _query => _controller.query ?? defaultIncidentQuery;
  bool get _filtered =>
      _query !=
      defaultIncidentQuery.copyWith(sort: _query.sort, group: _query.group);

  _Place _place(ConsoleIncidentView row) {
    final open = row.status == 'open';
    return (
      open: open,
      key: open
          ? switch (_query.group) {
              null => null,
              .team => row.teamKey,
              .rule => row.ruleId,
              .owner => row.owner,
            }
          : null,
    );
  }

  /// The rows of [latest] with each group at the place of its first row.
  List<ConsoleIncidentView> _arranged(ConsoleIncidentSnapshot latest) {
    final groups = <_Place, List<ConsoleIncidentView>>{};
    for (final row in latest.rows) {
      groups.putIfAbsent(_place(row), () => []).add(row);
    }
    return [for (final rows in groups.values) ...rows];
  }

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
          // A first answer announces itself below.
          if ((previousPhase == ConsolePhase.catchingUp ||
                  previousPhase == ConsolePhase.reconnecting) &&
              latest != null &&
              _snapshot != null) {
            _speak(_initialSpeech(latest));
          }
        default:
          break;
      }
    }
    if (latest == null) {
      if (_snapshot != null) {
        _clear();
        if (_scroll.hasClients) _scroll.jumpTo(0);
      }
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
              'Incident ${placed.row.id} is no longer in this list. Its details stay as they were at ${consoleClock(panel!.frozenAt!)}.',
              frozenId: placed.row.id,
            );
          }
          if (panel != null) continue;
          // A row that waits to leave still shows what became of it. Nothing
          // says any more why the search would find it.
          placed.inCurrentAlert = null;
          if (_controller.updatedRow(placed.row.id) case final update?) {
            changed |= _refreshRow(placed, update);
          }
          continue;
        }
        placed.frozen = false;
        placed.inCurrentAlert = latest.summaryMatches?[placed.row.id];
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
        changed |= _refreshRow(placed, row);
      }
      if (_hidden(latest, open: true) != _hidden(previous, open: true) ||
          _hidden(latest, open: false) != _hidden(previous, open: false)) {
        final until = _controller.clock().add(const Duration(seconds: 2));
        if (_hidden(latest, open: true) != _hidden(previous, open: true)) {
          _openGroupTintUntil = until;
        }
        if (_hidden(latest, open: false) != _hidden(previous, open: false)) {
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
    if (_hidden(latest, open: false) > 0) _hiddenResolved = true;
  }

  /// Shows [row] in place and says whether to mark it as changed.
  bool _refreshRow(_Placed placed, ConsoleIncidentView row) {
    final changed = _different(placed.row, row);
    if (changed) {
      placed.tintUntil = _controller.clock().add(const Duration(seconds: 2));
    }
    placed.row = row;
    return changed;
  }

  static bool _different(ConsoleIncidentView left, ConsoleIncidentView right) =>
      left.version != right.version ||
      left.members != right.members ||
      left.firing != right.firing ||
      left.lastChange != right.lastChange ||
      left.ruleState != right.ruleState;

  void _calculate(ConsoleIncidentSnapshot latest) {
    final arranged = _arranged(latest);
    _new = [
      for (final row in arranged)
        if (!_placed.containsKey(row.id)) row,
    ];
    final retained = <String, int>{};
    _leaving = 0;
    var placeMoves = 0;
    for (final local in _order) {
      final id = local.row.id;
      final canonical = _controller.currentRow(id);
      if (canonical == null) {
        if (_controller.panel(id) == null) _leaving++;
      } else if (_place(canonical) != local.place) {
        placeMoves++;
      } else {
        retained[id] = retained.length;
      }
    }
    final increasing = <int>[];
    for (final row in arranged) {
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
    _moved = placeMoves + retained.length - increasing.length;
    _openDebut = !_hiddenOpen && _hidden(latest, open: true) > 0;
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
    _leaving = 0;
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
    _pendingFreezes.clear();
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
    // The open groups in their order, then the ended rows.
    final blocks = <List<_Placed>>[];
    final byPlace = <_Place, List<_Placed>>{};
    for (final row in latest.rows) {
      final place = _place(row);
      final old = _placed[row.id];
      final item = old == null
          ? _Placed(row, place)
          : old.place == place
          ? old
          : _Placed.withFocus(row, place, old);
      item
        ..row = row
        ..inCurrentAlert = latest.summaryMatches?[row.id];
      if (!initial && old == null) {
        item.freshUntil = _controller.clock().add(const Duration(seconds: 60));
        item.freshBatch = _batch;
      }
      next[row.id] = item;
      byPlace
          .putIfAbsent(place, () {
            blocks.add([]);
            return blocks.last;
          })
          .add(item);
    }
    final slots = <_Place, int>{};
    for (final local in _order) {
      final slot = slots.update(local.place, (n) => n + 1, ifAbsent: () => 0);
      if (next.containsKey(local.row.id) ||
          _controller.panel(local.row.id) == null) {
        continue;
      }
      // Frozen rows keep their place in their group even if it shrinks or
      // grows. A group with nothing else keeps its place among the groups.
      final block = byPlace.putIfAbsent(local.place, () {
        final groups = blocks.where((rows) => rows.first.open).length;
        final alone = <_Placed>[];
        blocks.insert(
          local.open ? (slots.length - 1).clamp(0, groups) : blocks.length,
          alone,
        );
        return alone;
      });
      block.insert(slot.clamp(0, block.length), local);
      next[local.row.id] = local;
    }
    final live = [for (final block in blocks) ...block];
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
    _leaving = 0;
    _openDebut = false;
    _hiddenOpen = _hidden(latest, open: true) > 0;
    _hiddenResolved = _hidden(latest, open: false) > 0;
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
    if (live.isEmpty && (explicit || focusLost)) widget.onLeave?.call();
    if (additions > 0 && !initial) {
      _speak(
        '${consoleCount(additions)} new ${additions == 1 ? 'incident' : 'incidents'} added. ${_filtered ? _totals(latest) : '${consoleCount(latest.openTotal)} open'}.',
      );
    }
    _armPaintTimer();
  }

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
        } else {
          widget.onLeave?.call();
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
    final open = _matched(view, open: true);
    final ended = _matched(view, open: false);
    final prefix = view.rows.isEmpty
        ? (_filtered
              ? '$_noMatch.'
              : view.hasRules
              ? 'No incidents yet.'
              : 'No correlation rules are configured.')
        : _query.status == .ended
        ? '${consoleCount(ended)} resolved or closed ${ended == 1 ? 'incident' : 'incidents'}.'
        : open == 0
        ? _emptySection(open: true)
        : '${consoleCount(open)} open ${open == 1 ? 'incident' : 'incidents'}${_query.sort == .severity ? ', highest ${view.rows.first.currentSeverity ?? 'none'}' : ''}.';
    return [
      prefix,
      if (_hidden(view, open: true) > 0)
        hiddenGroups(
          _hidden(view, open: true),
          open: true,
          hasRows: _hasRows(true),
        ),
      if (_hidden(view, open: false) > 0)
        hiddenGroups(
          _hidden(view, open: false),
          open: false,
          hasRows: _hasRows(false),
        ),
    ].join(' ');
  }

  void _forgetPendingSpeech(String? text) {
    if (text == _pendingSpeech) _pendingSpeech = null;
  }

  /// Announces [text], at most once in ten seconds. A later text replaces one
  /// that still waits, except about the frozen incident [frozenId].
  void _speak(String text, {String? frozenId}) {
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
    if (frozenId != null) {
      _pendingFreezes[frozenId] = text;
    } else {
      _pendingSpeech = text;
    }
    if (_speechTimer?.isActive ?? false) return;
    _speechTimer = _controller.schedule(
      const Duration(seconds: 10) - elapsed,
      () {
        if (!mounted) return;
        final texts = [
          for (final MapEntry(key: id, value: text) in _pendingFreezes.entries)
            if (_controller.panel(id)?.frozenAt != null) text,
          ?_pendingSpeech,
        ];
        _pendingFreezes.clear();
        if (texts.isEmpty) return;
        setState(() {
          _spoken = texts.join(' ');
          _lastSpeech = _controller.clock();
          _pendingSpeech = null;
        });
      },
    );
  }

  String _waitingText() {
    final newRows = _new;
    if (newRows.isEmpty && _moved == 0 && _leaving == 0) {
      final count = _hidden(_snapshot!, open: true);
      final line = hiddenGroups(count, open: true, hasRows: _hasRows(true));
      return line.replaceFirst(' and not listed.', '.');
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
    String incidents(int count) =>
        '${consoleCount(count)} ${count == 1 ? 'incident' : 'incidents'}';
    return [
      if (newRows.isNotEmpty)
        '${consoleCount(newRows.length)} new ${newRows.length == 1 ? 'incident' : 'incidents'}$highest.',
      if (_moved > 0)
        newRows.isEmpty
            ? '${incidents(_moved)} would move.'
            : '${consoleCount(_moved)} ${_moved == 1 ? 'other' : 'others'} would move.',
      if (_leaving > 0)
        newRows.isEmpty && _moved == 0
            ? '${incidents(_leaving)} would leave the list.'
            : '${consoleCount(_leaving)} would leave the list.',
    ].join(' ');
  }

  /// The groups below a threshold, which only a whole list mentions.
  int _hidden(ConsoleIncidentSnapshot view, {required bool open}) => _filtered
      ? 0
      : open
      ? view.hiddenOpen
      : view.hiddenResolved;

  static const _noMatch = 'No incident matches the filters';

  /// How many incidents match, also beyond the rows of [view].
  int _matched(ConsoleIncidentSnapshot view, {required bool open}) => open
      ? view.matchedOpen ?? view.openTotal
      : view.matchedEnded ?? view.endedTotal;

  String _emptySection({required bool open}) {
    final kind = open ? 'open' : 'resolved or closed';
    return _filtered
        ? 'No $kind incident matches the filters.'
        : 'No incident is $kind.';
  }

  /// The totals of the sections on screen, next to those without filters.
  String _totals(ConsoleIncidentSnapshot view) {
    String count(int matched, int all) => _filtered
        ? '${consoleCount(matched)} of ${consoleCount(all)}'
        : consoleCount(all);
    return [
      if (_query.status != .ended)
        '${count(_matched(view, open: true), view.openTotal)} open',
      if (_query.status != .open)
        '${count(_matched(view, open: false), view.endedTotal)} resolved or closed',
    ].join(', ');
  }

  /// Whether no open incident of some group is in [view]. Only full counts of
  /// every group in it can show that.
  bool _lacksGroup(ConsoleIncidentSnapshot view) {
    final sizes = {
      for (final row in view.rows)
        if (row.status == 'open') _place(row): view.groupCounts?[row.id],
    };
    var known = 0;
    for (final size in sizes.values) {
      if (size == null) return false;
      known += size;
    }
    return known < _matched(view, open: true);
  }

  /// What the headings of the open groups on screen say, by their key.
  Map<String?, IncidentGroup> _groups(
    ConsoleIncidentGroup by,
    ConsoleIncidentSnapshot latest,
  ) {
    final painted = <String?, Set<String>>{};
    for (final placed in _order) {
      if (placed.open) (painted[placed.place.key] ??= {}).add(placed.row.id);
    }
    final returned = <String?, Set<String>>{};
    for (final row in latest.rows) {
      final (:open, :key) = _place(row);
      if (open) (returned[key] ??= {}).add(row.id);
    }
    // The newest row of a group knows its name best.
    final known = <String?, ConsoleIncidentView>{};
    for (final row in [
      for (final placed in _order) placed.row,
      for (final placed in _order) ?_controller.updatedRow(placed.row.id),
      ...latest.rows,
    ]) {
      known[switch (by) {
            .team => row.teamKey,
            .rule => row.ruleId,
            .owner => row.owner,
          }] =
          row;
    }
    final names = {
      for (final key in painted.keys)
        key: by == .team ? known[key]?.teamName ?? key : key,
    };
    return {
      for (final MapEntry(:key, value: ids) in painted.entries)
        key: IncidentGroup(
          by: by,
          name: names[key],
          key:
              by == .team &&
                  key != null &&
                  (names[key] == IncidentGroup.noTeam ||
                      names.values.where((n) => n == names[key]).length > 1)
              ? key
              : null,
          removed: by == .owner && (known[key]?.ownerRemoved ?? false),
          shown: ids.length,
          total: setEquals(ids, returned[key])
              ? (latest.groupCounts?[ids.first])
              : null,
        ),
    };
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
      final ConsoleIncidentQuery(status: only, :severity) = _query;
      final matchedOpen = snapshot == null ? 0 : _matched(snapshot, open: true);
      final matchedEnded = snapshot == null
          ? 0
          : _matched(snapshot, open: false);
      final openShown =
          snapshot?.rows.where((r) => r.status == 'open').length ?? 0;
      final shown = snapshot?.rows.length ?? 0;
      final omittedOpen = only == .ended ? 0 : matchedOpen - openShown;
      final omittedEnded = only == .open
          ? 0
          : matchedEnded - (shown - openShown);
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
      final grouping = _query.group;
      final lacksGroup =
          omittedOpen > 0 &&
              grouping != null &&
              snapshot != null &&
              _lacksGroup(snapshot)
          ? ' At least one group is missing.'
          : '';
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
              title: _filtered
                  ? _noMatch
                  : snapshot.hasRules
                  ? 'No incidents yet'
                  : 'No correlation rules are configured',
              body: _filtered
                  ? 'Without them the list has ${consoleCount(snapshot.openTotal)} open and ${consoleCount(snapshot.endedTotal)} resolved or closed ${snapshot.endedTotal == 1 ? 'incident' : 'incidents'}.'
                  : snapshot.hasRules
                  ? 'An incident appears here by itself when firing alerts match a correlation rule and reach its threshold.'
                  : 'Without a correlation rule, Correlia records alerts but opens no incidents. Add a rule to the ingest configuration and publish it.',
              action: _filtered
                  ? ConsoleAction(
                      width: width,
                      label: AppLocalizations.of(context).clearFilters,
                      onPressed: widget.onClear,
                    )
                  : null,
            ),
          ),
        );
        if (_hiddenOpen) {
          slivers.add(
            _hiddenLine(
              _hidden(snapshot, open: true),
              true,
              width,
              empty: true,
            ),
          );
        }
        if (_hiddenResolved) {
          slivers.add(
            _hiddenLine(
              _hidden(snapshot, open: false),
              false,
              width,
              empty: true,
            ),
          );
        }
      } else {
        for (final open in [
          if (only != .ended) true,
          if (only != .open) false,
        ]) {
          final rows = _order
              .where((p) => p.open == open)
              .toList(growable: false);
          final count = open ? matchedOpen : matchedEnded;
          slivers.add(
            SliverToBoxAdapter(
              child: IncidentLine(
                width: width,
                text: open ? 'Open' : 'Resolved and closed',
                count: count,
                remark: open
                    ? grouping == null
                          ? null
                          : '${switch (_query.sort) {
                              .severity => 'most severe first',
                              .newest => 'newest first',
                              .changed => 'last change first',
                            }} within each group'
                    : severity == .any
                    ? null
                    : 'matched by peak severity',
              ),
            ),
          );
          if (rows.isEmpty && count == 0) {
            slivers.add(
              SliverToBoxAdapter(
                child: _line(width, _emptySection(open: open)),
              ),
            );
          }
          final groups = open && grouping != null
              ? _groups(grouping, snapshot)
              : const <String?, IncidentGroup>{};
          _Place? above;
          for (final placed in rows) {
            final id = placed.row.id;
            final group = groups[placed.place.key];
            if (group != null && placed.place != above) {
              slivers.add(
                SliverToBoxAdapter(
                  key: ValueKey(placed.place),
                  child: IncidentGroupHeading(width: width, group: group),
                ),
              );
            }
            above = placed.place;
            final panel = _controller.panel(id);
            Widget row() => IncidentRow(
              width: width,
              row: placed.row,
              group: group,
              values: placed.sharedValues,
              inCurrentAlert: placed.inCurrentAlert,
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
          if (partial && open == (only == .open)) {
            slivers.add(
              SliverToBoxAdapter(
                child: _line(
                  width,
                  '${omittedIncidents(
                    omittedOpen,
                    omittedEnded,
                    filtered: _filtered,
                  )}$lacksGroup',
                ),
              ),
            );
          }
          if (open ? _hiddenOpen : _hiddenResolved) {
            slivers.add(
              _hiddenLine(
                open
                    ? _hidden(snapshot, open: true)
                    : _hidden(snapshot, open: false),
                open,
                width,
              ),
            );
          }
        }
      }
      final matching = _filtered ? 'matching ' : '';
      final summary = snapshot == null
          ? (firstError ? '' : 'Loading incidents')
          : partial
          ? [
              '${consoleCount(shown)} of ${consoleCount(shown + omittedOpen + omittedEnded)} ${matching}incidents shown.',
              if (only != .ended && omittedOpen == 0)
                'All ${matching}open ones are included.',
              '${missingIncidents(omittedOpen, omittedEnded)}$lacksGroup',
            ].join(' ')
          : _filtered
          ? 'Filtered: ${_totals(snapshot)}'
          : matchedOpen + matchedEnded == 0
          ? 'No incidents'
          : _totals(snapshot);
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
                pending: widget.pending,
                child: status != null
                    ? consolePendingText(status, widget.pending)
                    : _waiting
                    ? ConsoleMessageAction(
                        text: _waitingText(),
                        pending: widget.pending,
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
                    : consolePendingText(summary, widget.pending),
              ),
            if (width >= incidentPhoneWidth && (hasRows || waiting))
              IncidentHeaders(width: width),
            Expanded(
              child: Focus(
                // Around the selection: on the web that adds a focusable view of its
                // own, which would otherwise send Shift+Tab back into the rows.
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
                // Keeps the parts of the selection in one place while the list
                // stops and starts taking focus; Flutter loses them otherwise.
                child: Semantics(
                  container: true,
                  explicitChildNodes: true,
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
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          CustomScrollView(
                            controller: _scroll,
                            slivers: slivers,
                          ),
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
              0,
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
