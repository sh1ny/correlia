import 'dart:async';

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
import 'src/console_source_ids.dart';
import 'src/incident_feed_controller.dart';
import 'src/incident_list_page.dart';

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
    this.routeInformationProvider,
    this.clock,
    this.timerFactory,
  });
  final ConsoleApi? alertsApi;
  final IncidentConsoleApi? incidentsApi;
  final RouteInformationProvider? routeInformationProvider;
  final DateTime Function()? clock;
  final TimerFactory? timerFactory;

  @override
  State<CorreliaApp> createState() => _CorreliaAppState();
}

class _CorreliaAppState extends State<CorreliaApp> {
  final _denied = ValueNotifier(false);
  final _sourceIds = ConsoleSourceIds();
  late final AlertFeedController _alerts;
  late final IncidentFeedController _incidents;
  late final _ConsoleRouter _router;
  SemanticsHandle? _semantics;

  @override
  void initState() {
    super.initState();
    // Expose the web console to assistive technology on first load.
    if (kIsWeb) _semantics = SemanticsBinding.instance.ensureSemantics();
    _alerts = AlertFeedController(
      api: widget.alertsApi ?? ServerConsoleApi(client),
      clock: widget.clock,
      timerFactory: widget.timerFactory,
      access: _denied,
      sourceIds: _sourceIds,
    );
    _incidents = IncidentFeedController(
      api: widget.incidentsApi ?? ServerIncidentConsoleApi(client),
      clock: widget.clock,
      timerFactory: widget.timerFactory,
      access: _denied,
      sourceIds: _sourceIds,
    );
    _router = _ConsoleRouter(_alerts, _incidents, _denied);
    unawaited(_alerts.start());
    unawaited(_incidents.start());
  }

  @override
  void dispose() {
    _router.dispose();
    _alerts.dispose();
    _incidents.dispose();
    _sourceIds.dispose();
    _denied.dispose();
    _semantics?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'Correlia',
    theme: consoleTheme(Brightness.light),
    darkTheme: consoleTheme(Brightness.dark),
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

final class _ConsoleParser extends RouteInformationParser<_ConsoleRoute> {
  const _ConsoleParser();
  @override
  Future<_ConsoleRoute> parseRouteInformation(
    RouteInformation routeInformation,
  ) => SynchronousFuture(
    routeInformation.uri.path == '/incidents'
        ? _ConsoleRoute.incidents
        : _ConsoleRoute.alerts,
  );
  @override
  RouteInformation restoreRouteInformation(_ConsoleRoute configuration) =>
      RouteInformation(uri: Uri(path: '/${configuration.name}'));
}

final class _ConsoleRouter extends RouterDelegate<_ConsoleRoute>
    with ChangeNotifier {
  _ConsoleRouter(this.alerts, this.incidents, this.denied);
  final AlertFeedController alerts;
  final IncidentFeedController incidents;
  final ValueNotifier<bool> denied;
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

  @override
  Widget build(BuildContext context) => Navigator(
    pages: [
      MaterialPage<void>(
        key: const ValueKey('console-shell'),
        child: _Shell(
          route: _route,
          alerts: alerts,
          incidents: incidents,
          denied: denied,
          onTab: (route) {
            if (route == _route) return;
            Router.navigate(context, () {
              _route = route;
              notifyListeners();
            });
          },
        ),
      ),
    ],
    onDidRemovePage: (_) {},
  );
}

final class _Shell extends StatelessWidget {
  const _Shell({
    required this.route,
    required this.alerts,
    required this.incidents,
    required this.denied,
    required this.onTab,
  });
  final _ConsoleRoute route;
  final AlertFeedController alerts;
  final IncidentFeedController incidents;
  final ValueNotifier<bool> denied;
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
                    colors,
                    _ConsoleRoute.alerts,
                    locked || alerts.lastRead == null
                        ? null
                        : alerts.alerts.length + alerts.omittedCount,
                    phone,
                  ),
                  _tab(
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
                  ),
                );
                final state = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(
                      child: Icon(
                        Icons.circle,
                        size: 8,
                        color: colors.shellInk,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      phase.label,
                      style: TextStyle(color: colors.shellInk, fontSize: 15),
                    ),
                  ],
                );
                final dev = Text(
                  'Development only',
                  style: TextStyle(color: colors.shellMuted, fontSize: 15),
                );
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
                              child: Row(
                                children: [
                                  if (phone)
                                    caption
                                  else
                                    SizedBox(width: 93, child: caption),
                                  if (!phone) ...tabs,
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.centerRight,
                                      child: Wrap(
                                        spacing: 12,
                                        alignment: WrapAlignment.end,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [dev, state],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (phone)
                            Row(
                              children: [
                                for (final tab in tabs) Expanded(child: tab),
                              ],
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: locked
                          ? _AccessDenied(onRetry: () => denied.value = false)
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
    ConsoleColors colors,
    _ConsoleRoute value,
    int? count,
    bool phone,
  ) => Semantics(
    selected: value == route,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: value == route ? colors.shellActive : null,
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
          foregroundColor: value == route ? colors.shellInk : colors.shellMuted,
          minimumSize: Size(0, phone ? 46 : 48),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          shape: const RoundedRectangleBorder(),
        ),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: value.title,
                style: TextStyle(
                  fontWeight: value == route ? FontWeight.w700 : null,
                ),
              ),
              if (count != null)
                TextSpan(
                  text:
                      '  ${consoleCount(count)}${value == _ConsoleRoute.incidents ? ' open' : ''}',
                ),
            ],
          ),
          textAlign: TextAlign.center,
        ),
      ),
    ),
  );
}

final class _AccessDenied extends StatefulWidget {
  const _AccessDenied({required this.onRetry});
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
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Focus(
                focusNode: _headingFocus,
                child: Semantics(
                  headingLevel: 1,
                  liveRegion: true,
                  child: const Text(
                    'This console does not have access',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Until Correlia has sign-in, the console answers only on the machine that runs the server, and only in development mode. Open it there with the address localhost.',
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: widget.onRetry,
                child: const Text('Try again'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
