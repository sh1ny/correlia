import 'package:correlia_client/correlia_client.dart';

/// Every incident the person may read, the most severe open ones first.
final defaultIncidentQuery = ConsoleIncidentQuery(
  status: .all,
  severity: .any,
  sort: .severity,
);

/// Reads the choices in [address], or null if any part of it is not a choice.
///
/// A dropped part would show more than the link promised, so there is no
/// partial answer.
ConsoleIncidentQuery? readIncidentQuery(Uri address) {
  final Map<String, List<String>> terms;
  try {
    terms = address.queryParametersAll;
  } on FormatException {
    return null;
  }
  var ConsoleIncidentQuery(:status, :severity, :sort) = defaultIncidentQuery;
  for (final MapEntry(:key, :value) in terms.entries) {
    switch ((key, value)) {
      case ('st', ['all']):
        status = .all;
      case ('st', ['open']):
        status = .open;
      case ('st', ['ended']):
        status = .ended;
      case ('severity', ['critical']):
        severity = .critical;
      case ('severity', ['error']):
        severity = .error;
      case ('severity', ['warning']):
        severity = .warning;
      case ('sort', ['sev']):
        sort = .severity;
      case ('sort', ['new']):
        sort = .newest;
      case ('sort', ['chg']):
        sort = .changed;
      case _:
        return null;
    }
  }
  return ConsoleIncidentQuery(status: status, severity: severity, sort: sort);
}

/// The one address that the console writes for [query], without defaults.
Uri incidentAddress(ConsoleIncidentQuery query) {
  final terms = {
    'st': ?switch (query.status) {
      .all => null,
      .open => 'open',
      .ended => 'ended',
    },
    'severity': ?switch (query.severity) {
      .any => null,
      .critical => 'critical',
      .error => 'error',
      .warning => 'warning',
    },
    'sort': ?switch (query.sort) {
      .severity => null,
      .newest => 'new',
      .changed => 'chg',
    },
  };
  return Uri(path: '/incidents', queryParameters: terms.isEmpty ? null : terms);
}
