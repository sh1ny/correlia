import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Keeps the first visible row in place when a source column changes height.
final class ConsoleReadingPosition {
  final _rows = <_ReadingRow>{};
  _ReadingRow? _anchor;
  double _offset = 0;

  /// The scroll position that [_offset] was measured at.
  double _pixels = 0;
  Map<Key, int>? _order;

  /// Whether this row must remain mounted until the viewport is corrected.
  bool retains(GlobalKey key) => _anchor?.key == key;

  /// Captures the rendered rows before layout, including on an inactive tab.
  ///
  /// A lazy list passes the coming [order] of its rows. A row without a place
  /// in it is about to go and cannot hold the position.
  void preserve(ScrollController controller, {Map<Key, int>? order}) {
    if (!controller.hasClients || controller.offset <= 0) return;
    final held = _anchor;
    _order = order ?? _order;
    if (held != null && (order == null || order.containsKey(held.key))) return;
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
      if (order != null && !order.containsKey(row.key)) continue;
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
    _pixels = anchor.laidOutPixels ?? scroll.pixels;
    if (held != null) return;
    _restoreAfterFrame(controller, scroll);
  }

  /// Undoes what the next layout moves, but never what the reader scrolls.
  void _restoreAfterFrame(
    ScrollController controller,
    ScrollPosition scroll, [
    int attempts = 10,
  ]) {
    // Scrolling notifies listeners. A correction during layout does not.
    var scrolled = scroll.pixels;
    void record() => scrolled = scroll.pixels;
    scroll.addListener(record);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scroll.removeListener(record);
      final selected = _anchor!;
      // Jumping would end a drag or a fling, so a moving list is left alone.
      if (!controller.hasClients ||
          controller.position != scroll ||
          scroll.isScrollingNotifier.value) {
        _anchor = null;
        return;
      }
      _offset -= scrolled - _pixels;
      // A list builds a row again when its index changes.
      final key = selected.key;
      final row = selected.attached || key == null
          ? selected
          : _rows.where((row) => row.key == key).firstOrNull;
      final bounds = row?.bounds;
      // A pinned row that was scrolled past reports a place at the edge.
      if (bounds != null && _offset + bounds.bottom - bounds.top <= 0) {
        _anchor = null;
        return;
      }
      final top = bounds?.top ?? _estimatedTop(key);
      final before = scroll.pixels;
      if (top != null && (top - _offset).abs() > 0.01) {
        scroll.jumpTo(
          (before + top - _offset).clamp(0, scroll.maxScrollExtent),
        );
      }
      _pixels = scroll.pixels;
      // A row far from its old index is built only once the list is near it.
      if (bounds == null && scroll.pixels != before && attempts > 1) {
        _restoreAfterFrame(controller, scroll, attempts - 1);
      } else {
        _anchor = null;
      }
    });
  }

  /// Where the row with this [key] should be, judged by the rows built now.
  double? _estimatedTop(Key? key) {
    final target = _order?[key];
    if (target == null) return null;
    ({int distance, double top})? nearest;
    var height = 0.0;
    var count = 0;
    for (final row in _rows) {
      final index = _order?[row.key];
      final bounds = row.bounds;
      if (index == null || bounds == null) continue;
      height += bounds.bottom - bounds.top;
      count++;
      final distance = target - index;
      if (nearest == null || distance.abs() < nearest.distance.abs()) {
        nearest = (distance: distance, top: bounds.top);
      }
    }
    if (nearest == null) return null;
    return nearest.top + nearest.distance * height / count;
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

  /// The scroll position of the last layout, which [bounds] belong to.
  double? get laidOutPixels => switch (RenderAbstractViewport.maybeOf(this)) {
    RenderViewport(:final firstChild?) => firstChild.constraints.scrollOffset,
    _ => null,
  };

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
