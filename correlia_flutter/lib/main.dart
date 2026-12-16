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
import 'src/console_glyph.dart';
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
        title: 'This console does not have access',
        body:
            'Until Correlia has sign-in, the console answers only on the machine that runs the server, and only in development mode. Open it there with the address localhost.',
        action: ConsoleAction(
          width: widget.width,
          label: 'Try again',
          onPressed: widget.onRetry,
        ),
      ),
    ),
  );
}
