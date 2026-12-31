import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en')];

  /// Spoken name of the console navigation
  ///
  /// In en, this message translates to:
  /// **'Main'**
  String get navigation;

  /// No description provided for @openNavigation.
  ///
  /// In en, this message translates to:
  /// **'Open navigation'**
  String get openNavigation;

  /// No description provided for @closeNavigation.
  ///
  /// In en, this message translates to:
  /// **'Close navigation'**
  String get closeNavigation;

  /// Heading above the live lists in the navigation
  ///
  /// In en, this message translates to:
  /// **'Watch'**
  String get watch;

  /// No description provided for @incidentsTitle.
  ///
  /// In en, this message translates to:
  /// **'Incidents'**
  String get incidentsTitle;

  /// No description provided for @alertsTitle.
  ///
  /// In en, this message translates to:
  /// **'Alerts'**
  String get alertsTitle;

  /// Open incidents after the Incidents link
  ///
  /// In en, this message translates to:
  /// **'{count} open'**
  String incidentsOpen(int count);

  /// Firing alerts after the Alerts link
  ///
  /// In en, this message translates to:
  /// **'{count} firing'**
  String alertsFiring(int count);

  /// Spoken name of the Incidents link
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Incidents, {count} open incident} other{Incidents, {count} open incidents}}'**
  String incidentsLink(int count);

  /// Spoken name of the Alerts link
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{Alerts, {count} firing alert} other{Alerts, {count} firing alerts}}'**
  String alertsLink(int count);

  /// Spoken name of the account
  ///
  /// In en, this message translates to:
  /// **'Signed in as {email}, {role, select, viewer{viewer} incidentOperator{operator} other{admin}}'**
  String signedInAs(String email, String role);

  /// Installation role below the address
  ///
  /// In en, this message translates to:
  /// **'{role, select, viewer{Viewer} incidentOperator{Operator} other{Admin}}'**
  String roleName(String role);

  /// No description provided for @signOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get signOut;

  /// Short incident status; a tag beside the rule can add to it
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get statusOpen;

  /// No description provided for @statusResolved.
  ///
  /// In en, this message translates to:
  /// **'Resolved'**
  String get statusResolved;

  /// No description provided for @statusClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get statusClosed;

  /// No description provided for @statusMerged.
  ///
  /// In en, this message translates to:
  /// **'Merged'**
  String get statusMerged;

  /// No description provided for @tagReopened.
  ///
  /// In en, this message translates to:
  /// **'Reopened'**
  String get tagReopened;

  /// No description provided for @tagSplitOff.
  ///
  /// In en, this message translates to:
  /// **'Split off'**
  String get tagSplitOff;

  /// Beside a closed incident
  ///
  /// In en, this message translates to:
  /// **'By hand'**
  String get tagByHand;

  /// Beside a merged incident, naming the incident it went into
  ///
  /// In en, this message translates to:
  /// **'Into {incident}'**
  String tagInto(String incident);

  /// Alerts of an ended incident when none is firing
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{{count} alert} other{{count} alerts}}'**
  String alertCount(int count);

  /// Firing alerts of an incident. The no-break spaces keep a long count whole, so it wraps after of
  ///
  /// In en, this message translates to:
  /// **'{firing} of {members} firing'**
  String firingOf(int firing, int members);

  /// Spoken name of the choices above the list of incidents
  ///
  /// In en, this message translates to:
  /// **'Filters and order'**
  String get listChoices;

  /// Spoken name of a choice with its current value
  ///
  /// In en, this message translates to:
  /// **'{name}: {value}'**
  String choice(String name, String value);

  /// No description provided for @statusChoice.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get statusChoice;

  /// No description provided for @showAll.
  ///
  /// In en, this message translates to:
  /// **'Open and ended'**
  String get showAll;

  /// No description provided for @showOpen.
  ///
  /// In en, this message translates to:
  /// **'Open only'**
  String get showOpen;

  /// No description provided for @showEnded.
  ///
  /// In en, this message translates to:
  /// **'Ended only'**
  String get showEnded;

  /// No description provided for @statusNote.
  ///
  /// In en, this message translates to:
  /// **'Ended incidents are resolved or closed.'**
  String get statusNote;

  /// No description provided for @severityChoice.
  ///
  /// In en, this message translates to:
  /// **'Severity'**
  String get severityChoice;

  /// No description provided for @severityAny.
  ///
  /// In en, this message translates to:
  /// **'Any severity'**
  String get severityAny;

  /// No description provided for @severityCritical.
  ///
  /// In en, this message translates to:
  /// **'Critical only'**
  String get severityCritical;

  /// No description provided for @severityError.
  ///
  /// In en, this message translates to:
  /// **'Error and above'**
  String get severityError;

  /// No description provided for @severityWarning.
  ///
  /// In en, this message translates to:
  /// **'Warning and above'**
  String get severityWarning;

  /// No description provided for @severityNote.
  ///
  /// In en, this message translates to:
  /// **'Open incidents count by severity now, ended ones by their peak. Unknown counts as below warning.'**
  String get severityNote;

  /// No description provided for @orderChoice.
  ///
  /// In en, this message translates to:
  /// **'Order'**
  String get orderChoice;

  /// No description provided for @orderSeverity.
  ///
  /// In en, this message translates to:
  /// **'Most severe first'**
  String get orderSeverity;

  /// No description provided for @orderNewest.
  ///
  /// In en, this message translates to:
  /// **'Newest first'**
  String get orderNewest;

  /// No description provided for @orderChanged.
  ///
  /// In en, this message translates to:
  /// **'Last change first'**
  String get orderChanged;

  /// No description provided for @orderNote.
  ///
  /// In en, this message translates to:
  /// **'Orders open incidents. Ended ones follow, last change first.'**
  String get orderNote;

  /// Marks the order that the list has without a choice
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get orderDefault;

  /// Takes the place of the order when only ended incidents show
  ///
  /// In en, this message translates to:
  /// **'Ordered by last change'**
  String get orderOfEnded;

  /// No description provided for @clearFilters.
  ///
  /// In en, this message translates to:
  /// **'Clear filters'**
  String get clearFilters;

  /// Says beside Clear filters what it does not reset
  ///
  /// In en, this message translates to:
  /// **'Keeps the order'**
  String get keepsOrder;

  /// Opens the choices in a narrow window. The count leaves out the order
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Filters} other{Filters, {count} set}}'**
  String filters(int count);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
