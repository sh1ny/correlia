import 'package:flutter/material.dart';

/// The IDs encountered by both console lists and their shared display mode.
final class ConsoleSourceIds extends ChangeNotifier {
  final _first = <String, String>{};
  final _collisions = <String>{};
  bool _full = false;

  /// Whether the reader asked for complete IDs, or a full ID needs column space.
  bool get full => _full;

  /// Whether the wide incident column needs room for a complete ID.
  bool get needsFullColumn => _full || _collisions.isNotEmpty;

  /// Records a source from an accepted response without retaining its row.
  void remember(String? id) {
    if (id == null) return;
    final ending = _ending(id);
    if (_collisions.contains(ending)) return;
    final first = _first.putIfAbsent(ending, () => id);
    if (first == id) return;
    _first.remove(ending);
    _collisions.add(ending);
    notifyListeners();
  }

  /// Clears received IDs after refusal without changing the display preference.
  void clearSeen() {
    _first.clear();
    if (_collisions.isEmpty) return;
    _collisions.clear();
    notifyListeners();
  }

  /// Whether this row must spell out its ID even in a short wide column.
  bool isWhole(String id) =>
      id.length <= 8 || _collisions.contains(_ending(id));

  /// Describes the source at the end of the accessible Alerts row label.
  String alertRowLabel(String id) =>
      isWhole(id) ? 'source $id' : 'source ending ${_ending(id)}';

  void _toggle() {
    _full = !_full;
    notifyListeners();
  }
}

String _ending(String id) => id.length <= 8 ? id : id.substring(id.length - 8);

/// The only Source toggle; a stable button keeps its keyboard focus.
final class ConsoleSourceHeader extends StatelessWidget {
  const ConsoleSourceHeader({super.key, required this.ids, this.focusNode});

  final ConsoleSourceIds ids;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final action = ids.full ? 'Show short' : 'Show full';
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      children: [
        const Text('Source'),
        TextButton(
          focusNode: focusNode,
          onPressed: ids._toggle,
          style: TextButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            minimumSize: const Size(0, 30),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Semantics(
            liveRegion: true,
            excludeSemantics: true,
            label: '$action source IDs',
            child: Text(
              action,
              softWrap: false,
              style: const TextStyle(decoration: TextDecoration.underline),
            ),
          ),
        ),
      ],
    );
  }
}

final class _SourceSelection extends StatefulWidget {
  const _SourceSelection({required this.child});
  final Widget child;

  @override
  State<_SourceSelection> createState() => _SourceSelectionState();
}

final class _SourceSelectionState extends State<_SourceSelection> {
  final _focus = FocusNode(skipTraversal: true);

  @override
  Widget build(BuildContext context) =>
      SelectionArea(focusNode: _focus, child: widget.child);

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }
}

/// Selectable source text, with break opportunities only after hyphens.
final class ConsoleSourceLabel extends StatelessWidget {
  const ConsoleSourceLabel({
    super.key,
    required this.id,
    required this.ids,
    required this.wide,
    this.style,
  });

  final String? id;
  final ConsoleSourceIds ids;
  final bool wide;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final id = this.id;
    if (id == null) {
      return Semantics(
        label: 'Source unknown',
        excludeSemantics: true,
        child: Text('Unknown', style: style),
      );
    }
    if (wide && !ids.full && !ids.isWhole(id)) {
      final ending = _ending(id);
      return Tooltip(
        message: id,
        excludeFromSemantics: true,
        child: Semantics(
          label: 'Source ending $ending',
          excludeSemantics: true,
          child: Text(ending, softWrap: false, style: style),
        ),
      );
    }
    final parts = id.split('-');
    return Semantics(
      label: 'Source $id',
      excludeSemantics: true,
      // A single selection container keeps adjacent columns out of the copy
      // when the ID wraps onto two lines.
      child: _SourceSelection(
        child: Wrap(
          children: [
            for (var i = 0; i < parts.length; i++)
              Text(
                '${parts[i]}${i == parts.length - 1 ? '' : '-'}',
                softWrap: false,
                style: style,
              ),
          ],
        ),
      ),
    );
  }
}
