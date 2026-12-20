import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsBinding, SemanticsHandle;
import 'package:flutter_web_plugins/url_strategy.dart';

import 'client.dart';
import 'src/alert_feed_controller.dart';
import 'src/alert_list_page.dart';
import 'src/browser_parts.dart';
import 'src/console_api.dart';
import 'src/console_client.dart';
import 'src/console_connection.dart';
import 'src/console_foundation.dart';
import 'src/console_glyph.dart';
import 'src/console_session.dart';
import 'src/console_source_ids.dart';
import 'src/incident_feed_controller.dart';
import 'src/incident_list_page.dart';
import 'src/session_apis.dart';
import 'src/sign_in_pages.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  usePathUrlStrategy();
  await initializeClient();
  runApp(const CorreliaApp());
}

/// Root widget of the Correlia operator console.
class CorreliaApp extends StatefulWidget {
  /// Uses the browser and the generated client unless tests give fakes.
  const CorreliaApp({
    super.key,
    this.alertsApi,
    this.incidentsApi,
    this.sessionApi,
    this.signInApi,
    this.storage,
    this.routeInformationProvider,
    this.clock,
    this.timerFactory,
  });
  final ConsoleApi? alertsApi;
  final IncidentConsoleApi? incidentsApi;
  final SessionApi? sessionApi;
  final SignInApi? signInApi;
  final ConsoleStorage? storage;
  final RouteInformationProvider? routeInformationProvider;
  final DateTime Function()? clock;
  final TimerFactory? timerFactory;

  @override
  State<CorreliaApp> createState() => _CorreliaAppState();
}

/// The lists of one session generation, made when a person is signed in
/// and disposed as soon as that generation ends.
final class _Lists {
  _Lists(this.generation, this.alerts, this.incidents, this.denied, this.ids);
  final int generation;
  final AlertFeedController alerts;
  final IncidentFeedController incidents;
  final ValueNotifier<bool> denied;
  final ConsoleSourceIds ids;

  void dispose() {
    alerts.dispose();
    incidents.dispose();
    denied.dispose();
    ids.dispose();
  }
}

class _CorreliaAppState extends State<CorreliaApp> {
  late final ConsoleSession _session;
  late final ConsoleApi _alertsApi;
  late final IncidentConsoleApi _incidentsApi;
  late final SignInApi _signInApi;
  late final _ConsoleRouter _router;
  _Lists? _lists;
  SemanticsHandle? _semantics;

  @override
  void initState() {
    super.initState();
    // Expose the web console to assistive technology on first load.
    if (kIsWeb) _semantics = SemanticsBinding.instance.ensureSemantics();
    final ConsoleClient? server = widget.sessionApi == null ? connection : null;
    _session = ConsoleSession(
      api: widget.sessionApi ?? ServerSessionApi(server!),
      storage: widget.storage ?? browserStorage(),
      clock: widget.clock,
      timerFactory: widget.timerFactory,
    );
    String handle() => _session.handle ?? '';
    server?.handle = () => _session.handle;
    _alertsApi =
        widget.alertsApi ??
        ServerConsoleApi(() => server!.client, sessionHandle: handle);
    _incidentsApi =
        widget.incidentsApi ??
        ServerIncidentConsoleApi(() => server!.client, sessionHandle: handle);
    _signInApi = widget.signInApi ?? ServerSignInApi(() => server!.client);
    _router = _ConsoleRouter(this);
    _session
      ..onResumeLists = () {
        _lists?.alerts.resume();
        _lists?.incidents.resume();
      }
      ..onHoldLists = () {
        _lists?.alerts.hold();
        _lists?.incidents.hold();
      }
      ..addListener(_sessionChanged);
    if (widget.storage == null) watchPageResume(_session.resumed);
    _session.start();
    _sessionChanged();
  }

  void _sessionChanged() {
    final generation = switch (_session.access) {
      AccessSignedIn(:final generation) => generation,
      _ => null,
    };
    if (_lists?.generation != generation) {
      // A new generation drops every list of the old one at once.
      _lists?.dispose();
      _lists = null;
      if (generation != null) _lists = _openLists(generation);
    }
    _router.sessionChanged();
  }

  _Lists _openLists(int generation) {
    final gate = SessionGate(_session, generation);
    final denied = ValueNotifier(false);
    final ids = ConsoleSourceIds();
    final lists = _Lists(
      generation,
      AlertFeedController(
        api: GatedConsoleApi(_alertsApi, gate),
        clock: widget.clock,
        timerFactory: widget.timerFactory,
        access: denied,
        sourceIds: ids,
      ),
      IncidentFeedController(
        api: GatedIncidentConsoleApi(_incidentsApi, gate),
        clock: widget.clock,
        timerFactory: widget.timerFactory,
        access: denied,
        sourceIds: ids,
      ),
      denied,
      ids,
    );
    unawaited(lists.alerts.start());
    unawaited(lists.incidents.start());
    return lists;
  }

  @override
  void dispose() {
    _session.removeListener(_sessionChanged);
    _router.dispose();
    _lists?.dispose();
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
  alerts,
  incidents;

  String get title => this == alerts ? 'Alerts' : 'Incidents';
}

/// Where the browser is: a console page, or one of the two pages open
/// without a session.
sealed class _Place {
  const _Place();
}

final class _ConsolePlace extends _Place {
  const _ConsolePlace(this.route, {this.known = true});
  final _ConsoleRoute route;

  /// False for an address the console does not know, shown as Alerts: it
  /// is never kept as the page to return to after sign-in.
  final bool known;
}

final class _SignInPlace extends _Place {
  const _SignInPlace([this.next]);

  /// The console page to show after sign-in; only a known page is kept.
  final _ConsoleRoute? next;
}

final class _FirstAdminPlace extends _Place {
  const _FirstAdminPlace();
}

_ConsoleRoute? _knownPage(String? path) => switch (path) {
  '/alerts' => _ConsoleRoute.alerts,
  '/incidents' => _ConsoleRoute.incidents,
  _ => null,
};

final class _ConsoleParser extends RouteInformationParser<_Place> {
  const _ConsoleParser();
  @override
  Future<_Place> parseRouteInformation(RouteInformation routeInformation) {
    final uri = routeInformation.uri;
    return SynchronousFuture(switch (uri.path) {
      '/sign-in' => _SignInPlace(_knownPage(uri.queryParameters['next'])),
      '/first-admin' => const _FirstAdminPlace(),
      '/incidents' => const _ConsolePlace(_ConsoleRoute.incidents),
      '/alerts' => const _ConsolePlace(_ConsoleRoute.alerts),
      _ => const _ConsolePlace(_ConsoleRoute.alerts, known: false),
    });
  }

  @override
  RouteInformation restoreRouteInformation(_Place configuration) =>
      RouteInformation(
        uri: switch (configuration) {
          _ConsolePlace(:final route) => Uri(path: '/${route.name}'),
          _SignInPlace(next: final next?) => Uri(
            path: '/sign-in',
            queryParameters: {'next': '/${next.name}'},
          ),
          _SignInPlace() => Uri(path: '/sign-in'),
          _FirstAdminPlace() => Uri(path: '/first-admin'),
        },
      );
}

final class _ConsoleRouter extends RouterDelegate<_Place> with ChangeNotifier {
  _ConsoleRouter(this.app);
  final _CorreliaAppState app;
  final _navigator = GlobalKey<NavigatorState>();
  _Place _place = const _ConsolePlace(_ConsoleRoute.alerts);
  bool _signingOut = false;

  /// Set by "Use another address" on the denied page, which opens
  /// `/sign-in` whatever page was asked for (CS2d).
  bool _otherAddress = false;

  ConsoleSession get session => app._session;

  @override
  _Place get currentConfiguration => _place;

  @override
  Future<void> setNewRoutePath(_Place configuration) {
    _place = configuration;
    _settle();
    return SynchronousFuture<void>(null);
  }

  @override
  Future<bool> popRoute() => SynchronousFuture(false);

  /// Moves the place to fit the session, replacing the history entry.
  void sessionChanged() {
    final before = _place;
    _settle();
    final context = _navigator.currentContext;
    if (context != null && !identical(before, _place)) {
      Router.neglect(context, notifyListeners);
    } else {
      notifyListeners();
    }
  }

  void _settle() {
    switch ((session.access, _place)) {
      case (AccessSignedIn(), _SignInPlace(:final next)):
        _place = _ConsolePlace(next ?? _ConsoleRoute.incidents);
      case (AccessSignedIn(), _FirstAdminPlace()):
        _place = const _ConsolePlace(_ConsoleRoute.incidents);
      case (AccessSignedOut(), _ConsolePlace(:final route, :final known)):
        _place = _SignInPlace(_signingOut || !known ? null : route);
      case (AccessSignedOut(), _FirstAdminPlace()) when _otherAddress:
        _place = const _SignInPlace();
      // A notice about this tab's own session, or blocked storage, shows on
      // the sign-in page. An earlier page's sign-out that is still being
      // retried does not concern the setup form, which keeps its fields.
      case (
        AccessSignedOut(stoppedFor: _?) ||
            AccessSignedOut(notice: SessionNotice.storageBlocked),
        _FirstAdminPlace(),
      ):
        _place = const _SignInPlace();
      case _:
        break;
    }
    _signingOut = false;
    _otherAddress = false;
  }

  void _useAnotherAddress() {
    _otherAddress = true;
    session.useAnotherAddress();
  }

  void _signOut() {
    _signingOut = true;
    session.signOut();
  }

  void _go(_Place place) {
    final context = _navigator.currentContext;
    void move() {
      _place = place;
      notifyListeners();
    }

    if (context == null) {
      move();
    } else {
      Router.navigate(context, move);
    }
  }

  Widget _page() {
    final access = session.access;
    final place = _place;
    return switch (access) {
      AccessChecking() => const _Checking(),
      AccessUnreachable(:final offline) => _IdentityProblem(
        offline: offline,
        onRetry: session.retryIdentity,
      ),
      AccessDenied() => _IdentityDenied(
        onRetry: session.retryIdentity,
        onOtherAddress: _useAnotherAddress,
      ),
      AccessSignedOut(:final notice) => switch (place) {
        _FirstAdminPlace() => Title(
          title: 'Create the first admin · Correlia',
          color: ConsoleColors.of(_navigator.currentContext!).shell,
          child: FirstAdminPage(
            api: app._signInApi,
            onEntered: session.entered,
            checkSignedIn: session.confirmEntry,
            onOpenSignIn: () => _go(const _SignInPlace()),
            onTyping: (typing) => session.typing = typing,
          ),
        ),
        // One form for every notice: a notice that changes while the person
        // types keeps what they typed and the step they are on (CS9i).
        _ => SignInPage(
          key: const ValueKey('sign-in'),
          api: app._signInApi,
          onEntered: session.entered,
          checkSignedIn: session.confirmEntry,
          notice: notice?.text,
          onTyping: (typing) => session.typing = typing,
        ),
      },
      // Each generation gets its own shell, so a replaced session keeps
      // none of the previous one's page state, such as a filter.
      AccessSignedIn(:final person, :final generation) => _Shell(
        key: ValueKey(('shell', generation)),
        route: switch (place) {
          _ConsolePlace(:final route) => route,
          _ => _ConsoleRoute.incidents,
        },
        person: person,
        lists: app._lists!,
        notice: access.notice,
        onSignOut: _signOut,
        onTab: (route) {
          if (place case _ConsolePlace(
            route: final current,
          ) when current == route) {
            return;
          }
          _go(_ConsolePlace(route));
        },
      ),
    };
  }

  @override
  Widget build(BuildContext context) => Navigator(
    key: _navigator,
    pages: [
      MaterialPage<void>(
        key: const ValueKey('console-shell'),
        child: Builder(builder: (context) => _page()),
      ),
    ],
    onDidRemovePage: (_) {},
  );
}

/// The blank page while the console asks who is signed in.
final class _Checking extends StatelessWidget {
  const _Checking();

  @override
  Widget build(BuildContext context) =>
      Scaffold(backgroundColor: ConsoleColors.of(context).ground);
}

/// The identity check got no answer, or a server failure: not a sign-out.
final class _IdentityProblem extends StatelessWidget {
  const _IdentityProblem({required this.offline, required this.onRetry});
  final bool offline;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => _StandalonePage(
    builder: (width, heading) => ConsoleBlank(
      width: width,
      headingFocus: heading,
      title: offline ? 'Correlia cannot be reached' : 'Correlia did not answer',
      body: offline
          ? 'The console cannot reach the server. It tries again by itself.'
          : 'The server reported an error. The console tries again by itself.',
      action: ConsoleAction(width: width, label: 'Try now', onPressed: onRetry),
    ),
  );
}

/// `whoAmI` answered HTTP 403: the account cannot use the console.
final class _IdentityDenied extends StatelessWidget {
  const _IdentityDenied({required this.onRetry, required this.onOtherAddress});
  final VoidCallback onRetry;
  final VoidCallback onOtherAddress;

  @override
  Widget build(BuildContext context) => _StandalonePage(
    focusHeading: true,
    builder: (width, heading) => ConsoleBlank(
      width: width,
      headingFocus: heading,
      title: _deniedTitle,
      body: _deniedBody,
      action: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          ConsoleAction(width: width, label: 'Try again', onPressed: onRetry),
          ConsoleAction(
            width: width,
            label: 'Use another address',
            onPressed: onOtherAddress,
          ),
        ],
      ),
    ),
  );
}

const _deniedTitle = 'Your account cannot use the console';
const _deniedBody =
    'Ask an admin of your Correlia to check your role, then try again.';

/// A page outside the console frame, with one blank state.
final class _StandalonePage extends StatefulWidget {
  const _StandalonePage({required this.builder, this.focusHeading = false});
  final Widget Function(double width, FocusNode heading) builder;
  final bool focusHeading;

  @override
  State<_StandalonePage> createState() => _StandalonePageState();
}

final class _StandalonePageState extends State<_StandalonePage> {
  final _heading = FocusNode();

  @override
  void initState() {
    super.initState();
    if (widget.focusHeading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _heading.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _heading.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Title(
    title: 'Correlia',
    color: ConsoleColors.of(context).shell,
    child: Scaffold(
      backgroundColor: ConsoleColors.of(context).surface,
      body: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          child: widget.builder(
            consoleLayoutWidth(context, constraints.maxWidth),
            _heading,
          ),
        ),
      ),
    ),
  );
}

final class _Shell extends StatelessWidget {
  const _Shell({
    super.key,
    required this.route,
    required this.person,
    required this.lists,
    required this.onSignOut,
    required this.onTab,
    this.notice,
  });
  final _ConsoleRoute route;
  final SignedInPerson person;
  final _Lists lists;
  final VoidCallback onSignOut;
  final ValueChanged<_ConsoleRoute> onTab;
  final SessionNotice? notice;

  AlertFeedController get alerts => lists.alerts;
  IncidentFeedController get incidents => lists.incidents;
  ValueNotifier<bool> get denied => lists.denied;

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
              listenable: Listenable.merge([alerts, incidents, denied]),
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
                  style: TextStyle(
                    color: colors.shellInk,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.17,
                  ),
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
                  key: const ValueKey('connection-state'),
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
                final development =
                    '${person.email} · ${_roleName(person.role)}';
                // On a phone the address gives way to an ellipsis, so the
                // bar keeps one row as the design's phone header does; the
                // role and the whole text stay.
                // On a phone the address gives way to an ellipsis, so the
                // bar keeps one row as the design's phone header does; the
                // role and the whole text stay.
                final dev = phone
                    ? Semantics(
                        key: const ValueKey('signed-in-person'),
                        label: development,
                        child: ExcludeSemantics(
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  person.email,
                                  style: devStyle,
                                  softWrap: false,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Text(
                                ' · ${_roleName(person.role)}',
                                style: devStyle,
                                softWrap: false,
                              ),
                            ],
                          ),
                        ),
                      )
                    : Text(
                        development,
                        key: const ValueKey('signed-in-person'),
                        style: devStyle,
                        softWrap: false,
                      );
                final signOut = TextButton(
                  key: const ValueKey('sign-out'),
                  onPressed: onSignOut,
                  style: TextButton.styleFrom(
                    foregroundColor: colors.shellInk,
                    minimumSize: Size(0, phone ? 44 : 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    textStyle: devStyle,
                  ),
                  child: const Text('Sign out'),
                );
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
                              ' · ${_roleName(person.role)}',
                              baseStyle.merge(devStyle),
                            ) +
                            // The shortest address shown before an ellipsis.
                            consoleTextWidth(
                              context,
                              'ada@ex…',
                              baseStyle.merge(devStyle),
                            ) +
                            consoleTextWidth(
                              context,
                              phase.label,
                              baseStyle.merge(phaseStyle),
                            ) +
                            consoleTextWidth(
                              context,
                              'Sign out',
                              baseStyle.merge(devStyle),
                            ) +
                            phaseIcon +
                            65 >
                        constraints.maxWidth - 2 * gutter;
                return Column(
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
                                          children: [
                                            caption,
                                            Wrap(
                                              spacing: 8,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [dev, signOut],
                                            ),
                                            state,
                                          ],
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
                                        if (phone)
                                          Expanded(
                                            child: Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.end,
                                              spacing: 14,
                                              children: [
                                                Flexible(child: dev),
                                                signOut,
                                                state,
                                              ],
                                            ),
                                          )
                                        else
                                          Expanded(
                                            child: Align(
                                              alignment: Alignment.centerRight,
                                              child: Wrap(
                                                spacing: phone ? 14 : 20,
                                                alignment: WrapAlignment.end,
                                                crossAxisAlignment:
                                                    WrapCrossAlignment.center,
                                                children: [dev, signOut, state],
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                            ),
                          ),
                          if (phone)
                            IntrinsicHeight(
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (final tab in tabs) Expanded(child: tab),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (notice case final notice?) _SessionNote(notice.text),
                    Expanded(
                      child: locked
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
                    ),
                  ],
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
        title: _deniedTitle,
        body: _deniedBody,
        action: ConsoleAction(
          width: widget.width,
          label: 'Try again',
          onPressed: widget.onRetry,
        ),
      ),
    ),
  );
}

String _roleName(String role) =>
    role.isEmpty ? role : role[0].toUpperCase() + role.substring(1);

/// A note about an earlier session, above the lists.
final class _SessionNote extends StatelessWidget {
  const _SessionNote(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    return Semantics(
      container: true,
      liveRegion: true,
      child: ColoredBox(
        color: colors.warnGround,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Text(text, style: TextStyle(color: colors.warnInk)),
        ),
      ),
    );
  }
}
