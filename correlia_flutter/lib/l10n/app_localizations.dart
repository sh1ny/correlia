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
  /// **'Search, filters and order'**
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

  /// No description provided for @groupChoice.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get groupChoice;

  /// No description provided for @groupNone.
  ///
  /// In en, this message translates to:
  /// **'Not grouped'**
  String get groupNone;

  /// No description provided for @groupTeam.
  ///
  /// In en, this message translates to:
  /// **'By team'**
  String get groupTeam;

  /// No description provided for @groupRule.
  ///
  /// In en, this message translates to:
  /// **'By rule'**
  String get groupRule;

  /// No description provided for @groupOwner.
  ///
  /// In en, this message translates to:
  /// **'By owner'**
  String get groupOwner;

  /// No description provided for @groupNote.
  ///
  /// In en, this message translates to:
  /// **'Groups open incidents. The group of the incident that comes first in the chosen order is at the top.'**
  String get groupNote;

  /// No description provided for @nameChoice.
  ///
  /// In en, this message translates to:
  /// **'{kind, select, team{Team} owner{Owner} rule{Rule} other{Source}}'**
  String nameChoice(String kind);

  /// No description provided for @nameAny.
  ///
  /// In en, this message translates to:
  /// **'{kind, select, team{Any team} owner{Any owner} rule{Any rule} other{Any source}}'**
  String nameAny(String kind);

  /// No description provided for @teamMine.
  ///
  /// In en, this message translates to:
  /// **'My teams'**
  String get teamMine;

  /// Stands beside My teams
  ///
  /// In en, this message translates to:
  /// **'where you are a member'**
  String get teamMineNote;

  /// No description provided for @teamNone.
  ///
  /// In en, this message translates to:
  /// **'No team'**
  String get teamNone;

  /// No description provided for @ownerMe.
  ///
  /// In en, this message translates to:
  /// **'Acknowledged by me'**
  String get ownerMe;

  /// No description provided for @ownerFree.
  ///
  /// In en, this message translates to:
  /// **'Not acknowledged'**
  String get ownerFree;

  /// Takes the place of a name from a link until the server answers
  ///
  /// In en, this message translates to:
  /// **'{kind, select, team{Chosen team} owner{Chosen person} rule{Chosen rule} other{Chosen source}}'**
  String nameChosen(String kind);

  /// Takes the place of a name that the server did not return, for whatever reason
  ///
  /// In en, this message translates to:
  /// **'{kind, select, team{Team not available} owner{Person not available} rule{Rule not available} other{Source not available}}'**
  String nameGone(String kind);

  /// Speaks a team with its key
  ///
  /// In en, this message translates to:
  /// **'{name}, key {key}'**
  String nameWithKey(String name, String key);

  /// Takes the place of the name of a source that has none
  ///
  /// In en, this message translates to:
  /// **'ID {id}'**
  String sourceUnnamed(String id);

  /// Spoken name of the field in the menu
  ///
  /// In en, this message translates to:
  /// **'{kind, select, team{Find a team} owner{Find a person} rule{Find a rule} other{Find a source}}'**
  String nameFind(String kind);

  /// No description provided for @nameHint.
  ///
  /// In en, this message translates to:
  /// **'{kind, select, team{Team name or key} owner{Email address} rule{Rule name} other{Source name or ID}}'**
  String nameHint(String kind);

  /// No description provided for @nameNote.
  ///
  /// In en, this message translates to:
  /// **'{kind, select, team{Any team includes incidents without a team.} owner{The person who acknowledged the incident. Any owner includes incidents that nobody acknowledged.} rule{The rule that opened the incident.} other{Finds incidents with at least one alert from this source, current or past.}}'**
  String nameNote(String kind);

  /// No description provided for @namesLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading names'**
  String get namesLoading;

  /// No description provided for @namesSearching.
  ///
  /// In en, this message translates to:
  /// **'Looking for more names'**
  String get namesSearching;

  /// No description provided for @namesBusy.
  ///
  /// In en, this message translates to:
  /// **'The server is busy. The names did not load.'**
  String get namesBusy;

  /// No description provided for @namesFailed.
  ///
  /// In en, this message translates to:
  /// **'The names did not load.'**
  String get namesFailed;

  /// No description provided for @namesOffline.
  ///
  /// In en, this message translates to:
  /// **'Names appear when the connection is back.'**
  String get namesOffline;

  /// No description provided for @namesMore.
  ///
  /// In en, this message translates to:
  /// **'First 50 shown. Type more of {kind, select, team{the name or key} owner{the address} rule{the name} other{the name or ID}}.'**
  String namesMore(String kind);

  /// No description provided for @namesNone.
  ///
  /// In en, this message translates to:
  /// **'{kind, select, team{There is no team to choose yet.} owner{There is no person to choose yet.} rule{There is no rule to choose yet.} other{There is no source to choose yet.}}'**
  String namesNone(String kind);

  /// No description provided for @namesUnmatched.
  ///
  /// In en, this message translates to:
  /// **'Nothing starts with \"{text}\".'**
  String namesUnmatched(String text);

  /// No description provided for @nameLong.
  ///
  /// In en, this message translates to:
  /// **'Use at most 254 characters. This text has {count}.'**
  String nameLong(int count);

  /// No description provided for @tryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get tryAgain;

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

  /// No description provided for @keepsGroup.
  ///
  /// In en, this message translates to:
  /// **'Keeps the group'**
  String get keepsGroup;

  /// No description provided for @keepsBoth.
  ///
  /// In en, this message translates to:
  /// **'Keeps order and group'**
  String get keepsBoth;

  /// Opens the choices in a narrow window. The count leaves out the order and the group
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Filters} other{Filters, {count} set}}'**
  String filters(int count);

  /// Spoken name of the search field and its hint when the longer one does not fit
  ///
  /// In en, this message translates to:
  /// **'Search incidents'**
  String get searchName;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Number, rule, host, owner or alert'**
  String get searchHint;

  /// No description provided for @search.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get search;

  /// No description provided for @clearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get clearSearch;

  /// No description provided for @searchPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Search text stays in browser history and shared links. Do not enter secrets.'**
  String get searchPrivacy;

  /// No description provided for @searchLong.
  ///
  /// In en, this message translates to:
  /// **'Use at most 128 characters. This text has {count}.'**
  String searchLong(int count);

  /// No description provided for @searchControl.
  ///
  /// In en, this message translates to:
  /// **'Remove the control characters, for example a tab.'**
  String get searchControl;

  /// No description provided for @pendingSearch.
  ///
  /// In en, this message translates to:
  /// **'Search is not applied yet.'**
  String get pendingSearch;

  /// No description provided for @pendingTimes.
  ///
  /// In en, this message translates to:
  /// **'Opening times are not applied yet.'**
  String get pendingTimes;

  /// No description provided for @pendingBoth.
  ///
  /// In en, this message translates to:
  /// **'Search and opening times are not applied yet.'**
  String get pendingBoth;

  /// No description provided for @stillUsesText.
  ///
  /// In en, this message translates to:
  /// **'The list still uses \"{text}\".'**
  String stillUsesText(String text);

  /// No description provided for @stillUsesTimes.
  ///
  /// In en, this message translates to:
  /// **'The list still uses opening times {range}.'**
  String stillUsesTimes(String range);

  /// No description provided for @stillUsesBoth.
  ///
  /// In en, this message translates to:
  /// **'The list still uses \"{text}\" and opening times {range}.'**
  String stillUsesBoth(String text, String range);

  /// Name beside the opening times in a narrow window
  ///
  /// In en, this message translates to:
  /// **'Opened'**
  String get openedChoice;

  /// No description provided for @openedName.
  ///
  /// In en, this message translates to:
  /// **'Opening time'**
  String get openedName;

  /// No description provided for @openedAny.
  ///
  /// In en, this message translates to:
  /// **'Any opening time'**
  String get openedAny;

  /// No description provided for @openedAnySpoken.
  ///
  /// In en, this message translates to:
  /// **'any'**
  String get openedAnySpoken;

  /// No description provided for @openedRange.
  ///
  /// In en, this message translates to:
  /// **'Opened {range}'**
  String openedRange(String range);

  /// Takes the place of a range that leaves the search field too little room
  ///
  /// In en, this message translates to:
  /// **'Opening times set'**
  String get openedShort;

  /// No description provided for @rangeBetween.
  ///
  /// In en, this message translates to:
  /// **'{from} to {until}'**
  String rangeBetween(String from, String until);

  /// No description provided for @rangeFrom.
  ///
  /// In en, this message translates to:
  /// **'from {time}'**
  String rangeFrom(String time);

  /// No description provided for @rangeBefore.
  ///
  /// In en, this message translates to:
  /// **'before {time}'**
  String rangeBefore(String time);

  /// No description provided for @dayOfYear.
  ///
  /// In en, this message translates to:
  /// **'{day}'**
  String dayOfYear(DateTime day);

  /// No description provided for @dayWithYear.
  ///
  /// In en, this message translates to:
  /// **'{day}'**
  String dayWithYear(DateTime day);

  /// No description provided for @fullDay.
  ///
  /// In en, this message translates to:
  /// **'{day}'**
  String fullDay(DateTime day);

  /// No description provided for @timeOnDay.
  ///
  /// In en, this message translates to:
  /// **'{time} on {day}'**
  String timeOnDay(String time, String day);

  /// No description provided for @timeFrom.
  ///
  /// In en, this message translates to:
  /// **'From'**
  String get timeFrom;

  /// No description provided for @timeBefore.
  ///
  /// In en, this message translates to:
  /// **'Before'**
  String get timeBefore;

  /// No description provided for @timeHelp.
  ///
  /// In en, this message translates to:
  /// **'Your local time, for example {example}. A time without a date means today.'**
  String timeHelp(String example);

  /// No description provided for @timeWrong.
  ///
  /// In en, this message translates to:
  /// **'Enter a real date and time, for example {example}.'**
  String timeWrong(String example);

  /// No description provided for @timeSkipped.
  ///
  /// In en, this message translates to:
  /// **'The clocks skipped {time}. Enter a time before {from} or from {until}.'**
  String timeSkipped(String time, String from, String until);

  /// No description provided for @timeTwice.
  ///
  /// In en, this message translates to:
  /// **'{time} came twice on {day}. Which one?'**
  String timeTwice(String time, String day);

  /// No description provided for @timeFirst.
  ///
  /// In en, this message translates to:
  /// **'First, {zone}'**
  String timeFirst(String zone);

  /// No description provided for @timeSecond.
  ///
  /// In en, this message translates to:
  /// **'Second, {zone}'**
  String timeSecond(String zone);

  /// No description provided for @timeChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose the first or the second {time}.'**
  String timeChoose(String time);

  /// No description provided for @timeOrder.
  ///
  /// In en, this message translates to:
  /// **'Before must be later than From.'**
  String get timeOrder;

  /// No description provided for @applyTimes.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get applyTimes;

  /// No description provided for @removeTimes.
  ///
  /// In en, this message translates to:
  /// **'Remove times'**
  String get removeTimes;

  /// Takes the place of the choices behind Filters when a link has a wrong time
  ///
  /// In en, this message translates to:
  /// **'Correct the opening time'**
  String get correctTime;

  /// No description provided for @foundInCurrent.
  ///
  /// In en, this message translates to:
  /// **'Found in a current alert'**
  String get foundInCurrent;

  /// No description provided for @foundInPast.
  ///
  /// In en, this message translates to:
  /// **'Found in a past alert'**
  String get foundInPast;

  /// Names the box of views, and the button before the saved ones are known
  ///
  /// In en, this message translates to:
  /// **'Views'**
  String get views;

  /// No description provided for @viewChoice.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get viewChoice;

  /// No description provided for @viewNone.
  ///
  /// In en, this message translates to:
  /// **'No view'**
  String get viewNone;

  /// No description provided for @viewNoneSpoken.
  ///
  /// In en, this message translates to:
  /// **'none of your views'**
  String get viewNoneSpoken;

  /// No description provided for @viewNoneOld.
  ///
  /// In en, this message translates to:
  /// **'none'**
  String get viewNoneOld;

  /// No description provided for @viewsLoadingSpoken.
  ///
  /// In en, this message translates to:
  /// **'loading'**
  String get viewsLoadingSpoken;

  /// No description provided for @viewAll.
  ///
  /// In en, this message translates to:
  /// **'All incidents'**
  String get viewAll;

  /// No description provided for @viewWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for my teams'**
  String get viewWaiting;

  /// No description provided for @viewWaitingNote.
  ///
  /// In en, this message translates to:
  /// **'not acknowledged'**
  String get viewWaitingNote;

  /// Tells the view from the owner of the same name, which also finds ended incidents
  ///
  /// In en, this message translates to:
  /// **'open only'**
  String get viewMineNote;

  /// No description provided for @viewTwin.
  ///
  /// In en, this message translates to:
  /// **'Same choices as {name}'**
  String viewTwin(String name);

  /// No description provided for @viewUnreadable.
  ///
  /// In en, this message translates to:
  /// **'This version of the console cannot open it. You can still remove it.'**
  String get viewUnreadable;

  /// No description provided for @viewsHint.
  ///
  /// In en, this message translates to:
  /// **'Change a filter to save a view of your own.'**
  String get viewsHint;

  /// No description provided for @viewsOffline.
  ///
  /// In en, this message translates to:
  /// **'You can save and remove views when the connection is back.'**
  String get viewsOffline;

  /// No description provided for @viewsUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This server does not keep saved views.'**
  String get viewsUnsupported;

  /// No description provided for @viewsLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading your views.'**
  String get viewsLoading;

  /// No description provided for @viewsFull.
  ///
  /// In en, this message translates to:
  /// **'You have ten saved views, the most possible. Remove one to save another.'**
  String get viewsFull;

  /// No description provided for @viewSave.
  ///
  /// In en, this message translates to:
  /// **'Save as view'**
  String get viewSave;

  /// No description provided for @viewSaveShort.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get viewSaveShort;

  /// No description provided for @viewDrop.
  ///
  /// In en, this message translates to:
  /// **'Remove a view'**
  String get viewDrop;

  /// No description provided for @viewDropWhich.
  ///
  /// In en, this message translates to:
  /// **'Remove which view?'**
  String get viewDropWhich;

  /// No description provided for @viewBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get viewBack;

  /// No description provided for @viewName.
  ///
  /// In en, this message translates to:
  /// **'View name'**
  String get viewName;

  /// No description provided for @viewKeeps.
  ///
  /// In en, this message translates to:
  /// **'Only you see this view. It keeps the applied filters, order and grouping.'**
  String get viewKeeps;

  /// No description provided for @viewKeepsTimes.
  ///
  /// In en, this message translates to:
  /// **'Opening times keep their dates.'**
  String get viewKeepsTimes;

  /// No description provided for @viewKeepsText.
  ///
  /// In en, this message translates to:
  /// **'The search text is stored on the server.'**
  String get viewKeepsText;

  /// No description provided for @viewLeavesText.
  ///
  /// In en, this message translates to:
  /// **'The new search is not applied, so it is not saved.'**
  String get viewLeavesText;

  /// No description provided for @viewLeavesTimes.
  ///
  /// In en, this message translates to:
  /// **'The new opening times are not applied, so they are not saved.'**
  String get viewLeavesTimes;

  /// No description provided for @viewLeavesBoth.
  ///
  /// In en, this message translates to:
  /// **'The new search and opening times are not applied, so they are not saved.'**
  String get viewLeavesBoth;

  /// No description provided for @viewAlready.
  ///
  /// In en, this message translates to:
  /// **'{name} already keeps the same choices.'**
  String viewAlready(String name);

  /// No description provided for @viewSubmit.
  ///
  /// In en, this message translates to:
  /// **'Save view'**
  String get viewSubmit;

  /// No description provided for @viewSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving'**
  String get viewSaving;

  /// No description provided for @viewCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get viewCancel;

  /// No description provided for @viewNameless.
  ///
  /// In en, this message translates to:
  /// **'Enter a name.'**
  String get viewNameless;

  /// No description provided for @viewLong.
  ///
  /// In en, this message translates to:
  /// **'Use at most 64 characters. This name has {count}.'**
  String viewLong(int count);

  /// No description provided for @viewTaken.
  ///
  /// In en, this message translates to:
  /// **'There is already a view called \"{name}\".'**
  String viewTaken(String name);

  /// No description provided for @viewControl.
  ///
  /// In en, this message translates to:
  /// **'Remove the control characters, for example a tab.'**
  String get viewControl;

  /// No description provided for @viewSaveUnknown.
  ///
  /// In en, this message translates to:
  /// **'Correlia could not confirm that the view was saved. Look at your views before you try again.'**
  String get viewSaveUnknown;

  /// No description provided for @viewRemoveUnknown.
  ///
  /// In en, this message translates to:
  /// **'Correlia could not confirm that the view was removed. Look at your views before you try again.'**
  String get viewRemoveUnknown;

  /// No description provided for @viewSaved.
  ///
  /// In en, this message translates to:
  /// **'View {name} saved.'**
  String viewSaved(String name);

  /// No description provided for @viewRemoved.
  ///
  /// In en, this message translates to:
  /// **'View {name} removed.'**
  String viewRemoved(String name);

  /// No description provided for @viewAsk.
  ///
  /// In en, this message translates to:
  /// **'Remove this view?'**
  String get viewAsk;

  /// No description provided for @viewAskNote.
  ///
  /// In en, this message translates to:
  /// **'The list and its filters stay as they are. You cannot undo this.'**
  String get viewAskNote;

  /// No description provided for @viewRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove view'**
  String get viewRemove;

  /// No description provided for @viewRemoving.
  ///
  /// In en, this message translates to:
  /// **'Removing'**
  String get viewRemoving;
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
