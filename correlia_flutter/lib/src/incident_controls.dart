import 'dart:ui' show SemanticsRole;

import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/app_localizations.dart';
import 'console_foundation.dart';
import 'console_glyph.dart';

/// The narrowest list, at normal text size, with every choice on one line.
const _directWidth = 680.0;

/// The widest list, at normal text size, with each name above its choice.
const _stackedWidth = 300.0;

/// Chooses which incidents the list shows and in which order.
///
/// Every choice applies at once. A narrow list keeps them behind Filters.
final class IncidentControls extends StatefulWidget {
  /// Shows [query] in a list of [width] and reports each other choice.
  const IncidentControls({
    super.key,
    required this.width,
    required this.query,
    required this.onChoose,
  });
  final double width;
  final ConsoleIncidentQuery query;
  final ValueChanged<ConsoleIncidentQuery> onChoose;

  @override
  State<IncidentControls> createState() => IncidentControlsState();
}

/// Lets the list below clear the filters and hand over its focus.
final class IncidentControlsState extends State<IncidentControls> {
  final _filters = FocusNode();
  final _status = _Menu();
  final _severity = _Menu();
  final _order = _Menu();
  final _clear = FocusNode();
  var _open = false;

  bool get _folded => widget.width < _directWidth;

  @override
  void didUpdateWidget(IncidentControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.width < _directWidth == _folded) return;
    _open = false;
    final used = [
      for (final menu in [_status, _severity, _order])
        if (menu.controller.isOpen || menu.trigger.hasFocus) menu.trigger,
      for (final node in [_filters, _clear])
        if (node.hasFocus) node,
    ].firstOrNull;
    if (used == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      used.context?.mounted ?? false ? used.requestFocus() : focus();
    });
  }

  @override
  void dispose() {
    for (final node in [
      _filters,
      _clear,
      _status.trigger,
      _severity.trigger,
      _order.trigger,
    ]) {
      node.dispose();
    }
    super.dispose();
  }

  /// Closes an open menu, as browser history changes the list below it.
  void closeMenus() {
    for (final menu in [_status, _severity, _order]) {
      menu.controller.close();
    }
  }

  /// Moves focus to the first choice, or to Filters while it is closed.
  void focus() =>
      (_folded && !_open ? _filters : _status.trigger).requestFocus();

  /// Shows every incident again, in the order that the reader picked.
  void clear() {
    focus();
    _choose(status: .all, severity: .any);
  }

  void _choose({
    ConsoleIncidentStatus? status,
    ConsoleIncidentSeverity? severity,
    ConsoleIncidentSort? sort,
  }) => widget.onChoose(
    widget.query.copyWith(status: status, severity: severity, sort: sort),
  );

  void _toggle() {
    setState(() => _open = !_open);
    _filters.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final words = AppLocalizations.of(context);
    final colors = ConsoleColors.of(context);
    final muted = TextStyle(color: colors.muted);
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final ConsoleIncidentQuery(:status, :severity, :sort) = widget.query;
    final filters = [status != .all, severity != .any].where((set) => set);
    final ended = status == .ended;
    final double height = _folded
        ? (26 * scale).clamp(44, double.infinity)
        : (widget.width < 700 ? 44 : 32) * scale;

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
      onPick: (status) => _choose(status: status),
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
      onPick: (severity) => _choose(severity: severity),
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
      onPick: (sort) => _choose(sort: sort),
    );
    final clearButton = TextButton(
      focusNode: _clear,
      onPressed: clear,
      style:
          TextButton.styleFrom(
            minimumSize: Size(0, height),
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
              (states) =>
                  states.contains(WidgetState.hovered) ? colors.hover : null,
            ),
          ),
      child: Text(words.clearFilters),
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
      if (!ended && (sort != .severity || filters.isEmpty)) orderMenu.shown,
    ];
    final summary = [
      for (final (index, text) in chosen.indexed)
        index == 0 ? text : '${text[0].toLowerCase()}${text.substring(1)}',
    ].join(', ');
    return CallbackShortcuts(
      bindings: {
        if (_open) const SingleActivator(LogicalKeyboardKey.escape): _toggle,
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
                    _Disclosure(
                      focus: _filters,
                      width: widget.width,
                      height: height,
                      open: _open,
                      active: filters.isNotEmpty || !ended && sort != .severity,
                      title: words.filters(filters.length),
                      summary: summary,
                      onPressed: _toggle,
                    ),
                    if (_open) ...[
                      line(words.statusChoice, statusMenu),
                      line(words.severityChoice, severityMenu),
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
                      if (filters.isNotEmpty)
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
                              if (!ended && sort != .severity)
                                Text(words.keepsOrder, style: muted),
                            ],
                          ),
                        ),
                    ],
                  ],
                )
              : SizedBox(
                  height: height,
                  child: Row(
                    spacing: 8 * scale,
                    children: [
                      statusMenu,
                      severityMenu,
                      if (filters.isNotEmpty) clearButton,
                      const Spacer(),
                      ended
                          ? Text(words.orderOfEnded, style: muted)
                          : orderMenu,
                    ],
                  ),
                ),
        ),
      ),
    );
  }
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
  final ValueChanged<T> onPick;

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
    final words = AppLocalizations.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    // The outline lies around the drawn size.
    final widest = (full ?? 300 * scale) + 2;
    final small = Theme.of(context).textTheme.bodySmall!;
    return MenuAnchor(
      controller: menu.controller,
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
          _MenuShape(
            colors.dark ? const Color(0x8c000000) : const Color(0x33082228),
          ),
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
        child: _Spoken(
          open: controller.isOpen,
          label: words.choice(name, shown),
          child: OutlinedButton(
            focusNode: menu.trigger,
            onPressed: _toggle,
            style: _choiceStyle(
              colors,
              active: value != standard,
              open: controller.isOpen,
              height: height,
              padding: EdgeInsets.only(left: 14 * scale, right: 11 * scale),
            ),
            child: ExcludeSemantics(
              child: Row(
                mainAxisSize: folded ? MainAxisSize.max : MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                spacing: 8 * scale,
                children: [
                  Flexible(child: Text(shown)),
                  const ConsoleGlyph(ConsoleSymbol.expand),
                ],
              ),
            ),
          ),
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
            if (!selected) onPick(item);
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
    ).copyWith(
      side: WidgetStateProperty.resolveWith(
        (states) =>
            consoleFocusRing(colors.link).resolve(states) ??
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
        Text(title),
      ],
    );
    final values = Text(
      summary,
      textAlign: stacked ? TextAlign.left : TextAlign.right,
      style: TextStyle(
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
