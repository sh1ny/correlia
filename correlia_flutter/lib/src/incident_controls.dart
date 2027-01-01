import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show SemanticsHitTestBehavior, SemanticsRole;

import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import 'console_foundation.dart';
import 'console_glyph.dart';
import 'incident_feed_controller.dart';
import 'incident_fields.dart';
import 'incident_name_lookup.dart';
import 'incident_query.dart';
import 'incident_time.dart';

part 'incident_views.dart';

/// The narrowest list, at normal text size, with every choice on one line.
const _directWidth = 680.0;

/// The narrowest list, at normal text size, with the names beside the severity.
const _wideWidth = 1136.0;

/// The widest list, at normal text size, with each name above its choice.
const _stackedWidth = 300.0;

/// The narrowest search field, at normal text size, beside a whole range.
const _searchWidth = 176.0;

/// The value of the group menu without a group.
const _notGrouped = 'none';

/// Chooses which incidents the list shows, in which order and groups.
///
/// Menus apply at once. Text and opening times wait for their button. A
/// narrow list keeps all but the text behind Filters.
final class IncidentControls extends StatefulWidget {
  /// Shows [query] in a list of [width] and reports each other choice.
  const IncidentControls({
    super.key,
    required this.width,
    required this.query,
    required this.onChoose,
    required this.onPending,
    required this.clock,
    required this.times,
    required this.lookUp,
    this.names,
    this.valid = true,
    this.visit,
  });
  final double width;
  final ConsoleIncidentQuery query;
  final ValueChanged<ConsoleIncidentQuery> onChoose;

  /// Hears when typed text or times start or stop to differ from [query].
  final ValueChanged<ConsolePending?> onPending;
  final DateTime Function() clock;
  final LocalTimes times;

  /// Starts to look for names when a menu opens.
  final IncidentNameLookup Function(ConsoleChoiceKind kind) lookUp;

  /// The names that the server gave for the choices in [query], or null until
  /// it answers.
  final List<ConsoleNameChoice>? names;

  /// Whether the opening times in [query] are real. A list needs them to be.
  final bool valid;

  /// The entry of the browser history that [query] came from, or null when
  /// the reader chose it here. Another entry drops what was typed.
  final Object? visit;

  @override
  State<IncidentControls> createState() => IncidentControlsState();
}

/// Lets the list below clear the filters and hand over its focus.
final class IncidentControlsState extends State<IncidentControls> {
  final _filters = FocusNode();
  final _status = _Menu();
  final _severity = _Menu();
  final _order = _Menu();
  final _group = _Menu();
  final _names = {for (final kind in ConsoleChoiceKind.values) kind: _Menu()};
  final _clear = FocusNode();
  final _text = TextEditingController();
  final _textFocus = FocusNode();
  final _search = FocusNode();
  final _opened = FocusNode();
  final _from = TimeDraft('14:05');
  final _until = TimeDraft('14:10');

  /// Keeps the caret and the keyboard when the layout moves the field.
  final _searchLine = GlobalKey();
  IncidentWords? _textError;
  ConsolePending? _reported;

  /// The last name of each choice, for while the next answer is on its way.
  final _known = <ConsoleChoiceKind, ConsoleNameChoice>{};
  var _open = false;
  var _timesOpen = false;

  bool get _folded => widget.width < _directWidth;
  List<_Menu> get _menus => [
    _status,
    _severity,
    ..._names.values,
    _order,
    _group,
  ];

  @override
  void initState() {
    super.initState();
    for (final edited in [_text, _from.text, _until.text]) {
      edited.addListener(() => setState(() {}));
    }
    for (final draft in [_from, _until]) {
      draft.focus.addListener(() {
        if (mounted && !draft.focus.hasFocus) {
          draft.spellOut(widget.times, widget.clock());
        }
      });
    }
    _reset();
    _learnNames();
  }

  @override
  void didUpdateWidget(IncidentControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    _learnNames();
    if (widget.visit != null && !identical(oldWidget.visit, widget.visit)) {
      _reset();
    } else {
      final ConsoleIncidentQuery(:q, :from, :until) = widget.query;
      if (oldWidget.query.q != q) _resetText();
      if (oldWidget.query.from != from) _from.reset(from, widget.times);
      if (oldWidget.query.until != until) _until.reset(until, widget.times);
      if (!oldWidget.valid && widget.valid) _timesOpen = false;
    }
    if (oldWidget.width < _directWidth == _folded) return;
    _open = _timesOpen = !widget.valid;
    final used = [
      for (final menu in _menus)
        if (menu.controller.isOpen || menu.trigger.hasFocus) menu.trigger,
      for (final node in [_filters, _clear, _opened])
        if (node.hasFocus) node,
      for (final draft in [_from, _until])
        if (draft.focus.hasFocus) _timesOpen ? draft.focus : _opened,
    ].firstOrNull;
    if (used == null) return;
    _afterFrame(
      () => used.context?.mounted ?? false ? used.requestFocus() : focus(),
    );
  }

  @override
  void dispose() {
    for (final node in [
      _filters,
      _clear,
      for (final menu in _menus) menu.trigger,
      _textFocus,
      _search,
      _opened,
    ]) {
      node.dispose();
    }
    _text.dispose();
    _from.dispose();
    _until.dispose();
    super.dispose();
  }

  void _afterFrame(VoidCallback action) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) action();
      });

  /// Keeps the names of the last answer. One that it lacks is not available.
  void _learnNames() {
    final names = widget.names;
    if (names == null) return;
    _known
      ..clear()
      ..addAll({for (final name in names) name.kind: name});
  }

  /// What the button of [kind] says.
  _Name _chosen(AppLocalizations words, ConsoleChoiceKind kind) {
    final value = chosenName(widget.query, kind);
    for (final (id, name) in _fixedNames(words, kind)) {
      if (id == value) return (text: name.text, key: null, fixed: true);
    }
    return switch (_known[kind]) {
      final known? when nameValue(kind, known.id) == value => _named(
        words,
        known,
      ),
      _ => (
        text: widget.names == null
            ? words.nameChosen(kind.name)
            : words.nameGone(kind.name),
        key: null,
        fixed: true,
      ),
    };
  }

  void _resetText() {
    _text.text = widget.query.q ?? '';
    _textError = null;
  }

  /// Drops everything typed. A link with a wrong time opens at that time.
  void _reset() {
    _resetText();
    _from.reset(widget.query.from, widget.times);
    _until.reset(widget.query.until, widget.times);
    _timesOpen = !widget.valid;
    if (widget.valid) return;
    _open = true;
    final wrong = _checkTimes(widget.clock());
    _afterFrame(() => wrong?.focus.requestFocus());
  }

  /// Closes an open menu, as browser history changes the list below it.
  void closeMenus() {
    for (final menu in _menus) {
      menu.controller.close();
    }
  }

  /// Moves focus to the first choice, or to Filters while it is closed.
  void focus() =>
      (_folded && !_open ? _filters : _status.trigger).requestFocus();

  /// Drops what nobody applied, as a view replaces all choices.
  void reset() => setState(_reset);

  /// Empties the text and the times, also those that nobody applied.
  void drop() {
    _from.reset(null, widget.times);
    _until.reset(null, widget.times);
    _text.clear();
    _textError = null;
  }

  /// Shows every incident again, in the order and groups the reader picked.
  void clear() {
    final locked = !widget.valid;
    setState(() => _timesOpen = false);
    drop();
    _commit(
      widget.query.copyWith(
        status: .all,
        severity: .any,
        q: null,
        from: null,
        until: null,
        team: null,
        owner: null,
        rule: null,
        source: null,
      ),
    );
    // The choices of a wrong link take focus only from the next frame on.
    locked ? _afterFrame(focus) : focus();
  }

  void _commit(ConsoleIncidentQuery query) {
    if (query != widget.query) widget.onChoose(query);
  }

  void _toggle() {
    setState(() {
      _open = !_open;
      _timesOpen = false;
    });
    _filters.requestFocus();
  }

  void _toggleTimes() {
    setState(() => _timesOpen = !_timesOpen);
    _timesOpen ? _afterFrame(_from.focus.requestFocus) : _opened.requestFocus();
  }

  void _submitText() {
    final text = _text.text = _text.text.trim();
    final fault = searchFault(text);
    setState(
      () => _textError = switch (fault) {
        .long => (words) => words.searchLong(text.runes.length),
        .control => (words) => words.searchControl,
        null => null,
      },
    );
    final query = widget.query.copyWith(q: text.isEmpty ? null : text);
    fault != null || query == widget.query
        ? _textFocus.requestFocus()
        : _search.requestFocus();
    if (fault == null) _commit(query);
  }

  void _clearText() {
    _text.clear();
    setState(() => _textError = null);
    _textFocus.requestFocus();
    _commit(widget.query.copyWith(q: null));
  }

  OpeningTime? _meant(TimeDraft draft, DateTime now) =>
      switch (draft.read(widget.times, now)) {
        RealTime(:final at) => at,
        _ => null,
      };

  /// Explains the wrong ends of the range and gives the first one.
  TimeDraft? _checkTimes(DateTime now) {
    for (final draft in [_from, _until]) {
      final example = '${widget.times.day(now)}\u00a0${draft.example}';
      draft.error = switch (draft.read(widget.times, now)) {
        WrongTime() => (words) => words.timeWrong(example),
        SkippedTime(:final wall, :final from, :final until) => (words) {
          final oneDay = DateUtils.isSameDay(from, until);
          String at(DateTime time) => oneDay
              ? words.clockTime(time)
              : words.timeOnDay(words.clockTime(time), words.fullDay(time));
          return words.timeSkipped(
            words.timeOnDay(words.clockTime(wall), words.fullDay(wall)),
            at(from),
            at(until),
          );
        },
        RealTime(:final wall, at: null) => (words) => words.timeChoose(
          words.clockTime(wall),
        ),
        _ => null,
      };
    }
    if ((_meant(_from, now), _meant(_until, now)) case (
      final from?,
      final until?,
    ) when from.compareTo(until) >= 0) {
      _until.error = (words) => words.timeOrder;
    }
    return [_from, _until].where((draft) => draft.error != null).firstOrNull;
  }

  void _submitTimes() {
    final now = widget.clock();
    for (final draft in [_from, _until]) {
      draft.spellOut(widget.times, now);
    }
    final wrong = _checkTimes(now);
    setState(() => _timesOpen = wrong != null);
    if (wrong != null) {
      wrong.focus.requestFocus();
      if (!_folded) return;
      // The error stands below the field, which may be at the lower edge.
      return _afterFrame(() {
        final field = wrong.focus.context;
        final box = field?.findRenderObject();
        if (field == null || box is! RenderBox) return;
        // Four lines are enough for the longest error on a phone.
        final end = box.localToGlobal(Offset(0, 5 * box.size.height)).dy;
        if (end <= MediaQuery.sizeOf(field).height) return;
        unawaited(Scrollable.ensureVisible(field, alignment: .5));
      });
    }
    _opened.requestFocus();
    _commit(
      widget.query.copyWith(
        from: _meant(_from, now)?.utc,
        until: _meant(_until, now)?.utc,
      ),
    );
  }

  void _removeTimes() {
    _from.reset(null, widget.times);
    _until.reset(null, widget.times);
    setState(() => _timesOpen = false);
    _opened.requestFocus();
    _commit(widget.query.copyWith(from: null, until: null));
  }

  /// Tells the page after this frame when what is typed starts to matter.
  void _reportPending(AppLocalizations words, String? range, bool times) {
    final used = widget.query.q;
    final text = _text.text.trim() != (used ?? '');
    final quote = !text || used == null
        ? null
        : used.characters.length > 24
        ? '${used.characters.take(24)}…'
        : used;
    final still = times ? range : null;
    final ConsolePending? pending = !widget.valid || !text && !times
        ? null
        : (
            change: text && times
                ? words.pendingBoth
                : text
                ? words.pendingSearch
                : words.pendingTimes,
            unsaved: text && times
                ? words.viewLeavesBoth
                : text
                ? words.viewLeavesText
                : words.viewLeavesTimes,
            applied: switch ((quote, still)) {
              (final text?, final range?) => words.stillUsesBoth(text, range),
              (final text?, _) => words.stillUsesText(text),
              (_, final range?) => words.stillUsesTimes(range),
              _ => '',
            },
          );
    if (pending == _reported) return;
    _reported = pending;
    _afterFrame(() => widget.onPending(pending));
  }

  @override
  Widget build(BuildContext context) {
    final words = AppLocalizations.of(context);
    final colors = ConsoleColors.of(context);
    final muted = TextStyle(color: colors.muted);
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final ConsoleIncidentQuery(:status, :severity, :sort, :q, :group) =
        widget.query;
    final now = widget.clock();
    final valid = widget.valid;
    final range = valid
        ? words.openingRange(
            widget.times,
            now,
            OpeningTime.parse(widget.query.from ?? ''),
            OpeningTime.parse(widget.query.until ?? ''),
          )
        : null;
    final timesChanged = [
      _from,
      _until,
    ].any((draft) => draft.changed(widget.times, now));
    _reportPending(words, range, timesChanged);
    final filters = [
      status != .all,
      severity != .any,
      range != null,
      for (final kind in ConsoleChoiceKind.values)
        chosenName(widget.query, kind) != null,
    ].where((set) => set);
    final clears = filters.isNotEmpty || q != null || !valid;
    final ended = status == .ended;
    final double height = _folded
        ? (26 * scale).clamp(44, double.infinity)
        : (widget.width < 700 ? 44 : 32) * scale;
    final entry = math.max(
      26 * scale,
      widget.width < 700 ? 44.0 : 32.0,
    );
    final inset = (widget.width < 700 ? 15 : 13) * scale;
    void closeTimes() => setState(() => _timesOpen = false);

    final statusMenu = _ChoiceMenu<ConsoleIncidentStatus>(
      menu: _status,
      folded: _folded,
      height: height,
      name: words.statusChoice,
      values: {
        .all: words.showAll,
        .open: words.showOpen,
        .ended: words.showEnded,
      },
      value: status,
      standard: .all,
      note: words.statusNote,
      onOpen: _folded ? null : closeTimes,
      onPick: valid
          ? (status) => _commit(widget.query.copyWith(status: status))
          : null,
    );
    final severityMenu = _ChoiceMenu<ConsoleIncidentSeverity>(
      menu: _severity,
      folded: _folded,
      height: height,
      name: words.severityChoice,
      values: {
        .any: words.severityAny,
        .critical: words.severityCritical,
        .error: words.severityError,
        .warning: words.severityWarning,
      },
      value: severity,
      standard: .any,
      note: words.severityNote,
      onOpen: _folded ? null : closeTimes,
      onPick: valid
          ? (severity) => _commit(widget.query.copyWith(severity: severity))
          : null,
    );
    final orderMenu = _ChoiceMenu<ConsoleIncidentSort>(
      menu: _order,
      folded: _folded,
      height: height,
      name: words.orderChoice,
      values: {
        .severity: words.orderSeverity,
        .newest: words.orderNewest,
        .changed: words.orderChanged,
      },
      value: sort,
      standard: .severity,
      marksStandard: true,
      atEnd: true,
      note: words.orderNote,
      onOpen: _folded ? null : closeTimes,
      onPick: valid
          ? (sort) => _commit(widget.query.copyWith(sort: sort))
          : null,
    );
    final groupMenu = _ChoiceMenu<String>(
      menu: _group,
      folded: _folded,
      height: height,
      name: words.groupChoice,
      values: {
        _notGrouped: words.groupNone,
        ConsoleIncidentGroup.team.name: words.groupTeam,
        ConsoleIncidentGroup.rule.name: words.groupRule,
        ConsoleIncidentGroup.owner.name: words.groupOwner,
      },
      value: group?.name ?? _notGrouped,
      standard: _notGrouped,
      atEnd: true,
      note: words.groupNote,
      onOpen: _folded ? null : closeTimes,
      onPick: valid
          ? (name) => _commit(
              widget.query.copyWith(
                group: ConsoleIncidentGroup.values.asNameMap()[name],
              ),
            )
          : null,
    );
    final names = {
      for (final kind in ConsoleChoiceKind.values) kind: _chosen(words, kind),
    };
    _NameMenu nameMenu(ConsoleChoiceKind kind, [double? widest]) => _NameMenu(
      menu: _names[kind]!,
      kind: kind,
      value: chosenName(widget.query, kind),
      shown: names[kind]!,
      folded: _folded,
      height: height,
      entry: entry,
      widest: widest,
      lookUp: widget.lookUp,
      onOpen: _folded ? null : closeTimes,
      onPick: valid
          ? (value, name) {
              if (name != null) _known[kind] = name;
              _commit(withName(widget.query, kind, value));
            }
          : null,
    );

    /// The four names with a [gap] between them, where [line] leaves them room
    /// beside [taken].
    List<Widget> nameMenus(BoxConstraints line, double taken, double gap) {
      final widths = [
        for (final name in names.values) _buttonWidth(context, name),
      ];
      final widest = _commonWidth(
        widths,
        line.maxWidth - taken - (widths.length - 1) * gap,
      );
      return [
        for (final kind in names.keys)
          nameMenu(kind, math.min(widest, 320 * scale)),
      ];
    }

    final ordered = !ended && sort != .severity;
    final grouped = !ended && group != null;
    Widget quiet(String label, FocusNode? node, VoidCallback onPressed) =>
        _Quiet(
          label,
          focus: node,
          height: node == null ? entry : height,
          padding: 9 * scale,
          onPressed: onPressed,
        );
    final clearButton = quiet(words.clearFilters, _clear, clear);
    final form = OpeningTimeForm(
      times: widget.times,
      now: now,
      from: _from,
      until: _until,
      boxed: !_folded,
      stacked: widget.width <= _stackedWidth,
      height: entry,
      onChanged: () => setState(() {}),
      onSubmitted: _submitTimes,
      apply: _Submit(
        words.applyTimes,
        solid: timesChanged || !valid,
        height: entry,
        padding: _folded ? inset : 13 * scale,
        onPressed: _submitTimes,
      ),
      remove:
          range == null && _from.text.text.isEmpty && _until.text.text.isEmpty
          ? null
          : quiet(words.removeTimes, null, _removeTimes),
    );
    final opened = range == null
        ? words.openedAny
        : _folded
        ? '${range[0].toUpperCase()}${range.substring(1)}'
        : words.openedRange(range);
    Widget times(String shown) => _Below(
      width: _timesOpen && !_folded ? 344 * scale : null,
      onOutside: valid ? closeTimes : null,
      box: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: 16 * scale,
          vertical: 4 * scale + 12,
        ),
        child: FocusTraversalGroup(child: form),
      ),
      child: Tooltip(
        message: range == null ? '' : words.openedRange(range),
        excludeFromSemantics: true,
        child: _ChoiceButton(
          focus: _opened,
          folded: _folded,
          height: height,
          name: words.openedName,
          shown: shown,
          spoken: range ?? words.openedAnySpoken,
          active: range != null,
          open: _timesOpen,
          onPressed: _toggleTimes,
        ),
      ),
    );
    final search = _SearchLine(
      key: _searchLine,
      text: _text,
      focus: _textFocus,
      submit: _search,
      height: entry,
      padding: widget.width <= _stackedWidth ? 8 * scale : inset,
      stacked: widget.width <= _stackedWidth,
      enabled: valid,
      solid: valid && _text.text.trim() != (q ?? ''),
      error: _textError?.call(words),
      onChanged: () => setState(() => _textError = null),
      onSubmitted: _submitText,
      onClear: _clearText,
    );

    _Name plain(String text) => (text: text, key: null, fixed: true);
    final wide = widget.width >= _wideWidth;
    final bold = consoleActionText(Theme.of(context).textTheme.bodyMedium!);
    // What shares the line with the names, and a gap for each of them.
    final besideNames =
        _buttonWidth(context, plain(statusMenu.shown)) +
        _buttonWidth(context, plain(severityMenu.shown)) +
        (clears
            ? consoleTextWidth(context, words.clearFilters, bold) + 26 * scale
            : 0) +
        (ended
            ? consoleTextWidth(
                context,
                words.orderOfEnded,
                Theme.of(context).textTheme.bodyMedium!,
              )
            : _buttonWidth(context, plain(orderMenu.shown))) +
        3 * 8 * scale;

    Widget line(String name, Widget choice) {
      final label = ExcludeSemantics(child: Text(name, style: muted));
      return widget.width <= _stackedWidth
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [label, choice],
            )
          : Row(
              children: [
                SizedBox(width: 72 * scale, child: label),
                Expanded(child: choice),
              ],
            );
    }

    final chosen = [
      if (status != .all) plain(statusMenu.shown),
      if (severity != .any) plain(severityMenu.shown),
      if (range != null) plain(words.openedRange(range)),
      for (final MapEntry(:key, value: name) in names.entries)
        if (chosenName(widget.query, key) != null) name,
      if (grouped) plain(groupMenu.shown.replaceAll(' ', '\u00a0')),
      if (ordered || !ended && !grouped && filters.isEmpty)
        plain(orderMenu.shown),
    ];
    String summary(String Function(_Name name) text) => [
      for (final (index, name) in chosen.indexed)
        name.fixed && index > 0
            ? '${name.text[0].toLowerCase()}${name.text.substring(1)}'
            : text(name),
    ].join(', ');
    return CallbackShortcuts(
      bindings: {
        if (_open || _timesOpen)
          const SingleActivator(LogicalKeyboardKey.escape): _timesOpen
              ? _toggleTimes
              : _toggle,
      },
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        label: words.listChoices,
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: consoleMargin(widget.width),
            vertical: _folded ? 8 : (widget.width < 700 ? 8 : 10) * scale,
          ),
          child: _folded
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    search,
                    _Disclosure(
                      focus: _filters,
                      width: widget.width,
                      height: height,
                      open: _open,
                      active: filters.isNotEmpty || ordered || grouped,
                      named: ConsoleChoiceKind.values.any(
                        (kind) => chosenName(widget.query, kind) != null,
                      ),
                      title: words.filters(filters.length),
                      summary: valid ? summary(_cut) : words.correctTime,
                      spoken: valid
                          ? summary((name) => _spoken(words, name))
                          : words.correctTime,
                      onPressed: _toggle,
                    ),
                    if (_open) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: line(words.statusChoice, statusMenu),
                      ),
                      line(words.severityChoice, severityMenu),
                      line(words.openedChoice, times(opened)),
                      if (_timesOpen)
                        Padding(
                          padding: EdgeInsets.only(
                            left: widget.width <= _stackedWidth
                                ? 0
                                : 72 * scale,
                            top: 4,
                            bottom: 8,
                          ),
                          child: form,
                        ),
                      for (final kind in names.keys)
                        line(words.nameChoice(kind.name), nameMenu(kind)),
                      line(
                        words.orderChoice,
                        ended
                            ? Container(
                                constraints: BoxConstraints(
                                  minHeight: widget.width <= _stackedWidth
                                      ? 0
                                      : height,
                                ),
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  words.orderChanged,
                                  semanticsLabel: words.choice(
                                    words.orderChoice,
                                    words.orderChanged,
                                  ),
                                  style: muted,
                                ),
                              )
                            : orderMenu,
                      ),
                      if (!ended) line(words.groupChoice, groupMenu),
                      if (clears)
                        Padding(
                          padding: EdgeInsets.only(
                            left: widget.width <= _stackedWidth
                                ? 0
                                : 64 * scale,
                          ),
                          child: Wrap(
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8 * scale,
                            runSpacing: 8 * scale,
                            children: [
                              clearButton,
                              if (ordered || grouped)
                                Text(
                                  ordered && grouped
                                      ? words.keepsBoth
                                      : ordered
                                      ? words.keepsOrder
                                      : words.keepsGroup,
                                  style: muted,
                                ),
                            ],
                          ),
                        ),
                    ],
                  ],
                )
              : Column(
                  spacing: 8,
                  children: [
                    // Tab leaves the open box before it goes to the next line.
                    FocusTraversalGroup(
                      child: LayoutBuilder(
                        builder: (context, line) => Row(
                          spacing: 8 * scale,
                          children: [
                            // The open box comes before the group.
                            Expanded(
                              child: FocusTraversalGroup(
                                child: Row(
                                  spacing: 8 * scale,
                                  children: [
                                    Flexible(
                                      child: ConstrainedBox(
                                        constraints: BoxConstraints(
                                          maxWidth: 424 * scale,
                                        ),
                                        child: search,
                                      ),
                                    ),
                                    times(
                                      range == null ||
                                              _roomBeside(
                                                    context,
                                                    opened,
                                                    ended
                                                        ? null
                                                        : groupMenu.shown,
                                                    line,
                                                  ) >=
                                                  _searchWidth * scale
                                          ? opened
                                          : words.openedShort,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (!ended) groupMenu,
                          ],
                        ),
                      ),
                    ),
                    SizedBox(
                      height: height,
                      child: LayoutBuilder(
                        builder: (context, line) => Row(
                          spacing: 8 * scale,
                          children: [
                            Expanded(
                              child: Row(
                                spacing: 8 * scale,
                                children: [
                                  statusMenu,
                                  severityMenu,
                                  if (wide)
                                    ...nameMenus(line, besideNames, 8 * scale),
                                  if (clears) clearButton,
                                ],
                              ),
                            ),
                            ended
                                ? Text(words.orderOfEnded, style: muted)
                                : orderMenu,
                          ],
                        ),
                      ),
                    ),
                    if (!wide)
                      SizedBox(
                        height: height,
                        child: LayoutBuilder(
                          builder: (context, line) => Row(
                            spacing: 8,
                            children: nameMenus(line, 0, 8),
                          ),
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// The width that a button with [shown], and one with [group] if there is one,
/// leaves for the search field.
double _roomBeside(
  BuildContext context,
  String shown,
  String? group,
  BoxConstraints line,
) {
  final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
  final style = consoleActionText(Theme.of(context).textTheme.bodyMedium!);
  double button(String text) =>
      _buttonWidth(context, (text: text, key: null, fixed: true));
  final beside =
      8 * scale +
      button(shown) +
      (group == null ? 0 : 8 * scale + button(group));
  final submit =
      consoleTextWidth(context, AppLocalizations.of(context).search, style) +
      26 * scale;
  return math.min(424 * scale, line.maxWidth - beside) - 8 - submit;
}

/// The width of a button that shows all of [name].
double _buttonWidth(BuildContext context, _Name name) {
  final style = Theme.of(context).textTheme.bodyMedium!;
  final key = name.key;
  return consoleTextWidth(context, name.text, consoleActionText(style)) +
      (key == null ? 0 : consoleTextWidth(context, '$_gap$key', style)) +
      49 * MediaQuery.textScalerOf(context).scale(15) / 15;
}

/// The width that the longest of [widths] share so that all fit in [room].
double _commonWidth(List<double> widths, double room) {
  var left = room;
  final sorted = [...widths]..sort();
  for (final (index, width) in sorted.indexed) {
    final share = left / (sorted.length - index);
    if (width > share) return math.max(72, share);
    left -= width;
  }
  return double.infinity;
}

/// The space between a name and the quieter text behind it.
const _gap = '\u00a0\u00a0';

/// What stands for a choice: its name and, where the name alone could mislead,
/// the key. A [fixed] text is part of the page and not a name.
typedef _Name = ({String text, String? key, bool fixed});

/// The choices above the names, each with its value and with words in [_Name]'s
/// key that explain it.
List<(String?, _Name)> _fixedNames(
  AppLocalizations words,
  ConsoleChoiceKind kind,
) => [
  (null, (text: words.nameAny(kind.name), key: null, fixed: true)),
  ...switch (kind) {
    .team => [
      ('mine', (text: words.teamMine, key: words.teamMineNote, fixed: true)),
      ('none', (text: words.teamNone, key: null, fixed: true)),
    ],
    .owner => [
      ('me', (text: words.ownerMe, key: null, fixed: true)),
      ('free', (text: words.ownerFree, key: null, fixed: true)),
    ],
    .rule || .source => const [],
  },
];

/// How the page shows [name].
_Name _named(AppLocalizations words, ConsoleNameChoice name) {
  final ConsoleNameChoice(:kind, :id, :label) = name;
  final lower = label.toLowerCase();
  // A key that repeats the name adds nothing, unless the name is also a choice.
  final plain =
      lower
              .replaceAll(RegExp('[^a-z0-9]+'), '-')
              .replaceAll(RegExp(r'^-|-$'), '') ==
          id &&
      !_fixedNames(
        words,
        kind,
      ).any((fixed) => fixed.$2.text.toLowerCase() == lower);
  return (
    text: kind == .source && label == id ? words.sourceUnnamed(id) : label,
    key: kind == .team && !plain ? id : null,
    fixed: false,
  );
}

String _spoken(AppLocalizations words, _Name name) => switch (name.key) {
  final key? when !name.fixed => words.nameWithKey(name.text, key),
  _ => name.text,
};

/// The start of [text] where the whole does not fit.
String _clip(String text) => text.characters.length > 24
    ? '${text.characters.take(24).toString().trimRight()}…'
    : text;

/// [name] for the line behind Filters. A cut name leaves no room for the key.
String _cut(_Name name) => switch ((_clip(name.text), name.key)) {
  (final text, final key?) when text == name.text => '$text ${_clip(key)}',
  (final text, _) => text,
};

/// The parts of a menu that outlive a change of layout.
final class _Menu {
  final controller = MenuController();
  final trigger = FocusNode();
}

/// A button that shows one choice and opens a menu with all of them.
final class _ChoiceMenu<T extends Object> extends StatelessWidget {
  const _ChoiceMenu({
    required this.menu,
    required this.folded,
    required this.height,
    required this.name,
    required this.values,
    required this.value,
    required this.standard,
    required this.note,
    required this.onPick,
    this.onOpen,
    this.marksStandard = false,
    this.atEnd = false,
  });
  final _Menu menu;

  /// Whether the button and its menu take the full width.
  final bool folded;
  final double height;
  final String name, note;
  final Map<T, String> values;
  final T value;

  /// The value that the list has without a choice.
  final T standard;
  final bool marksStandard;

  /// Whether the menu ends where the button ends.
  final bool atEnd;

  /// Applies another value, or null while the menu cannot open.
  final ValueChanged<T>? onPick;
  final VoidCallback? onOpen;

  String get shown => values[value]!;

  @override
  Widget build(BuildContext context) => folded
      ? LayoutBuilder(
          builder: (context, constraints) =>
              _anchor(context, constraints.maxWidth),
        )
      : _anchor(context, null);

  Widget _anchor(BuildContext context, double? full) {
    final colors = ConsoleColors.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    // The outline lies around the drawn size.
    final widest = (full ?? 300 * scale) + 2;
    final small = Theme.of(context).textTheme.bodySmall!;
    return MenuAnchor(
      controller: menu.controller,
      onOpen: onOpen,
      childFocusNode: menu.trigger,
      crossAxisUnconstrained: false,
      // The shadow lies outside the menu.
      clipBehavior: Clip.none,
      alignmentOffset: atEnd && !folded
          ? Offset(1 - widest, 3)
          : const Offset(-1, 3),
      style: _menuStyle(
        colors,
        atEnd: atEnd && !folded,
        least: folded || atEnd ? widest : 248 * scale + 2,
        most: widest,
      ),
      menuChildren: [
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          includeSemantics: false,
          onKeyEvent: _menuKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                role: SemanticsRole.menu,
                container: true,
                explicitChildNodes: true,
                label: name,
                hint: note,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final MapEntry(key: item, value: text)
                        in values.entries)
                      _item(context, item, text, scale),
                  ],
                ),
              ),
              Container(
                margin: EdgeInsets.only(top: 4 * scale),
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 6) * scale,
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: colors.line)),
                ),
                child: ExcludeSemantics(child: Text(note, style: small)),
              ),
            ],
          ),
        ),
      ],
      builder: (context, controller, _) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        includeSemantics: false,
        onKeyEvent: (_, event) => _triggerKey(event, menu.controller.open),
        child: _ChoiceButton(
          focus: menu.trigger,
          folded: folded,
          height: height,
          name: name,
          shown: shown,
          active: value != standard,
          open: controller.isOpen,
          onPressed: onPick == null ? null : _toggle,
        ),
      ),
    );
  }

  Widget _item(BuildContext context, T item, String text, double scale) {
    final selected = item == value;
    return _Option(
      text: Text(text),
      selected: selected,
      autofocus: selected,
      height: height,
      end: marksStandard && item == standard
          ? Text(
              AppLocalizations.of(context).orderDefault,
              style: Theme.of(context).textTheme.bodySmall,
            )
          : null,
      onPressed: () {
        menu.trigger.requestFocus();
        if (!selected) onPick!(item);
      },
    );
  }

  void _toggle() =>
      menu.controller.isOpen ? menu.controller.close() : menu.controller.open();

  /// Adds the keys that a Flutter menu lacks and lets Tab leave the menu.
  KeyEventResult _menuKey(FocusNode node, KeyEvent event) {
    if (_repeats(event)) return KeyEventResult.handled;
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final items = node.traversalDescendants;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.home || LogicalKeyboardKey.end:
        // The next arrow key goes on from here, not back along older ones.
        FocusTraversalGroup.of(
          items.first.context!,
        ).invalidateScopeData(node.nearestScope!);
        (event.logicalKey == LogicalKeyboardKey.home ? items.first : items.last)
            .requestFocus();
      case LogicalKeyboardKey.tab:
        menu.controller.close();
        menu.trigger.requestFocus();
        HardwareKeyboard.instance.isShiftPressed
            ? menu.trigger.previousFocus()
            : menu.trigger.nextFocus();
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }
}

/// Whether a held key would choose again or open the menu again.
bool _repeats(KeyEvent event) =>
    event is KeyRepeatEvent &&
    (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.space);

/// Lets Down open a menu from its button.
KeyEventResult _triggerKey(KeyEvent event, VoidCallback open) {
  if (_repeats(event)) return KeyEventResult.handled;
  if (event is KeyUpEvent || event.logicalKey != LogicalKeyboardKey.arrowDown) {
    return KeyEventResult.ignored;
  }
  open();
  return KeyEventResult.handled;
}

/// The frame of a menu below its button, or [atEnd] of it.
MenuStyle _menuStyle(
  ConsoleColors colors, {
  required bool atEnd,
  required double least,
  required double most,
}) => MenuStyle(
  alignment: atEnd ? Alignment.bottomRight : Alignment.bottomLeft,
  minimumSize: WidgetStatePropertyAll(Size(least, 0)),
  maximumSize: WidgetStatePropertyAll(Size(most, double.infinity)),
  padding: const WidgetStatePropertyAll(EdgeInsets.all(5)),
  backgroundColor: WidgetStatePropertyAll(colors.surface),
  surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
  elevation: const WidgetStatePropertyAll(0),
  side: WidgetStatePropertyAll(BorderSide(color: colors.line)),
  shape: WidgetStatePropertyAll(_MenuShape(_shadow(colors))),
  visualDensity: VisualDensity.standard,
);

/// Whether the window leaves so little room that controls give up insets.
bool _tight(BuildContext context) =>
    MediaQuery.sizeOf(context).width <=
    _stackedWidth * MediaQuery.textScalerOf(context).scale(15) / 15;

/// One line in a menu that applies what it says.
final class _Option extends StatelessWidget {
  const _Option({
    super.key,
    required this.text,
    required this.selected,
    required this.height,
    required this.onPressed,
    this.focus,
    this.autofocus = false,
    this.end,
    this.named = false,
    this.radio = true,
    this.held,
  });
  final Widget text;
  final Widget? end;
  final bool selected, autofocus;

  /// Whether [text] can be a long name, which needs room in a narrow window.
  final bool named;

  /// Whether the line is one of several values and not an action.
  final bool radio;

  /// What speech says for a line that nobody can choose.
  final String? held;
  final double height;
  final FocusNode? focus;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final tight = named && _tight(context);
    final mark = (tight ? 10 : 16) * scale;
    // A new button does not notice that its node already has the focus.
    bool focused(Set<WidgetState> states) =>
        focus?.hasFocus ?? states.contains(WidgetState.focused);
    return MergeSemantics(
      child: Semantics(
        role: radio ? SemanticsRole.menuItemRadio : SemanticsRole.menuItem,
        inMutuallyExclusiveGroup: radio ? true : null,
        checked: radio ? selected : null,
        child: _Held(
          focus: focus,
          label: held,
          child: ListenableBuilder(
            listenable: Listenable.merge([focus]),
            builder: (context, _) => MenuItemButton(
              focusNode: focus,
              autofocus: autofocus,
              requestFocusOnHover: false,
              overflowAxis: Axis.vertical,
              onPressed: onPressed,
              style: ButtonStyle(
                minimumSize: WidgetStatePropertyAll(Size(0, height)),
                padding: WidgetStatePropertyAll(
                  named
                      ? EdgeInsets.fromLTRB(
                          (tight ? 4 : 10) * scale,
                          math.max(6, (height - 20 * scale) / 2),
                          (tight ? 4 : 6) * scale,
                          math.max(6, (height - 20 * scale) / 2),
                        )
                      : const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ) *
                            scale,
                ),
                shape: WidgetStatePropertyAll(
                  RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                visualDensity: VisualDensity.standard,
                foregroundColor: WidgetStatePropertyAll(
                  held == null ? colors.ink : colors.muted,
                ),
                textStyle: WidgetStatePropertyAll(
                  Theme.of(context).textTheme.bodyMedium,
                ),
                overlayColor: const WidgetStatePropertyAll(Colors.transparent),
                backgroundColor: WidgetStateProperty.resolveWith(
                  (states) =>
                      focused(states) || states.contains(WidgetState.hovered)
                      ? colors.hover
                      : Colors.transparent,
                ),
                side: WidgetStateProperty.resolveWith(
                  (states) => consoleFocusRing(
                    colors.link,
                  ).resolve({if (focused(states)) WidgetState.focused}),
                ),
              ),
              child: Row(
                crossAxisAlignment: named
                    ? CrossAxisAlignment.start
                    : CrossAxisAlignment.center,
                children: [
                  if (radio) ...[
                    Container(
                      width: mark,
                      height: 16 * scale,
                      margin: EdgeInsets.only(top: named ? 2 * scale : 0),
                      child: selected
                          ? FittedBox(
                              child: ConsoleGlyph(
                                ConsoleSymbol.cleared,
                                color: colors.ink,
                              ),
                            )
                          : null,
                    ),
                    SizedBox(width: (tight ? 4 : 8) * scale),
                  ],
                  Expanded(child: text),
                  if (end case final end?)
                    Padding(
                      padding: EdgeInsets.only(left: 16 * scale),
                      child: end,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A button that shows the chosen name and opens the names to choose from.
final class _NameMenu extends StatefulWidget {
  const _NameMenu({
    required this.menu,
    required this.kind,
    required this.value,
    required this.shown,
    required this.folded,
    required this.height,
    required this.entry,
    required this.widest,
    required this.lookUp,
    required this.onPick,
    this.onOpen,
  });
  final _Menu menu;
  final ConsoleChoiceKind kind;

  /// What the query asks for, or null for any.
  final String? value;
  final _Name shown;
  final bool folded;

  /// The height of a choice and of what the reader types into or presses.
  final double height, entry;

  /// The widest button, or null if it takes the full width.
  final double? widest;
  final IncidentNameLookup Function(ConsoleChoiceKind kind) lookUp;

  /// Applies another value, or null while the menu cannot open.
  final void Function(String? value, ConsoleNameChoice? name)? onPick;
  final VoidCallback? onOpen;

  @override
  State<_NameMenu> createState() => _NameMenuState();
}

final class _NameMenuState extends State<_NameMenu> {
  /// Whether the menu ends where the button ends, as the window ends there.
  var _atEnd = false;

  void _toggle() {
    final controller = widget.menu.controller;
    if (controller.isOpen) return controller.close();
    final place = widget.menu.trigger.rect;
    setState(
      () => _atEnd =
          !widget.folded &&
          place.left + _width(context) > MediaQuery.sizeOf(context).width - 7,
    );
    controller.open();
  }

  /// The outline lies around the drawn size.
  double _width(BuildContext context) =>
      math.min(
        320 * MediaQuery.textScalerOf(context).scale(15) / 15,
        MediaQuery.sizeOf(context).width - 32,
      ) +
      2;

  @override
  Widget build(BuildContext context) {
    if (!widget.folded) return _anchor(_width(context), atEnd: _atEnd);
    final least = _tight(context)
        ? 0.0
        : 248 * MediaQuery.textScalerOf(context).scale(15) / 15;
    return LayoutBuilder(
      builder: (context, line) => _anchor(
        math.max(least, line.maxWidth) + 2,
        atEnd: line.maxWidth < least,
      ),
    );
  }

  Widget _anchor(double width, {required bool atEnd}) {
    final words = AppLocalizations.of(context);
    final name = words.nameChoice(widget.kind.name);
    final spoken = _spoken(words, widget.shown);
    return MenuAnchor(
      controller: widget.menu.controller,
      onOpen: widget.onOpen,
      childFocusNode: widget.menu.trigger,
      crossAxisUnconstrained: false,
      clipBehavior: Clip.none,
      alignmentOffset: Offset(atEnd ? 1 - width : -1, 3),
      style: _menuStyle(
        ConsoleColors.of(context),
        atEnd: atEnd,
        least: width,
        most: width,
      ),
      menuChildren: [_NamePicker(widget, width: width - 10)],
      builder: (context, controller, _) => _Keys(
        onKey: (_, event) => _triggerKey(event, _toggle),
        child: Tooltip(
          message: widget.value == null ? '' : words.choice(name, spoken),
          excludeFromSemantics: true,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: widget.widest ?? double.infinity,
            ),
            child: _ChoiceButton(
              focus: widget.menu.trigger,
              folded: widget.folded,
              height: widget.height,
              name: name,
              shown: widget.shown.text,
              after: widget.shown.key,
              cuts: !widget.folded,
              spoken: spoken,
              active: widget.value != null,
              open: controller.isOpen,
              onPressed: widget.onPick == null ? null : _toggle,
            ),
          ),
        ),
      ),
    );
  }
}

/// What the open menu of [menu] holds: a field, fixed choices and names.
final class _NamePicker extends StatefulWidget {
  const _NamePicker(this.menu, {required this.width});
  final _NameMenu menu;
  final double width;

  @override
  State<_NamePicker> createState() => _NamePickerState();
}

final class _NamePickerState extends State<_NamePicker> {
  late final IncidentNameLookup _lookup;
  final _text = TextEditingController();
  final _field = FocusNode();
  final _again = FocusNode();

  /// The focus of each choice by its value.
  final _options = <String?, FocusNode>{};

  /// The focus of the choices in the order they stand in.
  final _order = <FocusNode>[];

  /// The focus of the first name that matches.
  FocusNode? _match;

  final _head = GlobalKey();
  final _below = GlobalKey();
  final _view = GlobalKey();
  final _list = GlobalKey();

  /// The height below the field, the part of it where only names scroll, and
  /// the least height that keeps a menu above its button there.
  ({double room, double names, double? above}) _size = (
    room: 0,
    names: double.infinity,
    above: null,
  );

  /// Whether the focus is set. A browser would otherwise focus the field of a
  /// dialog that appears, and a phone would show its keyboard over the names.
  var _opened = false;

  /// Whether the menu stays above its button while names come and go.
  var _above = false;

  /// Whether the chosen name has to come into view among new names.
  var _arrived = false;

  _NameMenu get _menu => widget.menu;
  Iterable<FocusNode> get _stops => [
    _field,
    _again,
    ..._order,
  ];

  @override
  void initState() {
    super.initState();
    _lookup = _menu.lookUp(_menu.kind)..addListener(_changed);
  }

  @override
  void dispose() {
    _lookup
      ..removeListener(_changed)
      ..dispose();
    _text.dispose();
    for (final node in [_field, _again, ..._options.values]) {
      node.dispose();
    }
    super.dispose();
  }

  void _changed() {
    final held = _stops.any((node) => node.hasFocus);
    setState(() => _arrived = true);
    if (!held) return;
    // An answer can take away what had the focus.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_stops.any((node) => node.hasFocus)) _start();
    });
  }

  FocusNode get _choice => _options[_menu.value]!;

  /// On a phone the keyboard would cover the names, so the choice has focus.
  void _start() =>
      (_menu.folded || _lookup.status == .offline ? _choice : _field)
          .requestFocus();

  void _retry() {
    _lookup.retry();
    _start();
  }

  /// Fits the menu to the window once its parts have a height.
  ///
  /// If fewer than two lines of names would show, all below the field scrolls.
  void _fit() {
    double tall(GlobalKey key) =>
        (key.currentContext?.findRenderObject() as RenderBox?)?.size.height ??
        0;
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final page =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    final button = _menu.menu.trigger.rect;
    final names = tall(_list);
    final rest = tall(_below) - tall(_view);
    final frame = tall(_head) + 8;
    final over = button.top - 12;
    final under = page - button.bottom - 12;
    final most = 440 * scale;
    final up =
        over > under &&
        (_above || math.min(frame + rest + names, most) > under);
    _above = up && _lookup.status != .loading;
    final room = (up ? over : under).clamp(math.min(120.0, most), most) - frame;
    final list = room - rest;
    final fits = rest + names <= room;
    final low = !fits && list < 76 * scale;
    final size = (
      room: room,
      names: fits || low ? double.infinity : list,
      above: up ? math.min(room, math.max(0.0, under + 8 - frame)) : null,
    );
    if (!_opened) {
      setState(() => _opened = true);
      _start();
    }
    if (size != _size) return setState(() => _size = size);
    if (!_arrived) return;
    _arrived = false;
    final node = _order.firstWhere(
      (node) => node.hasFocus,
      orElse: () => _choice,
    );
    if (_text.text.isEmpty && (node.hasFocus || size.names.isFinite)) {
      _reveal(node.context!, 40 * scale);
    }
  }

  /// Scrolls until what [context] builds is [below] the top of the names, or
  /// closer to it if the menu is too low.
  void _reveal(BuildContext context, double below) {
    final shown = context.findRenderObject()!;
    final names = Scrollable.of(context);
    final inner = RenderAbstractViewport.of(shown);
    // In a low menu all below the field scrolls, not the names by themselves.
    final all = _size.names.isInfinite
        ? Scrollable.maybeOf(names.context)
        : null;
    final position = (all ?? names).position;
    final top = (all == null ? inner : RenderAbstractViewport.of(inner.parent))
        .getOffsetToReveal(shown, 0);
    // At least a row of it shows. A long name can go on below the edge.
    final row = math.min(shown.paintBounds.height, 1.1 * below);
    final spare = math.max(0.0, position.viewportDimension - row);
    final above = math.min(below, spare);
    position.jumpTo(
      (top.offset - above).clamp(0.0, position.maxScrollExtent).toDouble(),
    );
  }

  /// Moves between the field, Try again and the choices. The menu itself
  /// closes on Escape.
  KeyEventResult _key(FocusNode _, KeyEvent event) {
    final inField = _field.hasFocus;
    final key = event.logicalKey;
    if (inField
        ? event is KeyRepeatEvent && key == LogicalKeyboardKey.enter
        : _repeats(event)) {
      return KeyEventResult.handled;
    }
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final first = _lookup.status == .offline ? null : _field;
    final again = switch (_lookup.status) {
      .busy || .failed => _again,
      _ => null,
    };
    final at = _order.indexWhere((node) => node.hasFocus);
    if (key == LogicalKeyboardKey.tab) {
      final back = HardwareKeyboard.instance.isShiftPressed;
      final next = switch ((back, inField, at < 0)) {
        (true, true, _) => null,
        (true, _, true) => first,
        (true, _, _) => again ?? first,
        (false, true, _) => again ?? _choice,
        (false, _, true) => _choice,
        (false, _, _) => null,
      };
      if (next != null) {
        _goTo(next);
      } else {
        _menu.menu.controller.close();
        _menu.menu.trigger.requestFocus();
        if (!back) _menu.menu.trigger.nextFocus();
      }
      return KeyEventResult.handled;
    }
    if (inField) {
      if (key != LogicalKeyboardKey.arrowDown) return KeyEventResult.ignored;
      _goTo(_match ?? _order.first);
      return KeyEventResult.handled;
    }
    final last = _order.length - 1;
    final to = switch (key) {
      LogicalKeyboardKey.arrowDown => math.min(at + 1, last),
      LogicalKeyboardKey.arrowUp => at - 1,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => last,
      _ => null,
    };
    if (to == null) return KeyEventResult.ignored;
    final next = to < 0 ? first : _order[to];
    if (next != null) _goTo(next);
    return KeyEventResult.handled;
  }

  void _submitted() {
    final first = _text.text.isEmpty ? _order.first : _match;
    first == null ? _field.requestFocus() : _goTo(first);
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fit();
    });
    final words = AppLocalizations.of(context);
    final colors = ConsoleColors.of(context);
    final small = Theme.of(context).textTheme.bodySmall!;
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final tight = _tight(context);
    final _NameMenu(:kind, :value, :folded, :entry) = _menu;
    final status = _lookup.status;
    final names = _lookup.names;
    final typed = _text.text;
    final wrong = status != .invalid
        ? null
        : searchFault(typed, max: IncidentNameLookup.maxLength) == .long
        ? words.nameLong(typed.runes.length)
        : words.searchControl;
    final says = switch (status) {
      .loading => words.namesLoading,
      .narrowing => words.namesSearching,
      .busy => words.namesBusy,
      .failed => words.namesFailed,
      .offline => words.namesOffline,
      .ready when names.isEmpty =>
        typed.isEmpty
            ? words.namesNone(kind.name)
            : words.namesUnmatched(_clip(typed)),
      .ready when _lookup.more => words.namesMore(kind.name),
      .ready || .invalid => null,
    };
    final fixed = _fixedNames(words, kind);
    _order.clear();
    Widget option(String? value, _Name name, [ConsoleNameChoice? choice]) {
      final focus = _options.putIfAbsent(value, FocusNode.new);
      _order.add(focus);
      return _Option(
        // A choice that moves among the names gets a new element there. Firefox
        // and WebKit would drop the focus of a moved one without a word.
        key: ValueKey(value),
        named: true,
        focus: focus,
        selected: value == _menu.value,
        height: entry,
        text: Text.rich(
          TextSpan(
            text: name.text,
            children: [
              if (name.key case final key?)
                TextSpan(
                  text: '$_gap$key',
                  style: TextStyle(color: colors.muted),
                ),
            ],
          ),
          semanticsLabel: name.fixed && name.key != null
              ? '${name.text}, ${name.key}'
              : _spoken(words, name),
        ),
        onPressed: () {
          _menu.menu.trigger.requestFocus();
          if (value != _menu.value) _menu.onPick!(value, choice);
        },
      );
    }

    final choices = [
      for (final (value, name) in fixed) option(value, name),
      if (!fixed.any((choice) => choice.$1 == value) &&
          !names.any((name) => nameValue(kind, name.id) == value))
        option(value, _menu.shown),
    ];
    final line = BoxDecoration(
      border: Border(top: BorderSide(color: colors.line)),
    );
    final side = tight ? 4.0 : 10.0;
    final inset = EdgeInsets.fromLTRB(side, 8, side, 6) * scale;
    final dialog = Semantics(
      role: SemanticsRole.dialog,
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: words.nameChoice(kind.name),
      child: SizedBox(
        width: widget.width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              key: _head,
              children: [
                // Speaks at once, also while the text is out of view.
                if (wrong ?? says case final says?)
                  Positioned.fill(
                    child: Semantics(
                      container: true,
                      liveRegion: true,
                      label: says,
                    ),
                  ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 6),
                      child: DefaultTextEditingShortcuts(
                        child: _Keys(
                          onKey: _key,
                          child: Stack(
                            alignment: Alignment.centerLeft,
                            children: [
                              ConsoleInput(
                                controller: _text,
                                focusNode: _field,
                                name: words.nameFind(kind.name),
                                help: [
                                  ?wrong,
                                  words.nameNote(kind.name),
                                ].join(' '),
                                height: entry,
                                padding: EdgeInsets.only(
                                  left: tight
                                      ? 6 * scale
                                      : scale > 1
                                      ? 26 * scale
                                      : 34,
                                  right: 11,
                                ),
                                placeholder: words.nameHint(kind.name),
                                enabled: status != .offline,
                                invalid: wrong != null,
                                onChanged: () => _lookup.type(_text.text),
                                onSubmitted: _submitted,
                              ),
                              if (!tight)
                                Positioned(
                                  left: scale > 1 ? 6 * scale : 10,
                                  child: IgnorePointer(
                                    child: ConsoleGlyph(
                                      ConsoleSymbol.search,
                                      color: colors.muted,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: _size.above ?? 0,
                maxHeight: _size.room,
              ),
              child: SingleChildScrollView(
                primary: false,
                child: Column(
                  key: _below,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (wrong != null)
                      Padding(
                        padding:
                            const EdgeInsets.fromLTRB(10, 0, 10, 6) * scale,
                        child: ExcludeSemantics(
                          child: Text(
                            wrong,
                            style: small.copyWith(
                              color: colors.severity('critical'),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    _Keys(
                      onKey: _key,
                      child: Semantics(
                        role: SemanticsRole.menu,
                        container: true,
                        explicitChildNodes: true,
                        label: words.nameChoice(kind.name),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ...choices,
                            if (names.isNotEmpty)
                              Container(
                                margin: EdgeInsets.only(top: 4 * scale),
                                decoration: line,
                                child: ConstrainedBox(
                                  key: _view,
                                  constraints: BoxConstraints(
                                    maxHeight: _size.names,
                                  ),
                                  child: SingleChildScrollView(
                                    primary: false,
                                    child: Padding(
                                      key: _list,
                                      padding: EdgeInsets.only(top: 4 * scale),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          for (final name in names)
                                            option(
                                              nameValue(kind, name.id),
                                              _named(words, name),
                                              name,
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (status == .loading)
                      Container(
                        margin: EdgeInsets.only(top: 4 * scale),
                        padding: EdgeInsets.only(top: 4 * scale),
                        decoration: line,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // The places of the first names.
                            for (final share in const [.45, .62, .38])
                              Container(
                                width: widget.width * share,
                                height: 10 * scale,
                                margin:
                                    const EdgeInsets.fromLTRB(34, 11, 10, 11) *
                                    scale,
                                decoration: BoxDecoration(
                                  color: colors.line,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                          ],
                        ),
                      ),
                    if (says != null)
                      Container(
                        margin: EdgeInsets.only(
                          top: names.isEmpty ? 4 * scale : 0,
                        ),
                        padding: inset,
                        decoration: line,
                        child: Wrap(
                          spacing: 8 * scale,
                          runSpacing: 8 * scale,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ExcludeSemantics(
                              child: Text(
                                says,
                                style: small.copyWith(color: colors.ink),
                              ),
                            ),
                            if (status == .busy || status == .failed)
                              _Keys(
                                onKey: _key,
                                child: _Submit(
                                  words.tryAgain,
                                  focus: _again,
                                  solid: false,
                                  height: entry,
                                  padding: 13 * scale,
                                  onPressed: _retry,
                                ),
                              ),
                          ],
                        ),
                      ),
                    Container(
                      margin: EdgeInsets.only(top: 4 * scale),
                      padding: inset,
                      decoration: line,
                      child: ExcludeSemantics(
                        child: Text(words.nameNote(kind.name), style: small),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    _match = typed.isEmpty || names.isEmpty
        ? null
        : _options[nameValue(kind, names.first.id)];
    return ExcludeSemantics(excluding: !_opened, child: dialog);
  }
}

/// Moves the focus to [node] and scrolls as little as shows all of it.
void _goTo(FocusNode node) {
  node.requestFocus();
  for (final policy in [
    ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    ScrollPositionAlignmentPolicy.keepVisibleAtStart,
  ]) {
    unawaited(
      Scrollable.ensureVisible(node.context!, alignmentPolicy: policy),
    );
  }
}

/// Handles keys for [child] without a place of its own in the focus order.
final class _Keys extends StatelessWidget {
  const _Keys({required this.onKey, required this.child});
  final FocusOnKeyEventCallback onKey;
  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    includeSemantics: false,
    onKeyEvent: onKey,
    child: child,
  );
}

/// A button that shows a choice and opens what changes it.
final class _ChoiceButton extends StatelessWidget {
  const _ChoiceButton({
    required this.focus,
    required this.folded,
    required this.height,
    required this.name,
    required this.shown,
    this.spoken,
    this.after,
    this.cuts = false,
    this.small = false,
    this.quiet = false,
    required this.active,
    required this.open,
    required this.onPressed,
  });
  final FocusNode focus;
  final bool folded, active, open;
  final double height;
  final String name, shown;

  /// What speech says instead of [shown].
  final String? spoken;

  /// What stands in a quieter color behind [shown].
  final String? after;

  /// Whether a narrow button cuts [shown] and does not wrap it.
  final bool cuts;

  /// Whether the button gives up space at its sides for [shown].
  final bool small;

  /// Whether [shown] says that there is no choice, in the weight of a text.
  final bool quiet;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final tight = _tight(context);
    return _Spoken(
      open: open,
      label: AppLocalizations.of(context).choice(name, spoken ?? shown),
      child: OutlinedButton(
        focusNode: focus,
        onPressed: onPressed,
        style: _choiceStyle(
          ConsoleColors.of(context),
          active: active,
          open: open,
          height: height,
          padding:
              (small
                      ? const EdgeInsets.only(left: 7, right: 5)
                      : EdgeInsets.only(
                          left: tight ? 9 : 14,
                          right: tight ? 7 : 11,
                        )) *
                  scale +
              EdgeInsets.symmetric(vertical: folded ? 6 : 0),
        ),
        child: ExcludeSemantics(
          child: Row(
            mainAxisSize: folded ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            spacing: (small ? 3 : 8) * scale,
            children: [
              Flexible(
                child: Text.rich(
                  TextSpan(
                    text: shown,
                    children: [
                      if (after != null)
                        TextSpan(
                          text: '$_gap$after',
                          style: TextStyle(
                            fontWeight: FontWeight.w400,
                            color: ConsoleColors.of(context).muted,
                          ),
                        ),
                    ],
                  ),
                  style: quiet
                      ? _digits.copyWith(fontWeight: FontWeight.w400)
                      : _digits,
                  maxLines: cuts ? 1 : null,
                  overflow: cuts ? TextOverflow.ellipsis : null,
                ),
              ),
              const ConsoleGlyph(ConsoleSymbol.expand),
            ],
          ),
        ),
      ),
    );
  }
}

/// The search field with its button.
final class _SearchLine extends StatelessWidget {
  const _SearchLine({
    required super.key,
    required this.text,
    required this.focus,
    required this.submit,
    required this.height,
    required this.padding,
    required this.stacked,
    required this.enabled,
    required this.solid,
    required this.error,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
  });
  final TextEditingController text;
  final FocusNode focus, submit;
  final double height;

  /// The space at both sides of the word on the button.
  final double padding;
  final bool stacked, enabled, solid;
  final String? error;
  final VoidCallback onChanged, onSubmitted, onClear;

  @override
  Widget build(BuildContext context) {
    final words = AppLocalizations.of(context);
    final colors = ConsoleColors.of(context);
    final theme = Theme.of(context).textTheme;
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final inset = scale > 1 ? 26 * scale : 34.0;
    final left = stacked ? 7 * scale : inset;
    final cross = math.max(22 * scale, height == 32 ? 32.0 : 44.0);
    final empty = text.text.isEmpty;
    final field = LayoutBuilder(
      builder: (context, room) => Stack(
        alignment: Alignment.centerLeft,
        children: [
          ConsoleInput(
            controller: text,
            focusNode: focus,
            name: words.searchName,
            help: [?error, words.searchPrivacy].join(' '),
            height: height,
            padding: EdgeInsets.only(left: left, right: empty ? 11 : cross),
            placeholder:
                consoleTextWidth(
                      context,
                      words.searchHint,
                      theme.bodyMedium!,
                    ) >
                    room.maxWidth - left - 11
                ? words.searchName
                : words.searchHint,
            action: TextInputAction.search,
            enabled: enabled,
            invalid: error != null,
            onChanged: onChanged,
            onSubmitted: onSubmitted,
          ),
          if (!stacked)
            Positioned(
              left: scale > 1 ? 6 * scale : 10,
              child: IgnorePointer(
                child: ConsoleGlyph(ConsoleSymbol.search, color: colors.muted),
              ),
            ),
          if (!empty && enabled)
            Positioned(
              right: 0,
              child: IconButton(
                onPressed: onClear,
                style:
                    IconButton.styleFrom(
                      foregroundColor: colors.muted,
                      hoverColor: Colors.transparent,
                      minimumSize: Size(cross, height),
                      maximumSize: Size(cross, height),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.standard,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ).copyWith(
                      side: consoleFocusRing(colors.link),
                      foregroundColor: WidgetStateProperty.resolveWith(
                        (states) => states.contains(WidgetState.hovered)
                            ? colors.ink
                            : colors.muted,
                      ),
                    ),
                icon: Semantics(
                  label: words.clearSearch,
                  child: const ConsoleGlyph(ConsoleSymbol.remove),
                ),
              ),
            ),
        ],
      ),
    );
    return Flex(
      direction: stacked ? Axis.vertical : Axis.horizontal,
      crossAxisAlignment: stacked
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.center,
      spacing: 8,
      children: [
        Flexible(
          flex: stacked ? 0 : 1,
          child: ListenableBuilder(
            listenable: focus,
            // The note covers the page only while it matters, so that nothing
            // below moves. Speech gets it from the field.
            builder: (context, field) => _Below(
              width: error != null || focus.hasFocus ? 330 * scale : null,
              shrinks: true,
              box: ExcludeSemantics(
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8) *
                      scale,
                  child: Text(
                    error ?? words.searchPrivacy,
                    style: theme.bodySmall!.copyWith(
                      color: error == null
                          ? colors.ink
                          : colors.severity('critical'),
                      fontWeight: error == null ? null : FontWeight.w600,
                    ),
                  ),
                ),
              ),
              child: field!,
            ),
            child: field,
          ),
        ),
        _Submit(
          words.search,
          focus: submit,
          solid: solid,
          height: height,
          padding: padding,
          onPressed: enabled ? onSubmitted : null,
        ),
      ],
    );
  }
}

/// The button that applies something typed, [solid] while that would matter.
final class _Submit extends StatelessWidget {
  const _Submit(
    this.label, {
    this.focus,
    required this.solid,
    this.danger = false,
    this.held = false,
    required this.height,
    required this.padding,
    required this.onPressed,
  });
  final String label;
  final FocusNode? focus;

  /// Whether the button stands out, and whether it does so as a warning.
  final bool solid, danger;

  /// Whether a press does nothing for now. The button keeps its focus.
  final bool held;
  final double height, padding;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    final ring = consoleFocusRing(colors.link);
    final style =
        _choiceStyle(
          colors,
          active: false,
          height: height,
          padding: EdgeInsets.symmetric(horizontal: padding),
        ).copyWith(
          side: WidgetStateProperty.resolveWith(
            (states) => BorderSide(
              color: solid && !held
                  ? danger
                        ? colors.severity('critical')
                        : colors.action
                  : states.contains(WidgetState.disabled)
                  ? colors.line
                  : colors.lineStrong,
            ),
          ),
          // The ring lies outside, with a gap.
          backgroundBuilder: (context, states, child) => DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              border: switch (ring.resolve(states)) {
                final side? => Border.fromBorderSide(
                  side.copyWith(strokeAlign: 3),
                ),
                null => null,
              },
            ),
            child: child,
          ),
        );
    final (fill, over, ink) = held
        ? (colors.held, colors.held, colors.ink)
        : danger
        ? (
            colors.criticalFill,
            Color.lerp(colors.criticalFill, Colors.black, .1)!,
            Colors.white,
          )
        : (colors.action, colors.actionHover, colors.actionInk);
    return _Held(
      focus: focus,
      label: held ? label : null,
      button: true,
      child: OutlinedButton(
        focusNode: focus,
        // A background builder would otherwise cut the ring off.
        clipBehavior: Clip.none,
        onPressed: held ? () {} : onPressed,
        style: solid
            ? style.copyWith(
                foregroundColor: WidgetStatePropertyAll(ink),
                backgroundColor: WidgetStateProperty.resolveWith(
                  (states) =>
                      states.contains(WidgetState.hovered) ? over : fill,
                ),
              )
            : style,
        child: Text(label),
      ),
    );
  }
}

/// Speaks [child] as the disabled [label], if there is one, and lets it keep the
/// focus.
final class _Held extends StatefulWidget {
  const _Held({
    required this.focus,
    required this.label,
    required this.child,
    this.button = false,
  });
  final FocusNode? focus;
  final String? label;
  final bool button;
  final Widget child;

  @override
  State<_Held> createState() => _HeldState();
}

final class _HeldState extends State<_Held> {
  // Flutter never gives the focus of the browser to something disabled. So the
  // focus arrives first, and the next frame says that it is disabled.
  var _arrived = false;

  @override
  void initState() {
    super.initState();
    widget.focus?.addListener(_follow);
  }

  @override
  void dispose() {
    widget.focus?.removeListener(_follow);
    super.dispose();
  }

  void _follow() {
    setState(() => _arrived = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _arrived = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final held = widget.label != null;
    final focused = widget.focus?.hasFocus ?? false;
    return Semantics(
      label: widget.label,
      button: held && widget.button ? true : null,
      enabled: held ? focused && !_arrived : null,
      focusable: held ? true : null,
      focused: held ? focused : null,
      excludeSemantics: held,
      child: widget.child,
    );
  }
}

/// A button that reads like a link and stands beside a stronger one.
final class _Quiet extends StatelessWidget {
  const _Quiet(
    this.label, {
    required this.focus,
    required this.height,
    required this.padding,
    required this.onPressed,
  });
  final String label;
  final FocusNode? focus;
  final double height, padding;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    return TextButton(
      focusNode: focus,
      onPressed: onPressed,
      style:
          TextButton.styleFrom(
            minimumSize: Size(0, height),
            padding: EdgeInsets.symmetric(horizontal: padding),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.standard,
            overlayColor: Colors.transparent,
            disabledForegroundColor: colors.muted,
            textStyle: consoleActionText(
              Theme.of(context).textTheme.bodyMedium!,
            ),
          ).copyWith(
            side: consoleFocusRing(colors.link),
            backgroundColor: WidgetStateProperty.resolveWith(
              (states) =>
                  states.contains(WidgetState.hovered) ? colors.hover : null,
            ),
          ),
      child: Text(label),
    );
  }
}

/// Puts a box over the page, right below [child].
final class _Below extends StatefulWidget {
  const _Below({
    required this.width,
    required this.box,
    required this.child,
    this.shrinks = false,
    this.gap = 4,
    this.keyboard = 0,
    this.onOutside,
  });

  /// The space above [box], and the height that it leaves free at the bottom.
  final double gap, keyboard;

  /// The width of [box], or null while it is closed.
  final double? width;
  final Widget box, child;

  /// Called on a press outside an open [box] and [child].
  final VoidCallback? onOutside;

  /// Whether [box] may be narrower than [width].
  final bool shrinks;

  @override
  State<_Below> createState() => _BelowState();
}

final class _BelowState extends State<_Below> {
  // Always shown, because a controller cannot change while the page builds.
  final _portal = OverlayPortalController()..show();

  @override
  Widget build(BuildContext context) => OverlayPortal.overlayChildLayoutBuilder(
    controller: _portal,
    overlayChildBuilder: (context, layout) {
      final wanted = widget.width;
      // The overlay has a speech node as large as the page. A browser would send
      // a click to it instead of the field below, which then loses the keyboard.
      Widget clear(Widget box) => Semantics(
        hitTestBehavior: SemanticsHitTestBehavior.transparent,
        child: box,
      );
      if (wanted == null) return clear(const SizedBox.shrink());
      final colors = ConsoleColors.of(context);
      final place = MatrixUtils.transformRect(
        layout.childPaintTransform,
        Offset.zero & layout.childSize,
      );
      final page = layout.overlaySize;
      // The outline lies around the drawn size.
      final width = math.min(wanted, page.width - 32) + 2;
      final left = place.left + width > page.width - 7
          ? math.max(15.0, place.right + 1 - width)
          : place.left - 1;
      final top = place.bottom + widget.gap - 1;
      return clear(
        Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              child: TapRegion(
                groupId: this,
                onTapOutside: (_) => widget.onOutside?.call(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: widget.shrinks ? 0 : width,
                    maxWidth: width,
                    maxHeight: math.max(
                      120,
                      page.height - widget.keyboard - top - 8,
                    ),
                  ),
                  child: Material(
                    color: colors.surface,
                    shape: _MenuShape(
                      _shadow(colors),
                      side: BorderSide(color: colors.line),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(1),
                      child: widget.box,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
    child: TapRegion(groupId: this, child: widget.child),
  );
}

/// Gives the digits on a button one width, as in the rest of the page.
const _digits = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

/// The colors of a choice. Only one that is not the default has a fill.
ButtonStyle _choiceStyle(
  ConsoleColors colors, {
  required bool active,
  required double height,
  required EdgeInsets padding,
  bool open = false,
}) =>
    OutlinedButton.styleFrom(
      minimumSize: Size(0, height),
      padding: padding,
      overlayColor: Colors.transparent,
      disabledForegroundColor: colors.muted,
    ).copyWith(
      side: WidgetStateProperty.resolveWith(
        (states) =>
            consoleFocusRing(colors.link).resolve(states) ??
            (states.contains(WidgetState.disabled)
                ? BorderSide(color: colors.line)
                : null) ??
            BorderSide(color: active || open ? colors.link : colors.lineStrong),
      ),
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => active
            ? colors.held
            : states.contains(WidgetState.hovered) && !open
            ? colors.hover
            : colors.surface,
      ),
    );

/// The button that opens and closes the choices of a narrow list.
final class _Disclosure extends StatelessWidget {
  const _Disclosure({
    required this.focus,
    required this.width,
    required this.height,
    required this.open,
    required this.active,
    required this.named,
    required this.title,
    required this.summary,
    required this.spoken,
    required this.onPressed,
  });
  final FocusNode focus;
  final double width, height;
  final bool open, active;

  /// Whether [summary] holds names, which go below the title if need be.
  final bool named;
  final String title, summary;

  /// [summary] with every name in full.
  final String spoken;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final body = Theme.of(context).textTheme.bodyMedium!;
    final stacked = width <= _stackedWidth;
    final below =
        stacked ||
        named &&
            consoleTextWidth(context, summary, body) +
                    consoleTextWidth(context, title, consoleActionText(body)) +
                    62 * scale >
                width - 2 * consoleMargin(width);
    final heading = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 6 * scale,
      children: [
        RotatedBox(
          quarterTurns: open ? 2 : 0,
          child: const ConsoleGlyph(ConsoleSymbol.expand),
        ),
        Text(title, style: _digits),
      ],
    );
    final values = Text(
      summary,
      textAlign: below ? TextAlign.left : TextAlign.right,
      style: _digits.copyWith(
        fontWeight: FontWeight.w400,
        color: active ? null : colors.muted,
      ),
    );
    return _Spoken(
      open: open,
      label: spoken.isEmpty ? title : '$title, $spoken',
      child: OutlinedButton(
        focusNode: focus,
        onPressed: onPressed,
        style: _choiceStyle(
          colors,
          active: active,
          open: open,
          height: height,
          padding:
              (stacked
                  ? const EdgeInsets.symmetric(horizontal: 9, vertical: 6)
                  : const EdgeInsets.fromLTRB(12, 6, 14, 6)) *
              scale,
        ),
        child: ExcludeSemantics(
          child: below
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 4 * scale,
                  children: [heading, values],
                )
              : Row(
                  spacing: 12 * scale,
                  children: [
                    heading,
                    Expanded(child: values),
                  ],
                ),
        ),
      ),
    );
  }
}

/// Speaks a button that opens something as one control called [label].
final class _Spoken extends StatelessWidget {
  const _Spoken({required this.open, required this.label, required this.child});
  final bool open;
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(expanded: open, label: label, child: child),
  );
}

Color _shadow(ConsoleColors colors) =>
    colors.dark ? const Color(0x8c000000) : const Color(0x33082228);

/// The outline of an open menu with the drawn shadow over it, which is darker
/// than an elevation can be.
class _MenuShape extends RoundedRectangleBorder {
  const _MenuShape(this.shadow, {super.side})
    : super(borderRadius: const BorderRadius.all(Radius.circular(9)));

  final Color shadow;

  @override
  _MenuShape copyWith({BorderSide? side, BorderRadiusGeometry? borderRadius}) =>
      _MenuShape(shadow, side: side ?? this.side);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    super.paint(canvas, rect, textDirection: textDirection);
    final menu = getInnerPath(rect, textDirection: textDirection);
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(rect.inflate(60))
          ..addPath(menu, Offset.zero),
      )
      ..drawPath(
        menu.shift(const Offset(0, 10)),
        BoxShadow(color: shadow, blurRadius: 30).toPaint(),
      )
      ..restore();
  }
}
