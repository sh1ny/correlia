import 'package:correlia_client/correlia_client.dart';

/// Every incident the person may read, the most severe open ones first.
final defaultIncidentQuery = ConsoleIncidentQuery(
  status: .all,
  severity: .any,
  sort: .severity,
);
