// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get navigation => 'Main';

  @override
  String get openNavigation => 'Open navigation';

  @override
  String get closeNavigation => 'Close navigation';

  @override
  String get watch => 'Watch';

  @override
  String get incidentsTitle => 'Incidents';

  @override
  String get alertsTitle => 'Alerts';

  @override
  String incidentsOpen(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString open';
  }

  @override
  String alertsFiring(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString firing';
  }

  @override
  String incidentsLink(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Incidents, $countString open incidents',
      one: 'Incidents, $countString open incident',
    );
    return '$_temp0';
  }

  @override
  String alertsLink(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Alerts, $countString firing alerts',
      one: 'Alerts, $countString firing alert',
    );
    return '$_temp0';
  }

  @override
  String signedInAs(String email, String role) {
    String _temp0 = intl.Intl.selectLogic(
      role,
      {
        'viewer': 'viewer',
        'incidentOperator': 'operator',
        'other': 'admin',
      },
    );
    return 'Signed in as $email, $_temp0';
  }

  @override
  String roleName(String role) {
    String _temp0 = intl.Intl.selectLogic(
      role,
      {
        'viewer': 'Viewer',
        'incidentOperator': 'Operator',
        'other': 'Admin',
      },
    );
    return '$_temp0';
  }

  @override
  String get signOut => 'Sign out';

  @override
  String get statusOpen => 'Open';

  @override
  String get statusResolved => 'Resolved';

  @override
  String get statusClosed => 'Closed';

  @override
  String get statusMerged => 'Merged';

  @override
  String get tagReopened => 'Reopened';

  @override
  String get tagSplitOff => 'Split off';

  @override
  String get tagByHand => 'By hand';

  @override
  String tagInto(String incident) {
    return 'Into $incident';
  }

  @override
  String alertCount(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString alerts',
      one: '$countString alert',
    );
    return '$_temp0';
  }

  @override
  String firingOf(int firing, int members) {
    final intl.NumberFormat firingNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String firingString = firingNumberFormat.format(firing);
    final intl.NumberFormat membersNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String membersString = membersNumberFormat.format(members);

    return '$firingString of $membersString firing';
  }

  @override
  String get listChoices => 'Filters and order';

  @override
  String choice(String name, String value) {
    return '$name: $value';
  }

  @override
  String get statusChoice => 'Status';

  @override
  String get showAll => 'Open and ended';

  @override
  String get showOpen => 'Open only';

  @override
  String get showEnded => 'Ended only';

  @override
  String get statusNote => 'Ended incidents are resolved or closed.';

  @override
  String get severityChoice => 'Severity';

  @override
  String get severityAny => 'Any severity';

  @override
  String get severityCritical => 'Critical only';

  @override
  String get severityError => 'Error and above';

  @override
  String get severityWarning => 'Warning and above';

  @override
  String get severityNote =>
      'Open incidents count by severity now, ended ones by their peak. Unknown counts as below warning.';

  @override
  String get orderChoice => 'Order';

  @override
  String get orderSeverity => 'Most severe first';

  @override
  String get orderNewest => 'Newest first';

  @override
  String get orderChanged => 'Last change first';

  @override
  String get orderNote =>
      'Orders open incidents. Ended ones follow, last change first.';

  @override
  String get orderDefault => 'Default';

  @override
  String get orderOfEnded => 'Ordered by last change';

  @override
  String get clearFilters => 'Clear filters';

  @override
  String get keepsOrder => 'Keeps the order';

  @override
  String filters(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Filters, $count set',
      zero: 'Filters',
    );
    return '$_temp0';
  }
}
