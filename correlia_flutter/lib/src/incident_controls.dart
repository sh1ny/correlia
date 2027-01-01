import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show SemanticsHitTestBehavior, SemanticsRole;

import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import 'console_foundation.dart';
import 'console_glyph.dart';
import 'incident_fields.dart';
import 'incident_query.dart';
import 'incident_time.dart';

/// The narrowest list, at normal text size, with every choice on one line.
const _directWidth = 680.0;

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
  var _open = false;
  var _timesOpen = false;

  bool get _folded => widget.width < _directWidth;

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
  }

  @override
  void didUpdateWidget(IncidentControls oldWidget) {
    super.didUpdateWidget(oldWidget);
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
      for (final menu in [_status, _severity, _order, _group])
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
      _status.trigger,
      _severity.trigger,
      _order.trigger,
      _group.trigger,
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
    for (final menu in [_status, _severity, _order, _group]) {
      menu.controller.close();
    }
  }

  /// Moves focus to the first choice, or to Filters while it is closed.
  void focus() =>
      (_folded && !_open ? _filters : _status.trigger).requestFocus();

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
    final ordered = !ended && sort != .severity;
    final grouped = !ended && group != null;
    Widget quiet(String label, FocusNode? node, VoidCallback onPressed) =>
        TextButton(
          focusNode: node,
          onPressed: onPressed,
          style:
              TextButton.styleFrom(
                minimumSize: Size(0, node == null ? entry : height),
                padding: EdgeInsets.symmetric(horizontal: 9 * scale),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.standard,
                overlayColor: Colors.transparent,
                textStyle: consoleActionText(
                  Theme.of(context).textTheme.bodyMedium!,
                ),
              ).copyWith(
                side: consoleFocusRing(colors.link),
                backgroundColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.hovered)
                      ? colors.hover
                      : null,
                ),
              ),
          child: Text(label),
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
      if (status != .all) statusMenu.shown,
      if (severity != .any) severityMenu.shown,
      if (range != null) words.openedRange(range),
      if (grouped) groupMenu.shown.replaceAll(' ', '\u00a0'),
      if (ordered || !ended && !grouped && filters.isEmpty) orderMenu.shown,
    ];
    final summary = [
      for (final (index, text) in chosen.indexed)
        index == 0 ? text : '${text[0].toLowerCase()}${text.substring(1)}',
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
                      title: words.filters(filters.length),
                      summary: valid ? summary : words.correctTime,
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
                      child: Row(
                        spacing: 8 * scale,
                        children: [
                          statusMenu,
                          severityMenu,
                          if (clears) clearButton,
                          const Spacer(),
                          ended
                              ? Text(words.orderOfEnded, style: muted)
                              : orderMenu,
                        ],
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
      consoleTextWidth(context, text, style) + 49 * scale;
  final beside =
      8 * scale +
      button(shown) +
      (group == null ? 0 : 8 * scale + button(group));
  final submit =
      consoleTextWidth(context, AppLocalizations.of(context).search, style) +
      26 * scale;
  return math.min(424 * scale, line.maxWidth - beside) - 8 - submit;
}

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
      style: MenuStyle(
        alignment: atEnd && !folded
            ? Alignment.bottomRight
            : Alignment.bottomLeft,
        minimumSize: WidgetStatePropertyAll(
          Size(folded || atEnd ? widest : 248 * scale + 2, 0),
        ),
        maximumSize: WidgetStatePropertyAll(Size(widest, double.infinity)),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(5)),
        backgroundColor: WidgetStatePropertyAll(colors.surface),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(0),
        side: WidgetStatePropertyAll(BorderSide(color: colors.line)),
        shape: WidgetStatePropertyAll(
          _MenuShape(_shadow(colors)),
        ),
        visualDensity: VisualDensity.standard,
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
        onKeyEvent: _triggerKey,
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
    final colors = ConsoleColors.of(context);
    final theme = Theme.of(context).textTheme;
    final selected = item == value;
    return MergeSemantics(
      child: Semantics(
        role: SemanticsRole.menuItemRadio,
        inMutuallyExclusiveGroup: true,
        checked: selected,
        child: MenuItemButton(
          autofocus: selected,
          requestFocusOnHover: false,
          onPressed: () {
            menu.trigger.requestFocus();
            if (!selected) onPick!(item);
          },
          style: ButtonStyle(
            minimumSize: WidgetStatePropertyAll(Size(0, height)),
            padding: WidgetStatePropertyAll(
              const EdgeInsets.symmetric(horizontal: 10, vertical: 6) * scale,
            ),
            shape: WidgetStatePropertyAll(
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
            ),
            visualDensity: VisualDensity.standard,
            foregroundColor: WidgetStatePropertyAll(colors.ink),
            textStyle: WidgetStatePropertyAll(theme.bodyMedium),
            overlayColor: const WidgetStatePropertyAll(Colors.transparent),
            backgroundColor: WidgetStateProperty.resolveWith(
              (states) =>
                  states.contains(WidgetState.focused) ||
                      states.contains(WidgetState.hovered)
                  ? colors.hover
                  : Colors.transparent,
            ),
            side: consoleFocusRing(colors.link),
          ),
          child: Row(
            children: [
              selected
                  ? ConsoleGlyph(ConsoleSymbol.cleared, color: colors.ink)
                  : SizedBox(width: 16 * scale),
              SizedBox(width: 8 * scale),
              Expanded(child: Text(text)),
              if (marksStandard && item == standard)
                Padding(
                  padding: EdgeInsets.only(left: 16 * scale),
                  child: Text(
                    AppLocalizations.of(context).orderDefault,
                    style: theme.bodySmall,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _toggle() =>
      menu.controller.isOpen ? menu.controller.close() : menu.controller.open();

  /// Whether a held key would choose again or open the menu again.
  static bool _repeats(KeyEvent event) =>
      event is KeyRepeatEvent &&
      (event.logicalKey == LogicalKeyboardKey.enter ||
          event.logicalKey == LogicalKeyboardKey.space);

  KeyEventResult _triggerKey(FocusNode _, KeyEvent event) {
    if (_repeats(event)) return KeyEventResult.handled;
    if (event is KeyUpEvent ||
        event.logicalKey != LogicalKeyboardKey.arrowDown) {
      return KeyEventResult.ignored;
    }
    menu.controller.open();
    return KeyEventResult.handled;
  }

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

/// A button that shows a choice and opens what changes it.
final class _ChoiceButton extends StatelessWidget {
  const _ChoiceButton({
    required this.focus,
    required this.folded,
    required this.height,
    required this.name,
    required this.shown,
    this.spoken,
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
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final tight = MediaQuery.sizeOf(context).width <= _stackedWidth * scale;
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
              EdgeInsets.only(left: tight ? 9 : 14, right: tight ? 7 : 11) *
              scale,
        ),
        child: ExcludeSemantics(
          child: Row(
            mainAxisSize: folded ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            spacing: 8 * scale,
            children: [
              Flexible(child: Text(shown, style: _digits)),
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
    required this.height,
    required this.padding,
    required this.onPressed,
  });
  final String label;
  final FocusNode? focus;
  final bool solid;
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
              color: solid
                  ? colors.action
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
    return OutlinedButton(
      focusNode: focus,
      // A background builder would otherwise cut the ring off.
      clipBehavior: Clip.none,
      onPressed: onPressed,
      style: solid
          ? style.copyWith(
              foregroundColor: WidgetStatePropertyAll(colors.actionInk),
              backgroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.hovered)
                    ? colors.actionHover
                    : colors.action,
              ),
            )
          : style,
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
    this.onOutside,
  });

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
      final top = place.bottom + 3;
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
                    maxHeight: math.max(120, page.height - top - 8),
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
    required this.title,
    required this.summary,
    required this.onPressed,
  });
  final FocusNode focus;
  final double width, height;
  final bool open, active;
  final String title, summary;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final stacked = width <= _stackedWidth;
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
      textAlign: stacked ? TextAlign.left : TextAlign.right,
      style: _digits.copyWith(
        fontWeight: FontWeight.w400,
        color: active ? null : colors.muted,
      ),
    );
    return _Spoken(
      open: open,
      label: summary.isEmpty ? title : '$title, $summary',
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
          child: stacked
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
