import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsBinding, SemanticsHandle;
import 'package:flutter_web_plugins/url_strategy.dart';

import 'client.dart';
import 'src/alert_feed_controller.dart';
import 'src/alert_list_page.dart';
import 'src/console_api.dart';
import 'src/console_connection.dart';
import 'src/console_foundation.dart';
import 'src/console_glyph.dart';
import 'src/console_session.dart';
import 'src/console_source_ids.dart';
import 'src/incident_feed_controller.dart';
import 'src/incident_list_page.dart';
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
    this.timerFactory,
  });
  final ConsoleApi? alertsApi;
  final IncidentConsoleApi? incidentsApi;
  final SessionApi? sessionApi;
  final RouteInformationProvider? routeInformationProvider;
  final DateTime Function()? clock;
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

final class _ConsoleParser extends RouteInformationParser<_ConsoleRoute> {
  const _ConsoleParser();
  @override
  Future<_ConsoleRoute> parseRouteInformation(
    RouteInformation routeInformation,
  ) => SynchronousFuture(
    _ConsoleRoute.values.firstWhere(
      (route) => route.path == routeInformation.uri.path,
      orElse: () => _ConsoleRoute.alerts,
    ),
  );
  @override
  RouteInformation restoreRouteInformation(_ConsoleRoute configuration) =>
      RouteInformation(uri: Uri(path: configuration.path));
}

final class _ConsoleRouter extends RouterDelegate<_ConsoleRoute>
    with ChangeNotifier {
  _ConsoleRouter(this.session, this.app);
  final ConsoleSession session;
  final CorreliaApp app;
  var _route = _ConsoleRoute.alerts;

  @override
  _ConsoleRoute get currentConfiguration => _route;

  @override
  Future<void> setNewRoutePath(_ConsoleRoute configuration) {
    _route = configuration;
    return SynchronousFuture<void>(null);
  }

  @override
  Future<bool> popRoute() => SynchronousFuture(false);

  void _go(BuildContext context, _ConsoleRoute route) {
    if (route == _route) return;
    Router.navigate(context, () {
      _route = route;
      notifyListeners();
    });
  }

  @override
  Widget build(BuildContext context) => Navigator(
    pages: [
      switch (_route) {
        _ConsoleRoute.alerts || _ConsoleRoute.incidents => _InstantPage(
          key: const ValueKey('console-shell'),
          child: ListenableBuilder(
            listenable: session,
            builder: (context, _) => session.identity is SigningOut
                ? const _SigningOut()
                : _Lists(
                    key: ValueKey(session.listEpoch),
                    app: app,
                    session: session,
                    route: _route,
                    onTab: (route) => _go(context, route),
                  ),
          ),
        ),
        _ConsoleRoute.signIn => _form(context, _route, SignInForm.signIn),
        _ConsoleRoute.firstAdmin => _form(
          context,
          _route,
          SignInForm.firstAdmin,
        ),
      },
    ],
    onDidRemovePage: (_) {},
  );

  Page<void> _form(
    BuildContext context,
    _ConsoleRoute route,
    SignInForm form,
  ) => _InstantPage(
    key: ValueKey(form),
    child: _FormPage(
      session: session,
      page: SignInPage(
        form: form,
        session: session,
        onEntered: () {
          // Back changes the route a frame before this page goes away.
          if (_route == route) _go(context, _ConsoleRoute.incidents);
        },
        onCheck: () {
          _go(context, _ConsoleRoute.incidents);
          unawaited(session.check());
        },
        onSignIn: () => _go(context, _ConsoleRoute.signIn),
      ),
    ),
  );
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

/// Owns both live lists and everything they remember about the reader.
final class _Lists extends StatefulWidget {
  const _Lists({
    super.key,
    required this.app,
    required this.session,
    required this.route,
    required this.onTab,
  });
  final CorreliaApp app;
  final ConsoleSession session;
  final _ConsoleRoute route;
  final ValueChanged<_ConsoleRoute> onTab;

  @override
  State<_Lists> createState() => _ListsState();
}

final class _ListsState extends State<_Lists> {
  final _denied = ValueNotifier(false);
  final _sourceIds = ConsoleSourceIds();
  late final AlertFeedController _alerts;
  late final IncidentFeedController _incidents;

  @override
  void initState() {
    super.initState();
    final app = widget.app;
    _alerts = AlertFeedController(
      api: app.alertsApi ?? ServerConsoleApi(client),
      clock: app.clock,
      timerFactory: app.timerFactory,
      access: _denied,
      sourceIds: _sourceIds,
    );
    _incidents = IncidentFeedController(
      api: app.incidentsApi ?? ServerIncidentConsoleApi(client),
      clock: app.clock,
      timerFactory: app.timerFactory,
      access: _denied,
      sourceIds: _sourceIds,
    );
    unawaited(_alerts.start());
    unawaited(_incidents.start());
  }

  @override
  void dispose() {
    _alerts.dispose();
    _incidents.dispose();
    _sourceIds.dispose();
    _denied.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Shell(
    route: widget.route,
    alerts: _alerts,
    incidents: _incidents,
    denied: _denied,
    session: widget.session,
    onTab: widget.onTab,
  );
}

final class _Shell extends StatelessWidget {
  const _Shell({
    required this.route,
    required this.alerts,
    required this.incidents,
    required this.denied,
    required this.session,
    required this.onTab,
  });
  final _ConsoleRoute route;
  final AlertFeedController alerts;
  final IncidentFeedController incidents;
  final ValueNotifier<bool> denied;
  final ConsoleSession session;
  final ValueChanged<_ConsoleRoute> onTab;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    return Title(
      title: '${route.title} · Correlia',
      color: colors.shell,
      child: Scaffold(
        body: LayoutBuilder(
          builder: (context, constraints) {
            final width = consoleLayoutWidth(context, constraints.maxWidth);
            final gutter = consoleMargin(width);
            final phone = width < 700;
            return ListenableBuilder(
              listenable: Listenable.merge([
                alerts,
                incidents,
                denied,
                session,
              ]),
              builder: (context, _) {
                final locked = denied.value;
                final phase = locked
                    ? ConsolePhase.denied
                    : route == _ConsoleRoute.alerts
                    ? (alerts.heldDelay ? ConsolePhase.delayed : alerts.phase)
                    : incidents.phase;
                final tabs = [
                  _tab(
                    context,
                    colors,
                    _ConsoleRoute.alerts,
                    locked || alerts.lastRead == null
                        ? null
                        : alerts.alerts.length + alerts.omittedCount,
                    phone,
                  ),
                  _tab(
                    context,
                    colors,
                    _ConsoleRoute.incidents,
                    locked ? null : incidents.window?.openTotal,
                    phone,
                  ),
                ];
                final caption = Text(
                  'Correlia',
                  style: _captionStyle(colors),
                );
                final phaseStyle = TextStyle(
                  color: colors.shellInk,
                  fontSize: 15,
                );
                final devStyle = TextStyle(
                  color: colors.shellMuted,
                  fontSize: phone ? 14 : 15,
                );
                final state = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (phase.warns || phase == ConsolePhase.delayed)
                      ConsoleWarning(color: colors.shellInk)
                    else
                      ExcludeSemantics(
                        child: ConsoleGlyph(
                          phase == ConsolePhase.live
                              ? ConsoleSymbol.live
                              : ConsoleSymbol.connecting,
                          color: colors.shellInk,
                        ),
                      ),
                    const SizedBox(width: 7),
                    Text(phase.label, style: phaseStyle, softWrap: false),
                  ],
                );
                final person = switch (session.identity) {
                  SignedIn(:final person) => _Person(
                    person,
                    width: width,
                    onSignOut: () => unawaited(session.signOut()),
                  ),
                  _ => null,
                };
                const development = 'Development only';
                final dev = Text(development, style: devStyle, softWrap: false);
                final baseStyle = Theme.of(context).textTheme.bodyMedium!;
                final phaseIcon = MediaQuery.textScalerOf(context).scale(
                  phase.warns || phase == ConsolePhase.delayed ? 16 : 8,
                );
                final separate =
                    phone &&
                    consoleTextWidth(
                              context,
                              'Correlia',
                              baseStyle.merge(caption.style),
                            ) +
                            consoleTextWidth(
                              context,
                              development,
                              baseStyle.merge(devStyle),
                            ) +
                            consoleTextWidth(
                              context,
                              phase.label,
                              baseStyle.merge(phaseStyle),
                            ) +
                            phaseIcon +
                            35 >
                        constraints.maxWidth - 2 * gutter;
                return ConsoleTopAndRest(
                  top: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ColoredBox(
                        color: colors.shell,
                        child: Column(
                          children: [
                            Padding(
                              padding: EdgeInsets.symmetric(horizontal: gutter),
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  minHeight: phone ? 44 : 48,
                                ),
                                child: separate
                                    ? Padding(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 8,
                                        ),
                                        child: Align(
                                          alignment: Alignment.centerLeft,
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            spacing: 6,
                                            children: [caption, dev, state],
                                          ),
                                        ),
                                      )
                                    : Row(
                                        children: [
                                          Padding(
                                            padding: EdgeInsets.only(
                                              right: phone ? 14 : 32,
                                            ),
                                            child: caption,
                                          ),
                                          if (!phone) ...tabs,
                                          Expanded(
                                            child: Align(
                                              alignment: Alignment.centerRight,
                                              child: Wrap(
                                                spacing: phone ? 14 : 20,
                                                runSpacing: 4,
                                                alignment: WrapAlignment.end,
                                                crossAxisAlignment:
                                                    WrapCrossAlignment.center,
                                                children: [
                                                  if (!phone) ?person,
                                                  Wrap(
                                                    spacing: phone ? 14 : 20,
                                                    runSpacing: 4,
                                                    alignment:
                                                        WrapAlignment.end,
                                                    crossAxisAlignment:
                                                        WrapCrossAlignment
                                                            .center,
                                                    children: [dev, state],
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                            ),
                            if (phone && person != null)
                              Padding(
                                padding: EdgeInsets.fromLTRB(
                                  gutter,
                                  0,
                                  gutter,
                                  8,
                                ),
                                child: person,
                              ),
                            if (phone)
                              IntrinsicHeight(
                                child: Row(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    for (final tab in tabs)
                                      Expanded(child: tab),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (!locked || session.identity is SignOutUnconfirmed)
                        ?_sessionNotice(session.identity, width),
                    ],
                  ),
                  rest: locked
                      ? _AccessDenied(
                          width: width,
                          onRetry: () => denied.value = false,
                        )
                      : IndexedStack(
                          index: route.index,
                          sizing: StackFit.expand,
                          children: [
                            ExcludeFocus(
                              excluding: route != _ConsoleRoute.alerts,
                              child: AlertListPage(controller: alerts),
                            ),
                            ExcludeFocus(
                              excluding: route != _ConsoleRoute.incidents,
                              child: IncidentListPage(
                                controller: incidents,
                              ),
                            ),
                          ],
                        ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _tab(
    BuildContext context,
    ConsoleColors colors,
    _ConsoleRoute value,
    int? count,
    bool phone,
  ) => Semantics(
    selected: value == route,
    child: ConstrainedBox(
      constraints: BoxConstraints(minHeight: phone ? 46 : 48),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: value == route ? colors.shellActive : null,
        ),
        position: DecorationPosition.background,
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                width: 3,
                color: value == route ? colors.shellInk : Colors.transparent,
              ),
            ),
          ),
          child: TextButton(
            key: ValueKey('tab-${value.name}'),
            onPressed: () => onTab(value),
            style: TextButton.styleFrom(
              foregroundColor: value == route
                  ? colors.shellInk
                  : colors.shellMuted,
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.standard,
              textStyle: Theme.of(context).textTheme.bodyMedium,
              padding: EdgeInsets.symmetric(horizontal: phone ? 8 : 16),
              shape: const RoundedRectangleBorder(),
            ),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: value.title,
                    style: TextStyle(
                      fontWeight: value == route ? FontWeight.w600 : null,
                    ),
                  ),
                  if (count != null)
                    TextSpan(
                      text:
                          '  ${consoleCount(count)}${value == _ConsoleRoute.incidents ? ' open' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.w400),
                    ),
                ],
              ),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    ),
  );
}

/// What the reader must know about a session that is not simply on or off.
Widget? _sessionNotice(Identity identity, double width) {
  final (text, tone) = switch (identity) {
    SignedOut(confirmed: true) => ('You are signed out.', ConsoleTone.plain),
    SignOutUnconfirmed() => (
      'Correlia did not confirm the sign-out. Your session may still be active, and reloading the page may show you as signed in again.',
      ConsoleTone.warning,
    ),
    UnknownIdentity() => (
      'Correlia could not check who is signed in. Reload the page to check again.',
      ConsoleTone.warning,
    ),
    SignedOut() || CheckingIdentity() || SignedIn() || SigningOut() => (
      null,
      ConsoleTone.plain,
    ),
  };
  return text == null
      ? null
      : ConsoleStatusLine(
          key: const ValueKey('session-notice'),
          width: width,
          live: true,
          tone: tone,
          warning: tone == ConsoleTone.warning,
          child: Text(text),
        );
}

/// A form, below the warning about a sign-out that the reader went Back from.
final class _FormPage extends StatelessWidget {
  const _FormPage({required this.session, required this.page});
  final ConsoleSession session;
  final SignInPage page;

  @override
  Widget build(BuildContext context) => Material(
    color: ConsoleColors.of(context).ground,
    child: LayoutBuilder(
      builder: (context, constraints) => ListenableBuilder(
        listenable: session,
        builder: (context, page) => ConsoleTopAndRest(
          top: switch (session.identity) {
            final SignOutUnconfirmed identity => _sessionNotice(
              identity,
              consoleLayoutWidth(context, constraints.maxWidth),
            ),
            _ => null,
          },
          rest: page!,
        ),
        child: page,
      ),
    ),
  );
}

/// Replaces the lists until the server answers a sign-out.
final class _SigningOut extends StatelessWidget {
  const _SigningOut();

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    return Title(
      title: 'Signing out · Correlia',
      color: colors.shell,
      child: Scaffold(
        body: LayoutBuilder(
          builder: (context, constraints) {
            final width = consoleLayoutWidth(context, constraints.maxWidth);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  color: colors.shell,
                  constraints: BoxConstraints(minHeight: width < 700 ? 44 : 48),
                  padding: EdgeInsets.symmetric(
                    horizontal: consoleMargin(width),
                  ),
                  alignment: AlignmentDirectional.centerStart,
                  child: Text('Correlia', style: _captionStyle(colors)),
                ),
                ConsoleStatusLine(
                  width: width,
                  live: true,
                  child: const Text('Signing out'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

TextStyle _captionStyle(ConsoleColors colors) => TextStyle(
  color: colors.shellInk,
  fontSize: 17,
  fontWeight: FontWeight.w700,
  letterSpacing: -.17,
);

/// Who the server says uses this browser, with the way to end the session.
final class _Person extends StatelessWidget {
  const _Person(this.person, {required this.width, required this.onSignOut});
  final CurrentPerson person;
  final double width;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    final role = switch (person.role) {
      PersonRole.viewer => 'viewer',
      PersonRole.incidentOperator => 'operator',
      PersonRole.admin => 'admin',
    };
    final colors = ConsoleColors.of(context);
    final phone = width < 700;
    final name = Text(
      '${person.email} · $role',
      key: const ValueKey('person'),
      semanticsLabel: 'Signed in as ${person.email}, $role',
      style: TextStyle(color: colors.shellInk, fontSize: phone ? 14 : 15),
    );
    // A very long address scrolls, so that the lists keep most of the page.
    final line = ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height / 4,
      ),
      child: SingleChildScrollView(child: name),
    );
    final signOut = OutlinedButton(
      onPressed: onSignOut,
      style: OutlinedButton.styleFrom(
        minimumSize: Size(0, phone ? 44 : 32),
        foregroundColor: colors.shellInk,
        backgroundColor: colors.shell,
        side: BorderSide(color: colors.shellMuted),
      ),
      child: const Text('Sign out'),
    );
    return phone
        ? Row(
            spacing: 12,
            children: [
              Expanded(child: line),
              signOut,
            ],
          )
        : Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.end,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [line, signOut],
          );
  }
}

final class _AccessDenied extends StatefulWidget {
  const _AccessDenied({required this.width, required this.onRetry});
  final double width;
  final VoidCallback onRetry;

  @override
  State<_AccessDenied> createState() => _AccessDeniedState();
}

final class _AccessDeniedState extends State<_AccessDenied> {
  final _headingFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _headingFocus.requestFocus();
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
        headingFocus: _headingFocus,
        title: 'This console does not have access',
        body:
            'Correlia answers this console only on the computer that runs the server, and only in development or test mode. Open it there, using the address from your setup instructions. Signing in does not change this.',
        action: ConsoleAction(
          width: widget.width,
          label: 'Try again',
          onPressed: widget.onRetry,
        ),
      ),
    ),
  );
}
