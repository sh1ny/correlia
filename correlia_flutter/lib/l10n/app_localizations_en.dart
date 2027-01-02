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
  String get listChoices => 'Search, filters and order';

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
  String get groupChoice => 'Group';

  @override
  String get groupNone => 'Not grouped';

  @override
  String get groupTeam => 'By team';

  @override
  String get groupRule => 'By rule';

  @override
  String get groupOwner => 'By owner';

  @override
  String get groupNote =>
      'Groups open incidents. The group of the incident that comes first in the chosen order is at the top.';

  @override
  String nameChoice(String kind) {
    String _temp0 = intl.Intl.selectLogic(
      kind,
      {
        'team': 'Team',
        'owner': 'Owner',
        'rule': 'Rule',
        'other': 'Source',
      },
    );
    return '$_temp0';
  }

  @override
  String nameAny(String kind) {
    String _temp0 = intl.Intl.selectLogic(
      kind,
      {
        'team': 'Any team',
        'owner': 'Any owner',
        'rule': 'Any rule',
        'other': 'Any source',
      },
    );
    return '$_temp0';
  }

  @override
  String get teamMine => 'My teams';

  @override
  String get teamMineNote => 'where you are a member';

  @override
  String get teamNone => 'No team';

  @override
  String get ownerMe => 'Acknowledged by me';

  @override
  String get ownerFree => 'Not acknowledged';

  @override
  String nameChosen(String kind) {
    String _temp0 = intl.Intl.selectLogic(
      kind,
      {
        'team': 'Chosen team',
        'owner': 'Chosen person',
        'rule': 'Chosen rule',
        'other': 'Chosen source',
      },
    );
    return '$_temp0';
  }

  @override
  String nameGone(String kind) {
    String _temp0 = intl.Intl.selectLogic(
      kind,
      {
        'team': 'Team not available',
        'owner': 'Person not available',
        'rule': 'Rule not available',
        'other': 'Source not available',
      },
    );
    return '$_temp0';
  }

  @override
  String nameWithKey(String name, String key) {
    return '$name, key $key';
  }

  @override
  String sourceUnnamed(String id) {
    return 'ID $id';
  }

  @override
  String nameFind(String kind) {
    String _temp0 = intl.Intl.selectLogic(
      kind,
      {
        'team': 'Find a team',
        'owner': 'Find a person',
        'rule': 'Find a rule',
        'other': 'Find a source',
      },
    );
    return '$_temp0';
  }

  @override
  String nameHint(String kind) {
    String _temp0 = intl.Intl.selectLogic(
      kind,
      {
        'team': 'Team name or key',
        'owner': 'Email address',
        'rule': 'Rule name',
        'other': 'Source name or ID',
      },
    );
    return '$_temp0';
  }

  @override
  String nameNote(String kind) {
    String _temp0 = intl.Intl.selectLogic(
      kind,
      {
        'team': 'Any team includes incidents without a team.',
        'owner':
            'The person who acknowledged the incident. Any owner includes incidents that nobody acknowledged.',
        'rule': 'The rule that opened the incident.',
        'other':
            'Finds incidents with at least one alert from this source, current or past.',
      },
    );
    return '$_temp0';
  }

  @override
  String get namesLoading => 'Loading names';

  @override
  String get namesSearching => 'Looking for more names';

  @override
  String get namesBusy => 'The server is busy. The names did not load.';

  @override
  String get namesFailed => 'The names did not load.';

  @override
  String get namesOffline => 'Names appear when the connection is back.';

  @override
  String namesMore(String kind) {
    String _temp0 = intl.Intl.selectLogic(
      kind,
      {
        'team': 'the name or key',
        'owner': 'the address',
        'rule': 'the name',
        'other': 'the name or ID',
      },
    );
    return 'First 50 shown. Type more of $_temp0.';
  }

  @override
  String namesNone(String kind) {
    String _temp0 = intl.Intl.selectLogic(
      kind,
      {
        'team': 'There is no team to choose yet.',
        'owner': 'There is no person to choose yet.',
        'rule': 'There is no rule to choose yet.',
        'other': 'There is no source to choose yet.',
      },
    );
    return '$_temp0';
  }

  @override
  String namesUnmatched(String text) {
    return 'Nothing starts with \"$text\".';
  }

  @override
  String nameLong(int count) {
    return 'Use at most 254 characters. This text has $count.';
  }

  @override
  String get tryAgain => 'Try again';

  @override
  String get clearFilters => 'Clear filters';

  @override
  String get keepsOrder => 'Keeps the order';

  @override
  String get keepsGroup => 'Keeps the group';

  @override
  String get keepsBoth => 'Keeps order and group';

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

  @override
  String get searchName => 'Search incidents';

  @override
  String get searchHint => 'Number, rule, host, owner or alert';

  @override
  String get search => 'Search';

  @override
  String get clearSearch => 'Clear search';

  @override
  String get searchPrivacy =>
      'Search text stays in browser history and shared links. Do not enter secrets.';

  @override
  String searchLong(int count) {
    return 'Use at most 128 characters. This text has $count.';
  }

  @override
  String get searchControl =>
      'Remove the control characters, for example a tab.';

  @override
  String get pendingSearch => 'Search is not applied yet.';

  @override
  String get pendingTimes => 'Opening times are not applied yet.';

  @override
  String get pendingBoth => 'Search and opening times are not applied yet.';

  @override
  String stillUsesText(String text) {
    return 'The list still uses \"$text\".';
  }

  @override
  String stillUsesTimes(String range) {
    return 'The list still uses opening times $range.';
  }

  @override
  String stillUsesBoth(String text, String range) {
    return 'The list still uses \"$text\" and opening times $range.';
  }

  @override
  String get openedChoice => 'Opened';

  @override
  String get openedName => 'Opening time';

  @override
  String get openedAny => 'Any opening time';

  @override
  String get openedAnySpoken => 'any';

  @override
  String openedRange(String range) {
    return 'Opened $range';
  }

  @override
  String get openedShort => 'Opening times set';

  @override
  String rangeBetween(String from, String until) {
    return '$from to $until';
  }

  @override
  String rangeFrom(String time) {
    return 'from $time';
  }

  @override
  String rangeBefore(String time) {
    return 'before $time';
  }

  @override
  String dayOfYear(DateTime day) {
    final intl.DateFormat dayDateFormat = intl.DateFormat('d MMM', localeName);
    final String dayString = dayDateFormat.format(day);

    return '$dayString';
  }

  @override
  String dayWithYear(DateTime day) {
    final intl.DateFormat dayDateFormat = intl.DateFormat(
      'd MMM y',
      localeName,
    );
    final String dayString = dayDateFormat.format(day);

    return '$dayString';
  }

  @override
  String fullDay(DateTime day) {
    final intl.DateFormat dayDateFormat = intl.DateFormat(
      'd MMMM y',
      localeName,
    );
    final String dayString = dayDateFormat.format(day);

    return '$dayString';
  }

  @override
  String timeOnDay(String time, String day) {
    return '$time on $day';
  }

  @override
  String get timeFrom => 'From';

  @override
  String get timeBefore => 'Before';

  @override
  String timeHelp(String example) {
    return 'Your local time, for example $example. A time without a date means today.';
  }

  @override
  String timeWrong(String example) {
    return 'Enter a real date and time, for example $example.';
  }

  @override
  String timeSkipped(String time, String from, String until) {
    return 'The clocks skipped $time. Enter a time before $from or from $until.';
  }

  @override
  String timeTwice(String time, String day) {
    return '$time came twice on $day. Which one?';
  }

  @override
  String timeFirst(String zone) {
    return 'First, $zone';
  }

  @override
  String timeSecond(String zone) {
    return 'Second, $zone';
  }

  @override
  String timeChoose(String time) {
    return 'Choose the first or the second $time.';
  }

  @override
  String get timeOrder => 'Before must be later than From.';

  @override
  String get applyTimes => 'Apply';

  @override
  String get removeTimes => 'Remove times';

  @override
  String get correctTime => 'Correct the opening time';

  @override
  String get foundInCurrent => 'Found in a current alert';

  @override
  String get foundInPast => 'Found in a past alert';

  @override
  String get views => 'Views';

  @override
  String get viewChoice => 'View';

  @override
  String get viewNone => 'No view';

  @override
  String get viewNoneSpoken => 'none of your views';

  @override
  String get viewNoneOld => 'none';

  @override
  String get viewsLoadingSpoken => 'loading';

  @override
  String get viewAll => 'All incidents';

  @override
  String get viewWaiting => 'Waiting for my teams';

  @override
  String get viewWaitingNote => 'not acknowledged';

  @override
  String get viewMineNote => 'open only';

  @override
  String viewTwin(String name) {
    return 'Same choices as $name';
  }

  @override
  String get viewUnreadable =>
      'This version of the console cannot open it. You can still remove it.';

  @override
  String get viewsHint => 'Change a filter to save a view of your own.';

  @override
  String get viewsOffline =>
      'You can save and remove views when the connection is back.';

  @override
  String get viewsUnsupported => 'This server does not keep saved views.';

  @override
  String get viewsLoading => 'Loading your views.';

  @override
  String get viewsFull =>
      'You have ten saved views, the most possible. Remove one to save another.';

  @override
  String get viewSave => 'Save as view';

  @override
  String get viewSaveShort => 'Save';

  @override
  String get viewDrop => 'Remove a view';

  @override
  String get viewDropWhich => 'Remove which view?';

  @override
  String get viewBack => 'Back';

  @override
  String get viewName => 'View name';

  @override
  String get viewKeeps =>
      'Only you see this view. It keeps the applied filters, order and grouping.';

  @override
  String get viewKeepsTimes => 'Opening times keep their dates.';

  @override
  String get viewKeepsText => 'The search text is stored on the server.';

  @override
  String get viewLeavesText =>
      'The new search is not applied, so it is not saved.';

  @override
  String get viewLeavesTimes =>
      'The new opening times are not applied, so they are not saved.';

  @override
  String get viewLeavesBoth =>
      'The new search and opening times are not applied, so they are not saved.';

  @override
  String viewAlready(String name) {
    return '$name already keeps the same choices.';
  }

  @override
  String get viewSubmit => 'Save view';

  @override
  String get viewSaving => 'Saving';

  @override
  String get viewCancel => 'Cancel';

  @override
  String get viewNameless => 'Enter a name.';

  @override
  String viewLong(int count) {
    return 'Use at most 64 characters. This name has $count.';
  }

  @override
  String viewTaken(String name) {
    return 'There is already a view called \"$name\".';
  }

  @override
  String get viewControl => 'Remove the control characters, for example a tab.';

  @override
  String get viewSaveUnknown =>
      'Correlia could not confirm that the view was saved. Look at your views before you try again.';

  @override
  String get viewRemoveUnknown =>
      'Correlia could not confirm that the view was removed. Look at your views before you try again.';

  @override
  String viewSaved(String name) {
    return 'View $name saved.';
  }

  @override
  String viewRemoved(String name) {
    return 'View $name removed.';
  }

  @override
  String get viewAsk => 'Remove this view?';

  @override
  String get viewAskNote =>
      'The list and its filters stay as they are. You cannot undo this.';

  @override
  String get viewRemove => 'Remove view';

  @override
  String get viewRemoving => 'Removing';
}
