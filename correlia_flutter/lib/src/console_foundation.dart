import 'package:flutter/material.dart';

import 'console_connection.dart';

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
  Color get shell => _color(0xff0f3a42, 0xff0a2b32);
  Color get shellInk => _color(0xfff1f8f8, 0xffedf6f6);
  Color get shellMuted => _color(0xffb4cdd0, 0xffa6c2c6);
  Color get shellActive => _color(0xff1d525c, 0xff174650);
  Color get criticalFill => _color(0xffb0121b, 0xffc9252b);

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
  return theme.copyWith(
    textTheme: theme.textTheme.copyWith(
      bodyMedium: TextStyle(
        color: colors.ink,
        fontSize: 15,
        height: 20 / 15,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      bodySmall: TextStyle(
        color: colors.muted,
        fontSize: 13,
        height: 16 / 13,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: colors.link,
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
    ),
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
String consoleShortTime(DateTime value, DateTime now) {
  final t = value.toLocal();
  final n = now.toLocal();
  final prefix = (n.year, n.month, n.day) == (t.year, t.month, t.day)
      ? ''
      : '${t.day} ${_months[t.month - 1]} ';
  return '$prefix${consoleClock(t, seconds: false)}';
}

/// Formats a dated local timestamp with the exact UTC offset.
String consoleExactTime(DateTime value) {
  final t = value.toLocal();
  final offset = t.timeZoneOffset.inMinutes;
  final minutes = offset.abs() % 60;
  final zone = offset == 0
      ? 'UTC'
      : 'UTC${offset < 0 ? '-' : '+'}${offset.abs() ~/ 60}${minutes == 0 ? '' : ':${minutes.toString().padLeft(2, '0')}'}';
  return '${t.day} ${_months[t.month - 1]} ${t.year}, ${consoleClock(t)} ($zone)';
}

/// Returns the current list status without manufacturing a last-read time.
String? consoleConnectionText(
  ConsolePhase phase,
  DateTime? lastRead,
  Duration? retry, {
  bool held = false,
}) {
  final at = lastRead == null ? null : consoleClock(lastRead);
  final retryIn = retry == null ? '' : ' Trying again in ${retry.inSeconds} s.';
  if (held)
    return 'Recent changes may be missing from this list. The server cannot send them yet.';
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

/// The reserved status space above each list.
final class ConsoleStatusLine extends StatelessWidget {
  const ConsoleStatusLine({
    super.key,
    required this.width,
    required this.child,
    this.live = false,
  });
  final double width;
  final Widget child;
  final bool live;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(15) / 15;
    return ColoredBox(
      color: ConsoleColors.of(context).ground,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: (width < 700 ? 60 : 44) * scale),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: consoleMargin(width),
            vertical: 6,
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Semantics(liveRegion: live, child: child),
          ),
        ),
      ),
    );
  }
}

/// A short timestamp with the exact local time on hover or focus.
final class ConsoleTime extends StatelessWidget {
  const ConsoleTime({
    super.key,
    required this.value,
    required this.now,
    this.focusable = true,
  });
  final DateTime? value;
  final DateTime now;
  final bool focusable;
  @override
  Widget build(BuildContext context) => switch (value) {
    final at? => Focus(
      canRequestFocus: focusable,
      skipTraversal: !focusable,
      child: Tooltip(
        message: consoleExactTime(at),
        child: Text(
          consoleShortTime(at, now),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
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
    this.peak = false,
  });
  final String? severity;
  final bool chip;
  final bool emphasize;
  final bool peak;
  @override
  Widget build(BuildContext context) {
    final colors = ConsoleColors.of(context);
    final value = severity;
    final filled = chip && value == 'critical';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: filled ? colors.criticalFill : null,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: filled
            ? const EdgeInsets.symmetric(horizontal: 6, vertical: 2)
            : EdgeInsets.zero,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (value == 'unknown')
              ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: Text(
                    '?',
                    style: TextStyle(
                      color: colors.severity(value),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            if (value != null && value != 'unknown')
              ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: CustomPaint(
                    size: const Size(14, 12),
                    painter: _SeverityBars(
                      value,
                      filled ? Colors.white : colors.severity(value),
                      peak,
                    ),
                  ),
                ),
              ),
            Flexible(
              child: Text(
                value == null
                    ? 'None'
                    : '${value[0].toUpperCase()}${value.substring(1)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: filled ? Colors.white : colors.severity(value),
                  fontWeight: emphasize || filled ? FontWeight.w700 : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final class _SeverityBars extends CustomPainter {
  const _SeverityBars(this.severity, this.color, this.peak);
  final String severity;
  final Color color;
  final bool peak;

  @override
  void paint(Canvas canvas, Size size) {
    final active = switch (severity) {
      'critical' => 4,
      'error' => 3,
      'warning' => 2,
      _ => 1,
    };
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var step = 0; step < 4; step++) {
      paint.style = peak || step >= active
          ? PaintingStyle.stroke
          : PaintingStyle.fill;
      final h = 3.0 + step * 2.7;
      canvas.drawRect(
        Rect.fromLTWH(0.5 + step * 3.5, size.height - h - 0.5, 2, h),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SeverityBars oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.severity != severity ||
      oldDelegate.peak != peak;
}
