/// In-app copy. Humour is short, phlegmatic, and off primary actions.
abstract final class Copy {
  static const appName = 'Bearable Timesheet';
  static const signIn = 'Sign in with Google';
  static const signInInterrupted =
      'That sign-in did not finish. Have another go.';
  static const save = 'Save';
  static const add = 'Add';
  static const unlock = 'Unlock';
  static const invite = 'Invite';
  static const inviteAgain = 'Invite Again';
  static const createWorkspace = 'Create Workspace';
  static const pickWorkspaceTitle = 'Which workspace?';
  static const pickWorkspaceBody =
      'You belong to more than one. Choose where to continue.';
  static const createAnotherWorkspace = 'Create Another Workspace';
  static const duplicate = 'Duplicate';
  static const entryActions = 'Entry actions';
  static const usualDay = 'Usual day';
  static const usualAlreadyLogged = 'Those usual rows are already on the day.';
  static const nothingToAdd = 'Nothing to add.';
  static const usualDayEmpty = 'It learns from your days.';
  static const copyLastDay = 'Copy last working day';
  static const copyUsualDay = 'Copy Usual Day';
  static const copyLastDayLabel = 'Copy Last Day';
  static const copyUsualDayShort = 'Usual';
  static const copyLastDayShort = 'Last';

  static const _weekdayNames = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];
  static const _weekdayIds = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

  /// [weekday] is DateTime.weekday, Monday = 1.
  static String weekdayName(int weekday) => _weekdayNames[weekday - 1];

  static String copyUsualWeekday(int weekday) =>
      'Copy Usual ${weekdayName(weekday)}';

  static String copyUsualWeekdayShort(int weekday) =>
      'Usual ${weekdayShort(_weekdayIds[weekday - 1])}';

  static String usualWeekdayTitle(int weekday) =>
      'Usual ${weekdayName(weekday)}';

  static String usualWeekdayEmpty(int weekday) =>
      'It learns from your ${weekdayName(weekday)}s.';
  static const sameAsLast = 'Same as Last';
  static const sameAsLastEmpty =
      'Invite one person first. Then this has a pattern.';
  static const recentDescriptions = 'Recent descriptions';
  static const recentDescriptionsShort = 'Recent.';
  static const replace = 'Replace';
  static const undo = 'Undo';
  static const delete = 'Delete';
  static const undelete = 'Undelete';
  static const deletedLabel = 'Deleting. As requested.';
  static const reportThisWeek = 'This week';
  static const reportLastWeek = 'Last week';
  static const reportLast7Days = 'Last 7 days';
  static const reportThisMonth = 'This month';
  static const reportChooseDates = 'Choose dates';

  static const login = 'Login';
  static const deferredFailed = 'That did not load. Again?';
  static const orEmailLink = 'Or have a link emailed to you.';
  static const linkEmail = 'Email';
  static const sendLink = 'Send Link';
  static const linkSent = 'Link sent. Check your inbox.';
  static const linkSentDetail =
      'It works once, for a while, in this browser or any other.';
  static const linkEmailNeeded = 'An email address would help.';
  static const linkConfirmTitle = 'Which address was that?';
  static const linkConfirmHint =
      'This link was opened somewhere new. Type the address it was sent to.';
  static const linkConfirm = 'Sign In';
  static const linkGoogleAttach =
      "That address already uses an email link. We've sent one - click it and Google will be attached.";
  static const linkStale =
      'That link has been used or has expired. Send another.';
  static const linkWrongEmail = 'That is not the address the link was sent to.';
  static const logged = 'Noted.';
  static const emptyDay =
      'Nothing as yet. The day remains uncommitted. Add a row, or fill from usual.';
  static const locked =
      'Eight days old, or older. An admin may reopen it, as the mood takes them.';
  static const futureDay = 'Tomorrow has not occurred.';
  static const futureDayLater = 'Not yet. Hold your horses.';
  static const dayComplete = 'Sufficient for the day. One may stand down.';
  static const error = 'That declined to stay. Unfortunate, but there it is.';
  static const noCopyDay = 'No previous working day. A beginning, then.';
  static const someRowsSkipped = 'A few rows no longer apply. The rest are in.';
  static const privacy = 'The usual is remembered. It saves a certain palaver.';
  static const setupTitle = 'Three things, then it runs itself.';
  static const setupProject = 'Add a project.';
  static const setupProjectHint = 'Somewhere for the hours to go.';
  static const setupCategory = 'Add some categories.';
  static const setupCategoryHint = 'So the hours say what they were.';
  static const setupInvite = 'Invite someone.';
  static const setupInviteHint = "Otherwise it's just you.";
  static const invitedAdminNote =
      'Admin, then. Projects, people and reports are under Admin. Try not to '
      'let it go to your head.';
  static const inviteMismatch =
      'This invite went to a different email. Sign in with the one it was '
      'sent to.';
  static const useAnotherAccount = 'Use Another Account';
  static const startOwnWorkspace = 'Start My Own Workspace Instead';
  static const waitingInvite =
      'We assume you\'re the one organising the timesheets. '
      'So we\'ll make you a workspace.';
  static const overtime = 'Rather more than expected.';
  static const weekComplete = 'Accounted for.';
  static const weekLocked =
      'Eight days old, or older. Politely ask Admin to unlock to amend.';
  static const weekShort = 'A little short.';
  static const prevWeek = 'Last week, such as it was.';
  static const nextWeek = 'Next week. Unused, as yet.';
  static const notFoundTitle = "Not here, I'm afraid.";
  static const notFoundBody =
      'We looked. Thoroughly, by our standards. Whatever you wanted has '
      'moved, never existed, or is having a lie-down.';
  static const notFoundHome = 'Back to the Start';
  static const missingProject = 'a project';
  static const missingCategory = 'a category';
  static const missingDescriptionOnly = 'A description first, if you would.';
  static String missingPicks(String picks) => 'Pick $picks first.';
  static String missingPicksAndDescription(String picks) =>
      'Pick $picks, then a word of description.';
  static const shortDescription = 'Three characters, at the least.';
  static const longDescription = 'Two hundred characters is the allotment.';
  static const badCategory = 'That category belongs elsewhere.';
  static const dayTooLong = 'Twenty-four hours is the allotment.';
  static const inviteCaption = 'Here one adds a person.';
  static const inviteSent = 'The invitation is away.';
  static const inviteSavedNoEmail =
      'The invitation is saved. The email did not send. They can still sign in.';
  static const inviteUnsettled =
      'The invitation did not settle. Sign in once more.';
  static const dayUnlocked = 'The day is open again.';
  static const unlockCaption =
      'Unlock, and they may amend that old day. Twenty-four hours of clemency, then it shuts.';
  static const platformCaption = 'The tenants, such as they are.';
  static String activePeople(int n) =>
      '$n active ${n == 1 ? 'person' : 'people'}';
  static const noShortDays = 'No short days. Everyone seems to have appeared.';
  static const noneYet = 'None as yet.';
  static const addCategory = 'Add category';
  static const categoryEmoji = 'Category icon';
  static const categoryEmojiHint =
      'Pick a polite mark for this category. Leave blank for the automatic one.';
  static const clearEmoji = 'Use Automatic';
  static const exportTheseEntries = 'Export these entries';
  static const reportTotals = 'Totals';
  static const reportByProject = 'Project';
  static const reportByCategory = 'Category';
  static const durationHint =
      '8, 1:30, 1½, 90m, 90min or 1.5h - as you prefer.';
  static const badDuration = 'That did not parse as a duration.';
  static const durationLess = 'A quarter-hour less.';
  static const durationMore = 'A quarter-hour more.';
  static const emulatorHint =
      'This is the emulator. Google has been asked to wait outside.';
  static const deleted = 'The row is gone. So it goes.';
  static const goneUndo = 'Gone. Undo?';
  static const vanishedBringItBack = 'Vanished. Bring it back?';
  static const adding = 'A new thing';
  static const addingShort = 'New.';
  static const addingButton = 'A new thing';
  static const palette = 'Often logged; click to add once more.';
  static const paletteShort = 'Often logged.';
  static const amending = 'Editing this row.';
  static const amendingShort = 'Editing.';
  static const signOut = 'Sign Out';
  static const signedOut = 'That will be all for the present.';
  static const profile = 'Profile';
  static const profileHint = 'You, and the account.';
  static const workspaces = 'Workspaces';

  /// Read-only seat line on Profile: role, and timezone when we have it.
  static String profileSeat({required String role, String? timezone}) {
    final label = role == 'admin' ? roleAdminOption : roleWorkerOption;
    if (timezone == null || timezone.isEmpty) return label;
    return '$label  ·  $timezone';
  }

  static String categoryEmojiNow(String current) => 'Now: $current';

  static const noMatch = 'Nothing by that name.';
  static const csvExported = 'The figures have left the building.';
  static const quietLedger = 'No unlocks. A quiet ledger.';
  static const weekIdle = 'No hours were asked of this day.';
  static const bearAlt = 'The Bear. It minds the hours.';
  static const workspaceExists =
      'A workspace exists. Congratulations, in a small way.';
  static const memberDeactivated = 'They are no longer of this place.';
  static const timezoneHint = 'The clock we shall go by.';
  static const unknownTimezone = 'That zone is not on the list.';
  static const noProjects =
      'No projects assigned. An admin may yet be of some small use.';
  static const noCategories =
      'A quiet list. This project has no categories yet.';
  static const fetchingProjects = 'Hold on. Still fetching projects.';
  static const continueAction = 'Continue';
  static const firstSignInGateTitle = 'Before we begin.';
  // First sign-in consent, the same for everyone. Terms and Privacy Policy
  // render as links; the two labelled lines follow the body.
  static const consentLead =
      "Bearable Timesheet is for adults at work. By continuing you confirm "
      "you're 18 or over, accept our ";
  static const consentTermsLink = 'Terms';
  static const consentAnd = ' and ';
  static const consentPrivacyLink = 'Privacy Policy';
  static const consentAnalytics =
      ', and agree to Google Analytics, which we use for everyone.';
  static const consentAdminsLabel = 'Admins:';
  static const consentAdminsLine =
      " you'll get the odd email from us about your account and new "
      'features, and now and then an offer you can switch off.';
  static const consentWorkersLabel = 'Workers:';
  static const consentWorkersLine =
      ' we only email you to deliver your invitation, or if something '
      'important like a security issue means we must.';
  static const termsPath = '/terms';
  static const privacyPath = '/privacy';

  static const consentBody =
      '$consentLead$consentTermsLink$consentAnd$consentPrivacyLink'
      '$consentAnalytics\n\n$consentAdminsLabel$consentAdminsLine'
      '\n\n$consentWorkersLabel$consentWorkersLine';
  static const firstSignInGateAccept = 'Continue';

  static const cancel = 'Cancel';
  static const today = 'Today';
  static const confirm = 'Confirm';
  static const leaveWorkspace = 'Leave Workspace';
  static const deleteAccount = 'Delete Account';
  static const leaveConfirm =
      'Leave this workspace? The ledger stays. Your name will not.';
  static const deleteConfirm =
      'Delete the account and its personal records? This does not reverse.';
  static const leftWorkspace = 'You have left.';
  static const accountDeleted = 'The account is gone.';
  static const lastAdmin =
      'A workspace still needs an admin. Appoint another, then go. In that order.';
  static const lastAdminStay =
      'The last admin remains. That is the arrangement.';
  static const selfStay = 'One does not deactivate oneself.';
  static const soleAdmin = 'Sole Admin';
  static const invited = 'Invited';
  static const inviteExpired = 'Expired';
  static const alreadyMember = 'They are already of this place.';
  static const alreadyInvited = 'That invitation already stands.';
  static const reactivateInstead = 'They are deactivated. Reactivate them.';
  static const showCategories = 'Show categories';
  static const hideCategories = 'Hide categories';
  static const showHours = 'Show hours';
  static const hideHours = 'Hide hours';
  static const expectedWeekdayHours = 'Expectations, hours per weekday:';
  static const assignProjects = 'Projects they may log:';
  static const inviteRates = 'Rates, per hour:';
  static const findByEmail = 'Find by email';
  static const noEmailMatch = 'Nobody by that address.';
  static const googleEmail = 'Google email';
  static const inviteEmail = 'Email';
  static const emulatorEmailNeeded =
      'Enter the Google email the Auth emulator should use.';
  static const workspaceName = 'Workspace name';
  static const adminGoogleEmail = 'Admin Google email';
  static const createTenant = 'Create Tenant';
  static const projectName = 'Project name';
  static const addProject = 'Add Project';

  /// Field error: a name too like one already there (archived ones count).
  static String alreadyGot(String name) => 'Already got one of those: "$name".';
  static const nameNeedsLetters = 'A letter or a digit would help.';
  static const project = 'Project';
  static const category = 'Category';
  static const description = 'Description';
  static const duration = 'Duration';
  static const timezone = 'Timezone';
  static const saveHours = 'Save Hours';
  static const timesheetTab = 'Timesheet';
  static const adminTab = 'Admin';
  static const platformTab = 'Platform';
  static const workspacesTab = 'Workspaces';
  static const peopleTab = 'People';
  static const projectsTab = 'Projects';
  static const reportsTab = 'Reports';
  static const unlockTab = 'Unlock';
  static const themeTab = 'Theme';
  static const themesTab = 'Themes';
  static const themeCaption =
      'A colour for the workspace, and a mark if you have one.';
  static const themesCaption =
      'Pick a workspace, then a colour. The mark is optional.';
  static const themePresets = 'Colours';
  static const themeIcon = 'Workspace mark';
  static const themeIconHint =
      'A square mark of your choosing, should you wish to replace the Bear for this workspace.';
  static const themeIconUpload = 'Choose Image';
  static const themeIconClear = 'Use the Bear';
  static const themeSaved = 'Theme kept.';
  static const themePickWorkspace = 'Workspace';
  static const themeLoadFailed =
      'Theme settings could not be loaded. Colours below still work - try again if this persists.';
  static const themeEditorLoadFailed =
      'The theme editor failed to open. Check your connection and try again.';
  static const themeEditorRetry = 'Try Again';
  static const workspaceIconAlt = 'Workspace mark.';

  static const worker = 'Worker';
  static const roleWorker = 'worker';
  static const roleAdmin = 'admin';
  // Segmented role pickers are buttons, so Title Case; the lower-case pair
  // above stays for running text.
  static const roleWorkerOption = 'Worker';
  static const roleAdminOption = 'Admin';
  static const workDate = 'Work date';
  static const audit = 'Audit';
  static const shortDays = 'Short days';
  static const personByProject = 'Person by project';
  static const weeklyHours = 'Weekly hours';
  static const expectedVsActual = 'Expected against actual';
  static const reportTotal = 'Total';
  static const reportExpected = 'Expected';
  static const reportActual = 'Actual';
  static const reportDifference = 'Difference';
  static const reportWorker = 'Person';
  static const billable = 'Billable';
  static const billingRate = 'Billing rate / h';
  static const payRate = 'Pay rate / h';

  /// 'Billing rate $/h' once the workspace has a currency, else the plain one.
  static String billingRateIn(String? symbol) =>
      symbol == null ? billingRate : 'Billing rate $symbol/h';
  static String payRateIn(String? symbol) =>
      symbol == null ? payRate : 'Pay rate $symbol/h';
  static const currency = 'Currency';
  static const currencyMissing =
      'Pick a currency first. The Bear cannot bill in buttons.';
  static const currencyNeededTitle = 'Which currency?';
  static const currencyNeededBody =
      'Rates and reports need one. Choose carefully; it cannot be changed '
      'later.';
  static String currencyConfirm(String label) =>
      '$label, for good? There is no changing it afterwards.';
  static const currencyConfirmButton = 'Set For Good';
  static const currencySaved = 'Currency noted. Permanently.';
  static const currencySave = 'Save Currency';
  static const ratesCaption =
      'Rates seen by admins only, workers oblivious. Optional.';
  static const rateInvalid =
      'Rates are numbers from 0 to 100,000, with up to 2 decimal places.';
  static const ratesSaved = 'Rates noted.';
  static const rateFrom = 'From';
  static const earlierRates = 'Earlier Rates';
  static const hideEarlierRates = 'Hide Earlier Rates';
  static const ratesReadFailed =
      "Couldn't read the rates, so Save is off. Reload and try again.";
  static const rateDeleted = 'Rate removed. Reports have been told.';
  static const noRates = 'no rates';
  static const rateNotSet = 'not set';
  static const editRate = 'Edit';
  static const deleteRate = 'Remove';
  static String rateOnwards(String from) => '$from onwards';
  static String rateBetween(String from, String to) => '$from to $to';
  static String rateUpTo(String to) => 'Up to $to';
  static const rateAlways = 'Always';
  static String rateBefore(String from) => 'Before $from';
  static String rateSavedBackdated(String from) =>
      'Rate saved from $from. Old reports will reflect it.';
  static const reportBilling = 'Billing';
  static const reportPay = 'Pay';
  static const reportDisclaimer =
      'Amounts come from the rates you entered. Check them before you '
      'invoice or pay anyone.';
  static const reportEveryone = 'Everyone';
  static const reportAllProjects = 'All projects';
  static const reportAllCategories = 'All categories';
  static const downloadReportCsv = 'Download CSV';
  static const suggestionBox = 'Suggestion Box';
  static const suggestionBoxBody =
      'A report you wish existed? Describe exactly what it should show: the columns, the rows, the totals, the dates. "Something useful" has been suggested before. We are still working on it.';
  static const suggestionBoxLabel = 'What the report should show';
  static const suggestionBoxHint =
      'e.g. Hours per project per week, one row per person, totals at the bottom.';
  static const suggestionBoxRequired = 'The box is empty. We checked.';
  static const suggestionBoxCancel = 'Never mind';
  static const suggestionBoxSubmit = 'Post it';
  static const suggestionBoxSent = 'In the box. The box is taken seriously.';
  static const reportStart = 'Start';
  static const reportEnd = 'End';
  static const active = 'Active';
  static const inactive = 'Inactive';
  static const deactivate = 'Deactivate';
  static const activate = 'Activate';
  static const supportRead = 'Inspect Workspace';
  static const promoteToAdmin = 'Promote to Admin';
  static const demoteToWorker = 'Demote to Worker';
  static const reinstate = 'Reinstate Workspace';
  static const suspend = 'Suspend Workspace';
  static const adminFavouritesTitle =
      'Tools admins recommend - some links earn a commission';
  static const adminFavouritesTitleTight =
      'Admin favourites - some links earn a commission';
  static const adminFavouritesEmpty =
      'Nothing recommended as yet. One may begin.';
  static const adminFavouritesRecommend = 'Vote';
  static const adminFavouritesDialogTitle = 'Vote for a tool';
  static const adminFavouritesDialogIntro =
      'A quiet toplist of business tools other admins vote for. Votes count for 12 months. Some links may earn us a commission.';
  static const adminFavouritesDialogSearchHint = 'Search tools';
  static const adminFavouritesAffiliateLabel = 'Affiliate';
  static const adminFavouritesFavouriteLabel = 'Favourite';
  static const adminFavouritesRecommendedSnack = 'Noted. Vote counted.';
  static const adminFavouritesUnrecommendedSnack =
      'Vote withdrawn. As you were.';
  static const adminFavouritesDialogEmptySearch =
      'Nothing by that name. Suggest another below, if you must.';
  static const adminFavouritesDialogClose = 'Close';
  static const adminFavouritesVoteFailed =
      'That vote did not take. Do try again.';
  static const adminFavouritesSuggestCta = 'Suggest Another';
  static const adminFavouritesSuggestIntro =
      'Name something your lot actually use. It joins a queue. We tidy it before anyone else sees it.';
  static const adminFavouritesSuggestNameLabel = 'Company or product';
  static const adminFavouritesSuggestNameHint = 'e.g. Gusto';
  static const adminFavouritesSuggestUrlLabel = 'Website (optional)';
  static const adminFavouritesSuggestUrlHint = 'https://…';
  static const adminFavouritesSuggestWhyLabel = 'Why, in brief (optional)';
  static const adminFavouritesSuggestWhyHint = 'One line will do.';
  static const adminFavouritesSuggestSubmit = 'Send Suggestion';
  static const adminFavouritesSuggestSuccess = 'Received. It awaits a tidy-up.';
  static const adminFavouritesSuggestError =
      'That suggestion declined to stay. Try again shortly.';
  static const adminFavouritesSuggestNameRequired = 'A name, at the least.';
  static const affiliatesTab = 'Affiliates';
  static const affiliatesClicksHeading = 'Clicks and Votes';
  static const affiliatesClicksChangeRange = 'Change Dates';
  static const affiliatesClicksFailed =
      'The click counts are keeping themselves to themselves. Try again shortly.';
  static String affiliatesClicks(int n) => n == 1 ? '1 click' : '$n clicks';
  static String affiliatesVotes(int n) => n == 1 ? '1 vote' : '$n votes';
  static const reportRequestsTab = 'Report Requests';
  static const reportRequestsCaption =
      'Reports people would like. Open ones first, oldest at the top.';
  static const reportRequestsEmpty =
      'Nobody wants anything. Enjoy it while it lasts.';
  static const reportRequestUpdated = 'Status changed.';
  static String reportRequestStatusLabel(String status) =>
      status.replaceAll('_', ' ');
  static const affiliatesCaption =
      'Catalogue, queue, and the occasional link check. Workspace admins never see this page.';
  static const affiliatesCatalogueHeading = 'Catalogue';
  static const affiliatesQueueHeading = 'Suggestion queue';
  static const affiliatesQueueEmpty =
      'The queue is empty. A rare and pleasant state.';
  static const affiliatesApprove = 'Approve';
  static const affiliatesReject = 'Reject';
  static const affiliatesMerge = 'Merge into…';
  static const affiliatesMergeHint = 'Type to find an existing name';
  static const affiliatesMergeConfirm = 'Merge';
  static const affiliatesDisplayNameLabel = 'Display name';
  static const affiliatesBlurbLabel = 'One-line blurb';
  static const affiliatesBlurbHint =
      'Shown only when the affiliate link is live.';
  static const affiliatesUrlLabel = 'Affiliate URL';
  static const affiliatesUrlHint =
      'Paste the tracked link. Leave blank for a plain favourite.';
  static const affiliatesLogoUrlLabel = 'Logo URL (optional)';
  static const affiliatesLogoUrlHint =
      '/img/affiliates/name.png or https://... Blank shows the initial.';
  static const affiliatesLinkStatusLabel = 'Link status';
  static const affiliatesLinkUnknown = 'Untested';
  static const affiliatesLinkLive = 'Live';
  static const affiliatesLinkBroken = 'Broken';
  static const affiliatesEdit = 'Edit';
  static const affiliatesSaveTool = 'Save';
  static const affiliatesArchive = 'Archive';
  static const affiliatesTestLinks = 'Test Links';
  static const affiliatesTestLinksNone = 'No affiliate URLs to check.';
  static String affiliatesTestLinksDone({
    required int live,
    required int broken,
    required int unanswered,
  }) =>
      'Checked. $live live, $broken broken.'
      '${unanswered == 0 ? '' : ' $unanswered too slow to answer; left as they were.'}';
  static const affiliatesTestLinksFailed =
      'The check did not finish. Try again.';
  static const affiliatesApprovedSnack =
      'Approved. It joins the list with one recommendation.';
  static const affiliatesRejectedSnack = 'Discarded.';
  static const affiliatesMergedSnack = 'Merged into the existing name.';
  static const affiliatesSavedSnack = 'Kept.';
  static const affiliatesArchivedSnack = 'Archived. Out of the toplist.';

  static String weekdayShort(String id) => switch (id) {
    'mon' => 'Mon',
    'tue' => 'Tue',
    'wed' => 'Wed',
    'thu' => 'Thu',
    'fri' => 'Fri',
    'sat' => 'Sat',
    'sun' => 'Sun',
    _ => id,
  };

  /// One letter, Monday first: M T W T F S S.
  static String weekdayLetter(String id) => switch (id) {
    'mon' => 'M',
    'tue' => 'T',
    'wed' => 'W',
    'thu' => 'T',
    'fri' => 'F',
    'sat' => 'S',
    'sun' => 'S',
    _ => id,
  };

  static String supportReadTitle(String name) => 'Support read · $name';

  static String usualToAdd(int n) => '$n to add';

  static String alreadyHasRows(int count) =>
      'This day is not empty. '
      'Replace begins again and clears the day. Add appends.';

  static String unlockAuditLine({
    required String workDate,
    required String worker,
    required String actor,
  }) => '$workDate  ·  worker $worker  ·  by $actor';
}
