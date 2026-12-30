import 'package:flutter/material.dart';

import 'console_foundation.dart';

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

  /// The visible suffix, if this view is currently abbreviating [id].
  String? shortened(String id, {bool ignoreMode = false}) =>
      (ignoreMode || !_full) && !isWhole(id) ? _ending(id) : null;

  /// Whether a wide table leaves out the full ID of this source.
  ///
  /// A name is unique, so a source with one stays short beside a colliding ID.
  bool isShort(String id, String? name) =>
      name == null ? shortened(id) != null : !_full;

  /// Describes the source at the end of the accessible Alerts row label.
  String alertRowLabel(String id, String? name) =>
      'source ${name ?? (isWhole(id) ? id : 'ending ${_ending(id)}')}';

  void _toggle() {
    _full = !_full;
    notifyListeners();
  }
}

final _sourceId = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');

/// Distinguishes a stored source ID from a named opening namespace.
bool isSourceNamespace(String namespace) =>
    namespace.length == 36 && _sourceId.hasMatch(namespace);

/// Keeps each hyphen with the segment before it so copy needs no separators.
Iterable<String> sourceIdSegments(String id) sync* {
  final parts = id.split('-');
  for (var i = 0; i < parts.length; i++) {
    yield i == parts.length - 1 ? parts[i] : '${parts[i]}-';
  }
}

/// A source name that can break after every hyphen, even before a digit.
///
/// The empty box is a break opportunity that adds nothing to copied text.
List<InlineSpan> sourceNameSpans(String name) => [
  for (final (i, part) in sourceIdSegments(name).indexed) ...[
    if (i > 0 && part.startsWith(RegExp('[0-9]')))
      const WidgetSpan(child: SizedBox.shrink()),
    TextSpan(text: part),
  ],
];

/// Names a source and its full ID in a tooltip or a spoken label.
String sourceNameAndId(String name, String id) => '$name, ID $id';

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
            padding: EdgeInsets.zero,
            minimumSize: const Size(0, 24),
            visualDensity: VisualDensity.standard,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Semantics(
            liveRegion: true,
            excludeSemantics: true,
            label: '$action source IDs',
            child: Text(
              action,
              softWrap: false,
              style: consoleLinkText(
                Theme.of(context).textTheme.bodySmall!,
                ConsoleColors.of(context).link,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// A separate clipboard selection without a keyboard tab stop.
final class ConsoleTextSelection extends StatefulWidget {
  const ConsoleTextSelection({super.key, required this.child});
  final Widget child;

  @override
  State<ConsoleTextSelection> createState() => _SourceSelectionState();
}

final class _SourceSelectionState extends State<ConsoleTextSelection> {
  final _focus = FocusNode(skipTraversal: true);

  @override
  Widget build(BuildContext context) =>
      // On the web the selection area holds a browser element that takes focus.
      ExcludeFocusTraversal(
        child: SelectionArea(focusNode: _focus, child: widget.child),
      );

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }
}

/// A source as its name, its ID or both, as the width and mode ask.
///
/// A full ID is selectable on its own and breaks only after hyphens.
final class ConsoleSourceLabel extends StatelessWidget {
  const ConsoleSourceLabel({
    super.key,
    required this.id,
    required this.name,
    required this.ids,
    required this.width,
    required this.style,
    this.quiet = false,
  });

  final String? id;

  /// The configured name of the source, if it has one.
  final String? name;
  final ConsoleSourceIds ids;

  /// The width of the list, which decides between a column and a line of text.
  final double width;

  /// The muted style of the ID.
  final TextStyle style;

  /// Whether the name is muted too, as in a departed alert.
  final bool quiet;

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
    final wide = width > 1000;
    final nameStyle = quiet
        ? style
        : style.copyWith(color: ConsoleColors.of(context).ink);
    Widget nameAlone(String name) =>
        Text.rich(TextSpan(children: sourceNameSpans(name)), style: nameStyle);
    if (wide && ids.isShort(id, name)) {
      final ending = ids.shortened(id) ?? id;
      return Tooltip(
        message: switch (name) {
          final String name => sourceNameAndId(name, id),
          null => id,
        },
        excludeFromSemantics: true,
        child: Semantics(
          label: 'Source ${name ?? 'ending $ending'}',
          excludeSemantics: true,
          child: switch (name) {
            final String name => nameAlone(name),
            null => Text(ending, softWrap: false, style: style),
          },
        ),
      );
    }
    // A single selection container keeps adjacent columns out of the copy when
    // the ID wraps onto two lines.
    Widget fullId({Widget? before}) => ConsoleTextSelection(
      child: Wrap(
        children: [
          ?before,
          for (final part in sourceIdSegments(id))
            Text(part, softWrap: false, style: style),
        ],
      ),
    );
    // Copying the ID leaves out the word in front of it.
    Widget wordAndId() => fullId(
      before: SelectionContainer.disabled(
        child: Text('ID\u00a0', style: style),
      ),
    );
    return Semantics(
      label: 'Source ${name == null ? id : sourceNameAndId(name!, id)}',
      excludeSemantics: true,
      child: switch (name) {
        null => fullId(),
        final String name when wide => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ConsoleTextSelection(
              child: Text.rich(
                TextSpan(
                  children: [
                    ...sourceNameSpans(name),
                    // A space does not start a new line, unlike a padded word.
                    TextSpan(
                      text: ' ',
                      style: TextStyle(
                        letterSpacing:
                            _nameGap -
                            consoleTextWidth(
                              context,
                              ' ',
                              DefaultTextStyle.of(context).style.merge(style),
                            ),
                      ),
                    ),
                    TextSpan(text: 'ID', style: style),
                  ],
                ),
                style: nameStyle,
              ),
            ),
            fullId(),
          ],
        ),
        final String name when width < 700 => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [nameAlone(name), wordAndId()],
        ),
        final String name => Wrap(
          spacing: _nameGap,
          children: [
            nameAlone(name),
            // An ID that needs two lines goes below the name, not beside it.
            IntrinsicWidth(child: wordAndId()),
          ],
        ),
      },
    );
  }
}

/// The space between a name and the word `ID`.
const _nameGap = 8.0;
