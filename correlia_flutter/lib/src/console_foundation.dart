import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'console_connection.dart';
import 'console_glyph.dart';

/// Shared colors for the two console lists.
final class ConsoleColors {
  const ConsoleColors._(this.dark);

  /// Resolves the palette from the system-driven app theme.
  factory ConsoleColors.of(BuildContext context) =>
      ConsoleColors._(Theme.of(context).brightness == Brightness.dark);

  final bool dark;
  Color _color(int light, int darkColor) => Color(dark ? darkColor : light);
  Color get ground => _color(0xffeef3f3, 0xff0d1719);
  Color get surface => _color(0xffffffff, 0xff132124);
  Color get panel => _color(0xfff5f9f9, 0xff182a2e);
  Color get hover => _color(0xffe9f1f1, 0xff1d3236);
  Color get held => _color(0xffdcedef, 0xff17404a);
  Color get line => _color(0xffd3dedf, 0xff294045);
  Color get lineStrong => _color(0xff7b9093, 0xff6c868b);
  Color get ink => _color(0xff10262a, 0xffe4eeee);
  Color get muted => _color(0xff4a6064, 0xffa2b7ba);
  Color get link => _color(0xff0a6370, 0xff7acbd6);
  Color get action => _color(0xff0a6370, 0xff7acbd6);
  Color get actionInk => _color(0xffffffff, 0xff06262c);
  Color get actionHover => _color(0xff084f5a, 0xff9adbe4);
  Color get shell => _color(0xff0f3a42, 0xff0a2b32);
  Color get shellInk => _color(0xfff1f8f8, 0xffedf6f6);
  Color get shellMuted => _color(0xffb4cdd0, 0xffa6c2c6);
  Color get shellActive => _color(0xff1d525c, 0xff174650);
  Color get shellLine => _color(0xff2a5a63, 0xff1f4d57);
  Color get shade => _color(0x6b081c20, 0x99000000);
  Color get criticalFill => _color(0xffb0121b, 0xffc9252b);
  Color get warnGround => _color(0xfffff1cf, 0xff3b2f10);
  Color get warnInk => _color(0xff4e3800, 0xfff6dd9b);
  Color get badGround => _color(0xfffce4e2, 0xff481d1e);
  Color get badInk => _color(0xff7c0e14, 0xffffc9c5);

  /// The color of one display severity, including unknown and none.
  Color severity(String? value) => switch (value) {
    'critical' => _color(0xffb0121b, 0xffff9089),
    'error' => _color(0xffa8410a, 0xffffa468),
    'warning' => _color(0xff785600, 0xffe8c255),
    'info' => _color(0xff2c5c8a, 0xff94bfea),
    'unknown' => _color(0xff516568, 0xffa9bbbe),
    _ => muted,
  };
}

/// Builds the light or dark console theme without a network font lookup.
ThemeData consoleTheme(Brightness brightness) {
  final colors = ConsoleColors._(brightness == Brightness.dark);
  final scheme =
      ColorScheme.fromSeed(
        seedColor: colors.link,
        brightness: brightness,
      ).copyWith(
        primary: colors.link,
        surface: colors.surface,
        onSurface: colors.ink,
        onSurfaceVariant: colors.muted,
        outline: colors.lineStrong,
      );
  final theme = ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: colors.ground,
    fontFamily: 'Atkinson Hyperlegible Next',
    visualDensity: VisualDensity.compact,
    splashFactory: NoSplash.splashFactory,
  );
  final text = theme.textTheme;
  return theme.copyWith(
    textTheme: text.copyWith(
      bodyMedium: text.bodyMedium!.copyWith(
        color: colors.ink,
        fontSize: 15,
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
        height: 20 / 15,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      bodySmall: text.bodySmall!.copyWith(
        color: colors.muted,
        fontSize: 13,
        fontWeight: FontWeight.w400,
        letterSpacing: 0,
        height: 18 / 13,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: colors.link,
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        animationDuration: Duration.zero,
        textStyle: text.labelLarge!.copyWith(letterSpacing: 0),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.ink,
        backgroundColor: colors.surface,
        side: BorderSide(color: colors.lineStrong),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        textStyle: consoleActionText(text.bodyMedium!),
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 13),
        animationDuration: Duration.zero,
      ),
    ),
  );
}

/// The shared label style for filled and outlined console actions.
TextStyle consoleActionText(TextStyle base) => base.copyWith(
  fontSize: 15,
  height: 20 / 15,
  fontWeight: FontWeight.w600,
  letterSpacing: 0,
);

/// The underlined style of a link or a button that reads like one.
TextStyle consoleLinkText(TextStyle base, Color color) => base.copyWith(
  color: color,
  decoration: TextDecoration.underline,
  decorationColor: color,
);

/// The heading style of a page and of a message that takes its place.
TextStyle consoleTitleText(TextStyle base) => base.copyWith(
  fontSize: 22,
  height: 28 / 22,
  letterSpacing: 0,
  fontWeight: FontWeight.w700,
);

/// The 2 px ring of a console control while the keyboard moves focus.
WidgetStateProperty<BorderSide?> consoleFocusRing(Color color) =>
    WidgetStateProperty.resolveWith(
      (states) =>
          states.contains(WidgetState.focused) &&
              FocusManager.instance.highlightMode ==
                  FocusHighlightMode.traditional
          ? BorderSide(color: color, width: 2)
          : null,
    );

/// Measures an unwrapped console label using the active font and text size.
double consoleTextWidth(BuildContext context, String text, TextStyle style) =>
    TextPainter.computeWidth(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    );

/// Says that something typed is not in use, what the list still uses and what
/// a saved view would leave out.
typedef ConsolePending = ({String change, String applied, String unsaved});

/// Shows [text] after what is [pending]. Speech gives only [text].
Text consolePendingText(
  String text,
  ConsolePending? pending, {
  TextStyle? style,
}) => pending == null
    ? Text(text, style: style)
    : Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '${pending.change} ',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (pending.applied.isNotEmpty)
              TextSpan(text: '${pending.applied} '),
            TextSpan(text: text),
          ],
        ),
        semanticsLabel: text,
        style: style,
      );

/// Gives the message and action separate lines when they cannot share the space.
final class ConsoleMessageAction extends StatelessWidget {
  const ConsoleMessageAction({
    super.key,
    required this.text,
    required this.label,
    required this.action,
    this.pending,
    this.style,
    this.warning = false,
    this.actionFirst = false,
    this.stacked = false,
  });

  final String text, label;
  final Widget action;
  final ConsolePending? pending;
  final TextStyle? style;
  final bool warning, actionFirst;

  /// Whether the action always takes a full line below the message.
  final bool stacked;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final textStyle = DefaultTextStyle.of(context).style.merge(style);
      final scale = MediaQuery.textScalerOf(context);
      final textWidth =
          consoleTextWidth(
            context,
            [?pending?.change, ?pending?.applied, text].join(' '),
            textStyle,
          ) +
          (warning ? scale.scale(16) + 10 : 0);
      final buttonWidth =
          consoleTextWidth(
            context,
            label,
            consoleActionText(Theme.of(context).textTheme.bodyMedium!),
          ) +
          26;
      final enlarged = scale.scale(15) > 15;
      final availableForText = constraints.maxWidth - buttonWidth - 12;
      final below = stacked || availableForText < (enlarged ? textWidth : 132);
      final message = warning
          ? Semantics(
              liveRegion: true,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: ConsoleWarning(
                      color: textStyle.color ?? ConsoleColors.of(context).ink,
                    ),
                  ),
                  Flexible(child: Text(text, style: style)),
                ],
              ),
            )
          : consolePendingText(text, pending, style: style);
      // Relayout without remounting a focused action when the message grows.
      final button = SizedBox(
        key: const ValueKey('action'),
        width: stacked || below && enlarged ? double.infinity : null,
        child: stacked
            ? Padding(padding: const EdgeInsets.only(bottom: 4), child: action)
            : action,
      );
      final copy = Flexible(
        key: const ValueKey('message'),
        flex: below ? 0 : 1,
        child: message,
      );
      return Flex(
        direction: below ? Axis.vertical : Axis.horizontal,
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: below
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.center,
        spacing: stacked
            ? 4
            : below
            ? 8
            : 12,
        children: !below && actionFirst ? [button, copy] : [copy, button],
      );
    },
  );
}

/// The width available for a layout after honoring enlarged text.
double consoleLayoutWidth(BuildContext context, double width) =>
    width / (MediaQuery.textScalerOf(context).scale(15) / 15).clamp(1, 2);

/// The shared list gutter, with a tighter fold on phones.
double consoleMargin(double width) => width < 700 ? 16 : 24;

/// Shows an operator-facing count in the console's English copy.
String consoleCount(int value) =>
    '$value'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// An outlined console action, with a larger target at phone widths.
final class ConsoleAction extends StatelessWidget {
  const ConsoleAction({
    super.key,
    required this.width,
    required this.label,
    required this.onPressed,
    this.focusNode,
  });

  final double width;
  final String label;
  final VoidCallback? onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: onPressed,
    focusNode: focusNode,
    style: OutlinedButton.styleFrom(
      minimumSize: Size(0, width < 700 ? 44 : 32),
      padding: EdgeInsets.symmetric(horizontal: width < 700 ? 15 : 13),
    ),
    child: Text(label),
  );
}

/// An empty, unavailable or denied list message at the start of the page.
final class ConsoleBlank extends StatelessWidget {
  const ConsoleBlank({
    super.key,
    required this.width,
    required this.title,
    required this.body,
    this.action,
    this.headingFocus,
    this.top,
  });

  final double width;
  final String title, body;
  final Widget? action;
  final FocusNode? headingFocus;

  /// The space above the title at normal text size, if it is not the usual one.
  final double? top;

  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    final phone = width < 700;
    final bodyStyle = Theme.of(context).textTheme.bodyMedium!;
    final paragraph = bodyStyle.copyWith(
      color: colors.muted,
      fontSize: 16,
      height: 1.5,
    );
    final heading = Semantics(
      headingLevel: 2,
      liveRegion: headingFocus != null,
      child: Text(
        title,
        style: consoleTitleText(bodyStyle),
      ),
    );
    return Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          phone ? 16 : 72,
          top == null
              ? (phone ? 48 : 60)
              : MediaQuery.textScalerOf(context).scale(top!),
          phone ? 16 : 24,
          24,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: consoleTextWidth(context, '0', paragraph) * 60,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (headingFocus case final focus?)
                Focus(focusNode: focus, child: heading)
              else
                heading,
              const SizedBox(height: 8),
              Text(
                body,
                style: paragraph,
              ),
              if (action case final button?) ...[
                const SizedBox(height: 20),
                button,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A warning glyph shared by the shell, status line and error messages.
final class ConsoleWarning extends StatelessWidget {
  const ConsoleWarning({super.key, required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ConsoleGlyph(ConsoleSymbol.warning, color: color),
  );
}

/// Formats a local clock time for a row or status sentence.
String consoleClock(DateTime value, {bool seconds = true}) {
  final t = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(t.hour)}:${two(t.minute)}${seconds ? ':${two(t.second)}' : ''}';
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Formats a compact row timestamp relative to the console clock.
String consoleShortTime(DateTime value, DateTime now, {bool seconds = false}) {
  final t = value.toLocal();
  final n = now.toLocal();
  final prefix = (n.year, n.month, n.day) == (t.year, t.month, t.day)
      ? ''
      : '${t.day} ${_months[t.month - 1]} ';
  return '$prefix${consoleClock(t, seconds: seconds)}';
}

/// Formats a dated local timestamp with the exact UTC offset.
String consoleExactTime(DateTime value) {
  final t = value.toLocal();
  return '${t.day} ${_months[t.month - 1]} ${t.year}, ${consoleClock(t)} (${consoleZone(t.timeZoneOffset)})';
}

/// Names the zone that is [offset] ahead of UTC.
String consoleZone(Duration offset) {
  final total = offset.inMinutes;
  final minutes = total.abs() % 60;
  return total == 0
      ? 'UTC'
      : 'UTC${total < 0 ? '-' : '+'}${total.abs() ~/ 60}${minutes == 0 ? '' : ':${minutes.toString().padLeft(2, '0')}'}';
}

/// Returns the current list status without manufacturing a last-read time.
String? consoleConnectionText(
  ConsolePhase phase,
  DateTime? lastRead,
  Duration? retry,
) {
  final at = lastRead == null ? null : consoleClock(lastRead);
  final retryIn = retry == null ? '' : ' Trying again in ${retry.inSeconds} s.';
  return switch (phase) {
    ConsolePhase.offline =>
      at == null
          ? 'Connection lost.$retryIn'
          : 'Connection lost. This is the list as of $at.$retryIn',
    ConsolePhase.reconnecting =>
      at == null
          ? 'Reconnecting.'
          : 'Reconnecting. This is the list as of $at.',
    ConsolePhase.catchingUp =>
      at == null
          ? 'Connected again. Loading the list.'
          : 'Connected again. Loading what changed since $at.',
    ConsolePhase.delayed =>
      at == null ? null : 'This list may be out of date. Last update $at.',
    ConsolePhase.error =>
      at == null
          ? null
          : 'The server reported an error. This is the list as of $at.$retryIn',
    _ => null,
  };
}

/// Puts [top] above [rest], which fills what is left of the page.
///
/// The page scrolls when a tall [top] would leave [rest] too little room.
final class ConsoleTopAndRest extends StatelessWidget {
  const ConsoleTopAndRest({super.key, required this.top, required this.rest});
  final Widget? top;
  final Widget rest;

  @override
  Widget build(BuildContext context) {
    final least = MediaQuery.textScalerOf(context).scale(15) / 15 * 180;
    return CustomScrollView(
      primary: false,
      slivers: [
        SliverToBoxAdapter(child: top),
        SliverLayoutBuilder(
          builder: (context, constraints) => SliverToBoxAdapter(
            child: SizedBox(
              height: math.max(
                constraints.viewportMainAxisExtent -
                    constraints.precedingScrollExtent,
                least,
              ),
              child: rest,
            ),
          ),
        ),
      ],
    );
  }
}

/// The reserved status space above each list.
final class ConsoleStatusLine extends StatelessWidget {
  const ConsoleStatusLine({
    super.key,
    required this.width,
    required this.child,
    this.live = false,
    this.lastRead,
    this.tone = ConsoleTone.plain,
    this.warning = false,
    this.pending,
  });
  final double width;
  final Widget child;

  /// What [child] shows before its text, spoken here once when it changes.
  final ConsolePending? pending;
  final bool live, warning;
  final DateTime? lastRead;
  final ConsoleTone tone;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final colors = ConsoleColors.of(context);
    final (ground, ink) = switch (tone) {
      ConsoleTone.plain => (colors.surface, colors.ink),
      ConsoleTone.held => (colors.held, colors.ink),
      ConsoleTone.warning => (colors.warnGround, colors.warnInk),
      ConsoleTone.error => (colors.badGround, colors.badInk),
    };
    final timestamp = lastRead;
    final phone = width < 700;
    final stampStyle =
        Theme.of(
          context,
        ).textTheme.bodyMedium!.copyWith(
          color: tone == ConsoleTone.warning ? ink : colors.muted,
        );
    final message = Stack(
      fit: StackFit.passthrough,
      children: [
        if (pending case (:final change, :final applied, unsaved: _))
          Positioned.fill(
            child: Semantics(
              container: true,
              liveRegion: true,
              label: '$change $applied'.trim(),
            ),
          ),
        // Keeps a focused action mounted when something becomes pending.
        KeyedSubtree(
          key: const ValueKey('status-text'),
          child: Semantics(
            container: pending != null,
            liveRegion: live,
            child: child,
          ),
        ),
      ],
    );
    return Container(
      decoration: BoxDecoration(
        color: ground,
        border: Border(bottom: BorderSide(color: colors.line)),
      ),
      constraints: BoxConstraints(minHeight: (width < 700 ? 60 : 44) * scale),
      padding: EdgeInsets.symmetric(
        horizontal: consoleMargin(width),
        vertical: phone ? 8 : 6,
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: ink),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final gap = phone ? 12.0 : 16.0;
            final time = timestamp == null ? null : consoleClock(timestamp);
            final stamp = time == null ? '' : 'Last update $time';
            final stampWidth = time == null
                ? 0.0
                : consoleTextWidth(context, stamp, stampStyle).ceilToDouble();
            final text = switch (child) {
              Text(:final data, :final textSpan) =>
                data ?? textSpan?.toPlainText(includeSemanticsLabels: false),
              ConsoleMessageAction(:final text, :final label) => '$text $label',
              _ => null,
            };
            final natural = text == null
                ? 0.0
                : consoleTextWidth(
                    context,
                    text,
                    DefaultTextStyle.of(context).style,
                  );
            final fits = natural + stampWidth + gap + 1 <= constraints.maxWidth;
            final stackTimestamp = time != null && scale > 1 && !fits;
            final oneLine = !phone || scale > 1;
            // Keep the message mounted when a live update moves Last update.
            return Flex(
              direction: stackTimestamp ? Axis.vertical : Axis.horizontal,
              crossAxisAlignment: stackTimestamp
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.center,
              mainAxisSize: stackTimestamp
                  ? MainAxisSize.min
                  : MainAxisSize.max,
              spacing: stackTimestamp ? 4 : 0,
              children: [
                if (warning && !stackTimestamp) ...[
                  ConsoleWarning(color: ink),
                  const SizedBox(width: 12),
                ],
                Flexible(
                  key: const ValueKey('status-message'),
                  flex: stackTimestamp ? 0 : 1,
                  fit: FlexFit.tight,
                  child: message,
                ),
                if (time != null)
                  Padding(
                    key: const ValueKey('status-time'),
                    padding: EdgeInsets.only(left: stackTimestamp ? 0 : gap),
                    child: SizedBox(
                      width: stackTimestamp
                          ? null
                          : oneLine
                          ? stampWidth + 1
                          : consoleTextWidth(
                                  context,
                                  'Last update',
                                  stampStyle,
                                ).ceilToDouble() +
                                1,
                      child: Text(
                        oneLine ? stamp : 'Last update\n$time',
                        textAlign: stackTimestamp
                            ? TextAlign.left
                            : TextAlign.right,
                        style: stampStyle,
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

/// The palette for the reserved connection and pending-changes line.
enum ConsoleTone { plain, held, warning, error }

/// A short timestamp with the exact local time on hover or focus.
final class ConsoleTime extends StatelessWidget {
  const ConsoleTime({
    super.key,
    required this.value,
    required this.now,
    this.focusable = true,
    this.prefix = '',
    this.seconds = false,
    this.mutedPrefix = false,
    this.wrap = false,
  });
  final DateTime? value;
  final DateTime now;
  final bool focusable, seconds, mutedPrefix;

  /// Whether to wrap the timestamp even at normal text size.
  final bool wrap;
  final String prefix;
  @override
  Widget build(BuildContext context) => switch (value) {
    final at? => Focus(
      canRequestFocus: focusable,
      skipTraversal: !focusable,
      child: Tooltip(
        message: consoleExactTime(at),
        child: Text.rich(
          TextSpan(
            text: mutedPrefix ? null : prefix,
            children: [
              if (mutedPrefix)
                TextSpan(
                  text: prefix,
                  style: TextStyle(color: ConsoleColors.of(context).muted),
                ),
              TextSpan(text: consoleShortTime(at, now, seconds: seconds)),
            ],
          ),
          maxLines: wrap || MediaQuery.textScalerOf(context).scale(15) > 15
              ? null
              : 1,
          overflow: wrap || MediaQuery.textScalerOf(context).scale(15) > 15
              ? TextOverflow.visible
              : TextOverflow.ellipsis,
        ),
      ),
    ),
    _ => const Text(''),
  };
}

/// Readable severity text that does not rely on its color alone.
final class ConsoleSeverity extends StatelessWidget {
  const ConsoleSeverity({
    super.key,
    required this.severity,
    this.chip = false,
    this.emphasize = false,
    this.peakSeverity,
    this.muted = false,
  });
  final String? severity;
  final bool chip;
  final bool emphasize;
  final String? peakSeverity;
  final bool muted;
  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    final value = severity;
    final filled = chip && value == 'critical' && !muted;
    final ink = muted ? colors.muted : colors.severity(value);
    final currentBars = _barCount(value);
    final peakBars = _barCount(peakSeverity);
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    final bars = Size(22 * scale, 12 * scale);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (value == 'unknown' || currentBars > 0 || peakBars > 0)
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(right: 6),
              child: CustomPaint(
                size: bars,
                painter: value == 'unknown'
                    ? _UnknownSeverity(ink)
                    : _SeverityBars(
                        currentBars,
                        peakBars,
                        ink,
                        colors.ink,
                      ),
              ),
            ),
          ),
        Flexible(
          child: Container(
            decoration: filled
                ? BoxDecoration(
                    color: colors.criticalFill,
                    borderRadius: BorderRadius.circular(4),
                  )
                : null,
            padding: filled
                ? const EdgeInsets.symmetric(horizontal: 7, vertical: 1)
                : null,
            child: Text(
              value == null
                  ? 'None'
                  : '${value[0].toUpperCase()}${value.substring(1)}',
              maxLines: MediaQuery.textScalerOf(context).scale(15) > 15
                  ? null
                  : 1,
              overflow: MediaQuery.textScalerOf(context).scale(15) > 15
                  ? TextOverflow.visible
                  : TextOverflow.ellipsis,
              style: TextStyle(
                color: filled ? Colors.white : ink,
                fontWeight: emphasize || filled ? FontWeight.w600 : null,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

int _barCount(String? severity) => switch (severity) {
  'critical' => 4,
  'error' => 3,
  'warning' => 2,
  null || 'unknown' => 0,
  _ => 1,
};

/// A question mark in a box, for a severity without a rank.
final class _UnknownSeverity extends CustomPainter {
  const _UnknownSeverity(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 22, size.height / 12);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawRRect(
      RRect.fromLTRBR(5, .7, 16, 11.3, const Radius.circular(2)),
      pen,
    );
    canvas.drawPath(
      Path()
        ..moveTo(9, 4.4)
        ..cubicTo(9.2, 2.8, 12.2, 2.9, 12, 4.5)
        ..cubicTo(11.9, 5.4, 10.5, 5.5, 10.5, 6.6)
        ..moveTo(10.5, 8.7)
        ..lineTo(10.5, 8.8),
      pen,
    );
  }

  @override
  bool shouldRepaint(_UnknownSeverity oldDelegate) =>
      oldDelegate.color != color;
}

final class _SeverityBars extends CustomPainter {
  const _SeverityBars(
    this.current,
    this.peak,
    this.color,
    this.outline,
  );
  final int current, peak;
  final Color color, outline;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 22, size.height / 12);
    final paint = Paint();
    for (var step = 0; step < 4; step++) {
      final x = step * 5.8;
      final height = const [4.0, 6.5, 9.0, 12.0][step];
      if (step < current) {
        paint
          ..style = PaintingStyle.fill
          ..color = color;
        canvas.drawRect(Rect.fromLTWH(x, 12 - height, 4, height), paint);
      } else if (step < peak) {
        paint
          ..style = PaintingStyle.stroke
          ..color = outline;
        canvas.drawRect(
          Rect.fromLTWH(x + .5, 12.5 - height, 3, height - 1),
          paint,
        );
      } else {
        paint
          ..style = PaintingStyle.fill
          ..color = color;
        canvas.drawRect(Rect.fromLTWH(x, 11, 4, 1), paint);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SeverityBars oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.outline != outline ||
      oldDelegate.current != current ||
      oldDelegate.peak != peak;
}
