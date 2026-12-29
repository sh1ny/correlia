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
}
