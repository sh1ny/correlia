import 'dart:async';

import 'package:correlia_client/correlia_client.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsBinding, SemanticsHandle;
import 'package:flutter_web_plugins/url_strategy.dart';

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

  /// Whether this address belongs to a list, which needs a confirmed person.
  bool get isList => this == alerts || this == incidents;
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
          child: _ListEntry(
            app: app,
            session: session,
            route: _route,
            form: _form(context, SignInForm.signIn),
            onTab: (route) => _go(context, route),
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
    final route = _route;
    return _FormPage(
      // Moving between the two list addresses leaves the form as well.
      key: ValueKey(route),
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
    required this.form,
    required this.onTab,
  });
  final CorreliaApp app;
  final ConsoleSession session;
  final _ConsoleRoute route;
  final Widget form;
  final ValueChanged<_ConsoleRoute> onTab;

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
          onTab: widget.onTab,
        ),
        AccessRefused() => _Shell(
          route: widget.route,
          session: widget.session,
          onTab: widget.onTab,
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
    // Both controllers listen first, so they stop before the page changes.
    _access.addListener(_stopped);
    widget.session.addListener(_replaced);
    unawaited(_alerts.start());
    unawaited(_incidents.start());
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
    lists: (alerts: _alerts, incidents: _incidents),
    session: widget.session,
    onTab: widget.onTab,
  );
}

/// The console bar above both lists, or above the refusal without [lists].
final class _Shell extends StatelessWidget {
  const _Shell({
    required this.route,
    this.lists,
    required this.session,
    required this.onTab,
  });
  final _ConsoleRoute route;
  final ({AlertFeedController alerts, IncidentFeedController incidents})? lists;
  final ConsoleSession session;
  final ValueChanged<_ConsoleRoute> onTab;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    final messages = AppLocalizations.of(context);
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
                lists?.alerts,
                lists?.incidents,
                session,
              ]),
              builder: (context, _) {
                final phase = switch (lists) {
                  null => ConsolePhase.denied,
                  (:final alerts, incidents: _)
                      when route == _ConsoleRoute.alerts =>
                    alerts.phase,
                  (alerts: _, :final incidents) => incidents.phase,
                };
                final tabs = [
                  _tab(
                    context,
                    messages,
                    colors,
                    _ConsoleRoute.alerts,
                    switch (lists?.alerts) {
                      final alerts? when alerts.lastRead != null =>
                        alerts.alerts.length + alerts.omittedCount,
                      _ => null,
                    },
                    phone,
                  ),
                  _tab(
                    context,
                    messages,
                    colors,
                    _ConsoleRoute.incidents,
                    lists?.incidents.window?.openTotal,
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
                              phase.label,
                              baseStyle.merge(phaseStyle),
                            ) +
                            phaseIcon +
                            21 >
                        constraints.maxWidth - 2 * gutter;
                return ConsoleTopAndRest(
                  top: ColoredBox(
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
                                        children: [caption, state],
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
                                      if (!phone)
                                        for (final tab in tabs)
                                          Flexible(child: tab),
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
                                              state,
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
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final tab in tabs) Expanded(child: tab),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                  rest: switch (lists) {
                    null => _AccessDenied(
                      width: width,
                      onRetry: () => unawaited(session.check()),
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
                          child: IncidentListPage(
                            controller: incidents,
                          ),
                        ),
                      ],
                    ),
                  },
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
    AppLocalizations messages,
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
              semanticsLabel: count == null
                  ? null
                  : value == _ConsoleRoute.incidents
                  ? messages.incidentsLink(count)
                  : messages.alertsLink(count),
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
                          '  ${value == _ConsoleRoute.incidents ? messages.incidentsOpen(count) : messages.alertsFiring(count)}',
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
                _notice(text, width, warning: warning),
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
      semanticsLabel: AppLocalizations.of(
        context,
      ).signedInAs(person.email, person.role.name),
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
      child: Text(AppLocalizations.of(context).signOut),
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
