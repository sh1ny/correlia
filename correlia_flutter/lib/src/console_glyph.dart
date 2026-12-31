import 'package:flutter/material.dart';

/// The small pictograms used by the console shell and lists.
enum ConsoleSymbol {
  menu,
  incidents,
  alerts,
  chevron,
  expand,
  open,
  person,
  live,
  connecting,
  search,
  remove,
  sourceLink,
  split,
  reopen,
  merge,
  resolved,
  closed,
  information,
  cleared,
  moved,
  warning,
}

/// Draws a decorative icon at the current text size.
final class ConsoleGlyph extends StatelessWidget {
  const ConsoleGlyph(this.symbol, {super.key, this.color});

  final ConsoleSymbol symbol;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final diameter = switch (symbol) {
      ConsoleSymbol.live || ConsoleSymbol.connecting => 8.0,
      _ => 16.0,
    };
    final extent = MediaQuery.textScalerOf(context).scale(diameter);
    return CustomPaint(
      size: Size.square(extent),
      painter: _GlyphPainter(
        symbol,
        color ??
            IconTheme.of(context).color ??
            Theme.of(context).colorScheme.onSurface,
      ),
    );
  }
}

final class _GlyphPainter extends CustomPainter {
  const _GlyphPainter(this.symbol, this.color);
  final ConsoleSymbol symbol;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 16, size.height / 16);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void trace(List<Offset> points) {
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (final p in points.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, pen);
    }

    switch (symbol) {
      case ConsoleSymbol.menu:
        for (final y in const [4.5, 8.0, 11.5]) {
          canvas.drawLine(Offset(2.5, y), Offset(13.5, y), pen);
        }
      case ConsoleSymbol.incidents:
        for (final (y, end) in const [(4.0, 13.5), (8.0, 13.5), (12.0, 8.5)]) {
          canvas.drawLine(Offset(2.5, y), Offset(end, y), pen);
        }
        canvas.drawCircle(const Offset(12.5, 12), 1.2, pen);
      case ConsoleSymbol.alerts:
        canvas.drawPath(
          Path()
            ..moveTo(4, 11)
            ..lineTo(4, 7.5)
            ..arcToPoint(
              const Offset(12, 7.5),
              radius: const Radius.circular(4),
            )
            ..lineTo(12, 11)
            ..lineTo(13.2, 12.5)
            ..lineTo(2.8, 12.5)
            ..close(),
          pen,
        );
        canvas.drawLine(const Offset(7, 14.3), const Offset(9, 14.3), pen);
      case ConsoleSymbol.chevron:
        trace(const [Offset(6, 3.5), Offset(10.5, 8), Offset(6, 12.5)]);
      case ConsoleSymbol.expand:
        trace(const [Offset(3.5, 6), Offset(8, 10.5), Offset(12.5, 6)]);
      case ConsoleSymbol.open:
      case ConsoleSymbol.connecting:
        if (symbol == ConsoleSymbol.connecting) pen.strokeWidth = 4;
        canvas.drawCircle(const Offset(8, 8), 6, pen);
      case ConsoleSymbol.live:
        pen.style = PaintingStyle.fill;
        canvas.drawCircle(const Offset(8, 8), 8, pen);
      case ConsoleSymbol.person:
        canvas.drawCircle(const Offset(8, 5), 2.5, pen);
        canvas.drawPath(
          Path()
            ..moveTo(3, 13)
            ..cubicTo(4, 8, 12, 8, 13, 13),
          pen,
        );
      case ConsoleSymbol.search:
        canvas.drawCircle(const Offset(6.7, 6.7), 4.2, pen);
        canvas.drawLine(const Offset(9.8, 9.8), const Offset(13, 13), pen);
      case ConsoleSymbol.remove:
        canvas.drawLine(const Offset(4, 4), const Offset(12, 12), pen);
        canvas.drawLine(const Offset(12, 4), const Offset(4, 12), pen);
      case ConsoleSymbol.sourceLink:
        trace(const [
          Offset(6, 4),
          Offset(3, 4),
          Offset(3, 13),
          Offset(12, 13),
          Offset(12, 10),
        ]);
        trace(const [Offset(8, 3), Offset(13, 3), Offset(13, 8)]);
        canvas.drawLine(const Offset(13, 3), const Offset(7, 9), pen);
      case ConsoleSymbol.split:
        canvas.drawPath(
          Path()
            ..moveTo(3, 8)
            ..lineTo(6, 8)
            ..quadraticBezierTo(10, 8, 12, 3)
            ..moveTo(6, 8)
            ..quadraticBezierTo(10, 8, 12, 13),
          pen,
        );
        trace(const [Offset(10, 2), Offset(12, 3), Offset(13, 5)]);
        trace(const [Offset(13, 11), Offset(12, 13), Offset(10, 14)]);
      case ConsoleSymbol.reopen:
        canvas.drawArc(
          const Rect.fromLTWH(2.5, 2.5, 11, 11),
          -.15,
          5.65,
          false,
          pen,
        );
        trace(const [Offset(13.5, 2.5), Offset(13.5, 6), Offset(10, 6)]);
      case ConsoleSymbol.merge:
        trace(const [Offset(3, 3), Offset(5.5, 8), Offset(3, 13)]);
        trace(const [Offset(5.5, 8), Offset(13, 8), Offset(10, 5)]);
        canvas.drawLine(const Offset(13, 8), const Offset(10, 11), pen);
      case ConsoleSymbol.resolved:
        canvas.drawCircle(const Offset(8, 8), 6, pen);
        trace(const [Offset(5, 8), Offset(7.2, 10), Offset(11, 6)]);
      case ConsoleSymbol.cleared:
        trace(const [Offset(2.5, 8), Offset(6, 11), Offset(12.5, 4.5)]);
      case ConsoleSymbol.closed:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(3, 3, 10, 10),
            const Radius.circular(1),
          ),
          pen,
        );
        canvas.drawLine(const Offset(5.5, 8), const Offset(10.5, 8), pen);
      case ConsoleSymbol.information:
        canvas.drawCircle(const Offset(8, 8), 6, pen);
        canvas.drawLine(const Offset(8, 7.8), const Offset(8, 11), pen);
        pen.style = PaintingStyle.fill;
        canvas.drawCircle(const Offset(8, 5), 0.9, pen);
      case ConsoleSymbol.moved:
        trace(const [Offset(3, 8), Offset(12, 8), Offset(9, 5)]);
        canvas.drawLine(const Offset(12, 8), const Offset(9, 11), pen);
      case ConsoleSymbol.warning:
        pen.strokeWidth = 1.65;
        canvas.drawPath(
          Path()
            ..moveTo(8, 2.4)
            ..lineTo(14.1, 13)
            ..lineTo(1.9, 13)
            ..close(),
          pen,
        );
        canvas.drawLine(const Offset(8, 6), const Offset(8, 8.6), pen);
        pen.style = PaintingStyle.fill;
        canvas.drawCircle(const Offset(8, 10.9), .85, pen);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlyphPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.symbol != symbol;
}
