part of 'incident_controls.dart';

/// The most views that the server keeps for one person.
const _mostViews = 10;

/// What the box below the view button asks.
enum _Step { choose, save, drop, ask }

/// A line in the list of views. One that is not [saved] is always there.
typedef _View = ({
  Object id,
  String name,
  String? note,
  ConsoleIncidentQuery? query,
  ConsoleSavedView? saved,
});

/// Names the view in use and lets the person choose, save and remove views.
///
/// A view is only a name for choices. The list always follows its address, so
/// this widget compares the two and never remembers which view was chosen.
final class IncidentViews extends StatefulWidget {
  /// Compares the views of [controller] with [query] beside a page title.
  const IncidentViews({
    super.key,
    required this.width,
    required this.keyboard,
    required this.controller,
    required this.query,
    required this.visit,
    required this.pending,
    required this.onChoose,
  });
  final double width;

  /// The height that an on-screen keyboard takes from the page.
  final double keyboard;
  final IncidentFeedController controller;
  final ConsoleIncidentQuery query;

  /// Stands for the visit that [query] belongs to. Another one closes the box
  /// and drops what was typed in it.
  final Object visit;

  /// What is typed above the list but not applied, and so not saved.
  final ConsolePending? pending;
  final ValueChanged<ConsoleIncidentQuery> onChoose;

  @override
  State<IncidentViews> createState() => _IncidentViewsState();
}

final class _IncidentViewsState extends State<IncidentViews> {
  final _trigger = FocusNode();
  final _save = FocusNode();
  final _field = FocusNode();
  final _first = FocusNode();
  final _second = FocusNode();

  /// The focus of each view by its ID.
  final _options = <Object, FocusNode>{};

  /// The views in the order they stand in the open box.
  var _order = <Object>[];

  /// Where Tab stops in the open box.
  var _stops = <FocusNode>[];

  /// The view that Tab comes back to.
  Object? _cursor;

  final _text = TextEditingController();
  IncidentWords? _error;

  /// Why the last change did not happen, or [ViewAnswer.unknown].
  ViewAnswer? _refusal;
  ConsoleSavedView? _target;

  /// Whether Tab left the box while a change was waiting for its answer.
  var _left = false;

  /// Whether the form waits for a free place.
  var _resumes = false;
  _Step? _step;

  /// Whether the open box may take the focus. A browser would otherwise focus
  /// the first thing in a dialog that appears.
  var _ready = false;

  /// What speech says after a change, once.
  String? _told;

  final _all = GlobalKey();
  final _view = GlobalKey();
  final _list = GlobalKey();
  var _room = double.infinity;
  var _listRoom = double.infinity;

  IncidentFeedController get _feed => widget.controller;
  List<ConsoleSavedView> get _saved => _feed.savedViews ?? const [];
  bool get _waits => _feed.changingViews && _step != .choose && _step != .drop;
  FocusNode _option(Object id) => _options.putIfAbsent(id, FocusNode.new);

  @override
  void didUpdateWidget(IncidentViews oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.visit, widget.visit)) {
      _step = null;
      return _forget();
    }
    if (_feed.viewsKnown && _feed.savedViews == null) {
      // An older server answered, and no private text may stay.
      _told = null;
      _forget();
      if (_step != .choose && _step != null) {
        if (_stops.any((node) => node.hasFocus)) _trigger.requestFocus();
        _step = null;
      }
    }
    final lost = _order.indexWhere((id) => _options[id]!.hasFocus);
    if (_step == .drop && _saved.isEmpty) {
      _step = null;
      if (lost >= 0) _trigger.requestFocus();
    } else if (_step == .choose || _step == .drop) {
      final ids = [
        if (_step == .choose)
          for (final (index, _) in builtInQueries.indexed) index,
        for (final view in _saved) view.id,
      ];
      if (_cursor == null || ids.contains(_cursor)) return;
      final after = _order.skip(_order.indexOf(_cursor!) + 1);
      _cursor = after.where(ids.contains).firstOrNull ?? ids.first;
      if (lost >= 0) _afterFrame(() => _goTo(_option(_cursor!)));
    }
  }

  @override
  void dispose() {
    for (final node in [
      _trigger,
      _save,
      _field,
      _first,
      _second,
      ..._options.values,
    ]) {
      node.dispose();
    }
    _text.dispose();
    super.dispose();
  }

  void _afterFrame(VoidCallback action) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) action();
      });

  /// Drops the draft and everything said about it.
  void _forget() {
    _text.clear();
    _error = _refusal = null;
    _resumes = _left = false;
  }

  void _show(_Step step) {
    setState(() {
      _step = step;
      _ready = false;
      _told = _cursor = null;
    });
    _afterFrame(() {
      _fit();
      setState(() => _ready = true);
      _afterFrame(_start);
    });
  }

  /// Gives the open box its first focus. A low one starts at its top.
  void _start() {
    if (_left) {
      _left = false;
      return;
    }
    switch (_step) {
      case .choose || .drop:
        _goTo(_option(_cursor!));
      case .save:
        _text.selection = .collapsed(offset: _text.text.length);
        (_refusal == .full || _waits ? _first : _field).requestFocus();
      case .ask:
        (_waits ? _second : _first).requestFocus();
      case null:
    }
  }

  void _close({bool forget = false}) {
    if (!_left) _trigger.requestFocus();
    setState(() {
      _step = null;
      _left = false;
      if (forget) _forget();
    });
  }

  void _toggle() {
    if (_waits) return;
    _step == null || _step == .save ? _show(.choose) : _close();
  }

  /// Opens the form. It asks for a removal first, unless one was just [made].
  void _openForm({bool made = false}) {
    if (_waits) return;
    _error = null;
    _refusal = _saved.length >= _mostViews && !made ? .full : null;
    _show(.save);
  }

  void _openRemoval() {
    _resumes = _step == .save;
    _show(.drop);
  }

  void _back() => switch (_step) {
    .ask => _show(_saved.isEmpty ? .choose : .drop),
    .drop => _resumes ? _openForm() : _show(.choose),
    .save => _close(forget: true),
    _ => _close(),
  };

  void _pick(_View view) {
    final query = view.query;
    if (query == null) return;
    _close();
    if (query != widget.query) widget.onChoose(query);
  }

  void _ask(ConsoleSavedView view) {
    _target = view;
    _refusal = null;
    _show(.ask);
  }

  /// Says what is wrong with [typed], or null if the server should decide.
  IncidentWords? _fault(AppLocalizations words, String typed) {
    final name = typed.trim();
    final taken = [
      for (final view in _views(words))
        if (view.name.toLowerCase() == name.toLowerCase()) view.name,
    ].firstOrNull;
    return switch (searchFault(name, max: 64)) {
      // Trimming would hide a tab at either end.
      _ when searchFault(typed) == .control => (words) => words.viewControl,
      _ when name.isEmpty => (words) => words.viewNameless,
      .long => (words) => words.viewLong(name.runes.length),
      _ when taken != null => (words) => words.viewTaken(_short(taken)),
      _ => null,
    };
  }

  Future<void> _submit() async {
    if (_waits) return;
    final name = _text.text.trim();
    final error = _fault(AppLocalizations.of(context), _text.text);
    if (error != null) return _refuse(null, error);
    _first.requestFocus();
    final visit = widget.visit;
    final answer = await _feed.saveView(name);
    if (!mounted || !identical(visit, widget.visit) || _step != .save) return;
    switch (answer) {
      case .done:
        _close(forget: true);
        setState(() => _told = AppLocalizations.of(context).viewSaved(name));
      case .duplicate:
        _refuse(null, (words) => words.viewTaken(_short(name)));
      case .full:
        _refuse(.full);
      case .invalid || .unknown:
        _refuse(.unknown);
      case null:
        _refuse(null);
    }
  }

  /// Keeps the box open and says why, with the focus where the person goes on.
  void _refuse(ViewAnswer? refusal, [IncidentWords? error]) {
    setState(() {
      _refusal = refusal;
      _error = error;
    });
    _afterFrame(_start);
  }

  Future<void> _remove() async {
    if (_waits) return;
    _second.requestFocus();
    final ConsoleSavedView(:id, :name) = _target!;
    final visit = widget.visit;
    final answer = await _feed.removeView(id);
    if (!mounted || !identical(visit, widget.visit) || _step != .ask) return;
    if (answer != .done) return _refuse(answer == null ? null : .unknown);
    if (_resumes) {
      _resumes = false;
      _openForm(made: true);
    } else {
      _close();
    }
    setState(() => _told = AppLocalizations.of(context).viewRemoved(name));
  }

  /// Gives the list of views its own scrolling where at least four lines of it
  /// fit. Otherwise the whole box scrolls.
  void _fit() {
    double tall(GlobalKey key) =>
        (key.currentContext?.findRenderObject() as RenderBox?)?.size.height ??
        0;
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final list = tall(_list);
    final room = _room - (tall(_all) - tall(_view));
    final size = list <= room || room < 132 * scale ? double.infinity : room;
    if (size != _listRoom) setState(() => _listRoom = size);
  }

  /// Moves through the box. Tab at either end and Escape leave it.
  KeyEventResult _key(FocusNode _, KeyEvent event) {
    final key = event.logicalKey;
    if (_field.hasFocus
        ? event is KeyRepeatEvent && key == LogicalKeyboardKey.enter
        : _repeats(event)) {
      return KeyEventResult.handled;
    }
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.escape) {
      if (!_waits) _back();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.tab) {
      final back = HardwareKeyboard.instance.isShiftPressed;
      final to = _stops.indexWhere((node) => node.hasFocus) + (back ? -1 : 1);
      if (to >= 0 && to < _stops.length) {
        final node = _stops[to];
        _goTo(node);
        if (node == _first || node == _second) {
          // The buttons end the box. This shows the last one with its ring.
          final box = Scrollable.of(node.context!).position;
          box.jumpTo(box.maxScrollExtent);
        }
      } else {
        // The box stays open for an answer that is still to come.
        _waits ? _trigger.requestFocus() : _close();
        _left = _waits;
        if (!back) _afterFrame(_trigger.nextFocus);
      }
      return KeyEventResult.handled;
    }
    final at = _order.indexWhere((id) => _option(id).hasFocus);
    final to = switch (key) {
      _ when at < 0 => null,
      LogicalKeyboardKey.arrowDown => (at + 1) % _order.length,
      LogicalKeyboardKey.arrowUp => (at - 1) % _order.length,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => _order.length - 1,
      _ => null,
    };
    if (to == null) return KeyEventResult.ignored;
    setState(() => _cursor = _order[to]);
    _goTo(_option(_cursor!));
    return KeyEventResult.handled;
  }

  List<_View> _views(AppLocalizations words) => [
    for (final (index, (name, note)) in [
      (words.viewAll, null),
      (words.viewWaiting, words.viewWaitingNote),
      (words.ownerMe, words.viewMineNote),
    ].indexed)
      (
        id: index,
        name: name,
        note: note,
        query: builtInQueries[index],
        saved: null,
      ),
    for (final view in _saved)
      (
        id: view.id,
        name: view.name,
        note: null,
        query: readSavedView(view.description),
        saved: view,
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final words = AppLocalizations.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final width = widget.width;
    final folded = width < _directWidth;
    final tight = _tight(context);
    final entry = math.max(26 * scale, width < 700 ? 44.0 : 32.0);
    final views = _views(words);
    final now = views.where((view) => view.query == widget.query).firstOrNull;
    final known = _feed.viewsKnown;
    final old = known && _feed.savedViews == null;
    final unnamed = now == null && known;
    final shown = now?.name ?? (known ? words.viewNone : words.views);
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: width < 360 ? math.min(6 * scale, 8) : 8 * scale,
      children: [
        Flexible(
          child: _Keys(
            onKey: (_, event) => _triggerKey(event, _toggle),
            child: Tooltip(
              message: now == null ? '' : words.choice(words.viewChoice, shown),
              excludeFromSemantics: true,
              child: _ChoiceButton(
                focus: _trigger,
                folded: false,
                height: entry,
                name: words.viewChoice,
                shown: shown,
                spoken: now != null
                    ? shown
                    : !known
                    ? words.viewsLoadingSpoken
                    : old
                    ? words.viewNoneOld
                    : words.viewNoneSpoken,
                cuts: true,
                small: width <= 200,
                quiet: unnamed,
                active: now != null && now.id != 0,
                open: _step != null && _step != .save,
                onPressed: _toggle,
              ),
            ),
          ),
        ),
        if (unnamed && !old)
          _Spoken(
            open: _step == .save,
            label: words.viewSave,
            child: OutlinedButton(
              focusNode: _save,
              onPressed: _feed.canChangeViews ? _openForm : null,
              style: _choiceStyle(
                ConsoleColors.of(context),
                active: _step == .save,
                height: entry,
                padding: EdgeInsets.symmetric(
                  horizontal:
                      (width <= 200
                          ? 7
                          : tight
                          ? 8
                          : (width < 700 ? 15 : 13)) *
                      scale,
                ),
              ),
              child: ExcludeSemantics(
                child: Text(width < 360 ? words.viewSaveShort : words.viewSave),
              ),
            ),
          ),
      ],
    );
    return Stack(
      children: [
        if (_told case final told?)
          Positioned.fill(
            child: Semantics(container: true, liveRegion: true, label: told),
          ),
        _Below(
          width: _step == null
              ? null
              : folded
              ? double.infinity
              : 360 * scale,
          gap: folded ? 5 : 4,
          keyboard: widget.keyboard,
          onOutside: () {
            if (!_waits) setState(() => _step = null);
          },
          box: LayoutBuilder(
            builder: (context, constraints) {
              _room = constraints.maxHeight - 8 * scale;
              _afterFrame(_fit);
              return ExcludeSemantics(
                excluding: !_ready,
                child: _Keys(
                  onKey: _key,
                  // Only the view button and the keys of the box lead into it.
                  child: ExcludeFocusTraversal(
                    child: SingleChildScrollView(
                      // Each step starts at its top.
                      key: ValueKey(_step),
                      primary: false,
                      padding: EdgeInsets.all(4 * scale),
                      child: KeyedSubtree(
                        key: _all,
                        child: _box(context, views, now, entry),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          child: row,
        ),
      ],
    );
  }

  Widget _box(
    BuildContext context,
    List<_View> views,
    _View? now,
    double entry,
  ) {
    final words = AppLocalizations.of(context);
    _order = [];
    _stops = [];
    final (label, hint, box) = switch (_step) {
      .choose => (words.views, null, _chooser(context, views, now, entry)),
      .drop => (words.viewDrop, null, _dropper(context, entry)),
      .save => (words.viewSave, null, _form(context, now, entry)),
      .ask => (
        '${words.viewAsk} ${_target!.name}',
        words.viewAskNote,
        _question(context, entry),
      ),
      null => ('', null, const SizedBox.shrink()),
    };
    return Semantics(
      key: ValueKey(_step),
      role: SemanticsRole.dialog,
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: label,
      hint: hint,
      child: box,
    );
  }

  /// A scrolling list of [rows] that speech calls [label].
  Widget _menu(String label, List<Widget> rows) => ConstrainedBox(
    key: _view,
    constraints: BoxConstraints(maxHeight: _listRoom),
    child: SingleChildScrollView(
      primary: false,
      child: Semantics(
        key: _list,
        role: SemanticsRole.menu,
        container: true,
        explicitChildNodes: true,
        label: label,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        ),
      ),
    ),
  );

  Widget _chooser(
    BuildContext context,
    List<_View> views,
    _View? now,
    double entry,
  ) {
    final words = AppLocalizations.of(context);
    final colors = ConsoleColors.of(context);
    final small = Theme.of(context).textTheme.bodySmall!;
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final full = _saved.length >= _mostViews;
    final changes = _feed.canChangeViews;
    final note = !_feed.viewsKnown
        ? words.viewsLoading
        : _feed.savedViews == null
        ? words.viewsUnsupported
        : !changes
        ? words.viewsOffline
        : full
        ? words.viewsFull
        : now != null && now.saved == null
        ? words.viewsHint
        : null;
    final saves = changes && !full && now?.saved != null;
    final drops = changes && _saved.isNotEmpty;
    _cursor ??= now?.id ?? 0;
    _order = [for (final view in views) view.id];
    _stops = [
      _option(_cursor!),
      if (saves) _first,
      if (drops) _second,
    ];
    final line = BoxDecoration(
      border: Border(top: BorderSide(color: colors.line)),
    );
    final side = (_tight(context) ? 4 : 10) * scale;

    Widget row(_View view) {
      final twin = views.firstWhere(
        (other) => view.query != null && other.query == view.query,
        orElse: () => view,
      );
      final below = view.query == null
          ? words.viewUnreadable
          : twin.id != view.id
          ? words.viewTwin(twin.name)
          : null;
      return _Option(
        key: ValueKey(view.id),
        named: true,
        focus: _option(view.id),
        selected: view.id == now?.id,
        held: view.query == null ? '${view.name}, $below' : null,
        height: entry,
        text: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text.rich(
              TextSpan(
                text: view.name,
                children: [
                  if (view.note case final note?)
                    TextSpan(
                      text: '\u00a0 $note',
                      style: TextStyle(color: colors.muted),
                    ),
                ],
              ),
              semanticsLabel: [view.name, ?view.note].join(', '),
            ),
            if (below != null) Text(below, style: small),
          ],
        ),
        onPressed: () => _pick(view),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _menu(words.views, [
          for (final view in views.take(builtInQueries.length)) row(view),
          if (_saved.isNotEmpty)
            Container(
              height: 1,
              color: colors.line,
              margin: EdgeInsets.symmetric(vertical: 4 * scale),
            ),
          for (final view in views.skip(builtInQueries.length)) row(view),
        ]),
        if (note != null)
          Container(
            margin: EdgeInsets.only(top: 4 * scale),
            padding: EdgeInsets.fromLTRB(side, 8 * scale, side, 6 * scale),
            decoration: line,
            child: Text(note, style: small),
          ),
        if (saves || drops)
          Container(
            margin: note == null ? EdgeInsets.only(top: 4 * scale) : null,
            padding: note == null ? EdgeInsets.only(top: 4 * scale) : null,
            decoration: note == null ? line : null,
            child: Wrap(
              spacing: 4 * scale,
              children: [
                if (saves)
                  _Quiet(
                    words.viewSave,
                    focus: _first,
                    height: entry,
                    padding: 11 * scale,
                    onPressed: _openForm,
                  ),
                if (drops)
                  _Quiet(
                    words.viewDrop,
                    focus: _second,
                    height: entry,
                    padding: 11 * scale,
                    onPressed: _openRemoval,
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _dropper(BuildContext context, double entry) {
    final words = AppLocalizations.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    _cursor ??= _saved.first.id;
    _order = [for (final view in _saved) view.id];
    _stops = [_option(_cursor!), _first];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: math.max(10, 6 * scale),
            vertical: 8,
          ),
          child: Text(
            words.viewDropWhich,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        _menu(words.viewDrop, [
          for (final view in _saved)
            _Option(
              key: ValueKey(view.id),
              named: true,
              radio: false,
              focus: _option(view.id),
              selected: false,
              height: entry,
              text: Text(view.name),
              onPressed: () => _ask(view),
            ),
        ]),
        Container(
          margin: EdgeInsets.only(top: 4 * scale),
          padding: EdgeInsets.only(top: 4 * scale),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: ConsoleColors.of(context).line),
            ),
          ),
          child: _Quiet(
            words.viewBack,
            focus: _first,
            height: entry,
            padding: 11 * scale,
            onPressed: _back,
          ),
        ),
      ],
    );
  }

  /// Lays out the form and the question with the text that a change left.
  Widget _steps(BuildContext context, List<Widget> parts, {String? said}) {
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: math.max(10, 6 * scale),
        children: [
          ...parts.take(parts.length - 1),
          if (said != null)
            Semantics(container: true, liveRegion: true, child: Text(said)),
          parts.last,
        ],
      ),
    );
  }

  Widget _form(BuildContext context, _View? now, double entry) {
    final words = AppLocalizations.of(context);
    final colors = ConsoleColors.of(context);
    final small = Theme.of(context).textTheme.bodySmall!;
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final full = _refusal == .full;
    final error = _error?.call(words);
    final ConsoleIncidentQuery(:q, :from, :until) = widget.query;
    final unsaved = widget.pending?.unsaved;
    final before = [
      words.viewKeeps,
      if (from != null || until != null) words.viewKeepsTimes,
      if (q != null) words.viewKeepsText,
    ].join(' ');
    final after = now == null ? null : words.viewAlready(now.name);
    final typed = !full || _text.text.isNotEmpty;
    _stops = [
      if (typed && !_waits) _field,
      _first,
      if (!_waits) _second,
    ];
    return _steps(
      context,
      said: full
          ? words.viewsFull
          : !_feed.canChangeViews && !_waits
          ? words.viewsOffline
          : _refusal == .unknown
          ? words.viewSaveUnknown
          : null,
      [
        if (typed)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 4,
            children: [
              ExcludeSemantics(
                child: Text(
                  words.viewName,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              ConsoleInput(
                controller: _text,
                focusNode: _field,
                name: words.viewName,
                help: [?error, before, ?unsaved, ?after].join(' '),
                height: entry,
                padding: EdgeInsets.symmetric(
                  horizontal: _tight(context) ? 6 * scale : 11,
                ),
                enabled: !_waits,
                invalid: error != null,
                onChanged: () => setState(() => _error = _refusal = null),
                onSubmitted: () => unawaited(_submit()),
              ),
              if (error != null)
                ExcludeSemantics(
                  child: Text(
                    error,
                    style: small.copyWith(color: colors.severity('critical')),
                  ),
                ),
            ],
          ),
        if (!full)
          ExcludeSemantics(
            child: Text.rich(
              TextSpan(
                text: before,
                children: [
                  if (unsaved != null)
                    TextSpan(
                      text: ' $unsaved',
                      style: TextStyle(
                        color: colors.ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  if (after != null) TextSpan(text: ' $after'),
                ],
              ),
              style: small,
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            full
                ? _Submit(
                    words.viewDrop,
                    focus: _first,
                    solid: true,
                    held: _saved.isEmpty,
                    height: entry,
                    padding: 13 * scale,
                    onPressed: _openRemoval,
                  )
                : _Submit(
                    _waits ? words.viewSaving : words.viewSubmit,
                    focus: _first,
                    solid: true,
                    held: _waits || !_feed.canChangeViews,
                    height: entry,
                    padding: 13 * scale,
                    onPressed: () => unawaited(_submit()),
                  ),
            _Quiet(
              words.viewCancel,
              focus: _second,
              height: entry,
              padding: 9 * scale,
              onPressed: _waits ? null : () => _close(forget: true),
            ),
          ],
        ),
      ],
    );
  }

  Widget _question(BuildContext context, double entry) {
    final words = AppLocalizations.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    _stops = [if (!_waits) _first, _second];
    return _steps(
      context,
      said: !_feed.canChangeViews && !_waits
          ? words.viewsOffline
          : _refusal == .unknown
          ? words.viewRemoveUnknown
          : null,
      [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            Semantics(
              headingLevel: 2,
              child: Text(
                words.viewAsk,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            Text(
              _target!.name,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
        Text(words.viewAskNote),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _Submit(
              words.viewCancel,
              focus: _first,
              solid: false,
              height: entry,
              padding: 13 * scale,
              onPressed: _waits ? null : _back,
            ),
            _Submit(
              _waits ? words.viewRemoving : words.viewRemove,
              focus: _second,
              solid: true,
              danger: true,
              held: _waits || !_feed.canChangeViews,
              height: entry,
              padding: 13 * scale,
              onPressed: () => unawaited(_remove()),
            ),
          ],
        ),
      ],
    );
  }
}

/// The start of a view's [name] where an error quotes it.
String _short(String name) => name.runes.length > 40
    ? '${String.fromCharCodes(name.runes.take(40))}…'
    : name;
