import 'package:serverpod/serverpod.dart';

import '../people/team_access.dart';
import 'feed_cursor.dart';

/// One page of the activity that one person may read in one feed.
final class ActivityPage {
  ActivityPage._(
    this.rows,
    this.next, {
    required this.more,
    required this.held,
  });

  /// The entries by column name, in transaction and sequence order.
  final List<Map<String, Object?>> rows;

  /// Where the next page starts.
  final FeedCursor next;

  /// Whether another entry that the person may read is ready.
  final bool more;

  /// Whether an entry that they may read waits for an older transaction.
  final bool held;

  /// Reads up to [limit] entries after [position] and below [watermark].
  ///
  /// [from] names the activity `a` and holds every condition on it. It decides
  /// for the page, for [more] and for [held], so that an entry the person may
  /// not read changes none of them. [parameters] are the values it uses.
  static Future<ActivityPage> read(
    Future<List<DatabaseResultRow>> Function(String, Map<String, Object?>)
    query, {
    required FeedCursor position,
    required BigInt watermark,
    required int limit,
    required String columns,
    required String from,
    required Map<String, Object?> parameters,
  }) async {
    final size = limit.clamp(1, 1000);
    final found = await query(
      '''
SELECT a.txid::text AS tx,a.id::text AS position_id,$columns
$from AND (a.txid,a.id)>(@tx::xid8,@id::bigint) AND a.txid<@watermark::xid8
ORDER BY a.txid,a.id LIMIT @limit''',
      {
        ...parameters,
        'tx': '${position.txid}',
        'id': '${position.id}',
        'watermark': '$watermark',
        'limit': size + 1,
      },
    );
    final held = await query(
      'SELECT EXISTS(SELECT 1 $from AND a.txid>=@watermark::xid8)',
      {...parameters, 'watermark': '$watermark'},
    );
    final rows = [for (final row in found.take(size)) row.toColumnMap()];
    return ActivityPage._(
      rows,
      // A page with room left has passed everything below the watermark.
      rows.length < size
          ? FeedCursor(watermark, BigInt.zero)
          : FeedCursor(
              BigInt.parse(rows.last['tx'] as String),
              BigInt.parse(rows.last['position_id'] as String),
            ),
      more: found.length > size,
      held: held.single[0] as bool,
    );
  }

  /// Joins the other incident of an entry as `p`, if the person may read it.
  static String peer(ReadScope scope) =>
      'LEFT JOIN incidents p '
      'ON p.id=a.related_incident_id AND ${scope.reads('p')}';

  /// True unless the entry is a link whose other incident is not in [peer].
  ///
  /// Merges and splits also changed this incident, so they stay.
  static const linkIsReadable = "(a.change_kind<>'linked' OR p.id IS NOT NULL)";
}
