import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart'
    show SemanticsBinding, SemanticsHandle, SemanticsRole;
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:url_launcher/link.dart';

import 'client.dart';
import 'l10n/app_localizations.dart';
import 'src/alert_feed_controller.dart';
import 'src/alert_list_page.dart';
import 'src/console_api.dart';
import 'src/console_connection.dart';
import 'src/console_foundation.dart';
import 'src/console_glyph.dart';
import 'src/console_session.dart';
import 'src/console_source_ids.dart';
import 'src/incident_controls.dart';
import 'src/incident_feed_controller.dart';
import 'src/incident_list_page.dart';
import 'src/incident_query.dart';
import 'src/incident_time.dart';
import 'src/sign_in_pages.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  usePathUrlStrategy();
  await initializeClient();
  runApp(const CorreliaApp());
}

/// Root widget of the Correlia operator console.
class CorreliaApp extends StatefulWidget {
  /// Uses generated clients unless controllers are given test transports.
  const CorreliaApp({
    super.key,
    this.alertsApi,
    this.incidentsApi,
    this.sessionApi,
    this.routeInformationProvider,
    this.clock,
    this.localClock = browserClock,
    this.timerFactory,
  });
  final ConsoleApi? alertsApi;
  final IncidentConsoleApi? incidentsApi;
  final SessionApi? sessionApi;
  final RouteInformationProvider? routeInformationProvider;
  final DateTime Function()? clock;

  /// What the clock of the reader shows at a moment.
  final LocalClock localClock;
  final TimerFactory? timerFactory;

  @override
  State<CorreliaApp> createState() => _CorreliaAppState();
}

class _CorreliaAppState extends State<CorreliaApp> {
  late final ConsoleSession _session;
  late final _ConsoleRouter _router;
  SemanticsHandle? _semantics;

  @override
  void initState() {
    super.initState();
    // Expose the web console to assistive technology on first load.
    if (kIsWeb) _semantics = SemanticsBinding.instance.ensureSemantics();
    _session = ConsoleSession(widget.sessionApi ?? ServerSessionApi(client));
    _router = _ConsoleRouter(_session, widget);
    unawaited(_session.start());
  }

  @override
  void dispose() {
    _router.dispose();
    _session.dispose();
    _semantics?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'Correlia',
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: consoleTheme(Brightness.light),
    darkTheme: consoleTheme(Brightness.dark),
    themeAnimationDuration: Duration.zero,
    routerDelegate: _router,
    routeInformationParser: const _ConsoleParser(),
    routeInformationProvider: widget.routeInformationProvider,
  );
}

enum _ConsoleRoute {
  alerts('/alerts', 'Alerts'),
  incidents('/incidents', 'Incidents'),
  signIn('/sign-in', 'Sign in'),
  firstAdmin('/first-admin', 'Create the first admin');

  const _ConsoleRoute(this.path, this.title);
  final String path;
  final String title;
}

/// A page of the console and the address that asked for it.
@immutable
final class _Place {
  _Place(this.route) : address = Uri(path: route.path), chosen = false;

  /// Opens the list of incidents that [address] asks for.
  const _Place.incidents(this.address, {this.chosen = false})
    : route = _ConsoleRoute.incidents;
  final _ConsoleRoute route;

  /// Whether the reader chose it on the page and not in the browser.
  final bool chosen;

  /// The address as the browser gave it, so that Back leaves in one step.
  final Uri address;

  /// Which incidents to show, or null when the address does not say.
  ConsoleIncidentQuery? get query => switch (link) {
    (:final query, valid: true) => query,
    _ => null,
  };

  /// What [address] says, also when an opening time in it is wrong.
  IncidentLink? get link => readIncidentLink(address);

  /// Whether the router can compare and report [address].
  bool get decodes {
    try {
      address.queryParametersAll;
      return true;
    } on FormatException {
      return false;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is _Place && other.route == route && other.address == address;
  @override
  int get hashCode => Object.hash(route, address);
}

final class _ConsoleParser extends RouteInformationParser<_Place> {
  const _ConsoleParser();
  @override
  Future<_Place> parseRouteInformation(RouteInformation routeInformation) =>
      SynchronousFuture(switch (routeInformation.uri) {
        final uri && Uri(path: '' || '/' || '/incidents') => _Place.incidents(
          uri,
        ),
        Uri(:final path) => _Place(
          _ConsoleRoute.values.firstWhere(
            (route) => route.path == path,
            orElse: () => _ConsoleRoute.alerts,
          ),
        ),
      });

  // Without a report the browser keeps an address that nobody can decode.
  @override
  RouteInformation? restoreRouteInformation(_Place configuration) =>
      configuration.decodes
      ? RouteInformation(uri: configuration.address)
      : null;
}

final class _ConsoleRouter extends RouterDelegate<_Place> with ChangeNotifier {
  _ConsoleRouter(this.session, this.app) {
    session.addListener(_personChanged);
  }
  final ConsoleSession session;
  final CorreliaApp app;
  var _place = _Place(_ConsoleRoute.incidents);

  /// What the Incidents link opens, also while the reader is on Alerts.
  late var _incidents = _place;
  UuidValue? _person;

  @override
  _Place get currentConfiguration => _place;

  @override
  Future<void> setNewRoutePath(_Place configuration) {
    _open(configuration);
    return SynchronousFuture<void>(null);
  }

  @override
  Future<bool> popRoute() => SynchronousFuture(false);

  void _open(_Place place) {
    _place = place;
    if (place.route == _ConsoleRoute.incidents) {
      _incidents = place;
    } else if (!_incidents.decodes) {
      _incidents = _Place(_ConsoleRoute.incidents);
    }
  }

  void _go(BuildContext context, _Place place) {
    if (place == _place) return;
    Router.navigate(context, () {
      _open(place);
      notifyListeners();
    });
  }

  /// Opens the incidents that the address already names, or else all of them.
  void _enter(BuildContext context) {
    if (_place.route == _ConsoleRoute.incidents) return;
    _go(context, _Place(_ConsoleRoute.incidents));
  }

  /// Drops the hidden choices of a reader who left. The visible address stays.
  void _personChanged() {
    final left = switch (session.identity) {
      SignedIn(:final person) => _person != (_person = person.id),
      SignedOut() || SigningOut() || SignOutUnconfirmed() => true,
      _ => false,
    };
    if (!left || _place.route == _ConsoleRoute.incidents) return;
    _incidents = _Place(_ConsoleRoute.incidents);
    notifyListeners();
  }

  @override
  void dispose() {
    session.removeListener(_personChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Navigator(
    pages: [
      switch (_place.route) {
        _ConsoleRoute.alerts || _ConsoleRoute.incidents => _InstantPage(
          key: const ValueKey('console-shell'),
          child: _ListEntry(
            app: app,
            session: session,
            route: _place.route,
            incidents: _incidents,
            onChoose: (query) => _go(
              context,
              _Place.incidents(incidentAddress(query), chosen: true),
            ),
            form: _form(context, SignInForm.signIn),
          ),
        ),
        _ConsoleRoute.signIn => _InstantPage(
          key: const ValueKey(SignInForm.signIn),
          child: _form(context, SignInForm.signIn),
        ),
        _ConsoleRoute.firstAdmin => _InstantPage(
          key: const ValueKey(SignInForm.firstAdmin),
          child: _form(context, SignInForm.firstAdmin),
        ),
      },
    ],
    onDidRemovePage: (_) {},
  );

  Widget _form(BuildContext context, SignInForm form) {
    final place = _place;
    return _FormPage(
      // Another list address leaves the form as well.
      key: ValueKey(place),
      session: session,
      page: SignInPage(
        form: form,
        session: session,
        onEntered: () {
          // Back changes the place a frame before this page goes away.
          if (_place == place) _enter(context);
        },
        onCheck: () {
          _enter(context);
          unawaited(session.check());
        },
        onSignIn: () => _go(context, _Place(_ConsoleRoute.signIn)),
      ),
    );
  }
}

/// A page without a transition, so that a page the reader left is gone at once.
final class _InstantPage extends Page<void> {
  const _InstantPage({required super.key, required this.child});
  final Widget child;

  @override
  Route<void> createRoute(BuildContext context) => PageRouteBuilder<void>(
    settings: this,
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
    pageBuilder: (context, _, _) =>
        (ModalRoute.settingsOf(context)! as _InstantPage).child,
  );
}

/// Opens the lists only while the server confirms a person.
final class _ListEntry extends StatefulWidget {
  const _ListEntry({
    required this.app,
    required this.session,
    required this.route,
    required this.incidents,
    required this.onChoose,
    required this.form,
  });
  final CorreliaApp app;
  final ConsoleSession session;
  final _ConsoleRoute route;
  final _Place incidents;
  final ValueChanged<ConsoleIncidentQuery> onChoose;
  final Widget form;

  @override
  State<_ListEntry> createState() => _ListEntryState();
}

final class _ListEntryState extends State<_ListEntry> {
  var _formOpen = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.session,
    builder: (context, _) {
      final identity = widget.session.identity;
      // An unconfirmed entry keeps the form, which says what to do next.
      _formOpen = switch (identity) {
        SignedOut() || SignOutUnconfirmed() => true,
        UnknownIdentity() => _formOpen,
        _ => false,
      };
      if (_formOpen) return widget.form;
      return switch (identity) {
        SignedIn() => _Lists(
          key: ValueKey(widget.session.listEpoch),
          app: widget.app,
          session: widget.session,
          route: widget.route,
          incidents: widget.incidents,
          onChoose: widget.onChoose,
        ),
        AccessRefused() => _Shell(
          route: widget.route,
          incidents: widget.incidents,
          onChoose: widget.onChoose,
          session: widget.session,
          localClock: widget.app.localClock,
        ),
        SigningOut() => const _WithoutLists(
          title: 'Signing out',
          text: 'Signing out',
        ),
        CheckingIdentity() => _WithoutLists(
          title: widget.route.title,
          text: 'Checking who is signed in',
        ),
        SignedOut() ||
        SignOutUnconfirmed() ||
        UnknownIdentity() => _WithoutLists(
          title: widget.route.title,
          text:
              'Correlia could not check who is signed in. Reload the page to check again.',
          warning: true,
        ),
      };
    },
  );
}

/// Owns both live lists and everything they remember about the reader.
final class _Lists extends StatefulWidget {
  const _Lists({
    super.key,
    required this.app,
    required this.session,
    required this.route,
    required this.incidents,
    required this.onChoose,
  });
  final CorreliaApp app;
  final ConsoleSession session;
  final _ConsoleRoute route;
  final _Place incidents;
  final ValueChanged<ConsoleIncidentQuery> onChoose;

  @override
  State<_Lists> createState() => _ListsState();
}

final class _ListsState extends State<_Lists> {
  final _access = ValueNotifier<ConsoleStop?>(null);
  final _sourceIds = ConsoleSourceIds();
  late final AlertFeedController _alerts;
  late final IncidentFeedController _incidents;
  late final int _epoch;
  Future<void>? _rechecking;

  /// The rights behind the first reply, which both lists must share.
  String? _stamp;

  @override
  void initState() {
    super.initState();
    final app = widget.app;
    _epoch = widget.session.listEpoch;
    _alerts = AlertFeedController(
      api: app.alertsApi ?? ServerConsoleApi(client),
      clock: app.clock,
      timerFactory: app.timerFactory,
      access: _access,
      recheck: _recheck,
      accepts: _accepts,
      sourceIds: _sourceIds,
    );
    _incidents = IncidentFeedController(
      api: app.incidentsApi ?? ServerIncidentConsoleApi(client),
      clock: app.clock,
      timerFactory: app.timerFactory,
      access: _access,
      recheck: _recheck,
      accepts: _accepts,
      sourceIds: _sourceIds,
    );
    _incidents.show(widget.incidents.query);
    // Both controllers listen first, so they stop before the page changes.
    _access.addListener(_stopped);
    widget.session.addListener(_replaced);
    unawaited(_alerts.start());
    unawaited(_incidents.start());
  }

  @override
  void didUpdateWidget(_Lists oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.incidents != widget.incidents) {
      _incidents.show(widget.incidents.query);
    }
  }

  /// Runs one check for both lists, however many streams broke.
  Future<void> _recheck() => _rechecking ??= widget.session
      .recheck()
      .whenComplete(() => _rechecking = null);

  /// Whether a reply with [stamp] belongs on these lists.
  ///
  /// Other rights replace both lists before the reply can change either one.
  bool _accepts(String stamp) {
    if ((_stamp ??= stamp) == stamp) return true;
    unawaited(widget.session.replaceLists(_epoch));
    return false;
  }

  void _stopped() => widget.session.stop(_access.value!);

  void _replaced() {
    if (widget.session.listEpoch != _epoch) {
      _access.value ??= ConsoleStop.replaced;
    }
  }

  @override
  void dispose() {
    widget.session.removeListener(_replaced);
    _alerts.dispose();
    _incidents.dispose();
    _sourceIds.dispose();
    _access.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Shell(
    route: widget.route,
    incidents: widget.incidents,
    onChoose: widget.onChoose,
    lists: (alerts: _alerts, incidents: _incidents),
    session: widget.session,
    localClock: widget.app.localClock,
  );
}

/// The widest window, at normal text size, that keeps navigation in a menu.
const _menuWidth = 900.0;

/// The fixed navigation, which grows with the reader's text size.
double _railWidth(BuildContext context) =>
    216 * (MediaQuery.textScalerOf(context).scale(15) / 15).clamp(1, 2);

/// The frame around both lists, or around the refusal without [lists].
final class _Shell extends StatefulWidget {
  const _Shell({
    required this.route,
    required this.incidents,
    required this.onChoose,
    this.lists,
    required this.session,
    required this.localClock,
  });
  final _ConsoleRoute route;
  final _Place incidents;
  final ValueChanged<ConsoleIncidentQuery> onChoose;
  final ({AlertFeedController alerts, IncidentFeedController incidents})? lists;
  final ConsoleSession session;
  final LocalClock localClock;

  @override
  State<_Shell> createState() => _ShellState();
}

/// Leaves out the view that Flutter puts behind selectable text in a browser.
///
/// The view can take the focus, but nothing on the screen would show it.
final class _PageOrder extends ReadingOrderTraversalPolicy {
  @override
  Iterable<FocusNode> sortDescendants(
    Iterable<FocusNode> descendants,
    FocusNode currentNode,
  ) => super.sortDescendants(
    descendants.where(
      (node) =>
          node == currentNode ||
          node.context?.findAncestorWidgetOfExactType<PlatformViewLink>() ==
              null,
    ),
    currentNode,
  );
}

final class _ShellState extends State<_Shell> {
  final _scaffold = GlobalKey<ScaffoldState>();
  final _controls = GlobalKey<IncidentControlsState>();
  final _menuButton = FocusNode();
  final _navigation = FocusNode(canRequestFocus: false, skipTraversal: true);
  final _links = {
    _ConsoleRoute.incidents: FocusNode(),
    _ConsoleRoute.alerts: FocusNode(),
  };
  final _pageOrder = _PageOrder();
  var _menuOpen = false;

  /// What the reader typed above the incidents but did not apply.
  ConsolePending? _pending;

  /// Whether the last layout had room for the fixed navigation.
  bool? _rail;

  @override
  void didUpdateWidget(_Shell oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sameRoute = oldWidget.route == widget.route;
    if (sameRoute && identical(oldWidget.incidents, widget.incidents)) return;
    if (!sameRoute || !widget.incidents.chosen) _pending = null;
    _afterFrame(() {
      if (!widget.incidents.chosen) _controls.currentState?.closeMenus();
      if (sameRoute) return;
      _closeMenu();
      // Browser history changes the page without touching the focused link.
      if (_rail! && _navigation.hasFocus) _restoreFocus();
    });
  }

  @override
  void dispose() {
    for (final node in [_menuButton, _navigation, ..._links.values]) {
      node.dispose();
    }
    super.dispose();
  }

  void _afterFrame(VoidCallback action) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) action();
      });

  void _focusControls() => _controls.currentState?.focus();

  void _closeMenu() => _scaffold.currentState?.closeDrawer();

  void _menuChanged(bool open) {
    setState(() => _menuOpen = open);
    if (!open) _restoreFocus();
  }

  /// Puts focus on the navigation that this window shows.
  void _restoreFocus() =>
      (_rail! ? _links[widget.route]! : _menuButton).requestFocus();

  /// Remembers where navigation stands and follows it when that changes.
  void _place({required bool rail}) {
    if (_rail != null && _rail != rail) {
      final focused = _navigation.hasFocus || _menuButton.hasFocus;
      _afterFrame(() {
        _closeMenu();
        if (focused) _restoreFocus();
      });
    }
    _rail = rail;
  }

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    return Title(
      title: '${widget.route.title} · Correlia',
      color: colors.shell,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final window = consoleLayoutWidth(context, constraints.maxWidth);
          final rail = window > _menuWidth;
          _place(rail: rail);
          return ListenableBuilder(
            listenable: Listenable.merge([
              widget.lists?.alerts,
              widget.lists?.incidents,
              widget.session,
            ]),
            builder: (context, _) => Scaffold(
              key: _scaffold,
              backgroundColor: colors.surface,
              onDrawerChanged: _menuChanged,
              drawerEnableOpenDragGesture: false,
              drawerScrimColor: rail ? Colors.transparent : colors.shade,
              // An empty menu stays, so that the scaffold can close it.
              drawer: rail
                  ? const SizedBox.shrink()
                  : _menu(context, constraints.maxWidth, whole: window <= 300),
              body: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (rail)
                    SizedBox(
                      key: const ValueKey('rail'),
                      width: _railWidth(context),
                      // Tab leaves the navigation before it enters the page.
                      child: FocusTraversalGroup(
                        child: _main(context, touch: false),
                      ),
                    ),
                  Expanded(
                    key: const ValueKey('page'),
                    child: FocusTraversalGroup(
                      policy: _pageOrder,
                      child: _page(context, rail: rail),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// The navigation above a page that dismisses it.
  Widget _menu(BuildContext context, double width, {required bool whole}) =>
      BlockSemantics(
        child: SizedBox(
          width: width,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: whole ? width : width * .75,
                child: _main(context, touch: true),
              ),
              if (!whole)
                Expanded(
                  child: Semantics(
                    key: const ValueKey('close-navigation'),
                    button: true,
                    label: AppLocalizations.of(context).closeNavigation,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _closeMenu,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );

  Widget _main(BuildContext context, {required bool touch}) {
    final colors = ConsoleColors.of(context);
    final messages = AppLocalizations.of(context);
    final alerts = widget.lists?.alerts;
    return Semantics(
      key: const ValueKey('navigation'),
      container: true,
      explicitChildNodes: true,
      role: SemanticsRole.navigation,
      label: messages.navigation,
      child: Focus(
        focusNode: _navigation,
        child: Material(
          color: colors.shell,
          child: CustomScrollView(
            primary: false,
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(8, touch ? 8 : 0, 8, 0),
                sliver: SliverList.list(
                  children: [
                    _link(
                      _ConsoleRoute.incidents,
                      key: const ValueKey('brand'),
                      child: _brand(colors),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 14, 12, 4),
                      child: Semantics(
                        headingLevel: 2,
                        child: Text(
                          messages.watch,
                          style: _smallStyle(colors.shellMuted),
                        ),
                      ),
                    ),
                    _entry(
                      _ConsoleRoute.incidents,
                      touch: touch,
                      symbol: ConsoleSymbol.incidents,
                      title: messages.incidentsTitle,
                      count: widget.lists?.incidents.openTotal,
                      shown: messages.incidentsOpen,
                      spoken: messages.incidentsLink,
                    ),
                    _entry(
                      _ConsoleRoute.alerts,
                      touch: touch,
                      symbol: ConsoleSymbol.alerts,
                      title: messages.alertsTitle,
                      count: alerts?.lastRead == null
                          ? null
                          : alerts!.alerts.length + alerts.omittedCount,
                      shown: messages.alertsFiring,
                      spoken: messages.alertsLink,
                    ),
                  ],
                ),
              ),
              if (widget.session.identity case SignedIn(
                :final person,
              ) when widget.lists != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: _Account(
                      person,
                      touch: touch,
                      onSignOut: () => unawaited(widget.session.signOut()),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _entry(
    _ConsoleRoute route, {
    required bool touch,
    required ConsoleSymbol symbol,
    required String title,
    required int? count,
    required String Function(int) shown,
    required String Function(int) spoken,
  }) {
    final colors = ConsoleColors.of(context);
    final current = route == widget.route;
    return _link(
      route,
      key: ValueKey('tab-${route.name}'),
      node: _links[route],
      selected: current,
      autofocus: touch && current,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: touch ? 44 : 34),
        child: Row(
          spacing: 10,
          children: [
            ConsoleGlyph(symbol, color: colors.shellInk),
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 10,
                children: [
                  Text(
                    title,
                    semanticsLabel: count == null ? null : spoken(count),
                    style: TextStyle(fontWeight: current ? .w700 : null),
                  ),
                  if (count != null)
                    ExcludeSemantics(
                      child: Text(
                        shown(count),
                        style: TextStyle(color: colors.shellMuted),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// A link to a list; the one on screen only closes the menu.
  Widget _link(
    _ConsoleRoute route, {
    required Key key,
    required Widget child,
    FocusNode? node,
    bool? selected,
    bool autofocus = false,
  }) {
    final colors = ConsoleColors.of(context);
    return MergeSemantics(
      child: Link(
        uri: switch (route) {
          _ConsoleRoute.incidents => switch (widget.incidents) {
            _Place(:final query?) => incidentAddress(query),
            final broken => broken.address,
          },
          _ => Uri(path: route.path),
        },
        builder: (context, follow) => Semantics(
          link: true,
          selected: selected,
          child: TextButton(
            key: key,
            focusNode: node,
            autofocus: autofocus,
            isSemanticButton: false,
            onPressed: () {
              _closeMenu();
              if (route != widget.route) unawaited(follow!());
            },
            style:
                TextButton.styleFrom(
                  foregroundColor: colors.shellInk,
                  backgroundColor: selected ?? false
                      ? colors.shellActive
                      : null,
                  overlayColor: Colors.transparent,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: Size.zero,
                  alignment: Alignment.centerLeft,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.standard,
                  textStyle: Theme.of(context).textTheme.bodyMedium,
                ).copyWith(
                  side: consoleFocusRing(colors.shellInk),
                  backgroundColor: selected == null
                      ? null
                      : WidgetStateProperty.resolveWith(
                          (states) =>
                              selected || states.contains(WidgetState.hovered)
                              ? colors.shellActive
                              : Colors.transparent,
                        ),
                ),
            child: child,
          ),
        ),
      ),
    );
  }

  Widget _page(BuildContext context, {required bool rail}) {
    final route = widget.route;
    final lists = widget.lists;
    final phase = switch (lists) {
      null => ConsolePhase.denied,
      // A link that does not work reads nothing, so only Alerts can tell.
      (:final alerts, :final incidents)
          when route == _ConsoleRoute.alerts || incidents.query == null =>
        alerts.phase,
      (alerts: _, :final incidents) => incidents.phase,
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = consoleLayoutWidth(context, constraints.maxWidth);
        return ConsoleTopAndRest(
          top: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!rail) _topBar(context, phase),
              _head(context, width, rail ? phase : null),
              if (widget.incidents.link case (
                :final query,
                :final valid,
              ) when lists != null && route == _ConsoleRoute.incidents)
                IncidentControls(
                  key: _controls,
                  width: width,
                  query: query,
                  valid: valid,
                  visit: widget.incidents.chosen ? null : widget.incidents,
                  clock: lists.incidents.clock,
                  times: LocalTimes(widget.localClock),
                  lookUp: lists.incidents.lookUp,
                  names: lists.incidents.window?.selectedNames,
                  onChoose: widget.onChoose,
                  onPending: (pending) => setState(() => _pending = pending),
                ),
            ],
          ),
          rest: switch (lists) {
            null => _Unavailable(
              width: width,
              title: 'This console does not have access',
              body:
                  'Correlia answers this console only on the computer that runs the server, and only in development or test mode. Open it there, using the address from your setup instructions. Signing in does not change this.',
              label: 'Try again',
              onPressed: () => unawaited(widget.session.check()),
            ),
            (:final alerts, :final incidents) => IndexedStack(
              index: route.index,
              sizing: StackFit.expand,
              children: [
                ExcludeFocus(
                  excluding: route != _ConsoleRoute.alerts,
                  child: AlertListPage(controller: alerts),
                ),
                ExcludeFocus(
                  excluding: route != _ConsoleRoute.incidents,
                  child: incidents.query != null
                      ? IncidentListPage(
                          controller: incidents,
                          pending: _pending,
                          onClear: () => _controls.currentState?.clear(),
                          onLeave: _focusControls,
                        )
                      // Only while on screen, so that opening it moves focus.
                      : route == _ConsoleRoute.incidents
                      ? _Unavailable(
                          // The other kind of bad link moves the focus anew.
                          key: ValueKey(widget.incidents.link == null),
                          width: width,
                          title: widget.incidents.link == null
                              ? 'This link does not work'
                              : 'This link has a wrong opening time',
                          body: widget.incidents.link == null
                              ? 'Correlia cannot read the filters in this address, so it shows no incidents. Correct the address, or open the whole list.'
                              : 'Correct it and press Apply, or open the whole list. Until then Correlia shows no incidents.',
                          label: 'Show all incidents',
                          // The open box hangs over the start of the page, and
                          // the wrong time in it has the focus.
                          top: widget.incidents.link == null
                              ? null
                              : width < 680
                              ? 24
                              : 300,
                          onPressed: () {
                            _controls.currentState?.drop();
                            widget.onChoose(defaultIncidentQuery);
                            _afterFrame(_focusControls);
                          },
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          },
        );
      },
    );
  }

  Widget _topBar(BuildContext context, ConsolePhase phase) {
    final colors = ConsoleColors.of(context);
    return ColoredBox(
      color: colors.shell,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                MergeSemantics(
                  child: Semantics(
                    expanded: _menuOpen,
                    child: IconButton(
                      key: const ValueKey('menu-button'),
                      focusNode: _menuButton,
                      onPressed: () => _scaffold.currentState!.openDrawer(),
                      style: IconButton.styleFrom(
                        minimumSize: const Size.square(44),
                        padding: EdgeInsets.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.standard,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ).copyWith(side: consoleFocusRing(colors.shellInk)),
                      icon: Semantics(
                        label: AppLocalizations.of(context).openNavigation,
                        child: ConsoleGlyph(
                          ConsoleSymbol.menu,
                          color: colors.shellInk,
                        ),
                      ),
                    ),
                  ),
                ),
                _brand(colors),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
              child: _Connection(phase, color: colors.shellInk),
            ),
          ],
        ),
      ),
    );
  }

  Widget _head(BuildContext context, double width, ConsolePhase? phase) {
    final colors = ConsoleColors.of(context);
    final edge = consoleMargin(width);
    final title = Semantics(
      headingLevel: 1,
      child: Text(
        widget.route.title,
        key: const ValueKey('page-title'),
        style: consoleTitleText(Theme.of(context).textTheme.bodyMedium!),
      ),
    );
    final connection = phase == null
        ? null
        : _Connection(phase, color: colors.ink);
    final feed = widget.lists?.incidents;
    final query = widget.incidents.query;
    if (feed == null ||
        query == null ||
        widget.route != _ConsoleRoute.incidents) {
      return Padding(
        padding: EdgeInsets.fromLTRB(edge, 14, edge, 10),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 16,
          runSpacing: 8,
          children: [title, ?connection],
        ),
      );
    }
    final views = IncidentViews(
      // Another person or other rights start without anything of the last.
      key: GlobalObjectKey(feed),
      width: width,
      keyboard: MediaQuery.viewInsetsOf(this.context).bottom,
      controller: feed,
      query: query,
      visit: widget.incidents,
      pending: _pending,
      onChoose: (query) {
        _controls.currentState?.reset();
        widget.onChoose(query);
      },
    );
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        // The line stays 52 px high, whatever the height of the button.
        padding: EdgeInsets.symmetric(
          horizontal: edge,
          vertical: scale == 1 && width >= 700 ? 10 : 4,
        ),
        child: width <= 300
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [title, views],
              )
            : Row(
                spacing: width < 360
                    ? 8
                    : width < 700
                    ? 12
                    : 16,
                children: [
                  title,
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      heightFactor: 1,
                      child: views,
                    ),
                  ),
                  ?connection,
                ],
              ),
      ),
    );
  }
}

/// The connection state of the list on screen.
final class _Connection extends StatelessWidget {
  const _Connection(this.phase, {required this.color});
  final ConsolePhase phase;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 7,
    children: [
      if (phase.warns || phase == ConsolePhase.delayed)
        ConsoleWarning(color: color)
      else
        ExcludeSemantics(
          child: ConsoleGlyph(
            phase == ConsolePhase.live
                ? ConsoleSymbol.live
                : ConsoleSymbol.connecting,
            color: color,
          ),
        ),
      Text(phase.label, style: TextStyle(color: color), softWrap: false),
    ],
  );
}

Widget _brand(ConsoleColors colors) => ConstrainedBox(
  constraints: const BoxConstraints(minHeight: 48),
  child: Align(
    alignment: Alignment.centerLeft,
    widthFactor: 1,
    heightFactor: 1,
    child: Text(
      'Correlia',
      style: TextStyle(
        color: colors.shellInk,
        fontSize: 18,
        fontWeight: FontWeight.w700,
      ),
    ),
  ),
);

TextStyle _smallStyle(Color color) =>
    TextStyle(color: color, fontSize: 13, height: 18 / 13);

/// Who the server says uses this browser, with the way to end the session.
final class _Account extends StatelessWidget {
  const _Account(this.person, {required this.touch, required this.onSignOut});
  final CurrentPerson person;
  final bool touch;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    final messages = AppLocalizations.of(context);
    final role = person.role.name;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      padding: EdgeInsets.fromLTRB(12, 10, 12, touch ? 4 : 12),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.shellLine)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            key: const ValueKey('person'),
            container: true,
            label: messages.signedInAs(person.email, role),
            excludeSemantics: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // One selection keeps the address whole when it is copied.
                ConsoleTextSelection(
                  child: Wrap(
                    children: [
                      for (final part in person.email.split(
                        RegExp(r'(?=[@+.])'),
                      ))
                        Text(
                          part,
                          style: TextStyle(
                            color: colors.shellInk,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                ),
                Text(
                  messages.roleName(role),
                  style: _smallStyle(colors.shellMuted),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.only(top: touch ? 0 : 2),
            child: TextButton(
              key: const ValueKey('sign-out'),
              onPressed: onSignOut,
              style: TextButton.styleFrom(
                foregroundColor: colors.shellInk,
                overlayColor: Colors.transparent,
                padding: EdgeInsets.zero,
                minimumSize: Size(0, touch ? 44 : 24),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.standard,
                textStyle: Theme.of(context).textTheme.bodyMedium!.merge(
                  _smallStyle(colors.shellInk),
                ),
              ).copyWith(side: consoleFocusRing(colors.shellInk)),
              child: Text(
                messages.signOut,
                style: consoleLinkText(
                  _smallStyle(colors.shellInk),
                  colors.shellInk,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// How the last sign-out ended, above the form that follows it.
Widget? _signOutNotice(Identity identity, double width) => switch (identity) {
  SignedOut(confirmed: true) => _notice('You are signed out.', width),
  SignOutUnconfirmed() => _notice(
    'Correlia did not confirm the sign-out. Your session may still be active, and reloading the page may show you as signed in again.',
    width,
    warning: true,
  ),
  _ => null,
};

Widget _notice(String text, double width, {bool warning = false}) =>
    ConsoleStatusLine(
      key: const ValueKey('session-notice'),
      width: width,
      live: true,
      tone: warning ? ConsoleTone.warning : ConsoleTone.plain,
      warning: warning,
      child: Text(text),
    );

/// A form, below what the reader must know about their last sign-out.
final class _FormPage extends StatelessWidget {
  const _FormPage({
    required super.key,
    required this.session,
    required this.page,
  });
  final ConsoleSession session;
  final SignInPage page;

  @override
  Widget build(BuildContext context) => Material(
    color: ConsoleColors.of(context).ground,
    child: LayoutBuilder(
      builder: (context, constraints) => ListenableBuilder(
        listenable: session,
        builder: (context, page) => ConsoleTopAndRest(
          top: _signOutNotice(
            session.identity,
            consoleLayoutWidth(context, constraints.maxWidth),
          ),
          rest: page!,
        ),
        child: page,
      ),
    ),
  );
}

/// Takes the place of the lists while nobody is confirmed.
final class _WithoutLists extends StatelessWidget {
  const _WithoutLists({
    required this.title,
    required this.text,
    this.warning = false,
  });
  final String title, text;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    return Title(
      title: '$title · Correlia',
      color: colors.shell,
      child: Scaffold(
        backgroundColor: colors.surface,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final width = consoleLayoutWidth(context, constraints.maxWidth);
            final rail = width > _menuWidth;
            final brand = ColoredBox(
              color: colors.shell,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: rail ? 20 : 16),
                child: Align(
                  alignment: Alignment.topLeft,
                  heightFactor: rail ? null : 1,
                  child: _brand(colors),
                ),
              ),
            );
            return Flex(
              direction: rail ? Axis.horizontal : Axis.vertical,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (rail)
                  SizedBox(width: _railWidth(context), child: brand)
                else
                  brand,
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _notice(
                          text,
                          consoleLayoutWidth(context, constraints.maxWidth),
                          warning: warning,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Says why there is no list, and starts with the focus on that heading.
final class _Unavailable extends StatefulWidget {
  const _Unavailable({
    super.key,
    required this.width,
    required this.title,
    required this.body,
    required this.label,
    required this.onPressed,
    this.top,
  });
  final double width;
  final String title, body, label;

  /// The space above for a page that leaves the focus where it is.
  final double? top;
  final VoidCallback onPressed;

  @override
  State<_Unavailable> createState() => _UnavailableState();
}

final class _UnavailableState extends State<_Unavailable> {
  final _headingFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.top == null) _headingFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _headingFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
    color: ConsoleColors.of(context).surface,
    animationDuration: Duration.zero,
    child: SingleChildScrollView(
      child: ConsoleBlank(
        width: widget.width,
        headingFocus: widget.top == null ? _headingFocus : null,
        top: widget.top,
        title: widget.title,
        body: widget.body,
        action: ConsoleAction(
          width: widget.width,
          label: widget.label,
          onPressed: widget.onPressed,
        ),
      ),
    ),
  );
}
