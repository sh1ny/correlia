import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Keeps the first visible row in place when a source column changes height.
final class ConsoleReadingPosition {
  final _rows = <_ReadingRow>{};
  _ReadingRow? _anchor;
  double _offset = 0;

  /// Whether this row must remain mounted until the viewport is corrected.
  bool retains(GlobalKey key) => _anchor?.key == key;

  /// Captures the rendered rows before layout, including on an inactive tab.
  ///
  /// Rows whose key [stays] refuses are about to go and cannot hold the place.
  void preserve(ScrollController controller, {bool Function(Key?)? stays}) {
    if (!controller.hasClients || controller.offset <= 0) return;
    final held = _anchor;
    if (held != null && (stays == null || stays(held.key))) return;
    final scroll = controller.position;
    _ReadingRow? anchor;
    var offset = double.infinity;
    var covered = 0.0;
    for (final row in _rows) {
      if (!row.coversTop) continue;
      if (row.bounds case final bounds?
          when bounds.top <= 0 && bounds.bottom > covered) {
        covered = bounds.bottom;
      }
    }
    for (final row in _rows) {
      if (stays != null && !stays(row.key)) continue;
      if (row.bounds case final bounds?
          when bounds.bottom > covered &&
              bounds.top < bounds.viewport &&
              bounds.top < offset) {
        anchor = row;
        offset = bounds.top;
      }
    }
    if (anchor == null) return;
    _anchor = anchor;
    _offset = offset;
    if (held != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final selected = _anchor!;
      _anchor = null;
      if (!controller.hasClients || controller.position != scroll) return;
      // A list builds a row again when its index changes.
      final key = selected.key;
      final row = selected.attached || key == null
          ? selected
          : _rows.where((row) => row.key == key).firstOrNull;
      if (row?.bounds case final bounds?) {
        final correction = bounds.top - _offset;
        if (correction.abs() > 0.01) {
          scroll.jumpTo(
            (scroll.pixels + correction).clamp(0, scroll.maxScrollExtent),
          );
        }
      }
    });
  }
}

/// Registers only attached render rows. No per-row global key is needed.
final class ConsoleReadingRow extends SingleChildRenderObjectWidget {
  const ConsoleReadingRow({
    super.key,
    required this.position,
    this.coversTop = false,
    this.onLayoutHeight,
    required super.child,
  });

  final ConsoleReadingPosition position;
  final bool coversTop;

  /// Records a measured height for a row that can leave the viewport cache.
  final ValueChanged<double>? onLayoutHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _ReadingRow(position, coversTop, key, onLayoutHeight);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _ReadingRow)
      ..position = position
      ..coversTop = coversTop
      ..onLayoutHeight = onLayoutHeight;
  }
}

final class _ReadingRow extends RenderProxyBox {
  _ReadingRow(this._position, this.coversTop, this.key, this.onLayoutHeight);
  ConsoleReadingPosition _position;
  final Key? key;
  bool coversTop;
  ValueChanged<double>? onLayoutHeight;

  @override
  void performLayout() {
    super.performLayout();
    onLayoutHeight?.call(size.height);
  }

  set position(ConsoleReadingPosition value) {
    if (identical(_position, value)) return;
    if (attached) _position._rows.remove(this);
    _position = value;
    if (attached) _position._rows.add(this);
  }

  ({double top, double bottom, double viewport})? get bounds {
    if (!attached || !hasSize) return null;
    final Object? viewport = RenderAbstractViewport.maybeOf(this);
    if (viewport is! RenderBox || !viewport.hasSize) return null;
    final top = localToGlobal(Offset.zero, ancestor: viewport).dy;
    return top.isFinite
        ? (top: top, bottom: top + size.height, viewport: viewport.size.height)
        : null;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _position._rows.add(this);
  }

  @override
  void detach() {
    _position._rows.remove(this);
    super.detach();
  }
}
