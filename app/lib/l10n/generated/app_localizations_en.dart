// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String collectionProjectCount(int count) {
    return '$count projects selected';
  }

  @override
  String get collectionLeaveCollectionPrompt => 'Leave collection?';

  @override
  String get collectionDiscardChangesPrompt => 'Discard changes?';

  @override
  String get collectionPendingExitMessage =>
      'Your change may already have been saved. Leaving will stop you from retrying it here.';

  @override
  String get collectionDiscardMessage =>
      'Your changes to this collection won’t be saved.';

  @override
  String get collectionLeave => 'Leave';

  @override
  String get collectionDiscard => 'Discard';

  @override
  String get collectionStay => 'Stay';

  @override
  String get collectionKeepEditing => 'Keep editing';

  @override
  String get collectionDeleteCollectionPrompt => 'Delete collection?';

  @override
  String get collectionDeleteMessage =>
      'This removes the collection from your public repository. Your projects will stay.';

  @override
  String get collectionDelete => 'Delete';

  @override
  String get collectionPermissionError =>
      'Sign in again and check your collection permissions.';

  @override
  String get collectionLimitError =>
      'Collection limit reached. You can still edit existing collections.';

  @override
  String get collectionRevisionConflict =>
      'This collection changed. Reopen it before editing.';

  @override
  String get collectionValidationError =>
      'Check the collection details and selected projects.';

  @override
  String get collectionSaveError =>
      'Save not confirmed. Retry without changing your choices.';

  @override
  String get collectionAccountChanged =>
      'Account changed. Reopen the collection.';

  @override
  String get collectionConfirmChange => 'Confirm change';

  @override
  String get collectionUnknownOutcome =>
      'The change could not be confirmed. Retry the same request to check its outcome.';

  @override
  String get collectionDeleting => 'Deleting…';

  @override
  String get collectionSaving => 'Saving…';

  @override
  String get collectionRetrySameDeletion => 'Retry same deletion';

  @override
  String get collectionRetrySameSave => 'Retry same save';

  @override
  String get collectionNewCollection => 'New collection';

  @override
  String get collectionEditCollection => 'Edit collection';

  @override
  String get collectionEdit => 'Edit';

  @override
  String get collectionPreview => 'Preview';

  @override
  String get collectionSave => 'Save';

  @override
  String get collectionDiscardEditsAndReload => 'Discard edits and reload';

  @override
  String get collectionIntroduction =>
      'A collection groups your projects into a gallery on your profile. You can share it with a single link.';

  @override
  String get collectionName => 'Name';

  @override
  String get collectionDescription => 'Description';

  @override
  String get collectionProjects => 'Projects';

  @override
  String get collectionChooseProjectsForYourCollection =>
      'Choose projects for your collection';

  @override
  String get collectionOneSelected => '1 project selected';

  @override
  String get collectionCoverFallback =>
      'Cover unavailable. Showing the automatic cover.';

  @override
  String get collectionHorizontalFocus => 'Horizontal focus';

  @override
  String get collectionVerticalFocus => 'Vertical focus';

  @override
  String get collectionAutomaticCover => 'Automatic cover';

  @override
  String get collectionDeleteCollection => 'Delete collection';

  @override
  String get collectionVideo => 'Video';

  @override
  String get collectionTitle => 'Collection';

  @override
  String get collectionMoreCollectionActions => 'More collection actions';

  @override
  String get collectionViewMakerProfile => 'View maker profile';

  @override
  String get collectionEditorLoadError =>
      'Could not load the collection. Try again.';

  @override
  String get collectionReportCollection => 'Report collection';

  @override
  String get collectionGalleryLoadError => 'Collection unavailable. Try again';

  @override
  String get collectionCreateAShareImage => 'Create a share image';

  @override
  String get collectionEmptyGallery =>
      'Only you can see this empty collection. Add a project to show it on your profile.';

  @override
  String collectionCardCount(int count) {
    return 'Projects · $count of 4';
  }

  @override
  String collectionEditTile(int index, String name) {
    return 'Edit project $index, $name';
  }

  @override
  String get collectionExportError => 'Refresh this collection and try again.';

  @override
  String get collectionEditProjects => 'Edit projects';

  @override
  String get collectionChooseImagesHelp =>
      'Choose up to four. The first photo gets the most space.';

  @override
  String get collectionProject => 'Project';

  @override
  String get collectionMoveEarlier => 'Move earlier';

  @override
  String get collectionMoveLater => 'Move later';

  @override
  String get collectionRemove => 'Remove';

  @override
  String get collectionAdd => 'Add';

  @override
  String get collectionDone => 'Done';

  @override
  String get collectionCopyLink => 'Copy link';

  @override
  String get collectionShareImage => 'Share image';

  @override
  String get collectionShareCardPreview => 'Share card preview';

  @override
  String get collectionPost45 => 'Post · 4:5';

  @override
  String get collectionStory916 => 'Story · 9:16';

  @override
  String get collectionShareCollection => 'Share collection';

  @override
  String get collectionProfileUnavailable => 'Profile unavailable';

  @override
  String get collectionLoading => 'Loading…';

  @override
  String get collectionNoProjectPhotosAvailable =>
      'No project photos available.';

  @override
  String collectionSelectedCount(int count) {
    return '$count of 200 selected';
  }

  @override
  String get collectionSearchError =>
      'Could not load projects. Try searching again.';

  @override
  String get collectionOther => 'Other';

  @override
  String get collectionUnavailableProject => 'Unavailable project';

  @override
  String get collectionChoosePhoto => 'Choose photo';

  @override
  String get collectionFindYourProjects => 'Find your projects';

  @override
  String get collectionCoverHelp =>
      'The first project sets the collection cover.';

  @override
  String get collectionMoreProjects => 'More projects';

  @override
  String get collectionNoMatchingProjectsFound => 'No matching projects found.';

  @override
  String collectionPhotoIndex(int index, int total) {
    return 'Photo $index of $total';
  }

  @override
  String get collectionUseForCover => 'Use for cover';

  @override
  String collectionPublicationStatus(String name, String status) {
    return 'Your project is published. $name · $status';
  }

  @override
  String get collectionPublicationRefreshError =>
      'Refresh the project to check the latest status.';

  @override
  String get collectionRetryLoadingCollections => 'Retry loading collections';

  @override
  String get collectionAddingProject => 'Adding project…';

  @override
  String get collectionFull => 'Collection is full';

  @override
  String get collectionUnavailable => 'Collection unavailable';

  @override
  String get collectionAdditionNotConfirmed => 'Addition not confirmed';

  @override
  String get collectionRefresh => 'Refresh';

  @override
  String get collectionRetryAddition => 'Retry addition';

  @override
  String get collectionDismiss => 'Dismiss';

  @override
  String get collectionPartOf => 'Part of';

  @override
  String get collectionAddToCollections => 'Add to collections';

  @override
  String get collectionCancel => 'Cancel';

  @override
  String get collectionMembershipFull =>
      'A collection is full. Remove a project and try again.';

  @override
  String get collectionMembershipConflict =>
      'A collection changed. Review the latest selections.';

  @override
  String get collectionMembershipUnknown =>
      'Save not confirmed. Check your collections before trying again.';

  @override
  String get collectionPartialSave => 'Check which collections were saved.';

  @override
  String get collectionCheckTheSavedOrderAnd =>
      'Check the saved order and try again.';

  @override
  String get collectionRetryCollections => 'Retry collections';

  @override
  String get collectionArrangeCollections => 'Arrange collections';

  @override
  String get collectionEmpty => 'Empty';

  @override
  String get collectionDestinationsTitle => 'Collections';

  @override
  String get collectionNoDestinations =>
      'You don’t have any collections yet. Create one on your profile to group your projects.';

  @override
  String collectionDestinationCount(int count) {
    return 'Collections ($count)';
  }

  @override
  String postQuoteUseCurrentImage(int current, int total) {
    return 'Use current image ($current of $total)';
  }

  @override
  String get subscriptionsComplimentaryAccess => 'Complimentary access';

  @override
  String subscriptionsComplimentaryUntil(String tier, String date) {
    return '$tier until $date';
  }

  @override
  String subscriptionsComplimentaryNoExpiry(String tier) {
    return '$tier with no expiry date';
  }

  @override
  String get subscriptionsComplimentaryPurchaseTiming =>
      'Subscribing starts paid billing immediately. Remaining complimentary time is not added to your paid subscription.';

  @override
  String subscriptionsSubscribeTier(String tier) {
    return 'Subscribe to $tier';
  }

  @override
  String get subscriptionsPlanChangeScheduled =>
      'Your plan change is scheduled. Your current benefits continue until renewal.';

  @override
  String subscriptionsScheduledPlan(String tier) {
    return 'Your plan will change to $tier at the next renewal.';
  }

  @override
  String get subscriptionsPlanChangeUnavailable =>
      'This plan change is not available yet. Your existing subscription stays active.';

  @override
  String get subscriptionsCheckoutPendingTitle => 'Purchase pending';

  @override
  String get subscriptionsCheckoutPendingBody =>
      'A purchase is still pending for this account. Finish or cancel it before choosing a plan. Canceling an unpaid checkout does not cancel an active subscription.';

  @override
  String get subscriptionsCancelCheckout => 'Cancel pending purchase';

  @override
  String subscriptionsStoreAccountConflictKnown(String account) {
    return 'This store purchase is linked to $account. Switch to that CraftSky account to manage or restore it.';
  }

  @override
  String get subscriptionsStoreAccountConflict =>
      'This store purchase is linked to another CraftSky account. Switch to the account that originally subscribed to manage or restore it.';

  @override
  String get subscriptionsExistingStoreSubscription =>
      'Your store reports an existing subscription. Refresh status or restore purchases before changing plans.';

  @override
  String get discoveryYourCrafts => 'Your crafts';

  @override
  String get discoveryNewMembers => 'New to CraftSky';

  @override
  String get discoveryCraftsError => 'Couldn\'t load your crafts.';

  @override
  String get discoveryMembersError => 'Couldn\'t load new members.';

  @override
  String get discoveryMembersEmpty => 'No new members to show yet.';

  @override
  String get discoveryChooseCrafts => 'Choose your crafts';

  @override
  String get appTitle => 'CraftSky';

  @override
  String get homeSubtitle => 'Scaffold ready';

  @override
  String homeVersionLabel(String version) {
    return 'v$version';
  }

  @override
  String get homeTitle => 'Home';

  @override
  String get homeExtendedNetworkTab => 'Extended network';

  @override
  String get feedExtendedNetworkEmpty =>
      'Posts from people followed by accounts you follow will appear here.';

  @override
  String postFollowedBy(String name) {
    return 'Followed by $name';
  }

  @override
  String get homeFollowingTab => 'Following';

  @override
  String get homeManageFeedsTitle => 'Manage feeds';

  @override
  String get homeFeedsLoading => 'Loading feeds';

  @override
  String get homeManageFeedsLoadError => 'Could not load your feed settings.';

  @override
  String get homeManageFeedsSaveAction => 'Save';

  @override
  String get homeManageFeedsDiscardMessage =>
      'Your feed changes won’t be saved.';

  @override
  String get homeManageFeedsSaving => 'Saving feed settings';

  @override
  String get homeManageFeedsSaveError =>
      'Could not save your feed settings. Try again.';

  @override
  String get homeManageFeedsConflict =>
      'Your feed settings changed elsewhere. This edit wasn’t saved. Try again after the latest settings load.';

  @override
  String get homeFeedHiddenLabel => 'Hidden';

  @override
  String get homeFeedLastVisible => 'At least one feed must stay visible';

  @override
  String homeFeedShowAction(String name) {
    return 'Show $name';
  }

  @override
  String homeFeedHideAction(String name) {
    return 'Hide $name';
  }

  @override
  String get feedTitle => 'Feed';

  @override
  String get feedConnectInstagramAction => 'Connect Instagram';

  @override
  String get feedSearchAction => 'Search CraftSky';

  @override
  String get feedViewProjectsAction => 'View projects';

  @override
  String get navigationMenuTooltip => 'Open navigation menu';

  @override
  String get navigationProfile => 'Profile';

  @override
  String get handleUnavailable => 'Handle unavailable';

  @override
  String get navigationSaved => 'Saved';

  @override
  String get navigationScheduled => 'Scheduled';

  @override
  String get navigationTerms => 'Terms';

  @override
  String get navigationPrivacy => 'Privacy';

  @override
  String get navigationFeedback => 'Feedback';

  @override
  String get feedbackChild => 'Report a child safety concern';

  @override
  String get feedbackSafety => 'Report another safety concern';

  @override
  String get feedbackBug => 'Report a bug or share feedback';

  @override
  String get feedbackIntro =>
      'Your message goes privately to CraftSky’s moderation team without your account details.';

  @override
  String get feedbackWarning =>
      'If someone is in immediate danger, contact local emergency services. Describe where the concern occurred. Never download, copy or share suspected abuse material.';

  @override
  String get feedbackDetails => 'Your message';

  @override
  String get feedbackReceived =>
      'Thank you. CraftSky has received your message.';

  @override
  String get feedbackDone => 'Done';

  @override
  String get feedbackFailed => 'Couldn’t send your message. Please try again.';

  @override
  String navigationBuildVersion(String version, String buildNumber) {
    return '$version ($buildNumber)';
  }

  @override
  String get navigationLinkOpenError => 'Couldn\'t open that link.';

  @override
  String get externalLinkConfirmTitle => 'Open link?';

  @override
  String get externalLinkConfirmBody => 'This will open outside CraftSky.';

  @override
  String get externalLinkConfirmAction => 'Open link';

  @override
  String get craftsDefaultLabel => 'Default';

  @override
  String get craftsMoveUp => 'Move up';

  @override
  String get craftsMoveDown => 'Move down';

  @override
  String craftsReorderLabel(String craft) {
    return 'Reorder $craft';
  }

  @override
  String craftsDragLabel(String craft) {
    return 'Drag to reorder $craft';
  }

  @override
  String get craftsRequestMoreAction => 'Request more';

  @override
  String get notificationsTitle => 'Notifications';

  @override
  String get notificationsEmpty => 'No notifications yet.';

  @override
  String get notificationsLoadError => 'Notifications didn\'t load.';

  @override
  String get notificationsLoadMore => 'Load more';

  @override
  String notificationFollowRow(String actor) {
    return '$actor followed you';
  }

  @override
  String notificationLikeRow(String actor) {
    return '$actor liked your post';
  }

  @override
  String notificationLikeCommentRow(String actor) {
    return '$actor liked your comment';
  }

  @override
  String notificationLikeReplyRow(String actor) {
    return '$actor liked your reply';
  }

  @override
  String notificationRepostRow(String actor) {
    return '$actor reposted your post';
  }

  @override
  String notificationRepostCommentRow(String actor) {
    return '$actor reposted your comment';
  }

  @override
  String notificationRepostReplyRow(String actor) {
    return '$actor reposted your reply';
  }

  @override
  String notificationPostContext(String context) {
    return '↳ Your post: $context';
  }

  @override
  String notificationReplyContext(String context) {
    return '↳ You: “$context”';
  }

  @override
  String notificationReplyRow(String actor) {
    return '$actor commented on your post';
  }

  @override
  String notificationReplyToCommentRow(String actor) {
    return '$actor replied to your comment';
  }

  @override
  String notificationReplyToReplyRow(String actor) {
    return '$actor replied to your reply';
  }

  @override
  String notificationMentionRow(String actor) {
    return '$actor mentioned you';
  }

  @override
  String notificationQuoteRow(String actor) {
    return '$actor quoted your post';
  }

  @override
  String get notificationGenericRow => 'New activity';

  @override
  String get notificationNew => 'New notification';

  @override
  String get notificationModerationRow =>
      'Review an update to your account standing';

  @override
  String get notificationUnavailableRow => 'Activity unavailable';

  @override
  String notificationInstagramMatchActorRow(String actor) {
    return 'You found $actor through your Instagram following';
  }

  @override
  String get notificationSettingsAction => 'Notification settings';

  @override
  String get notificationSettingsIntro =>
      'Category preferences apply to all devices signed in to this account.';

  @override
  String get notificationDeviceDisabled =>
      'Notifications are disabled on this device';

  @override
  String get notificationDeviceDisabledDescription =>
      'Account preferences still apply. Enable alerts in system settings.';

  @override
  String get notificationOpenSettings => 'Open settings';

  @override
  String get notificationFilterAll => 'All categories';

  @override
  String get notificationFilterEmpty =>
      'No notifications in this category yet.';

  @override
  String get notificationFilterShowAll => 'Show all notifications';

  @override
  String get notificationCategoryLikes => 'Likes';

  @override
  String get notificationCategoryFollows => 'Follows';

  @override
  String get notificationCategoryReplies => 'Comments & replies';

  @override
  String get notificationCategoryMentions => 'Mentions';

  @override
  String get notificationCategoryQuotes => 'Quotes';

  @override
  String get notificationCategoryReposts => 'Reposts';

  @override
  String get notificationCategoryInstagramMatches => 'Instagram matches';

  @override
  String get notificationInstagramMatchPreferenceDescription =>
      'Push alerts are based on your private Instagram matches and never name the matched account.';

  @override
  String get notificationCategoryModeration => 'Moderation';

  @override
  String get notificationModerationPreferenceDescription =>
      'Push alerts notify you about changes to your account standing. Turning them off does not change your standing, moderation history, or enforcement.';

  @override
  String get notificationCategoryEverythingElse => 'Everything else';

  @override
  String get notificationPreferenceFrom => 'From';

  @override
  String get notificationScopeEveryone => 'Everyone';

  @override
  String get notificationScopePeopleIFollow => 'People I follow';

  @override
  String get notificationPushEnabled => 'Push notifications';

  @override
  String get notificationPreferenceSaveError =>
      'Could not save notification preference';

  @override
  String get notificationBannerOpen => 'Open';

  @override
  String notificationNewActivityCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new activities',
      one: '1 new activity',
    );
    return '$_temp0';
  }

  @override
  String get welcomeTitle => 'Welcome';

  @override
  String get welcomeJoinTitle => 'Join CraftSky';

  @override
  String get welcomeSubtitle =>
      'Share what you make. Find people who make what you love.';

  @override
  String get welcomeRegisterAction => 'Register';

  @override
  String get welcomeRedirectingAction => 'Redirecting...';

  @override
  String get welcomeRegistrationHandoff =>
      'You\'ll create your account with Bluesky, then return to CraftSky.';

  @override
  String get welcomeOr => 'Or';

  @override
  String get welcomeSignInAction => 'Sign in';

  @override
  String get welcomeCreateAccountAction => 'Create an account';

  @override
  String get registrationProviderDisclosure =>
      'Bluesky hosts your portable account, which you can use with Craftsky.';

  @override
  String get welcomeAtmosphereTitle => 'What is an Atmosphere account?';

  @override
  String get welcomeAtmosphereBody =>
      'CraftSky is built on the AT Protocol, so your account, posts and social graph are portable. You can use an existing Bluesky or compatible Atmosphere account, or register a new one.';

  @override
  String get welcomeLegalPrefix => 'By continuing, you agree to our';

  @override
  String get welcomeLegalAnd => 'and';

  @override
  String get welcomePrivacyAction => 'Privacy Policy';

  @override
  String get signInTitle => 'Sign in';

  @override
  String get addAccountTitle => 'Add account';

  @override
  String get addAccountDescription =>
      'Sign in to another account. Your current account stays signed in.';

  @override
  String get accountSwitcherAdd => 'Add account';

  @override
  String get accountSwitcherMaximum => 'Maximum of 5 accounts';

  @override
  String get accountSwitcherTooltip => 'Switch account';

  @override
  String get accountSwitcherLongPressHint => 'Long press to switch account';

  @override
  String get accountSwitchingLabel => 'Switching account';

  @override
  String get accountIdentityFallback => 'Account';

  @override
  String get signInHandleLabel => 'Your Atmosphere Handle';

  @override
  String get signInContinueAction => 'Continue';

  @override
  String get signInHandleRequiredError => 'Please enter a handle.';

  @override
  String get signInInvalidHandleError => 'We couldn\'t recognise that handle.';

  @override
  String get signInServerUnavailableError =>
      'Couldn\'t reach the server. Please try again.';

  @override
  String get signInBrowserLaunchError =>
      'Sign-in didn’t finish. Please try again.';

  @override
  String get signInGenericError => 'Something went wrong. Please try again.';

  @override
  String get authCompleteSigningIn => 'Signing in…';

  @override
  String get authCompleteTimedOutError =>
      'This sign-in link has already been used or has expired. Please sign in again.';

  @override
  String get authCompleteSignInAgain => 'Sign in again';

  @override
  String get authCompleteStorageError =>
      'Couldn\'t save your session securely. Please sign in again.';

  @override
  String get authCompleteGenericError =>
      'Couldn\'t complete sign-in. Please sign in again.';

  @override
  String get authRegistrationCanceledError => 'Account creation was canceled.';

  @override
  String get authRegistrationProviderUnavailableError =>
      'Bluesky is temporarily unavailable. Please try again.';

  @override
  String get authRegistrationIncompleteError =>
      'We couldn\'t verify or complete account creation.';

  @override
  String get dialogConfirmDefault => 'Confirm';

  @override
  String get dialogCancelDefault => 'Cancel';

  @override
  String get dialogOkDefault => 'OK';

  @override
  String get loading => 'Loading';

  @override
  String get initializationFailedTitle => 'Initialization Failed';

  @override
  String get retryButton => 'Retry';

  @override
  String get activeAccountInitializationFailedTitle =>
      'We couldn’t load this account';

  @override
  String get activeAccountInitializationFailedBody =>
      'Try again, switch accounts, or sign out.';

  @override
  String get activeAccountSwitchAction => 'Switch account';

  @override
  String get activeAccountSignOutAction => 'Sign out';

  @override
  String get activeAccountRecoveryFailed =>
      'That didn’t work. Please try again.';

  @override
  String get backButton => 'Back';

  @override
  String get notificationDestinationUnavailableTitle =>
      'This is no longer available';

  @override
  String get notificationDestinationUnavailableBody =>
      'This post or profile may have been deleted or hidden.';

  @override
  String get notificationDestinationViewNotifications => 'View notifications';

  @override
  String get notificationDestinationRetryTitle => 'That didn\'t load';

  @override
  String get notificationDestinationRetryBody =>
      'Check your connection and try again.';

  @override
  String get feedEmpty => 'Your feed is quiet.';

  @override
  String get feedLoadError => 'Feed didn\'t load.';

  @override
  String get messengerDismiss => 'Dismiss';

  @override
  String get signOutSuccess => 'Signed out successfully.';

  @override
  String signOutSuccessWithAccount(String handle) {
    return 'Signed out successfully. Now signed in as @$handle.';
  }

  @override
  String get routingErrorTitle => 'Something went wrong';

  @override
  String get goHomeButton => 'Go home';

  @override
  String get errorNetworkUnavailable =>
      'You\'re offline. Check your connection and try again.';

  @override
  String get errorServiceUnavailable =>
      'CraftSky is having trouble right now. Please try again.';

  @override
  String get errorRateLimited =>
      'Too many requests. Please wait a moment and try again.';

  @override
  String get errorSessionExpired => 'Please sign in again.';

  @override
  String get errorPermissionDenied => 'You don\'t have permission to do that.';

  @override
  String get errorContentUnavailable => 'That content is no longer available.';

  @override
  String get errorStorageUnavailable =>
      'CraftSky couldn\'t access secure storage. Please try again.';

  @override
  String get errorInitializationFailed =>
      'CraftSky couldn\'t finish starting. Please try again.';

  @override
  String get errorNavigationFailed => 'That page couldn\'t be opened.';

  @override
  String get errorActionFailed => 'That didn\'t work. Please try again.';

  @override
  String get errorBackgroundLoadFailed =>
      'This didn\'t load. Please try again.';

  @override
  String get errorUnexpected => 'Something went wrong. Please try again.';

  @override
  String get errorActionSignIn => 'Sign in';

  @override
  String get profileEditAction => 'Edit profile';

  @override
  String get profileVisitAction => 'Visit profile';

  @override
  String get profileSettingsAction => 'Settings';

  @override
  String get projectShareGraphicAction => 'Share as image';

  @override
  String get projectShareGraphic => 'Your project card';

  @override
  String get projectShareGraphicFailed =>
      'Couldn’t share your project card. Please try again.';

  @override
  String get projectCardFinishedKnit => 'Finished knit';

  @override
  String projectCardMaker(String handle) {
    return 'by @$handle';
  }

  @override
  String projectCardPattern(String name) {
    return 'Pattern · $name';
  }

  @override
  String projectCardDesignedPattern(String name, String designer) {
    return 'Pattern · $name by $designer';
  }

  @override
  String get projectCardLoadFailed =>
      'Couldn’t load this photo. Please try again.';

  @override
  String get profileShareCardAction => 'Share card';

  @override
  String get profileShareCardTitle => 'Your share card';

  @override
  String get profileShareCardScan => 'Meet me on CraftSky';

  @override
  String get profileShareCardQrLabel => 'Scan to open this CraftSky profile';

  @override
  String get profileShareAction => 'Share';

  @override
  String get profileMoreActions => 'More profile actions';

  @override
  String get profileMuteAction => 'Mute account';

  @override
  String get profileUnmuteAction => 'Unmute account';

  @override
  String get profileBlockAction => 'Block account';

  @override
  String get profileUnblockAction => 'Unblock account';

  @override
  String get profileMuteAnnotation => 'Muted account';

  @override
  String get profileBlockingAnnotation => 'Blocked by you';

  @override
  String get profileBlockedByAnnotation => 'This account has blocked you';

  @override
  String get profileMutualBlockAnnotation => 'You have blocked each other';

  @override
  String get profileRelationshipError =>
      'Could not update account relationship.';

  @override
  String get profileMuteSuccess => 'Account muted.';

  @override
  String get profileUnmuteSuccess => 'Account unmuted.';

  @override
  String get profileBlockSuccess => 'Account blocked.';

  @override
  String get profileUnblockSuccess => 'Account unblocked.';

  @override
  String get profileBlockConfirmTitle => 'Block this account?';

  @override
  String get profileBlockConfirmBody =>
      'Blocking is public on the AT Protocol. You will no longer see or interact with each other\'s content.';

  @override
  String get profileUnblockConfirmTitle => 'Unblock this account?';

  @override
  String get profileUnblockConfirmBody =>
      'You may see and interact with each other\'s content again.';

  @override
  String get imageEditFailed => 'Couldn’t edit that photo. Try again.';

  @override
  String get imageEditAction => 'Edit photo';

  @override
  String get imageEditRotate => 'Rotate 90°';

  @override
  String get imageEditCrop => 'Crop';

  @override
  String get imageEditTitle => 'Edit photo';

  @override
  String get actionCancel => 'Cancel';

  @override
  String get actionConfirm => 'Confirm';

  @override
  String get destructiveActionHint => 'Destructive action';

  @override
  String get settingsMutedAccounts => 'Muted accounts';

  @override
  String get settingsBlockedAccounts => 'Blocked accounts';

  @override
  String get settingsMutedAccountsEmpty => 'You have not muted any accounts.';

  @override
  String get settingsBlockedAccountsEmpty =>
      'You have not blocked any accounts.';

  @override
  String get settingsMutedAccountsError => 'Could not load muted accounts.';

  @override
  String get settingsBlockedAccountsError => 'Could not load blocked accounts.';

  @override
  String get relationshipListRetry => 'Try again';

  @override
  String get relationshipListLoadMore => 'Load more';

  @override
  String get relationshipListUnmute => 'Unmute';

  @override
  String get relationshipListUnblock => 'Unblock';

  @override
  String get relationshipListMutationError => 'Could not update this account.';

  @override
  String get postMutedPlaceholder => 'Post from a muted account';

  @override
  String get commentMutedPlaceholder => 'Comment from a muted account';

  @override
  String get replyMutedPlaceholder => 'Reply from a muted account';

  @override
  String get postUnavailablePlaceholder => 'Post unavailable';

  @override
  String get postInteractionLikesTitle => 'Likes';

  @override
  String postInteractionLikesTitleWithCount(int count) {
    return 'Likes ($count)';
  }

  @override
  String get postInteractionRepostsTitle => 'Reposts';

  @override
  String postInteractionRepostsTitleWithCount(int count) {
    return 'Reposts ($count)';
  }

  @override
  String postInteractionLikesSummary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Likes',
      one: '1 Like',
    );
    return '$_temp0';
  }

  @override
  String get postInteractionLikesSummaryHint => 'Open Likes for this post';

  @override
  String postInteractionRepostsSummary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Reposts',
      one: '1 Repost',
    );
    return '$_temp0';
  }

  @override
  String get postInteractionRepostsSummaryHint => 'Open Reposts for this post';

  @override
  String postInteractionQuotesSummary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Quotes',
      one: '1 Quote',
    );
    return '$_temp0';
  }

  @override
  String get postInteractionQuotesSummaryHint => 'Open Quotes for this post';

  @override
  String get postInteractionLikesEmpty => 'No likes yet.';

  @override
  String get postInteractionViewLikesAction => 'View likes';

  @override
  String get postInteractionRepostsEmpty => 'No reposts yet.';

  @override
  String get postInteractionQuotesTitle => 'Quotes';

  @override
  String get postInteractionQuotesEmpty => 'No quotes yet.';

  @override
  String get postRevealAction => 'Show post';

  @override
  String get commentRevealAction => 'Show comment';

  @override
  String get replyRevealAction => 'Show reply';

  @override
  String get postRevealError => 'Couldn\'t show this post.';

  @override
  String get profileFollowAction => 'Follow';

  @override
  String get profileFollowingAction => 'Unfollow';

  @override
  String get profileNonCraftskyMarker => 'Non CraftSky profile';

  @override
  String get profileTabPosts => 'Posts';

  @override
  String get profileTabComments => 'Comments & replies';

  @override
  String get profileTabProjects => 'Projects';

  @override
  String get profileTabSaved => 'Saved';

  @override
  String get profileTabReposts => 'Reposts';

  @override
  String get profileTabAbout => 'About';

  @override
  String get profileStatsFollowing => 'following';

  @override
  String get profileStatsFollowers => 'followers';

  @override
  String profileStatsProjects(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Projects',
      one: 'Project',
    );
    return '$_temp0';
  }

  @override
  String get profileLoadErrorTitle => 'That didn\'t load.';

  @override
  String get profileLoadErrorRetry => 'Try again';

  @override
  String get profileAboutEmpty => 'Nothing here yet.';

  @override
  String get profileAboutCraftsHeading => 'Crafts';

  @override
  String get profileAboutJoinedHeading => 'Joined';

  @override
  String get profileEmptyProjects => 'No projects yet.';

  @override
  String get profileEmptySaved => 'Nothing saved yet.';

  @override
  String get profileEmptyReposts => 'No reposts yet.';

  @override
  String get profileRepostsLoadError => 'Reposts didn\'t load.';

  @override
  String get profilePostsEmpty => 'No posts yet.';

  @override
  String get profilePostsLoadError => 'Posts didn\'t load.';

  @override
  String get profilePostsLoadMore => 'Load more posts';

  @override
  String get profileCommentsEmpty => 'No comments or replies yet.';

  @override
  String get profileCommentsLoadError => 'Comments and replies didn\'t load.';

  @override
  String get profileCommentsLoadMore => 'Load more comments';

  @override
  String get postThreadTitle => 'Post';

  @override
  String get postThreadEmptyReplies => 'No comments yet.';

  @override
  String get postThreadEmptyCommentsSubtitle =>
      'Start the conversation with a comment.';

  @override
  String get postThreadReadMoreReplies => 'Read more replies';

  @override
  String get postThreadShowMoreReplies => 'Show more replies';

  @override
  String get postThreadContinueThread => 'Continue thread';

  @override
  String get postThreadReplyAction => 'Reply';

  @override
  String get postCommentAction => 'Comment';

  @override
  String postThreadReplyToAuthor(String author) {
    return 'Reply to $author';
  }

  @override
  String postCommentOnAuthor(String author) {
    return 'Comment on $author';
  }

  @override
  String postThreadShowMoreRepliesForAuthor(String author) {
    return 'Show more replies to $author';
  }

  @override
  String postThreadContinueThreadFromAuthor(String author) {
    return 'Continue thread from $author';
  }

  @override
  String get postCommentsSortOldest => 'Oldest';

  @override
  String get postCommentsSortOldestDescription => 'Conversation order';

  @override
  String get postCommentsSortNewest => 'Newest';

  @override
  String get postCommentsSortNewestDescription => 'Most recent on top';

  @override
  String get postCommentsSortFollows => 'Follows';

  @override
  String get postCommentsSortFollowsDescription => 'People you follow first';

  @override
  String get postCommentsViewReplies => 'View replies';

  @override
  String postCommentsViewReplyCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count replies',
      one: '1 reply',
    );
    return 'Show $_temp0';
  }

  @override
  String get postCommentsLoadMoreReplies => 'Load more replies';

  @override
  String get postCommentsHideReplies => 'Hide replies';

  @override
  String get postCommentsFocusNotFound => 'That reply isn\'t available yet.';

  @override
  String get postCommentsFocusMismatchedRoot =>
      'That reply belongs to a different post.';

  @override
  String get postComposeAction => 'New post';

  @override
  String get postShowMore => 'Show more';

  @override
  String get postShowLess => 'Show less';

  @override
  String get scrollToTopAction => 'Back to top';

  @override
  String get postComposeTitle => 'New post';

  @override
  String get postTypeExplainerTitle => 'What would you like to share?';

  @override
  String get postTypeExplainerRegularDescription =>
      'Share a quick update, ask a question, or show what’s inspiring you.';

  @override
  String get postTypeExplainerProjectDescription =>
      'Document something you’re making, with details like the craft, pattern, materials, and progress.';

  @override
  String get postTypeRegularLabel => 'Regular post';

  @override
  String get postTypeRegularDescription =>
      'Share a quick update, thought or question.';

  @override
  String get postTypeProjectLabel => 'Project post';

  @override
  String get postTypeProjectDescription =>
      'Add photos and structured project details.';

  @override
  String get projectUpdateLabel => 'Project update';

  @override
  String get projectUpdateDescription =>
      'Share progress on a project you already posted.';

  @override
  String get projectSearchHint => 'Search your projects';

  @override
  String get projectSearchEmpty => 'No projects match your search.';

  @override
  String get projectSearchFailed => 'Could not load your projects.';

  @override
  String get projectLoadMore => 'Load more projects';

  @override
  String get projectUpdateUnavailable =>
      'This project is unavailable. Open a recent update and try again.';

  @override
  String get projectUpdatesNewerDetails => 'This project has a newer update.';

  @override
  String get projectKeepDraftDetails => 'Keep draft details';

  @override
  String get projectLoadLatestDetails => 'Load latest details';

  @override
  String get projectLinkLabel => 'Link to project';

  @override
  String get projectLinkLimit => 'You can link up to 10 projects in one post.';

  @override
  String get projectAlreadyLinked => 'This project is already linked.';

  @override
  String get projectLinkedPost => 'Linked post';

  @override
  String get projectHistoryNewer => 'Newer posts';

  @override
  String get projectHistoryOlder => 'Older posts';

  @override
  String get projectHistoryLoadNewer => 'Load newer posts';

  @override
  String get projectHistoryLoadOlder => 'Load older posts';

  @override
  String get projectHistoryLoadingNewer => 'Loading newer posts…';

  @override
  String get projectHistoryLoadingOlder => 'Loading older posts…';

  @override
  String get projectHistoryFailedNewer => 'Could not load newer posts.';

  @override
  String get projectHistoryFailedOlder => 'Could not load older posts.';

  @override
  String get projectHistoryContentWarning => 'Content warning';

  @override
  String get projectHistoryFinishedBadge => 'Finished';

  @override
  String get projectHistoryWipBadge => 'WIP';

  @override
  String get projectComposerTitle => 'Project post';

  @override
  String get projectBlueskyShare => 'Share to Bluesky';

  @override
  String get projectBlueskyCaption => 'Bluesky caption';

  @override
  String get projectBlueskyUseCaption => 'Use this caption';

  @override
  String get projectBlueskyRemove => 'Remove Bluesky';

  @override
  String projectBlueskyCount(int count, int limit) {
    return '$count of $limit characters';
  }

  @override
  String get projectBlueskyCaptionTooLong =>
      'Use at most 300 characters and 3,000 UTF-8 bytes.';

  @override
  String get projectBlueskyCardPreview => 'Project card preview';

  @override
  String get projectBlueskyCardTitleFallback => 'CraftSky project';

  @override
  String get projectBlueskyConsentTitle => 'Allow CraftSky to post to Bluesky?';

  @override
  String get projectBlueskyConsentMessage =>
      'Approve permission to create a Bluesky post from this account. You’ll return here to publish your project.';

  @override
  String get projectBlueskyAuthorize => 'Continue to authorization';

  @override
  String get projectBlueskyConsentCancel => 'Keep CraftSky only';

  @override
  String get projectBlueskyConsentUnavailable =>
      'Bluesky permission wasn’t granted. You can still publish to CraftSky.';

  @override
  String get projectBlueskyConsentGranted =>
      'Bluesky permission granted. Review your project and choose Post when ready.';

  @override
  String get projectBlueskyConsentRestoreFailed =>
      'Couldn’t reopen the project. You can find it in Drafts.';

  @override
  String get projectBlueskyPosted => 'Posted to CraftSky and Bluesky.';

  @override
  String get projectBlueskyFailed =>
      'Posted to CraftSky. The Bluesky post failed.';

  @override
  String get projectBlueskyPermissionRequired =>
      'Posted to CraftSky. The Bluesky post failed because permission is unavailable.';

  @override
  String get projectBlueskyProjectRestricted =>
      'Posted to CraftSky. The Bluesky post failed because this project cannot be shared publicly.';

  @override
  String get projectBlueskyUnconfirmed =>
      'Posted to CraftSky. The Bluesky post couldn’t be confirmed.';

  @override
  String get projectComposerNextAction => 'Next';

  @override
  String get projectComposerRequiredLabel => 'required';

  @override
  String get projectComposerOptionalDetailsPrompt =>
      'This information is optional but will help others find your project';

  @override
  String get projectComposerProjectTitleLabel => 'Project name';

  @override
  String get projectComposerDurationLabel => 'Duration';

  @override
  String get projectComposerDurationHint => 'e.g. 2 days or 4 weeks';

  @override
  String get projectComposerDescriptionLabel => 'Project description';

  @override
  String get projectComposerDescriptionHint =>
      'Tell everyone about your project.';

  @override
  String get projectComposerCraftTypeLabel => 'Primary craft';

  @override
  String get projectComposerStatusLabel => 'Status';

  @override
  String get projectComposerMaterialsLabel => 'Materials';

  @override
  String get projectComposerMaterialsAddHint => 'Add material';

  @override
  String get projectComposerMaterialsAddAction => 'Add';

  @override
  String get projectComposerMaterialsEditAction => 'Edit material';

  @override
  String get projectComposerMaterialsEditBlockedHint =>
      'Add or clear the current material first';

  @override
  String get projectComposerMaterialsDiscardTitle =>
      'Discard material changes?';

  @override
  String get projectComposerMaterialsDiscardMessage =>
      'Your current material input won\'t be saved. Materials you\'ve already added will be kept.';

  @override
  String projectComposerMaterialsMaxLengthError(int max) {
    return 'Keep each material to $max characters or fewer.';
  }

  @override
  String get projectComposerFieldDisabledLabel => 'Disabled';

  @override
  String projectComposerMultiSelectMaxSelectedError(int maxSelected) {
    return 'You can choose up to $maxSelected.';
  }

  @override
  String get projectComposerColoursLabel => 'Colours';

  @override
  String get projectComposerColoursSearchHint => 'Search colours';

  @override
  String get projectComposerDesignTagsLabel => 'Design';

  @override
  String get projectComposerDesignTagsSearchHint => 'Search designs';

  @override
  String get projectComposerAddPatternAction => 'Add pattern';

  @override
  String get projectComposerPatternSectionLabel => 'Pattern';

  @override
  String get projectComposerPatternInfoSectionLabel => 'Pattern info';

  @override
  String get projectComposerMoreDetailsLabel => 'More project details';

  @override
  String get projectComposerPatternDetailsTitle => 'Pattern details';

  @override
  String get projectComposerPatternDetailsDescription =>
      'Add patterns and their details';

  @override
  String get projectComposerPatternOrDraftTitle => 'Pattern or draft';

  @override
  String get projectComposerPatternOrDraftDescription =>
      'Add patterns or weaving drafts';

  @override
  String get projectComposerPatternOrDraftName => 'Pattern or draft name';

  @override
  String get projectComposerPatternOrTemplateTitle => 'Pattern or template';

  @override
  String get projectComposerPatternOrTemplateDescription =>
      'Add patterns or felting templates';

  @override
  String get projectComposerPatternOrTemplateName => 'Pattern or template name';

  @override
  String get projectComposerCommonDetailsTitle => 'Materials and style';

  @override
  String get projectComposerCommonDetailsDescription =>
      'Help others discover projects like yours';

  @override
  String projectComposerCraftDetailsTitle(String craft) {
    return '$craft details';
  }

  @override
  String get projectComposerGenericCraftDetailsTitle => 'Craft details';

  @override
  String get projectComposerCraftDetailsDescription =>
      'Add other crafts and details about what you made';

  @override
  String get projectComposerAdditionalCraftsDescription =>
      'Add other crafts used in this project';

  @override
  String projectComposerDetailsAdded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count details added',
      one: '1 detail added',
    );
    return '$_temp0';
  }

  @override
  String get projectComposerCraftCleared => 'Craft details cleared.';

  @override
  String get projectComposerPatternCleared => 'Pattern details cleared.';

  @override
  String get projectComposerSelectCraftTypeEmptyState => 'Select Craft Type';

  @override
  String get projectComposerSewingProjectTypeLabel => 'Project type';

  @override
  String get projectComposerProjectSubtypeLabel => 'Project subtype';

  @override
  String get projectComposerSizeMadeLabel => 'Size made';

  @override
  String get projectComposerSizeMadeHint =>
      'e.g. Medium or custom measurements';

  @override
  String get projectComposerFitNotesLabel => 'Fit notes';

  @override
  String get projectComposerFitNotesHint => 'Add fit notes';

  @override
  String get projectComposerKnittingProjectTypeLabel => 'Project type';

  @override
  String get projectComposerCrochetProjectTypeLabel => 'Project type';

  @override
  String get projectComposerQuiltingProjectTypeLabel => 'Project type';

  @override
  String get projectComposerYarnWeightLabel => 'Yarn weight';

  @override
  String get projectComposerNeedleSizesLabel => 'Needle sizes';

  @override
  String get projectComposerNeedleSizeLabel => 'Needle size';

  @override
  String get projectComposerHookSizesLabel => 'Hook sizes';

  @override
  String get projectComposerHookSizeLabel => 'Hook size';

  @override
  String get projectComposerGaugeStitchesLabel => 'Gauge stitches';

  @override
  String get projectComposerGaugeStitchesHint => 'Stitches';

  @override
  String get projectComposerGaugeRowsLabel => 'Gauge rows';

  @override
  String get projectComposerGaugeRowsHint => 'Rows';

  @override
  String get projectComposerGaugeMeasurementLabel => 'Gauge measurement';

  @override
  String get projectComposerGaugeMeasurementHint => 'Measurement';

  @override
  String get projectComposerGaugeUnitLabel => 'Gauge unit';

  @override
  String get projectComposerKnittingSizeMadeLabel => 'Size made';

  @override
  String get projectComposerKnittingSizeMadeHint => 'Add size made';

  @override
  String get projectComposerFinishedSizeLabel => 'Finished size';

  @override
  String get projectComposerFinishedSizeHint => 'Add finished size';

  @override
  String get projectComposerSizeLabel => 'Size';

  @override
  String get projectComposerPiecingTechniqueLabel => 'Piecing technique';

  @override
  String get projectComposerQuiltingMethodLabel => 'Quilting method';

  @override
  String get projectComposerBodyRequiredError => 'Add body text.';

  @override
  String get projectComposerCraftRequiredError => 'Choose a craft type.';

  @override
  String get projectComposerStatusRequiredError => 'Choose a status.';

  @override
  String get projectComposerPhotoRequiredError => 'Add at least one photo.';

  @override
  String get projectComposerGaugeInvalidError =>
      'Complete the gauge or clear it.';

  @override
  String get projectComposerAddDetailEntry => 'Add entry';

  @override
  String get projectComposerRemoveDetailEntry => 'Remove entry';

  @override
  String get projectComposerInvalidCraftDetails =>
      'Check the measurements and complete any added entries.';

  @override
  String get projectComposerAddPattern => 'Add another pattern';

  @override
  String get projectComposerRemovePattern => 'Remove pattern';

  @override
  String projectComposerPatternNumber(int number) {
    return 'Pattern $number';
  }

  @override
  String get projectComposerDyedItemLabel => 'What did you dye?';

  @override
  String get projectComposerCustomSubtypeLabel => 'What did you make?';

  @override
  String get projectComposerPatternNameLabel => 'Pattern name';

  @override
  String get projectComposerPatternNameHint => '#PatternName';

  @override
  String get projectComposerPatternUrlLabel => 'Link';

  @override
  String get projectComposerPatternLinkInvalid =>
      'Enter a full link such as https://example.com/pattern, or leave this field blank.';

  @override
  String projectComposerPatternLinkInvalidAt(int number) {
    return 'Check the link in pattern $number. Enter a full link such as https://example.com/pattern, or leave it blank.';
  }

  @override
  String get projectComposerPatternUrlHint => 'https://example.com/pattern';

  @override
  String get projectComposerPatternDifficultyLabel => 'Difficulty';

  @override
  String get projectComposerPatternSelfDraftedTitle => 'Self-drafted pattern';

  @override
  String get projectComposerPatternSelfDraftedDescription =>
      'I drafted this pattern';

  @override
  String get projectPatternSelfDraftedLabel => 'Self-drafted';

  @override
  String get projectComposerPatternDesignerLabel => 'Designer';

  @override
  String get projectComposerPatternDesignerHint =>
      'Add or @mention pattern designer';

  @override
  String get projectComposerPatternPublisherLabel => 'Publisher';

  @override
  String get projectComposerPatternPublisherHint =>
      'Add or @mention pattern publisher';

  @override
  String get postComposeQuoteLabel => 'Your thoughts';

  @override
  String get postComposeQuoteHint => 'Add your thoughts about this post…';

  @override
  String get postComposeHint => 'What would you like to share?';

  @override
  String get postComposeDone => 'Done';

  @override
  String get postComposeBodyHint =>
      'Share what you\'re making, learning, or thinking...';

  @override
  String get composerBodyInputHelp =>
      'You can @mention people, use #hashtags or add https://links.com.';

  @override
  String get postComposeRequiredLabel => 'required';

  @override
  String get postComposeBodyRequiredError => 'Add something to your post.';

  @override
  String get postSponsoredToggleTitle => 'Sponsored';

  @override
  String get postSponsoredToggleDescription =>
      'This post includes sponsorship or other commercial consideration';

  @override
  String get postSponsoredLabel => 'Sponsored';

  @override
  String get postSponsoredExplanation =>
      'The creator marked this post as sponsored because they received money, products, or another benefit.';

  @override
  String get postComposeReplyTitle => 'Reply';

  @override
  String get postComposeCommentTitle => 'Comment';

  @override
  String get postComposeReplyHint => 'Write your reply';

  @override
  String get postComposeCommentHint => 'Write your comment';

  @override
  String get postComposeSubmit => 'Post';

  @override
  String get postComposeReplySubmit => 'Reply';

  @override
  String get postComposeCommentSubmit => 'Comment';

  @override
  String get textInputTooLong => 'This text is too long. Please shorten it.';

  @override
  String get postComposeTooLong => 'Posts must be 2000 characters or fewer';

  @override
  String get postCreateSuccess => 'Posted.';

  @override
  String postPhotoUploadFailed(int number) {
    return 'Couldn’t upload photo $number. Try posting again or replace this photo.';
  }

  @override
  String get postImageUploadTimeout =>
      'An image took too long to upload. Please try again.';

  @override
  String get postCreateError => 'Couldn\'t post.';

  @override
  String get postComposeDiscardTitle => 'Discard draft?';

  @override
  String get postComposeDiscardMessage => 'Your draft won\'t be saved.';

  @override
  String get postComposeDiscardConfirm => 'Discard';

  @override
  String get postComposeDiscardCancel => 'Keep editing';

  @override
  String postComposeImageLimitError(int maxImages) {
    return 'You can add up to $maxImages images';
  }

  @override
  String postComposeUnsupportedImagesError(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count unsupported images',
      one: 'Unsupported image type',
    );
    return '$_temp0';
  }

  @override
  String get postComposeImagePickerError => 'Could not open image picker';

  @override
  String get postComposeMissingAltTitle => 'Some images do not have alt text';

  @override
  String get postComposeMissingAltMessage => 'Do you wish to post anyway?';

  @override
  String get postComposeMissingAltConfirm => 'Post anyway';

  @override
  String get postComposeMissingAltCancel => 'Go back';

  @override
  String get postComposeMediaTitle => 'Media';

  @override
  String get postComposePhotosTitle => 'Photos';

  @override
  String get postComposeNoImagesDescribed => '0 described';

  @override
  String postComposeImagesDescribed(int describedCount, int imageCount) {
    return '$describedCount / $imageCount described';
  }

  @override
  String postComposeChoosePhotosHelper(int maxImages) {
    return 'Choose up to $maxImages photos';
  }

  @override
  String postComposePhotosLimitHelper(int maxImages) {
    String _temp0 = intl.Intl.pluralLogic(
      maxImages,
      locale: localeName,
      other: 'Up to $maxImages photos',
      one: 'One photo',
    );
    return '$_temp0';
  }

  @override
  String postComposePhotosReorderHelper(int imageCount, int maxImages) {
    return '$imageCount/$maxImages · drag to reorder · first is the cover';
  }

  @override
  String get postComposeMoveImageUp => 'Move image up';

  @override
  String get postComposeMoveImageDown => 'Move image down';

  @override
  String get postComposeRemoveImage => 'Remove image';

  @override
  String get postComposeDragToReorder => 'Drag to reorder';

  @override
  String get postComposeAltTextLabel => 'ALT TEXT';

  @override
  String get postComposeAltTextHint =>
      'Describe the image for someone who cannot see it, including the craft, materials, colors, and important details.';

  @override
  String get postComposeImageDescribed => 'Described';

  @override
  String get postComposeImageNeedsAltText => 'Help screen readers';

  @override
  String get postComposeAddPhoto => 'Add a photo';

  @override
  String get postComposeAddPhotosOrVideo => 'Add photos or a video';

  @override
  String get postComposePhotosOrVideoHelper =>
      'Choose up to 8 photos or a video.';

  @override
  String get postComposeChoosePhotos => 'Choose photos';

  @override
  String get postComposeTakePhoto => 'Take a photo';

  @override
  String postComposeCameraLimits(int megabytes) {
    return '1 photo · up to $megabytes MB';
  }

  @override
  String postComposePhotoPickerLimits(int count, int megabytes) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Up to $count photos',
      one: '1 photo',
    );
    return '$_temp0 · $megabytes MB each';
  }

  @override
  String postComposeVideoPickerLimits(int minutes, int megabytes) {
    return 'MP4 or MOV · up to $minutes min · $megabytes MB';
  }

  @override
  String get postComposeChooseVideo => 'Choose a video';

  @override
  String get postComposeVideoSelected => 'Selected video';

  @override
  String get postComposeReplaceVideo => 'Replace video';

  @override
  String get postComposeRemoveVideo => 'Remove video';

  @override
  String get postComposeVideoAltHint =>
      'Describe the video for someone who cannot see it, including the craft, movement, materials, colors, and important details.';

  @override
  String get postVideoUploading => 'Uploading video';

  @override
  String get postVideoProcessing => 'Processing video';

  @override
  String get postVideoPublishing => 'Publishing post';

  @override
  String get postVideoCancel => 'Cancel';

  @override
  String get postVideoUnavailable => 'Video is unavailable. Try again later.';

  @override
  String get postVideoEmailUnverified =>
      'Verify your email with your account provider before uploading video.';

  @override
  String get postVideoQuotaExhausted =>
      'You\'ve reached your daily video limit. Try again after it resets.';

  @override
  String postVideoRemainingVideos(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count videos remaining today',
      one: '1 video remaining today',
      zero: 'No videos remaining today',
    );
    return '$_temp0';
  }

  @override
  String postVideoRemainingBytes(int count) {
    return '$count bytes remaining today';
  }

  @override
  String postVideoRemainingQuota(int videos, int bytes) {
    String _temp0 = intl.Intl.pluralLogic(
      videos,
      locale: localeName,
      other: '$videos videos',
      one: '1 video',
      zero: 'No videos',
    );
    return '$_temp0 and $bytes bytes remaining today';
  }

  @override
  String get postVideoProviderUnsupported =>
      'Your account provider doesn\'t support video uploads yet.';

  @override
  String get postVideoSourceTooLarge =>
      'This video is too large. Videos must be 300 MB or smaller. Choose a smaller file or export a smaller copy.';

  @override
  String get postVideoSourceTooLong =>
      'This video is too long. Videos must be ten minutes or shorter. Trim it and try again.';

  @override
  String get postVideoSourceUnsupported =>
      'This video format isn\'t supported. Choose an MP4 or MOV file.';

  @override
  String get postVideoSelectionFailed =>
      'Couldn\'t add this video. Try again, or choose another MP4 or MOV file.';

  @override
  String get postVideoValidationFailed =>
      'The video service couldn\'t accept this video. Check its size and duration, then try another file.';

  @override
  String get postVideoUploadsUnavailable =>
      'Video uploads aren’t available right now. You can still add photos.';

  @override
  String get postVideoProviderSizeLimit =>
      'The processed video exceeds your account provider’s upload limit. Choose a shorter video or reduce its size. Your draft is safe.';

  @override
  String get postVideoUploadTimedOut =>
      'The video was processed, but saving it to your account timed out. Your draft is safe. Please try posting again.';

  @override
  String get postVideoProcessingFailed =>
      'The video couldn\'t be processed. Retry or choose another video.';

  @override
  String get postVideoRetryableFailure =>
      'The video couldn\'t be published. Check your connection and retry.';

  @override
  String get postVideoCaptions => 'Captions';

  @override
  String get postVideoCaptionsOff => 'Captions off';

  @override
  String get postVideoPreviewLabel => 'Video';

  @override
  String get nativeVideoPlay => 'Play video';

  @override
  String get nativeVideoPause => 'Pause video';

  @override
  String get nativeVideoReplay => 'Replay video';

  @override
  String get nativeVideoMute => 'Mute video';

  @override
  String get nativeVideoUnmute => 'Unmute video';

  @override
  String get nativeVideoEnterFullscreen => 'Enter full screen';

  @override
  String get nativeVideoExitFullscreen => 'Exit full screen';

  @override
  String get postComposeVideoPublicNotice =>
      'Published videos are public and stored with your post on your account provider.';

  @override
  String get postComposeAddAnotherPhoto => 'Add another photo';

  @override
  String postComposePhotosRemaining(int remainingCount) {
    return 'Up to $remainingCount more';
  }

  @override
  String get postComposeReadingImage => 'Reading image';

  @override
  String get postComposePreparingImage => 'Preparing image';

  @override
  String get postComposeUploadingImage => 'Uploading image';

  @override
  String get postComposeUploadedImage => 'Uploaded';

  @override
  String get postComposeImageFailed => 'Failed';

  @override
  String get postComposeProcessingImage => 'Processing';

  @override
  String postComposeUploadingProgress(int percent) {
    return 'Uploading $percent%';
  }

  @override
  String get postLikeAction => 'Like';

  @override
  String get postUnlikeAction => 'Unlike';

  @override
  String get postLikeError => 'Couldn\'t update like.';

  @override
  String get postReplyAction => 'Reply';

  @override
  String get postRepostAction => 'Repost';

  @override
  String get postUnrepostAction => 'Unrepost';

  @override
  String get postRepostError => 'Couldn\'t update repost.';

  @override
  String get postQuoteAction => 'Quote';

  @override
  String get postShareAction => 'Share';

  @override
  String get postImportedFromInstagram => 'Imported from Instagram';

  @override
  String postRepostedBy(String name) {
    return 'Reposted by $name';
  }

  @override
  String get postQuoteHidden => 'Quoted post hidden';

  @override
  String get postQuoteUnavailable => 'Quoted post unavailable';

  @override
  String get postDeleteAction => 'Delete post';

  @override
  String get postReportAction => 'Report post';

  @override
  String get commentReportAction => 'Report comment';

  @override
  String get replyReportAction => 'Report reply';

  @override
  String get postPinAction => 'Pin post';

  @override
  String get postUnpinAction => 'Unpin post';

  @override
  String get postPinnedAnnotation => 'Pinned post';

  @override
  String get postPinSuccess => 'Post pinned';

  @override
  String get postUnpinSuccess => 'Post unpinned';

  @override
  String get postPinError => 'Couldn’t pin post. Try again.';

  @override
  String get postUnpinError => 'Couldn’t unpin post. Try again.';

  @override
  String get postMoreActions => 'More actions';

  @override
  String get commentDeleteAction => 'Delete comment';

  @override
  String get replyDeleteAction => 'Delete reply';

  @override
  String get postDeleteTitle => 'Delete post?';

  @override
  String get commentDeleteTitle => 'Delete comment?';

  @override
  String get replyDeleteTitle => 'Delete reply?';

  @override
  String get postDeleteMessage => 'This removes the post from CraftSky.';

  @override
  String get commentDeleteMessage => 'This removes the comment from CraftSky.';

  @override
  String get replyDeleteMessage => 'This removes the reply from CraftSky.';

  @override
  String get postDeleteConfirm => 'Delete';

  @override
  String get postDeleteSuccess => 'Post deleted.';

  @override
  String get commentDeleteSuccess => 'Comment deleted.';

  @override
  String get replyDeleteSuccess => 'Reply deleted.';

  @override
  String get responseDeleteError => 'Couldn\'t delete that comment or reply.';

  @override
  String get postDeleteError => 'Couldn\'t delete post.';

  @override
  String get profileFollowComingSoon => 'Follow coming soon.';

  @override
  String get profileFollowToggleError => 'Could not update follow state.';

  @override
  String get profileShareCardLoading => 'Loading...';

  @override
  String get profileShareCardFailed =>
      'Couldn’t share your card. Please try again.';

  @override
  String get profileReportAction => 'Report profile';

  @override
  String get moderationWarningPost =>
      'This post may not follow CraftSky community guidelines.';

  @override
  String get moderationWarningProfile =>
      'This profile may not follow CraftSky community guidelines.';

  @override
  String get moderationWarningAuthor =>
      'This author may not follow CraftSky community guidelines.';

  @override
  String get reportSubmit => 'Submit';

  @override
  String get reportSubmitting => 'Submitting…';

  @override
  String get safetyTitle => 'Safety and support';

  @override
  String get safetyFindSupport => 'Find support';

  @override
  String safetyResourcesReviewed(String date) {
    return 'Resources reviewed: $date';
  }

  @override
  String get reportSubmitSuccess =>
      'Report received. We’ll review it and take action if needed. We aim to decide routine reports within ten UK business days. Urgent safety concerns take priority.';

  @override
  String get reportSubmitError => 'Couldn\'t submit report. Please try again.';

  @override
  String get reportDetailsLabel => 'Details';

  @override
  String get reportDetailsTooLong =>
      'Details must be 1000 characters or fewer.';

  @override
  String get reportReasonTitle => 'Reason';

  @override
  String get reportGroupTitle => 'What is the concern about?';

  @override
  String get reportGroupChildSafety => 'Child safety';

  @override
  String get reportGroupSexualIntimate => 'Sexual or intimate content';

  @override
  String get reportGroupDanger => 'Threats, violence or self-harm';

  @override
  String get reportGroupHarassmentPrivacy => 'Harassment, hate or privacy';

  @override
  String get reportGroupFraudIdentity => 'Fraud, scams or impersonation';

  @override
  String get reportGroupContentIntegrity =>
      'Spam, misleading or off-topic content';

  @override
  String get reportGroupIntellectualProperty => 'Copyright or trade marks';

  @override
  String get reportGroupOther => 'Something else';

  @override
  String get reportChangeCategory => 'Change category';

  @override
  String get reportChildSafetyGuidance =>
      'Identify where the concern is. Do not download, attach, forward or redistribute suspected material.';

  @override
  String get reportImmediateDangerGuidance =>
      'If someone is in immediate danger, contact local emergency services first. CraftSky is not an emergency service, but you can still send this report.';

  @override
  String get reportIntellectualPropertyGuidance =>
      'Copyright and trade mark concerns use our dedicated email process. Identify the work, your authority and the CraftSky URL or AT URI. Do not attach media.';

  @override
  String get reportReasonChildSexualExploitation => 'Child sexual exploitation';

  @override
  String get reportReasonGrooming => 'Grooming';

  @override
  String get reportReasonChildAbuseMaterial =>
      'Suspected child sexual abuse material';

  @override
  String get reportReasonIntimateImageAbuse =>
      'Intimate-image abuse or cyberflashing';

  @override
  String get reportReasonSexualExploitation => 'Sexual exploitation';

  @override
  String get reportReasonAdultContent => 'Pornographic or adult content';

  @override
  String get reportReasonGraphicContent => 'Graphic content';

  @override
  String get reportReasonImmediateDanger => 'Someone is in immediate danger';

  @override
  String get reportReasonCredibleThreat => 'Credible threat';

  @override
  String get reportReasonTerrorism => 'Terrorism';

  @override
  String get reportReasonViolence => 'Violence';

  @override
  String get reportReasonSelfHarm => 'Encouraging serious self-harm';

  @override
  String get reportReasonHarassment => 'Harassment';

  @override
  String get reportReasonHate => 'Hate';

  @override
  String get reportReasonSpam => 'Spam';

  @override
  String get reportReasonMisleading => 'Misleading';

  @override
  String get reportReasonSuspectedAiGenerated => 'Suspected AI-generated';

  @override
  String get reportReasonAdultOrGraphic => 'Adult or graphic';

  @override
  String get reportReasonImpersonation => 'Impersonation';

  @override
  String get reportReasonOffTopic => 'Off-topic';

  @override
  String get reportReasonIntellectualProperty => 'Intellectual property';

  @override
  String get reportReasonOther => 'Other';

  @override
  String get editProfileTitle => 'Edit profile';

  @override
  String get editProfileSave => 'Save';

  @override
  String get editProfileCancel => 'Cancel';

  @override
  String get editProfileDisplayNameLabel => 'Display name';

  @override
  String get editProfileDisplayNameHint =>
      'How your name appears on your profile';

  @override
  String get editProfilePronounsLabel => 'Pronouns';

  @override
  String get editProfilePronounsHint => 'For example, she/her or they/them';

  @override
  String get editProfileBioLabel => 'Bio';

  @override
  String get editProfileBioHint => 'Tell people about yourself';

  @override
  String get editProfileDisplayNameTooLong =>
      'Display name must be 64 characters or fewer';

  @override
  String get editProfilePronounsTooLong =>
      'Pronouns must be 20 characters or fewer';

  @override
  String get editProfileBioTooLong => 'Bio must be 256 characters or fewer';

  @override
  String get editProfileCraftsLabel => 'Crafts';

  @override
  String get editProfileCraftsHelper => 'Pick the crafts you make';

  @override
  String get editProfileChangeAvatar => 'Change avatar';

  @override
  String get editProfileChangeCover => 'Change cover';

  @override
  String get profilePhotoTooManyPixels =>
      'That photo is over 48 megapixels. Choose a smaller photo or reduce its resolution and try again.';

  @override
  String get profilePhotoFileTooLarge =>
      'That photo is over 100 MB. Choose a smaller file and try again.';

  @override
  String get editProfilePhotoUploadError => 'Couldn\'t upload that photo.';

  @override
  String get editProfileSaveError => 'Couldn\'t save your profile.';

  @override
  String get editProfileBusinessPending =>
      'We couldn’t confirm your business profile yet. Check your profile before trying again.';

  @override
  String get editProfileBusinessInvalidRecord =>
      'Check your business links and product details. If they look right, contact support.';

  @override
  String get editProfileBusinessSaveError =>
      'Couldn\'t save your business details.';

  @override
  String get editProfileBothSaveError =>
      'Couldn\'t save your profile or business details.';

  @override
  String get editProfileBusinessRefreshedError =>
      'Your business details changed elsewhere. Your edits have been kept; review the updated details and save again.';

  @override
  String get editProfileBusinessProductsInvalidError =>
      'Check your featured products in Settings before saving your business details again.';

  @override
  String get editProfileBusinessConflictError =>
      'Your business details changed elsewhere. Reload before saving them again.';

  @override
  String get editProfileBusinessHeading => 'Business details';

  @override
  String get editProfileBusinessTypesHint => 'Select Business types';

  @override
  String get editProfileBusinessOfferingsHint => 'Select Offerings';

  @override
  String get editProfileBusinessTaglineHint =>
      'Hand-dyed yarn inspired by nature';

  @override
  String get editProfileBusinessHoursHint => 'Mon–Fri, 9am–5pm; Sat, 10am–2pm';

  @override
  String get editProfileBusinessServiceAreaHint =>
      'UK-wide shipping and local workshops';

  @override
  String get editProfileBusinessCountryHint => 'GB or US';

  @override
  String get editProfileBusinessLocalityHint => 'Bristol';

  @override
  String get editProfileBusinessActionHelper =>
      'Choose what visitors can do on your profile.';

  @override
  String get editProfileBusinessActionSearchHint => 'Select Primary action';

  @override
  String get editProfileBusinessShopUrlLabel => 'Shop URL';

  @override
  String get editProfileBusinessPatternsUrlLabel => 'Patterns URL';

  @override
  String get editProfileBusinessCustomOrderUrlLabel => 'Custom order URL';

  @override
  String get editProfileBusinessBookingUrlLabel => 'Booking URL';

  @override
  String get editProfileBusinessCalendarUrlLabel => 'Event calendar URL';

  @override
  String get editProfileBusinessEmailLabel => 'Email address';

  @override
  String get editProfileBusinessWebsiteUrlLabel => 'Website URL';

  @override
  String get editProfileBusinessWholesaleUrlLabel => 'Wholesale enquiries URL';

  @override
  String get editProfileBusinessPatternsUrlHint =>
      'https://example.com/patterns';

  @override
  String get editProfileBusinessCustomOrderUrlHint =>
      'https://example.com/custom-orders';

  @override
  String get editProfileBusinessBookingUrlHint => 'https://example.com/book';

  @override
  String get editProfileBusinessCalendarUrlHint => 'https://example.com/events';

  @override
  String get editProfileBusinessWebsiteUrlHint => 'https://example.com';

  @override
  String get editProfileBusinessWholesaleUrlHint =>
      'https://example.com/wholesale';

  @override
  String get editProfileBusinessActionUrlHint => 'https://example.com/shop';

  @override
  String get editProfileBusinessActionEmailHint => 'hello@example.com';

  @override
  String get editProfileBusinessHelper =>
      'These details appear on your public business profile.';

  @override
  String get editProfileBusinessTypesLabel => 'Business types';

  @override
  String get editProfileBusinessTypesHelper => 'Choose up to 5.';

  @override
  String get editProfileBusinessTypesLimit =>
      'Choose no more than 5 business types.';

  @override
  String get editProfileBusinessOfferingsLabel => 'Offerings';

  @override
  String get editProfileBusinessOfferingsHelper => 'Choose up to 10.';

  @override
  String get editProfileBusinessOfferingsLimit =>
      'Choose no more than 10 offerings.';

  @override
  String get editProfileBusinessTaglineLabel => 'Tagline';

  @override
  String get editProfileBusinessTaglineTooLong =>
      'Tagline must be 100 characters or fewer.';

  @override
  String get editProfileBusinessHoursLabel => 'Hours';

  @override
  String get editProfileBusinessHoursTooLong =>
      'Hours must be 300 characters or fewer.';

  @override
  String get editProfileBusinessServiceAreaLabel => 'Service area';

  @override
  String get editProfileBusinessServiceAreaTooLong =>
      'Service area must be 200 characters or fewer.';

  @override
  String get editProfileBusinessCountryLabel => 'Country code';

  @override
  String get editProfileBusinessCountryInvalid =>
      'Enter a valid two-letter country code.';

  @override
  String get editProfileBusinessLocalityLabel => 'Town or locality';

  @override
  String get editProfileBusinessLocalityTooLong =>
      'Town or locality must be 100 characters or fewer.';

  @override
  String get editProfileBusinessActionLabel => 'Primary action';

  @override
  String get editProfileBusinessActionNone => 'No primary action';

  @override
  String get editProfileBusinessActionDestinationLabel => 'Action URL';

  @override
  String get editProfileBusinessActionDestinationInvalid =>
      'Enter a valid HTTPS or email destination.';

  @override
  String get editProfileDiscardTitle => 'Discard changes?';

  @override
  String get editProfileDiscardMessage => 'Your edits won\'t be saved.';

  @override
  String get editProfileDiscardConfirm => 'Discard';

  @override
  String get editProfileDiscardCancel => 'Keep editing';

  @override
  String get profileCustomisationTitle => 'Customisation';

  @override
  String get profileCustomisationPreview => 'Preview';

  @override
  String get profileCustomisationColour => 'Colour';

  @override
  String get profileCustomisationBackground => 'Profile background';

  @override
  String get profileCustomisationSave => 'Save';

  @override
  String get profileCustomisationSaved => 'Profile customisation saved';

  @override
  String get profileCustomisationSaveError =>
      'Couldn\'t save your profile customisation.';

  @override
  String get profileCustomisationLoadError =>
      'Couldn\'t load your profile customisation.';

  @override
  String get profileCustomisationRetry => 'Retry';

  @override
  String get profileCustomisationDiscardTitle =>
      'Discard customisation changes?';

  @override
  String get profileCustomisationDiscardMessage =>
      'Your customisation changes won\'t be saved.';

  @override
  String get profileCustomisationNone => 'None';

  @override
  String get profileCustomisationColourCobalt => 'Cobalt';

  @override
  String get profileCustomisationColourOrchid => 'Orchid';

  @override
  String get profileCustomisationColourRose => 'Rose';

  @override
  String get profileCustomisationColourAmber => 'Amber';

  @override
  String get profileCustomisationColourGreen => 'Green';

  @override
  String get profileCustomisationColourInk => 'Ink';

  @override
  String get profileCustomisationColourTerracotta => 'Terracotta';

  @override
  String get profileCustomisationColourDenim => 'Denim';

  @override
  String get profileCustomisationColourForest => 'Forest';

  @override
  String get profileCustomisationColourPlum => 'Plum';

  @override
  String get profileCustomisationColourSeafoam => 'Seafoam';

  @override
  String get profileCustomisationColourDustyPink => 'Dusty pink';

  @override
  String get profileCustomisationColourChocolate => 'Chocolate';

  @override
  String get profileCustomisationBackgroundFlow => 'Aurora';

  @override
  String get profileCustomisationBackgroundWaves => 'Colour pools';

  @override
  String get profileCustomisationBackgroundWeave => 'Sunset';

  @override
  String get profileCustomisationBackgroundGrain => 'Pigment';

  @override
  String get profileCustomisationBackgroundMarble => 'Marble';

  @override
  String get profileCustomisationBackgroundTextile => 'Woven';

  @override
  String get profileCustomisationBackgroundRibbons => 'Ribbon bands';

  @override
  String get profileCustomisationBackgroundSilk => 'Liquid silk';

  @override
  String get profileCustomisationBackgroundBloom => 'Light bloom';

  @override
  String get profileCustomisationBackgroundSunbeams => 'Sunbeams';

  @override
  String get profileCustomisationBackgroundLagoon => 'Lagoon';

  @override
  String get profileCustomisationBackgroundNebula => 'Nebula';

  @override
  String get profileCustomisationBackgroundPrism => 'Prism';

  @override
  String get craftSewing => 'Sewing';

  @override
  String get craftQuilting => 'Quilting';

  @override
  String get craftKnitting => 'Knitting';

  @override
  String get craftCrochet => 'Crochet';

  @override
  String get craftEmbroidery => 'Embroidery';

  @override
  String get craftCrossStitch => 'Cross-stitch';

  @override
  String get craftWeaving => 'Weaving';

  @override
  String get craftDyeing => 'Dyeing';

  @override
  String get craftPunchNeedle => 'Punch Needle';

  @override
  String get projectsFilterKnittingMethod => 'Knitting method';

  @override
  String get projectsFilterFeltingMethod => 'Felting method';

  @override
  String get craftSpinning => 'Spinning';

  @override
  String get craftFelting => 'Felting';

  @override
  String get craftMacrame => 'Macramé';

  @override
  String get craftPottery => 'Pottery';

  @override
  String get craftWoodworking => 'Woodworking';

  @override
  String get craftLeatherwork => 'Leatherwork';

  @override
  String get craftJewellery => 'Jewellery';

  @override
  String get craftBookbinding => 'Bookbinding';

  @override
  String get craftCalligraphy => 'Calligraphy';

  @override
  String get craftPrintmaking => 'Printmaking';

  @override
  String get craftPapercraft => 'Paper craft';

  @override
  String get craftPainting => 'Painting';

  @override
  String get craftDrawing => 'Drawing';

  @override
  String get craftCandleMaking => 'Candle making';

  @override
  String get craftSoapMaking => 'Soap making';

  @override
  String get searchTitle => 'Search';

  @override
  String get searchHint => 'Search hashtags, people or projects...';

  @override
  String get searchCancelAction => 'Cancel';

  @override
  String get searchClearAction => 'Clear search text';

  @override
  String get searchRecentHeading => 'Recent searches';

  @override
  String get searchDeleteRecentAction => 'Delete recent search';

  @override
  String get searchTrendingHashtagsHeading => 'Trending hashtags';

  @override
  String get searchNewMakersHeading => 'New makers';

  @override
  String get searchProfilesHeading => 'Profiles';

  @override
  String get searchHashtagsHeading => 'Hashtags';

  @override
  String get searchViewAllAction => 'View all';

  @override
  String get searchTabPosts => 'Posts';

  @override
  String get searchTabProjects => 'Projects';

  @override
  String get searchTabProfiles => 'Profiles';

  @override
  String get searchTabTags => 'Tags';

  @override
  String get searchEmptyPosts => 'No posts found.';

  @override
  String get searchEmptyProjects => 'No projects found.';

  @override
  String get searchEmptyProfiles => 'No profiles found.';

  @override
  String get searchEmptyTags => 'No tags found.';

  @override
  String get searchLoadError => 'Search didn\'t load.';

  @override
  String get searchRecentSaveError => 'Couldn\'t save recent search.';

  @override
  String get searchRecentDeleteError => 'Couldn\'t delete recent search.';

  @override
  String searchTagPostCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count posts',
      one: '1 post',
    );
    return '$_temp0';
  }

  @override
  String searchProfileCraftSubtitle(String name, String crafts) {
    return '$name • $crafts';
  }

  @override
  String get searchSortNewest => 'Newest';

  @override
  String get searchSortNewestDescription => 'Show the newest items first.';

  @override
  String get searchSortPopular => 'Popular';

  @override
  String get searchSortPopularDescription =>
      'Show the most popular items first.';

  @override
  String tagSearchTitle(String tag) {
    return '#$tag';
  }

  @override
  String get tagSearchEmpty => 'No posts found for this tag.';

  @override
  String get projectsTitle => 'Projects';

  @override
  String get projectsFilterAction => 'Filters';

  @override
  String projectsFiltersTitle(String craft) {
    return 'Filter $craft projects';
  }

  @override
  String projectsCraftContext(String craft) {
    return 'Browsing $craft';
  }

  @override
  String get projectsFilterProjectType => 'Project type';

  @override
  String get projectsFilterStatus => 'Status';

  @override
  String get projectsFilterProjectSubtype => 'Project subtype';

  @override
  String get projectsFilterDifficulty => 'Pattern difficulty';

  @override
  String get projectsFilterColor => 'Color';

  @override
  String get projectsFilterDesignTag => 'Design';

  @override
  String get projectsFilterYarnWeight => 'Yarn weight';

  @override
  String get projectsFilterPiecingTechnique => 'Piecing technique';

  @override
  String get projectsFilterQuiltingMethod => 'Quilting method';

  @override
  String get projectsFilterSelfDrafted => 'Self drafted';

  @override
  String get projectsApplyFiltersAction => 'Apply filters';

  @override
  String get projectsClearFiltersAction => 'Clear all';

  @override
  String get projectsEmpty => 'No projects found.';

  @override
  String get projectsLoadError => 'Projects didn\'t load.';

  @override
  String get instagramMigrationTitle => 'Instagram';

  @override
  String get instagramMigrationSettingsSubtitle =>
      'Verify your account and import posts or accounts you follow.';

  @override
  String get instagramMigrationLoadError =>
      'Instagram migration data didn\'t load.';

  @override
  String get instagramMigrationNoActiveAccount =>
      'Sign in to an account to use Instagram migration.';

  @override
  String get instagramVerificationTitle => 'Verify your Instagram account';

  @override
  String get instagramVerificationDescription =>
      'Send a one-time challenge to CraftSky\'s official Instagram account. You will confirm the username here before it is verified.';

  @override
  String get instagramVerificationUnavailable =>
      'Instagram verification is unavailable right now.';

  @override
  String get instagramVerificationUnavailableImports =>
      'Imports become available after Instagram verification is configured and your account is verified.';

  @override
  String get instagramVerificationRequiredForImport =>
      'Complete verification to import the accounts you follow.';

  @override
  String get instagramVerificationStart => 'Create verification challenge';

  @override
  String get instagramVerificationSendChallenge =>
      'Send this exact one-time challenge in an Instagram DM:';

  @override
  String get instagramVerificationChallengeLabel =>
      'Instagram verification challenge';

  @override
  String get instagramVerificationProcessing => 'Checking your message…';

  @override
  String get instagramCopyChallenge => 'Copy challenge';

  @override
  String get instagramChallengeCopied => 'Challenge copied';

  @override
  String get instagramOpenDm => 'Open Instagram DM';

  @override
  String get instagramCancelVerification => 'Cancel verification';

  @override
  String instagramVerificationCandidate(String username) {
    return 'Account: @$username';
  }

  @override
  String get instagramUnknownUsername => 'unknown';

  @override
  String get instagramVerificationCandidateWarning =>
      'Confirm only if this is your Instagram username.';

  @override
  String get instagramDiscoverableLabel =>
      'Let others find me by my Instagram username';

  @override
  String get instagramDiscoverableDescription =>
      'When enabled, eligible CraftSky members who imported your Instagram username may see a private suggestion to follow you.';

  @override
  String get instagramDiscoverableAllow => 'Allow discovery';

  @override
  String get instagramDiscoverablePrivate => 'Keep private';

  @override
  String get instagramDiscoverablePrivateDescription =>
      'Your Instagram account remains verified, but CraftSky will not match it with people who imported your username.';

  @override
  String get instagramVerificationConfirm => 'Confirm this account';

  @override
  String get instagramVerificationConfirmed => 'Instagram account confirmed.';

  @override
  String get instagramVerificationExpired =>
      'This verification challenge expired.';

  @override
  String get instagramVerificationCancelled =>
      'This verification challenge is no longer active.';

  @override
  String get instagramVerificationRejected =>
      'Instagram could not verify this message. Create a new challenge to try again.';

  @override
  String get instagramVerificationProfileUnavailable =>
      'Instagram profile lookup is temporarily unavailable. Create a new challenge to try again.';

  @override
  String get instagramVerificationProfileInvalid =>
      'Instagram returned an invalid profile result. Create a new challenge to try again.';

  @override
  String get instagramVerificationMembershipInactive =>
      'Your CraftSky membership is inactive. Restore membership before trying again.';

  @override
  String get instagramVerificationConflict =>
      'This Instagram account cannot be verified automatically. Your existing verified account remains unchanged.';

  @override
  String get instagramActionError =>
      'That Instagram action didn\'t complete. Try again.';

  @override
  String get instagramRetry => 'Try again';

  @override
  String get instagramLoadMore => 'Load more';

  @override
  String get instagramAccountTitle => 'Instagram account';

  @override
  String get instagramManageAccount => 'Manage account';

  @override
  String get instagramVerificationUnavailableLinked =>
      'Instagram verification is temporarily unavailable. Your saved account and imports are still available.';

  @override
  String get instagramImportAccountBlocked =>
      'Resolve your Instagram account issue before starting a new import.';

  @override
  String get instagramPostImportAlreadyPublished =>
      'This Instagram post has already been imported. Return to the import list to check its status.';

  @override
  String get instagramPostImportHistoricalNote =>
      'This post keeps its original Instagram date and appears on your profile and in search.';

  @override
  String get instagramPostImportPendingPublication =>
      'CraftSky couldn’t confirm whether this Instagram post was published. Retrying uses your original submission.';

  @override
  String get instagramPostImportRetryPublication => 'Retry publication';

  @override
  String instagramLinkedAs(String username) {
    return 'Verified as @$username';
  }

  @override
  String get instagramConflictPending =>
      'There is a private account conflict to resolve. No ownership was transferred.';

  @override
  String get instagramAccountReactivationRequired =>
      'Reactivate your Instagram account to start a new import.';

  @override
  String get instagramReactivateAccount => 'Reactivate Instagram account';

  @override
  String get instagramReactivateAccountDisclosure =>
      'Reactivation keeps discovery off until you choose to turn it on again.';

  @override
  String get instagramRevokeAccount => 'Revoke Instagram verification';

  @override
  String get instagramRevokeAccountConfirmTitle =>
      'Revoke Instagram verification?';

  @override
  String get instagramRevokeAccountConfirmMessage =>
      'This removes your Instagram verification and deletes your imported handles. Existing CraftSky follows will not be affected.';

  @override
  String get instagramImportTitle => 'Import accounts you follow';

  @override
  String get instagramImportJsonDescription =>
      'Choose JSON format and All time when exporting from Instagram, then select the downloaded ZIP here. CraftSky processes it on this device and uploads only the usernames of accounts you follow. Everything else stays on your device.';

  @override
  String get instagramImportHelp => 'How to export your Instagram following';

  @override
  String get instagramImportHelpShort => 'How to export';

  @override
  String get instagramPostImportTitle => 'Import posts';

  @override
  String get instagramPostImportHelp => 'How to export your Instagram posts';

  @override
  String get instagramPostImportInstructions =>
      'In your Instagram export, select Media, JSON format, and All time. Then choose the downloaded ZIP.';

  @override
  String get instagramPostImportPrivacy =>
      'Your archive stays on this device. CraftSky checks a reference for each post to identify duplicates. Only the posts you publish share their caption, selected media and original date.';

  @override
  String get instagramPostImportVerificationRequired =>
      'Verify or reactivate your Instagram account to import posts and projects.';

  @override
  String get instagramPostImportClear => 'Clear export';

  @override
  String get instagramPostImportReading => 'Reading your export…';

  @override
  String get instagramPostImportPreparing => 'Preparing your post…';

  @override
  String get instagramPostImportChecking => 'Checking previous imports…';

  @override
  String get instagramPostImportLookupError =>
      'Couldn\'t check previous imports. Try again before opening a composer.';

  @override
  String get instagramPostImportOpenError =>
      'Couldn\'t prepare this post. Check your export or choose different media.';

  @override
  String get instagramPostImportReadError =>
      'Couldn\'t read this posts export. Choose an Instagram JSON export that includes Media.';

  @override
  String get instagramPostImportEmpty =>
      'No supported posts were found in this export.';

  @override
  String get instagramPostImportNoCaption => 'No caption';

  @override
  String get instagramPostImportCreatePost => 'Create post';

  @override
  String get instagramPostImportCreateProject => 'Create project';

  @override
  String get instagramPostImportPosted => 'Posted';

  @override
  String get instagramPostImportProjectCreated => 'Project created';

  @override
  String get instagramPostImportViewPost => 'View post';

  @override
  String get instagramPostImportViewProject => 'View project';

  @override
  String get instagramPostImportMore => 'Show more posts';

  @override
  String get instagramPostImportMediaTitle => 'Choose media';

  @override
  String get instagramPostImportMediaHelp =>
      'Choose up to eight photos or one video. Only the selected media will be added.';

  @override
  String get instagramPostImportPhotos => 'Photos';

  @override
  String get instagramPostImportVideo => 'One video';

  @override
  String get instagramPostImportContinue => 'Open composer';

  @override
  String get instagramPostImportMediaRecoveryTitle =>
      'Some media couldn\'t be added';

  @override
  String get instagramPostImportMediaRecoveryMessage =>
      'You can add replacement media in the composer.';

  @override
  String get instagramPostImportContinueWithoutMedia =>
      'Continue without media';

  @override
  String instagramPostImportContinueWithPhotos(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Continue with $count photos',
      one: 'Continue with 1 photo',
    );
    return '$_temp0';
  }

  @override
  String get instagramPostImportContinueWithVideo => 'Continue with video';

  @override
  String instagramPostImportPhotoLabel(int number) {
    return 'Photo $number';
  }

  @override
  String instagramPostImportVideoLabel(int number) {
    return 'Video $number';
  }

  @override
  String instagramPostImportCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count posts',
      one: '1 post',
    );
    return '$_temp0';
  }

  @override
  String instagramPostImportSkipped(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count unsupported or invalid entries skipped',
      one: '1 unsupported or invalid entry skipped',
    );
    return '$_temp0';
  }

  @override
  String instagramPostImportMediaSummary(
    int photos,
    int videos,
    int characters,
  ) {
    String _temp0 = intl.Intl.pluralLogic(
      photos,
      locale: localeName,
      other: '$photos photos',
      one: '1 photo',
    );
    String _temp1 = intl.Intl.pluralLogic(
      videos,
      locale: localeName,
      other: '$videos videos',
      one: '1 video',
    );
    String _temp2 = intl.Intl.pluralLogic(
      characters,
      locale: localeName,
      other: '$characters characters',
      one: '1 character',
    );
    return '$_temp0 · $_temp1 · $_temp2';
  }

  @override
  String get instagramPostImportCaptionLimit =>
      'Shorten the caption to 2,000 characters or fewer before publishing.';

  @override
  String get instagramPostImportPhotoLimit =>
      'Choose up to eight photos for this post.';

  @override
  String get instagramPostImportMultipleVideos =>
      'Choose one video for this post.';

  @override
  String get instagramPostImportMixedMedia =>
      'This post contains photos and videos. Choose one type to import.';

  @override
  String get instagramPostImportUnavailableMedia =>
      'Some media is missing, unsupported or too large to import.';

  @override
  String get instagramImportSelectJson => 'Select Instagram export';

  @override
  String get instagramImportFilePickerError =>
      'The Instagram export couldn\'t be opened on this device.';

  @override
  String get instagramImportInvalidJson => 'This file is not valid JSON.';

  @override
  String get instagramImportUnsupportedShape =>
      'This is not a supported Instagram accounts-followed export. Choose an export containing Accounts you follow.';

  @override
  String get instagramImportUnsupportedFormat =>
      'This Instagram export uses a format CraftSky can\'t read.';

  @override
  String get instagramImportInvalidArchive =>
      'This Instagram ZIP is incomplete or damaged. Download a new export and try again.';

  @override
  String get instagramImportArchiveTooLarge =>
      'This Instagram ZIP contains too many files to process safely.';

  @override
  String get instagramImportFileTooLarge =>
      'The accounts-followed data is larger than 20 MiB.';

  @override
  String get instagramImportTooManyEntries =>
      'This import contains more than 10,000 unique handles.';

  @override
  String instagramImportFollowingPreviewCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count accounts you follow ready',
      one: '1 account you follow ready',
    );
    return '$_temp0';
  }

  @override
  String instagramImportIgnoredCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count unsupported entries ignored',
      one: '1 unsupported entry ignored',
    );
    return '$_temp0';
  }

  @override
  String instagramImportDuplicateCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count duplicates removed',
      one: '1 duplicate removed',
    );
    return '$_temp0';
  }

  @override
  String get instagramImportUploadSuccess => 'Instagram import created';

  @override
  String get instagramImportUploadError =>
      'Instagram import wasn\'t created. Try again.';

  @override
  String get instagramImportsTitle => 'Your imports';

  @override
  String get instagramImportsLoadError =>
      'Your Instagram imports didn\'t load.';

  @override
  String get instagramImportsEmpty => 'No Instagram imports yet.';

  @override
  String get instagramImportManualSource => 'Manual handles';

  @override
  String get instagramImportJsonSource => 'Instagram export';

  @override
  String get instagramImportUnknownSource => 'Instagram import';

  @override
  String instagramImportCounts(int followingCount) {
    String _temp0 = intl.Intl.pluralLogic(
      followingCount,
      locale: localeName,
      other: '$followingCount accounts imported',
      one: '1 account imported',
    );
    return '$_temp0';
  }

  @override
  String get instagramImportReactivationDisclosure =>
      'This import paused when your CraftSky membership changed. Reactivate it to resume matching.';

  @override
  String get instagramImportReactivate => 'Reactivate import';

  @override
  String get instagramImportDelete => 'Delete import';

  @override
  String get instagramImportSuggestionDisclosure =>
      'Importing creates private suggestions only. You choose whether to follow each account.';

  @override
  String get instagramShareTitle => 'Help your Instagram followers find you';

  @override
  String get instagramShareDescription =>
      'Share your profile card on Instagram so your followers can find you on CraftSky.';

  @override
  String get instagramShareAction => 'Share profile card';

  @override
  String get instagramSuggestionsPausedHint =>
      'Reactivate a paused import to resume matching.';

  @override
  String get instagramViewImports => 'View imports';

  @override
  String get instagramSuggestionsImportedHint =>
      'Check back later for new matches.';

  @override
  String get instagramSuggestionsTitle => 'Suggested accounts';

  @override
  String get instagramSuggestionsDescription =>
      'Your imports find possible CraftSky accounts privately. Nobody is followed until you choose Follow.';

  @override
  String get instagramSuggestionsLoadError =>
      'Possible CraftSky accounts didn\'t load.';

  @override
  String get instagramSuggestionsEmpty => 'No possible CraftSky accounts yet.';

  @override
  String get instagramSuggestionsEmptyHint =>
      'Import the accounts you follow on Instagram to look for matches.';

  @override
  String get instagramSuggestionFollow => 'Follow';

  @override
  String get instagramSuggestionDismiss => 'Dismiss';

  @override
  String get instagramSuggestionsActionError =>
      'That suggestion action didn\'t complete. Try again.';

  @override
  String get savedPostSaveAction => 'Save post';

  @override
  String get savedPostUnsaveAction => 'Remove from saved posts';

  @override
  String get savedPostUnsaveError =>
      'This post couldn\'t be removed. Try again.';

  @override
  String get savedPostMoveTitle => 'Move saved post';

  @override
  String get savedPostMoveAction => 'Move';

  @override
  String get savedPostRowUnsaveAction => 'Unsave';

  @override
  String get savedPostNoFolder => 'No folder';

  @override
  String get savedPostFolderSelectionLabel => 'Folder';

  @override
  String get savedPostConfirmError =>
      'That change couldn\'t be saved. Try again.';

  @override
  String get savedPostFoldersLoadError => 'Folders couldn\'t load.';

  @override
  String get savedPostLoadMoreFolders => 'Load more folders';

  @override
  String get savedPostNewFolder => 'New folder';

  @override
  String get savedPostFolderNameHint => 'Folder name';

  @override
  String get savedPostCreateFolderAction => 'Create folder';

  @override
  String get savedPostCreateFolderError =>
      'That folder couldn\'t be created. Try again.';

  @override
  String get savedPostsTitle => 'Saved posts';

  @override
  String get savedPostsFoldersHeading => 'Folders';

  @override
  String get savedPostsUnfiledHeading => 'Unfiled';

  @override
  String get savedPostsEmpty => 'Nothing saved yet';

  @override
  String get savedPostsSortOldest => 'Oldest';

  @override
  String get savedPostsSortNewestDescription => 'Most recently saved first';

  @override
  String get savedPostsSortOldestDescription => 'Earliest saved first';

  @override
  String get savedPostsLoadError => 'Saved posts couldn\'t load.';

  @override
  String get savedPostsLoadMore => 'Load more';

  @override
  String get savedPostFolderActions => 'Folder actions';

  @override
  String get savedPostRowActions => 'Saved post actions';

  @override
  String get savedPostRenameFolder => 'Rename folder';

  @override
  String get savedPostDeleteFolder => 'Delete folder';

  @override
  String get savedPostDeleteFolderBody =>
      'What should happen to the posts in this folder?';

  @override
  String get savedPostKeepSaves => 'Keep saved posts';

  @override
  String get savedPostDeleteSaves => 'Delete saved posts';

  @override
  String get settingsLanguages => 'Languages';

  @override
  String get languagesTitle => 'Languages';

  @override
  String get appLanguageTitle => 'App language';

  @override
  String get appLanguageDescription =>
      'Select which language to use for the app\'s user interface.';

  @override
  String get appLanguageEnglish => 'English';

  @override
  String get appLanguageMoreComing => 'More app languages are coming.';

  @override
  String get primaryLanguageTitle => 'Primary language';

  @override
  String get primaryLanguageDescription =>
      'Select the default language used when you create a post.';

  @override
  String get contentLanguagesTitle => 'Content languages';

  @override
  String get contentLanguagesDescription =>
      'Select which languages you want posts in your feeds and discovery results to include. If none are selected, all languages will be shown.';

  @override
  String get languageSearchHint => 'Search languages';

  @override
  String get languageAddMore => 'Add more languages…';

  @override
  String get languageCancel => 'Cancel';

  @override
  String get languageDone => 'Done';

  @override
  String get languageSaveError => 'That change could not be saved. Try again.';

  @override
  String get postLanguagesSemantics => 'Post languages';

  @override
  String get postLanguageAdd => 'Add language';

  @override
  String get postLanguageLimit => 'Up to three languages';

  @override
  String get postLanguageDialogTitle => 'Add post language';

  @override
  String get postLanguageRetryLoading => 'Retry loading languages';

  @override
  String get scheduledPostsTitle => 'Scheduled posts';

  @override
  String get scheduledPostsEmpty => 'No scheduled posts';

  @override
  String get scheduledPostsDeleteTitle => 'Delete scheduled post?';

  @override
  String get scheduledPostsDeleteMessage =>
      'This removes the unpublished post and its private media.';

  @override
  String get scheduledPostsDeleteAction => 'Delete';

  @override
  String get scheduledPostDeleteError =>
      'Could not delete the scheduled post. Try again.';

  @override
  String get scheduledPostsKindProject => 'Project';

  @override
  String get scheduledPostsKindStandard => 'Standard';

  @override
  String scheduledPostsRowDateTime(String kind, String date, String time) {
    return '$kind · $date, $time';
  }

  @override
  String get scheduledPostsStatusScheduled => 'Scheduled';

  @override
  String get scheduledPostsStatusPublishing => 'Publishing';

  @override
  String get scheduledPostsStatusRetrying => 'Retrying';

  @override
  String get scheduledPostsStatusNeedsAttention => 'Needs attention';

  @override
  String get scheduledPostsPublishingLocked =>
      'Editing is unavailable while publishing';

  @override
  String get scheduledPostsPublishingLockSemantics => 'Publishing lock';

  @override
  String get scheduledPostsEditTooltip => 'Edit scheduled post';

  @override
  String get scheduledPostsDeleteTooltip => 'Delete scheduled post';

  @override
  String get scheduledPostsThumbnailSemantics => 'Scheduled post image';

  @override
  String scheduledPostsDeletedOn(String date) {
    return 'Deleted on $date';
  }

  @override
  String get scheduledPostsLoadError => 'Could not load scheduled posts';

  @override
  String get scheduledPostsRetryAction => 'Try again';

  @override
  String get scheduledPostWhenTitle => 'When';

  @override
  String get scheduledPostNow => 'Now';

  @override
  String get scheduledPostLater => 'Schedule for later';

  @override
  String scheduledPostCompactTime(String date, String time) {
    return '$date, $time';
  }

  @override
  String get scheduledPostTimeRangeError =>
      'Choose a whole-minute time from 5 minutes through 28 days from now';

  @override
  String get scheduledPostAction => 'Schedule';

  @override
  String scheduledPostStagingProgress(int current, int total) {
    return 'Preparing image $current of $total';
  }

  @override
  String get scheduledVideoTiming =>
      'Video processing starts at the scheduled time. Your post may appear a few minutes later.';

  @override
  String get scheduledPostCreating => 'Saving scheduled post';

  @override
  String get scheduledPostManageAction => 'Manage scheduled posts';

  @override
  String get scheduledPostCapacityWarning =>
      'You can\'t schedule another post because you already have 3 scheduled posts.';

  @override
  String scheduledPostLocalTime(
    String date,
    String time,
    String zone,
    String offset,
  ) {
    return '$date at $time ($zone, UTC$offset)';
  }

  @override
  String scheduledPostMissedTime(String time) {
    return 'Missed schedule: $time';
  }

  @override
  String get scheduledPostSaved => 'Post scheduled';

  @override
  String get scheduledPostSaveError =>
      'Could not schedule post. Your draft is still here.';

  @override
  String get scheduledPostNowError =>
      'Could not post now. Your draft is still here.';

  @override
  String get scheduledProjectSaved => 'Project scheduled';

  @override
  String get scheduledProjectSaveError =>
      'Could not schedule project. Your draft is still here.';

  @override
  String get scheduledProjectNowError =>
      'Could not post now. Your project is still here.';

  @override
  String get draftsTitle => 'Drafts';

  @override
  String get draftsEmpty => 'No drafts';

  @override
  String get draftsDeleteTitle => 'Delete draft?';

  @override
  String get draftsDeleteMessage =>
      'This removes the draft and its saved images from this device.';

  @override
  String get draftsDeleteAction => 'Delete';

  @override
  String get draftsKindProject => 'Project';

  @override
  String get draftsKindStandard => 'Standard';

  @override
  String draftsRowDateTime(String kind, String date, String time) {
    return '$kind · $date, $time';
  }

  @override
  String get draftsUnavailable => 'Draft unavailable';

  @override
  String get draftsUntitled => 'Untitled draft';

  @override
  String get draftsImageUnavailable => 'Image unavailable';

  @override
  String get draftsLoadError => 'Could not load drafts';

  @override
  String get draftsRetryAction => 'Try again';

  @override
  String get draftsEditTooltip => 'Edit draft';

  @override
  String get draftsDeleteTooltip => 'Delete draft';

  @override
  String get draftsThumbnailSemantics => 'Draft image';

  @override
  String get submissionPublishingPost => 'Publishing your post…';

  @override
  String get submissionPublishingComment => 'Publishing your comment…';

  @override
  String get submissionPublishingReply => 'Publishing your reply…';

  @override
  String get submissionSchedulingPost => 'Scheduling your post…';

  @override
  String get draftSaveAction => 'Save draft';

  @override
  String get draftSaveChangesAction => 'Save changes';

  @override
  String get draftSavedMessage => 'Draft saved';

  @override
  String get draftSaveError => 'Could not save draft';

  @override
  String get draftCloseTitle => 'Save your draft?';

  @override
  String get draftCloseMessage =>
      'You can save this work on this device before closing.';

  @override
  String get draftKeepEditingAction => 'Keep editing';

  @override
  String get draftDiscardAction => 'Discard';

  @override
  String get draftDiscardChangesAction => 'Discard changes';

  @override
  String get draftCleanupError =>
      'Your post was submitted, but the local draft could not be removed. You can delete it from Drafts.';

  @override
  String get draftsReplaceImageAction => 'Replace image';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get appearanceTitle => 'Appearance';

  @override
  String get appearanceUseDeviceSetting => 'Use device setting';

  @override
  String get appearanceLight => 'Light';

  @override
  String get appearanceDark => 'Dark';

  @override
  String get settingsSwitchAccount => 'Switch account';

  @override
  String get settingsSubscriptionCalloutTitle => 'Make more with CraftSky';

  @override
  String get settingsSubscriptionCalloutDescription =>
      'Unlock scheduling, saved folders and more with Plus or Business.';

  @override
  String get settingsSubscriptionCalloutExplore => 'Explore subscriptions';

  @override
  String get settingsSubscriptionCalloutActiveTitle =>
      'Your CraftSky subscription';

  @override
  String get settingsSubscriptionCalloutActiveDescription =>
      'Review your access and subscription details.';

  @override
  String get settingsSubscriptionCalloutView => 'View subscription';

  @override
  String get settingsSectionPreferences => 'Preferences';

  @override
  String get settingsSectionConnections => 'Connections';

  @override
  String get settingsSectionDiscovery => 'Discovery';

  @override
  String get settingsSectionGeneral => 'General';

  @override
  String get settingsSectionBusiness => 'Business';

  @override
  String get settingsBusinessEvents => 'Events';

  @override
  String get settingsBusinessProducts => 'Products';

  @override
  String get settingsNotifications => 'Notifications';

  @override
  String get settingsGrowth => 'Growth';

  @override
  String get growthMetricLabel => 'Followers';

  @override
  String get growthTrendLabel => 'Trend';

  @override
  String get growthScopeCopy => 'Craftsky followers.';

  @override
  String get growthFreshnessCopy => 'Updated daily. Dates are UTC.';

  @override
  String get growthPeriodSevenDays => '7 days';

  @override
  String get growthPeriodThirtyDays => '30 days';

  @override
  String get growthPeriodOneYear => '1 year';

  @override
  String growthLatestCount(String count) {
    return '$count followers';
  }

  @override
  String growthChangeUp(String count) {
    return 'Up $count';
  }

  @override
  String growthChangeDown(String count) {
    return 'Down $count';
  }

  @override
  String get growthNoChange => 'No change';

  @override
  String get growthInsufficientHistory => 'Not enough history';

  @override
  String growthLatestSnapshot(String date) {
    return 'Latest snapshot: $date';
  }

  @override
  String get growthNoHistory => 'No follower history yet';

  @override
  String get growthNoObservationsInPeriod => 'No observations in this period';

  @override
  String growthHistoryAvailableSince(String date) {
    return 'History available since $date';
  }

  @override
  String growthChartRange(String start, String end) {
    return 'From $start to $end';
  }

  @override
  String growthMissingDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count days have no observation',
      one: '1 day has no observation',
    );
    return '$_temp0';
  }

  @override
  String get growthLoadError => 'Could not load follower growth.';

  @override
  String get settingsFollowers => 'Followers';

  @override
  String get settingsFollowing => 'Following';

  @override
  String get followersEmptyTitle => 'No one follows you yet';

  @override
  String get followersEmptySubtitle =>
      'When someone follows you, they will appear here.';

  @override
  String get followingEmptyTitle => 'You are not following anyone';

  @override
  String get followingEmptySubtitle => 'Accounts you follow will appear here.';

  @override
  String get mutualFollowersEmptyTitle => 'No mutual followers';

  @override
  String get mutualFollowersEmptySubtitle =>
      'This list may have changed since the profile loaded.';

  @override
  String get settingsAccount => 'Account';

  @override
  String get settingsHelpCentre => 'Help Centre';

  @override
  String get settingsAbout => 'About';

  @override
  String get settingsTerms => 'Terms';

  @override
  String get settingsPrivacyPolicy => 'Privacy policy';

  @override
  String get settingsClearImageCache => 'Clear image cache';

  @override
  String get settingsImageCacheCleared => 'Image cache cleared';

  @override
  String get settingsVersion => 'Version';

  @override
  String get settingsSignOut => 'Sign out';

  @override
  String get accountTitle => 'Account';

  @override
  String get accountTypeTitle => 'Account type';

  @override
  String get accountTypeRegular => 'Regular';

  @override
  String get accountTypeBusiness => 'Business';

  @override
  String get deletionCancellationPending =>
      'We couldn’t confirm cancellation yet. Your account hasn’t been deleted. We’ll keep trying while the app is open.';

  @override
  String get deleteAccountTitle => 'Delete CraftSky account?';

  @override
  String get deleteAccountAction => 'Delete account';

  @override
  String get deleteAccountContinue => 'Continue';

  @override
  String get deleteAccountConfirmTitle => 'Confirm account deletion';

  @override
  String get deleteAccountTypeDidLabel => 'Type your DID';

  @override
  String deleteAccountDidConfirmationPrompt(String did) {
    return 'Type $did exactly to permanently delete this CraftSky account.';
  }

  @override
  String get accountDeletionAlreadyInProgress =>
      'Your CraftSky account deletion is already in progress. You cannot sign in again until it has finished.';

  @override
  String deleteAccountDidBoundary(String did) {
    return 'Deleting the CraftSky account identified by $did permanently removes all your CraftSky data from your PDS and all private data held by CraftSky. It won’t delete your PDS, DID, or wider AT Protocol account.\n\nTo continue, you’ll need to authenticate with your PDS again.';
  }

  @override
  String get linkPreviewLoading => 'Loading link preview';

  @override
  String get linkPreviewPrevious => 'Previous link preview';

  @override
  String get linkPreviewNext => 'Next link preview';

  @override
  String get linkPreviewDismiss => 'Dismiss link previews';

  @override
  String get linkPreviewHidden => 'Link previews hidden';

  @override
  String get linkPreviewUndo => 'Undo';

  @override
  String linkPreviewPosition(int current, int total) {
    return 'Link preview $current of $total';
  }

  @override
  String externalCardOpen(String host) {
    return 'Open link to $host';
  }

  @override
  String externalCardThumbnail(String title) {
    return 'Preview image for $title';
  }

  @override
  String youtubePlayVideo(String title) {
    return 'Play YouTube video: $title';
  }

  @override
  String youtubeVideoPlayer(String title) {
    return 'YouTube video player: $title';
  }

  @override
  String get youtubeConsentTitle => 'Play video from YouTube?';

  @override
  String get youtubeConsentMessage =>
      'Playing this video connects to YouTube. YouTube may receive your IP address and device information.';

  @override
  String get youtubeAllowOnce => 'Allow once';

  @override
  String get youtubeAlwaysAllow => 'Always allow YouTube';

  @override
  String get youtubeOpenExternally => 'Open in YouTube';

  @override
  String get youtubeEnterFullscreen => 'Enter full screen';

  @override
  String get youtubePlaybackUnavailable =>
      'This video can’t be played here. It may be private, unavailable, or restricted from embedded playback.';

  @override
  String get onboardingTitle => 'Set up your CraftSky profile';

  @override
  String get profileSyncTitle => 'Keep in sync with Bluesky';

  @override
  String get profileSyncEnabled =>
      'Your name, pronouns, bio, images and links come from Bluesky. Turn this off to edit them here.';

  @override
  String get profileSyncDisabled =>
      'Turning this on replaces your CraftSky details when you save.';

  @override
  String get onboardingSaving => 'Saving…';

  @override
  String get onboardingFinishing => 'Finishing…';

  @override
  String get onboardingNext => 'Next';

  @override
  String get onboardingSaveNext => 'Save & next';

  @override
  String get onboardingFinish => 'Finish';

  @override
  String onboardingStepProgress(int current, int total) {
    return 'Step $current of $total';
  }

  @override
  String get onboardingProfileTitle => 'Make it yours';

  @override
  String get onboardingProfileDescription =>
      'Add a name, pronouns, bio, and photo so other crafters can recognize you.';

  @override
  String get onboardingAvatarUploading => 'Uploading photo...';

  @override
  String get onboardingAvatarUploadFailed => 'Photo upload failed. Try again.';

  @override
  String onboardingHandleLabel(String handle) {
    return 'Signed in as @$handle';
  }

  @override
  String get onboardingCraftsTitle => 'What do you make?';

  @override
  String get onboardingCraftsDescription =>
      'Choose as many crafts as you like. You can change these later.';

  @override
  String get onboardingGuidelinesTitle => 'Our community guidelines';

  @override
  String get onboardingGuidelinesWelcomeHeading =>
      'A welcoming place to make and share';

  @override
  String get onboardingGuidelinesWelcomeBody =>
      'CraftSky is an inclusive space for textile and fibre crafters. Share your projects, ask questions, learn from each other, and express what matters to you through your makes.';

  @override
  String get onboardingGuidelinesRespectHeading =>
      'Be kind and keep CraftSky safe';

  @override
  String get onboardingGuidelinesRespectBody =>
      'Respect other people and help keep CraftSky safe for everyone. We do not allow harassment, hate speech, scams, spam, sexually explicit content or content materially created by generative AI. Businesses are welcome when they are transparent about commercial relationships and follow the same rules as everyone else.';

  @override
  String get onboardingGuidelinesCraftHeading => 'Keep it craft-focused';

  @override
  String get onboardingGuidelinesCraftBody =>
      'Most posts should relate to textile and fibre craft projects, materials, techniques, tools or the wider crafting community. Occasional off-topic posts are fine, but should remain secondary. Political and social expression is welcome when it connects to craft or the wider craft community.';

  @override
  String get onboardingGuidelinesCheckHeading => 'A useful check';

  @override
  String get onboardingGuidelinesCheckBody =>
      'If you are unsure whether something belongs on CraftSky, ask: Does this make the community a better place? If the answer is yes, you are probably on the right track.';

  @override
  String get onboardingGuidelinesViewFull => 'View full guidelines';

  @override
  String get privacyTitle => 'Privacy';

  @override
  String get errorReportingTitle => 'Error reporting';

  @override
  String get errorReportingOptIn => 'Enable error reporting (optional)';

  @override
  String get errorReportingDescription =>
      'Send crash reports and diagnostic logs to help improve CraftSky.';

  @override
  String get errorReportingSaveError =>
      'Could not update error reporting. Please try again.';

  @override
  String get onboardingMinimumAgeDeclaration =>
      'I confirm that I am at least 16 years old and accept the current CraftSky policies.';

  @override
  String get accountEligibilityTitle => 'Account eligibility';

  @override
  String get accountEligibilityHeading => 'Your account access is limited';

  @override
  String get accountEligibilityAppealGuidance =>
      'You can appeal this decision. Safety and account-management controls remain available while we review your appeal.';

  @override
  String get accountEligibilityViewStanding =>
      'View decision and appeal options';

  @override
  String get accountEligibilityManageAccount => 'Manage account';

  @override
  String get onboardingSaveError =>
      'We couldn\'t save your profile. Your changes are still here; try again.';

  @override
  String get onboardingLoadError => 'We couldn\'t load your profile.';

  @override
  String get onboardingRetry => 'Try again';

  @override
  String onboardingProgressSemantics(int current, int total) {
    return 'Onboarding step $current of $total';
  }

  @override
  String get businessProfileLabel => 'Business';

  @override
  String get profileTabProducts => 'Products';

  @override
  String get profileTabUpcomingEvents => 'Upcoming Events';

  @override
  String get businessTypesHeading => 'Business types';

  @override
  String get businessOfferingsHeading => 'Offerings';

  @override
  String get businessLocationHeading => 'Location';

  @override
  String get businessServiceAreaHeading => 'Service area';

  @override
  String get businessHoursHeading => 'Hours';

  @override
  String businessUnknownValue(String value) {
    return 'Other: $value';
  }

  @override
  String businessLocationValue(String locality, String country) {
    return '$locality, $country';
  }

  @override
  String get businessTypeDyer => 'Dyer';

  @override
  String get businessTypeFiberProducer => 'Fiber producer';

  @override
  String get businessTypeFiberProcessor => 'Fiber processor';

  @override
  String get businessTypeYarnShop => 'Yarn shop';

  @override
  String get businessTypeFabricShop => 'Fabric shop';

  @override
  String get businessTypeCraftSupplyShop => 'Craft supply shop';

  @override
  String get businessTypePatternDesigner => 'Pattern designer';

  @override
  String get businessTypeFinishedGoodsMaker => 'Finished goods maker';

  @override
  String get businessTypeToolMaker => 'Tool maker';

  @override
  String get businessTypeTeacher => 'Teacher';

  @override
  String get businessTypeCraftStudio => 'Craft studio';

  @override
  String get businessTypeRepairService => 'Repair service';

  @override
  String get businessTypeTechnicalEditor => 'Technical editor';

  @override
  String get businessTypePhotographer => 'Photographer';

  @override
  String get businessTypePublisher => 'Publisher';

  @override
  String get businessTypeOtherCraftBusiness => 'Other craft business';

  @override
  String get businessOfferingYarn => 'Yarn';

  @override
  String get businessOfferingFiber => 'Fiber';

  @override
  String get businessOfferingFabric => 'Fabric';

  @override
  String get businessOfferingPatterns => 'Patterns';

  @override
  String get businessOfferingKits => 'Kits';

  @override
  String get businessOfferingNotions => 'Notions';

  @override
  String get businessOfferingTools => 'Tools';

  @override
  String get businessOfferingFinishedGoods => 'Finished goods';

  @override
  String get businessOfferingCustomWork => 'Custom work';

  @override
  String get businessOfferingRepairs => 'Repairs';

  @override
  String get businessOfferingClasses => 'Classes';

  @override
  String get businessOfferingStudioHire => 'Studio hire';

  @override
  String get businessOfferingWholesale => 'Wholesale';

  @override
  String get businessOfferingDigitalProducts => 'Digital products';

  @override
  String get businessOfferingTechnicalEditing => 'Technical editing';

  @override
  String get businessOfferingPhotographyServices => 'Photography services';

  @override
  String get businessOfferingFiberProcessing => 'Fiber processing';

  @override
  String get businessActionShop => 'Shop';

  @override
  String get businessActionBrowsePatterns => 'Browse patterns';

  @override
  String get businessActionRequestCustomOrder => 'Request custom order';

  @override
  String get businessActionBookClass => 'Book class';

  @override
  String get businessActionBookAppointment => 'Book appointment';

  @override
  String get businessActionViewEventCalendar => 'View event calendar';

  @override
  String get businessActionEmail => 'Email';

  @override
  String get businessActionVisitWebsite => 'Visit website';

  @override
  String get businessActionWholesaleEnquiries => 'Wholesale enquiries';

  @override
  String get businessProductsOwnerEmpty =>
      'Add featured products to help visitors find your work.';

  @override
  String get businessProductsVisitorEmpty => 'No featured products yet.';

  @override
  String get businessProductsManageAction => 'Manage products';

  @override
  String businessProductOpen(String title) {
    return 'Open $title outside CraftSky';
  }

  @override
  String get businessEventsOwnerEmpty =>
      'Add an event appearance to share what’s coming up.';

  @override
  String get businessEventsVisitorEmpty => 'No upcoming events yet.';

  @override
  String get businessEventsManageAction => 'Manage events';

  @override
  String get businessEventsLoadError => 'Upcoming events could not be loaded.';

  @override
  String get businessEventsLoadMoreError => 'Couldn’t load more events.';

  @override
  String get businessEventsRefreshError => 'Couldn’t refresh upcoming events.';

  @override
  String get businessEventsRetryAction => 'Retry';

  @override
  String get businessEventsLoadMoreAction => 'Load more';

  @override
  String get businessEventsRefreshAction => 'Refresh';

  @override
  String get businessEventsEnd => 'You’ve reached the end.';

  @override
  String get businessEventAllDayDisplay => 'All day';

  @override
  String businessEventTimeRange(String start, String end) {
    return '$start–$end';
  }

  @override
  String businessEventDateRange(String start, String end, int year) {
    return '$start–$end, $year';
  }

  @override
  String get businessEventRoleOrganizer => 'Organizer';

  @override
  String get businessEventRoleInstructor => 'Instructor';

  @override
  String get businessEventRoleVendor => 'Vendor';

  @override
  String get businessEventRoleExhibitor => 'Exhibitor';

  @override
  String get businessEventRoleSpeaker => 'Speaker';

  @override
  String get businessEventRoleDemonstrator => 'Demonstrator';

  @override
  String get businessEventModeInPerson => 'In person';

  @override
  String get businessEventModeOnline => 'Online';

  @override
  String get businessEventModeHybrid => 'Hybrid';

  @override
  String get businessEventDetailTitle => 'Event';

  @override
  String get businessEventUnavailableTitle => 'Event unavailable';

  @override
  String get businessEventUnavailableBody => 'This event can’t be viewed.';

  @override
  String get businessEventReportAction => 'Report event';

  @override
  String get businessEventReportActionShort => 'Report';

  @override
  String get businessEventDetailLoadError =>
      'Event details could not be loaded.';

  @override
  String get businessEventStatusScheduled => 'Scheduled';

  @override
  String get businessEventStatusCancelled => 'Cancelled';

  @override
  String get businessEventStatusPostponed => 'Postponed';

  @override
  String get businessEventLifecycleUpcoming => 'Upcoming';

  @override
  String get businessEventLifecyclePast => 'Past';

  @override
  String get businessEventDateLabel => 'Date';

  @override
  String get businessEventTimeLabel => 'Time';

  @override
  String get businessEventRolesLabel => 'Your role';

  @override
  String get businessEventModeLabel => 'Attendance mode';

  @override
  String get businessEventStatusLabel => 'Status';

  @override
  String get businessEventLifecycleLabel => 'Lifecycle';

  @override
  String get businessEventTimeZoneLabel => 'Timezone';

  @override
  String get businessEventVenueLabel => 'Venue';

  @override
  String get businessEventPublishedLabel => 'Published';

  @override
  String businessEventPublishedOn(String date) {
    return 'Published $date';
  }

  @override
  String get businessEventWebsiteAction => 'Event website';

  @override
  String get businessEventRegistrationAction => 'Register';

  @override
  String get businessProductsSettingsTitle => 'Products';

  @override
  String get businessProductsAdd => 'Add product';

  @override
  String get businessProductsEmpty => 'No featured products yet.';

  @override
  String get businessProductsUnavailable =>
      'Product management is available to business accounts.';

  @override
  String get businessProductsLoadError => 'Products could not be loaded.';

  @override
  String get businessProductsRetry => 'Retry';

  @override
  String get businessProductsConflict =>
      'These business details changed elsewhere. Reload the complete current profile before trying again.';

  @override
  String get businessProductsReload => 'Reload current profile';

  @override
  String get businessProductsSaveError =>
      'Products could not be saved. Check the fields and try again.';

  @override
  String get businessProductsUploadError =>
      'The image could not be uploaded. Try again.';

  @override
  String get businessLoading => 'Loading business information';

  @override
  String get businessSaving => 'Saving business information';

  @override
  String get businessImageUploading => 'Uploading image';

  @override
  String businessProductsCount(int count, int limit) {
    return '$count of $limit products';
  }

  @override
  String businessProductEdit(String title) {
    return 'Edit $title';
  }

  @override
  String businessProductRemove(String title) {
    return 'Remove $title';
  }

  @override
  String get businessProductRemoveConfirmTitle => 'Remove product?';

  @override
  String businessProductRemoveConfirmMessage(String title) {
    return 'Remove $title from your featured products? This change is saved immediately.';
  }

  @override
  String get businessProductRemoveConfirm => 'Remove';

  @override
  String get businessProductRemoveCancel => 'Keep product';

  @override
  String businessProductMoveUp(String title) {
    return 'Move $title up';
  }

  @override
  String businessProductMoveDown(String title) {
    return 'Move $title down';
  }

  @override
  String get businessProductEditorAddTitle => 'Add product';

  @override
  String get businessProductEditorEditTitle => 'Edit product';

  @override
  String get businessProductTitleLabel => 'Title';

  @override
  String get businessProductDestinationLabel => 'Destination';

  @override
  String get businessProductDestinationHint => 'https://example.com/product';

  @override
  String get businessProductAmountLabel => 'Amount';

  @override
  String get businessProductCurrencyLabel => 'Currency';

  @override
  String get businessProductAltLabel => 'Image description';

  @override
  String get businessProductAddImage => 'Add image';

  @override
  String get businessProductReplaceImage => 'Replace image';

  @override
  String get businessProductRemoveImage => 'Remove image';

  @override
  String get businessProductSave => 'Save product';

  @override
  String get businessProductCancel => 'Cancel';

  @override
  String get businessProductTitleRequired => 'Add a title.';

  @override
  String get businessProductTitleTooLong => 'Use 150 characters or fewer.';

  @override
  String get businessProductDestinationInvalid =>
      'Enter a credential-free HTTPS link.';

  @override
  String get businessProductDestinationDuplicate =>
      'Use a different destination. Each product must link to a unique page.';

  @override
  String get businessProductImageRequired => 'Add an image.';

  @override
  String get businessProductPriceInvalid =>
      'Enter a canonical amount and uppercase ISO currency code, or clear both.';

  @override
  String get businessEventCreateTitle => 'Create event';

  @override
  String get businessEventEditTitle => 'Edit event';

  @override
  String get businessEventSave => 'Save event';

  @override
  String get businessEventNameHint => 'Autumn yarn fair';

  @override
  String get businessEventSummaryHint =>
      'Meet local makers, browse handmade goods and join a workshop.';

  @override
  String get businessEventVenueHint => 'Bristol Craft Hall';

  @override
  String get businessEventUriHint =>
      'https://your-business.com/events/autumn-fair';

  @override
  String get businessEventRegistrationUriHint =>
      'https://your-business.com/events/autumn-fair/book';

  @override
  String get businessEventTimeZoneHint => 'Select Timezone';

  @override
  String get businessEventModeHint => 'Select Attendance mode';

  @override
  String get businessEventStatusHint => 'Select Status';

  @override
  String get businessEventRolesSearchHint => 'Select roles';

  @override
  String get businessEventRolesHint => 'Choose up to 4 roles.';

  @override
  String get businessEventDateHint => 'Select date';

  @override
  String get businessEventAllDayHint =>
      'End is the first date after the event, in the selected timezone.';

  @override
  String get businessEventNameLabel => 'Event name';

  @override
  String get businessEventNameRequired => 'Add an event name.';

  @override
  String get businessEventStartLabel => 'Start';

  @override
  String get businessEventEndLabel => 'End';

  @override
  String get businessEventDateTimeHint => 'Select date and time';

  @override
  String get businessEventTimeHint => 'YYYY-MM-DD HH:MM';

  @override
  String get businessEventTimeInvalid => 'Enter a valid start and end.';

  @override
  String get businessEventEndAfterStart => 'End must be after start.';

  @override
  String get businessEventAllDay => 'All-day event';

  @override
  String get businessEventRolesRequired => 'Choose at least one role.';

  @override
  String get businessEventSummaryLabel => 'Summary';

  @override
  String get businessEventUriLabel => 'Event link';

  @override
  String get businessEventRegistrationUriLabel => 'Registration link';

  @override
  String get businessEventImageDescriptionLabel => 'Image description';

  @override
  String get businessEventAddImage => 'Add image';

  @override
  String get businessEventReplaceImage => 'Replace image';

  @override
  String get businessEventRemoveImage => 'Remove image';

  @override
  String get businessEventUploadError =>
      'The image could not be uploaded. Try again.';

  @override
  String get businessEventValidationError =>
      'Check the event details and try again.';

  @override
  String get businessEventTimeDoesNotExist =>
      'This time does not exist in the selected time zone. Choose another time.';

  @override
  String get businessEventCreatorProfileAction => 'View creator profile';

  @override
  String get businessEventCreatorRolesLabel => 'Creator\'s roles';

  @override
  String get businessEventActionError =>
      'The action could not be completed. Try again.';

  @override
  String get businessEventSaveError =>
      'The event could not be saved. Try again.';

  @override
  String get businessEventConflict =>
      'This event changed elsewhere. Reload the current event before trying again.';

  @override
  String get businessEventReload => 'Reload current event';

  @override
  String get businessEventDiscardTitle => 'Discard event changes?';

  @override
  String get businessEventDiscardMessage =>
      'Your unsaved event changes will be lost.';

  @override
  String get businessEventDiscard => 'Discard';

  @override
  String get businessEventKeepEditing => 'Keep editing';

  @override
  String get businessEventDiagnosticOwnerNotBusiness =>
      'Your account is not currently presented as a business.';

  @override
  String get businessEventDiagnosticInvalidTimeRange =>
      'The event’s time range is invalid.';

  @override
  String get businessEventDiagnosticDurationExceedsLimit =>
      'The event is longer than the supported limit.';

  @override
  String get businessEventDiagnosticRecordModerated =>
      'This event is hidden by moderation.';

  @override
  String get businessEventDiagnosticEnded => 'This event has ended.';

  @override
  String get businessEventDiagnosticCancelled => 'This event is cancelled.';

  @override
  String get businessEventDiagnosticPostponed => 'This event is postponed.';

  @override
  String get businessEventsSettingsTitle => 'Events';

  @override
  String get businessEventsUpcomingTab => 'Upcoming';

  @override
  String get businessEventsHistoryTab => 'History';

  @override
  String get businessEventsUnavailable =>
      'Event management is available to business accounts.';

  @override
  String get businessEventsOwnerLoadError => 'Events could not be loaded.';

  @override
  String get businessEventsOwnerRefreshError =>
      'Events could not be refreshed.';

  @override
  String get businessEventsUpcomingEmpty => 'No upcoming events yet.';

  @override
  String get businessEventsHistoryEmpty => 'No event history yet.';

  @override
  String businessEventManage(String name) {
    return 'Manage $name';
  }

  @override
  String get businessEventEditAction => 'Edit event';

  @override
  String get businessEventCancelAction => 'Cancel event';

  @override
  String get businessEventPostponeAction => 'Postpone event';

  @override
  String get businessEventDeleteAction => 'Delete event';

  @override
  String get businessEventDeleteConfirmTitle => 'Delete this event?';

  @override
  String get businessEventDeleteConfirmMessage =>
      'This permanently deletes the event record from your account.';

  @override
  String get businessEventDeleteConfirmAction => 'Delete';

  @override
  String get subscriptionsTitle => 'Subscriptions';

  @override
  String plusFeatureRequired(String feature) {
    return '$feature requires Plus';
  }

  @override
  String plusFeatureComingSoon(String feature) {
    return '$feature is coming soon';
  }

  @override
  String plusFeatureComingSoonExplanation(String feature) {
    return '$feature isn\'t available yet. We\'ll let you know when it launches.';
  }

  @override
  String plusFeatureExplanation(String feature) {
    return 'Subscribe to Plus or Business to use $feature.';
  }

  @override
  String get plusFeatureLearnMore => 'Learn about subscriptions';

  @override
  String plusFeatureAccessUnavailable(String feature) {
    return 'Subscription access is unavailable. Try again before using $feature.';
  }

  @override
  String get scheduledPostSubscriptionPending =>
      'Plus is required before this scheduled post can publish.';

  @override
  String get scheduledPostSubscriptionMissed =>
      'This post was not published because Plus access ended. Edit it to schedule again after subscribing.';

  @override
  String get subscriptionsTierFree => 'Standard';

  @override
  String get subscriptionsTierPlus => 'Plus';

  @override
  String get subscriptionsTierBusiness => 'Business';

  @override
  String subscriptionsTierPrice(String price) {
    return '$price / month';
  }

  @override
  String get subscriptionsPriceUnavailable => 'Price unavailable';

  @override
  String get subscriptionsPlusBenefits =>
      'Schedule posts, Saved folders, Profile customisation, Pinned posts, Follower growth.';

  @override
  String get subscriptionsBusinessBenefits =>
      'Everything in Plus, Featured products, Profile action button, Business details and events.';

  @override
  String get subscriptionsViewDetails => 'View details';

  @override
  String get subscriptionsTierLoading => 'Loading tier';

  @override
  String get subscriptionsTierUnavailable => 'Tier unavailable';

  @override
  String subscriptionsEffectiveAccess(String tier) {
    return 'Current access: $tier';
  }

  @override
  String subscriptionsDormantAssignment(String tier) {
    return 'Your $tier subscription is currently inactive.';
  }

  @override
  String get subscriptionsBeneficiaryExplanation =>
      'Subscription access is managed by the billing owner. Billing details stay private.';

  @override
  String get subscriptionsSwitchToOwner => 'Switch to billing owner';

  @override
  String get subscriptionsChooseOwnerTitle => 'Choose a billing owner';

  @override
  String get subscriptionsChooseOwnerBody =>
      'Use this account to manage subscriptions on this device. If it already owns a Craftsky subscription, we\'ll reconnect it here. Billing ownership can\'t be moved to a different account.';

  @override
  String get subscriptionsChooseOwnerAction => 'Use this account';

  @override
  String get subscriptionsSetupIncomplete =>
      'Billing setup is incomplete for this account.';

  @override
  String get subscriptionsRetrySetup => 'Retry setup';

  @override
  String get subscriptionsOwnerInactive =>
      'Switch to the billing owner to review or manage subscriptions.';

  @override
  String get subscriptionsOwnerReauthenticate =>
      'The billing owner must sign in again before subscriptions can be managed.';

  @override
  String get subscriptionsOwnerRecoveryLocked =>
      'We couldn\'t confirm this account\'s billing details. Subscription changes are paused. Please contact support for help.';

  @override
  String get subscriptionsOwnerSignInRequired =>
      'Your sign-in has expired. Sign in to this account again to manage subscriptions.';

  @override
  String get subscriptionsIndependentLicenses =>
      'Plus and Business are separate account licenses. After puchase, assign each license to a CraftSky account.';

  @override
  String get subscriptionsStatusAvailable => 'Available to purchase';

  @override
  String get subscriptionsStatusActive => 'Active';

  @override
  String get subscriptionsStatusCanceledAccessible =>
      'Canceled; access continues until the current period ends';

  @override
  String get subscriptionsStatusDormant => 'Not currently providing access';

  @override
  String get subscriptionsStatusStale => 'Subscription status needs refreshing';

  @override
  String get subscriptionsStatusPending =>
      'Payment or reconciliation is pending';

  @override
  String get subscriptionsStatusAnomaly => 'Subscription state needs support';

  @override
  String get subscriptionsStatusUnavailable => 'Status unavailable';

  @override
  String subscriptionsAssignedTo(String account) {
    return 'Assigned to $account';
  }

  @override
  String get subscriptionsUnassigned => 'Not assigned';

  @override
  String subscriptionsProductContext(String store, String product) {
    return 'Store: $store · Product: $product';
  }

  @override
  String subscriptionsCurrentPeriod(String start, String end) {
    return 'Current period: $start to $end';
  }

  @override
  String subscriptionsAccessEnds(String date) {
    return 'Access ends: $date';
  }

  @override
  String subscriptionsRenewsOn(String date) {
    return 'Renews on $date';
  }

  @override
  String subscriptionsAccessUntil(String date) {
    return 'Access until $date';
  }

  @override
  String get subscriptionsLicenseAssignable => 'License can be assigned';

  @override
  String get subscriptionsLicenseNotAssignable =>
      'License cannot currently be assigned';

  @override
  String subscriptionsReconciliationRequested(String date) {
    return 'Reconciliation requested: $date';
  }

  @override
  String subscriptionsLastReconciled(String date) {
    return 'Last reconciled: $date';
  }

  @override
  String subscriptionsPurchase(String tier) {
    return 'Purchase $tier';
  }

  @override
  String subscriptionsRepurchase(String tier) {
    return 'Purchase $tier again';
  }

  @override
  String get subscriptionsAssign => 'Assign license';

  @override
  String get subscriptionsNoAssignmentTargets =>
      'There’s no other account available to assign this licence to. Add another account using the account switcher, then try again.';

  @override
  String get subscriptionsUnassign => 'Remove assignment';

  @override
  String get subscriptionsRestore => 'Restore purchases';

  @override
  String get subscriptionsManage => 'Manage';

  @override
  String get subscriptionsManageAppStore =>
      'Manage or change your subscription in the App Store using the Apple Account you subscribed with.';

  @override
  String get subscriptionsManageGooglePlay =>
      'Manage or change your subscription in Google Play using the Google Account you subscribed with.';

  @override
  String get subscriptionsManageStripe =>
      'Manage or change your subscription through the Stripe billing portal.';

  @override
  String get subscriptionsManageTestStore =>
      'This RevenueCat Test Store subscription expires automatically after its test renewals.';

  @override
  String get subscriptionsManageOriginalProvider =>
      'Manage your subscription through the store or service where you subscribed.';

  @override
  String get subscriptionsRefresh => 'Refresh status';

  @override
  String get subscriptionsBillingUnavailable =>
      'Purchases and subscription management are unavailable on this device. Your CraftSky account remains fully usable.';

  @override
  String get subscriptionsOfferingUnavailable =>
      'This subscription option is unavailable right now.';

  @override
  String get subscriptionsProviderFailure =>
      'The subscription provider could not complete that action.';

  @override
  String get subscriptionsAssignmentConflict =>
      'That license is already assigned. Refresh to see its current assignment.';

  @override
  String get subscriptionsAssignmentCooldown =>
      'That license cannot be reassigned yet. Try again after the reassignment wait ends.';

  @override
  String get subscriptionsLicenseNotFound =>
      'That license is no longer available. Refresh to update this page.';

  @override
  String get subscriptionsTargetIneligible =>
      'That account cannot receive this license.';

  @override
  String get subscriptionsUnauthorized =>
      'Your session can no longer make that billing change. Sign in again and retry.';

  @override
  String get subscriptionsActionFailed =>
      'That subscription change could not be completed. Refresh and try again.';

  @override
  String get subscriptionsPendingRefresh =>
      'Your provider action completed. CraftSky is waiting for confirmed subscription status.';

  @override
  String subscriptionsActionSemantic(
    String tier,
    String status,
    String action,
  ) {
    return '$tier: $status. $action';
  }

  @override
  String get subscriptionsAssignmentConfirmTitle => 'Assign this license?';

  @override
  String subscriptionsAssignmentConfirmBody(String tier, String account) {
    return 'Assign $tier to $account?';
  }

  @override
  String get subscriptionsReassignmentCooldown =>
      'After this change, the license cannot be assigned to another account for seven days.';

  @override
  String get subscriptionsReassign => 'Change assignment';

  @override
  String get subscriptionsReassignmentConfirmTitle => 'Change this assignment?';

  @override
  String get subscriptionsUnassignmentConfirmTitle => 'Remove this assignment?';

  @override
  String get subscriptionsUnassignmentConfirmBody =>
      'The assigned account will lose paid access. Changing it again may require a seven-day wait.';

  @override
  String get accountStandingTitle => 'Account standing';

  @override
  String get moderationStandingGood => 'Your account is in good standing';

  @override
  String get moderationStandingActionRequired =>
      'Your account has active moderation action';

  @override
  String get moderationStandingSuspended => 'Your account is suspended';

  @override
  String moderationStandingCount(int count, int threshold) {
    return 'Active strikes: $count of the $threshold strike suspension threshold.';
  }

  @override
  String get moderationStandingThresholdDetail =>
      'The account is suspended because the active-strike threshold has been reached.';

  @override
  String get moderationStandingSevereDetail =>
      'The account is suspended because of a severe policy decision.';

  @override
  String get moderationStandingLoadError =>
      'Account standing could not be loaded.';

  @override
  String get moderationHistoryTitle => 'Moderation history';

  @override
  String get moderationHistoryEmptyTitle => 'No moderation history';

  @override
  String get moderationHistoryEmptyBody =>
      'There are no moderation decisions to show for this account.';

  @override
  String get moderationHistoryLoadError =>
      'Moderation history could not be loaded.';

  @override
  String get moderationRetryAction => 'Try again';

  @override
  String get moderationHistoryLoadMore => 'Load more';

  @override
  String get moderationHistoryLoadingMore => 'Loading…';

  @override
  String get moderationHistoryRetryMore => 'Try loading more again';

  @override
  String moderationHistoryEntrySemantics(String reference) {
    return 'Moderation history entry $reference';
  }

  @override
  String moderationHistoryOccurredAt(String date, String time) {
    return '$date at $time';
  }

  @override
  String get moderationConsequencesTitle => 'Consequences';

  @override
  String moderationEffectWithExpiry(String effect, String state, String date) {
    return '$effect · $state · Until $date';
  }

  @override
  String get moderationEffectFormalWarning => 'Formal warning';

  @override
  String get moderationEffectViewerWarning => 'Viewer warning';

  @override
  String get moderationEffectHidden => 'Content hidden';

  @override
  String get moderationEffectRemoved => 'Content removed from CraftSky';

  @override
  String get moderationEffectStrike => 'Account strike';

  @override
  String get moderationEffectSevereSuspension => 'Severe suspension';

  @override
  String get moderationEffectPolicyAction => 'Policy action';

  @override
  String get moderationEffectActive => 'Active';

  @override
  String get moderationEffectApplied => 'Applied';

  @override
  String get moderationEffectExpired => 'Expired';

  @override
  String get moderationEffectOverturned => 'Overturned';

  @override
  String get moderationEffectRestored => 'Access restored';

  @override
  String get moderationEffectNoLongerActive => 'No longer active';

  @override
  String get moderationReasonHarassment => 'Harassment';

  @override
  String get moderationReasonHate => 'Hate or hateful conduct';

  @override
  String get moderationReasonSpam => 'Spam';

  @override
  String get moderationReasonMisleading => 'Misleading content';

  @override
  String get moderationReasonSuspectedAi => 'Suspected AI-generated content';

  @override
  String get moderationReasonAdultOrGraphic => 'Adult or graphic content';

  @override
  String get moderationReasonImpersonation => 'Impersonation';

  @override
  String get moderationReasonOffTopic => 'Off-topic content';

  @override
  String get moderationReasonIntellectualProperty => 'Intellectual property';

  @override
  String get moderationReasonIllegalContent => 'Other illegal content';

  @override
  String get moderationReasonFraudOrScam => 'Fraud or scam';

  @override
  String get moderationReasonSelfHarm => 'Self-harm policy violation';

  @override
  String get moderationReasonOther => 'Other policy issue';

  @override
  String get moderationReasonPolicy => 'Policy decision';

  @override
  String get moderationSubjectAccount => 'Account';

  @override
  String get moderationSubjectPost => 'Post';

  @override
  String get moderationViewPost => 'View post';

  @override
  String get moderationSubjectEvent => 'Event';

  @override
  String get moderationSubjectUnavailable => 'Subject reference unavailable';

  @override
  String get moderationAppealAction => 'Appeal by email';

  @override
  String get moderationCopyAppealAddress => 'Copy email address';

  @override
  String get moderationCopyCaseReference => 'Copy case reference';

  @override
  String get moderationAppealAvailable =>
      'An appeal can be requested by email.';

  @override
  String get moderationAppealPending => 'Appeal under review';

  @override
  String get moderationAppealUpheld => 'Decision upheld after appeal';

  @override
  String get moderationAppealChanged => 'Decision changed after appeal';

  @override
  String get moderationAppealUpdated => 'Appeal status updated';

  @override
  String get moderationAppealError =>
      'No email app opened. You can copy the address and case reference instead.';

  @override
  String get moderationCopied => 'Copied';

  @override
  String get moderationCopyError =>
      'Could not copy. The text remains selectable.';

  @override
  String get reportReasonStalking => 'Stalking';

  @override
  String get reportReasonDoxxing => 'Doxxing';

  @override
  String get reportReasonBlockEvasion => 'Block evasion';

  @override
  String get reportReasonPrivacy => 'Privacy violation';

  @override
  String get reportReasonFraud => 'Fraud';

  @override
  String get reportReasonScam => 'Scam';

  @override
  String get reportReasonPhishing => 'Phishing';

  @override
  String get reportReasonCounterfeit => 'Counterfeit goods';

  @override
  String get reportReasonPlatformManipulation => 'Platform manipulation';

  @override
  String get serviceStatusTryAgain => 'Try again';

  @override
  String get serviceStatusDismiss => 'Dismiss';

  @override
  String serviceStatusEstimatedRecovery(String time) {
    return 'Estimated recovery: $time';
  }

  @override
  String get chatSendViaChat => 'Send via chat';

  @override
  String get chatShareRecent => 'Recent conversations';

  @override
  String get chatShareSearchHint => 'Search for someone to send this link to.';

  @override
  String get chatShareNoResults => 'No profiles found.';

  @override
  String get chatShareEnable => 'Open Messages to enable direct messages';

  @override
  String get recordCopyLinkAction => 'Copy link';

  @override
  String get recordShareLinkAction => 'Share';

  @override
  String get recordShareLinkFailed =>
      'Could not open sharing options. Please try again.';

  @override
  String get recordLinkCopied => 'Link copied';

  @override
  String get recordCopyLinkFailed => 'Could not copy link. Please try again.';

  @override
  String get postVideoThumbnailUpload => 'Add custom thumbnail';

  @override
  String postVideoThumbnailFrame(int percent) {
    return 'Frame at $percent%';
  }

  @override
  String get postVideoThumbnailRemove => 'Remove custom thumbnail';

  @override
  String get postVideoThumbnailPreview => 'Video thumbnail preview';

  @override
  String get postVideoThumbnailInvalid =>
      'Could not prepare the thumbnail. Choose another image.';

  @override
  String get postVideoThumbnailUploadFailed =>
      'Could not upload the thumbnail. Try again or remove it to use the automatic cover.';

  @override
  String get postComposeVideoDetailsTitle => 'Video details';

  @override
  String get postComposeVideoPreviewHeading => 'Video';

  @override
  String get postComposeVideoThumbnailHeading => 'Thumbnail';

  @override
  String get postComposeVideoAltTextHeading => 'Alt text';

  @override
  String get postVideoLocalPreviewUnavailable =>
      'This video can’t be previewed here. You can still add a description and publish it.';

  @override
  String get postComposePhotoDetailsTitle => 'Photo details';

  @override
  String get postComposeEditSinglePhotoHelper =>
      'Edit photo, remove it or add alt text';

  @override
  String get postComposeEditPhotosHelper =>
      'Reorder photos, remove them or add alt text';

  @override
  String get postComposeClearPhotos => 'Clear all';

  @override
  String get chatEnableTitle => 'Enable messaging';

  @override
  String get chatEnableExplanation =>
      'Use messaging in CraftSky. Turning it off stops CraftSky message access and push notifications.';

  @override
  String get chatOpenMessages => 'Open messages';

  @override
  String get chatAuthorizationNeeded =>
      'Approve messaging permissions to use direct messages in CraftSky.';

  @override
  String get chatSharedInboxDisclosure =>
      'This is your shared Bluesky inbox, showing conversations with CraftSky members, including those started in other apps. Read, accept, mute and leave actions also affect those apps.';

  @override
  String get chatStorageDisclosure =>
      'Messages are stored by Bluesky, outside public PDS records. They are not end-to-end encrypted.';

  @override
  String get chatReportDisclosure =>
      'Message reports go to Bluesky only. CraftSky moderators do not receive these reports.';

  @override
  String get chatPushTitle => 'CraftSky push notifications';

  @override
  String get chatPushDisclosure =>
      'Receive CraftSky push notifications about new messages.';

  @override
  String get chatSharedNotifications => 'Bluesky notification preferences';

  @override
  String get chatSharedNotificationsExplanation =>
      'These preferences are shared with Bluesky.';

  @override
  String get chatSharedNotificationsUnavailable =>
      'Could not load Bluesky notification preferences.';

  @override
  String chatSharedPushFor(String category) {
    return 'Push notifications for $category';
  }

  @override
  String get chatReportTitle => 'Report message';

  @override
  String get chatReportEvidenceDisclosure =>
      'Bluesky will receive a reference to this message, your selected reason and any explanation. CraftSky does not send a copied transcript.';

  @override
  String get chatReportReasonLabel => 'Reason';

  @override
  String get chatReportReasonSpam => 'Spam';

  @override
  String get chatReportReasonViolation => 'Illegal or prohibited content';

  @override
  String get chatReportReasonMisleading => 'Misleading content';

  @override
  String get chatReportReasonSexual => 'Sexual content';

  @override
  String get chatReportReasonRude => 'Harassment or abuse';

  @override
  String get chatReportReasonOther => 'Other';

  @override
  String get chatReportExplanationLabel => 'Explanation (optional)';

  @override
  String get chatReportInvalidExplanation =>
      'Use at most 2,000 characters and 20,000 UTF-8 bytes. Your explanation has been kept for editing.';

  @override
  String get chatReportAction => 'Report to Bluesky';

  @override
  String get chatReportConfirmed => 'Report sent to Bluesky.';

  @override
  String get chatReportFailed =>
      'Bluesky did not accept this report. Your explanation has been kept.';

  @override
  String get chatReportUncertain =>
      'We could not confirm whether Bluesky received this report. Your explanation has been kept; it will not be sent again automatically.';

  @override
  String get chatMessageDeleted => 'Message deleted';

  @override
  String get chatMessageUnsupported => 'Unsupported message';

  @override
  String get chatSharedRecord => 'Shared link';

  @override
  String get chatOpenSharedRecord => 'Open shared link';

  @override
  String get chatReplyAction => 'Reply';

  @override
  String get chatReplyContext => 'Reply to message';

  @override
  String chatReplyContextSender(String name) {
    return 'Reply to $name';
  }

  @override
  String get chatYou => 'you';

  @override
  String get chatReplyUnavailable => 'Original message unavailable';

  @override
  String get chatCancelReply => 'Cancel reply';

  @override
  String get chatJumpToReply => 'Jump to original message';

  @override
  String get chatReactAction => 'React';

  @override
  String chatAddReaction(String emoji) {
    return 'Add $emoji reaction';
  }

  @override
  String chatRemoveReaction(String emoji) {
    return 'Remove $emoji reaction';
  }

  @override
  String chatYouReacted(String emoji) {
    return 'You reacted $emoji';
  }

  @override
  String chatPeerReacted(String name, String emoji) {
    return '$name reacted $emoji';
  }

  @override
  String chatReactionWithSnippet(String activity, String snippet) {
    return '$activity to $snippet';
  }

  @override
  String get chatLoadingOlder => 'Loading older messages';

  @override
  String get chatInboxTitle => 'Messages';

  @override
  String get chatInboxTab => 'Inbox';

  @override
  String get chatRequestsTab => 'Requests';

  @override
  String get chatNewMessage => 'New message';

  @override
  String get chatSettingsTitle => 'Direct messages';

  @override
  String get chatUnavailable =>
      'Messaging is temporarily unavailable. Try again.';

  @override
  String get chatRestricted =>
      'Messaging is restricted by Bluesky. Other CraftSky features are still available.';

  @override
  String get chatEmptyInbox => 'No messages yet.';

  @override
  String get chatEmptyRequests => 'No message requests.';

  @override
  String get chatSomeone => 'Someone';

  @override
  String get chatMuted => 'Conversation muted';

  @override
  String get chatLoadMore => 'Load more';

  @override
  String get chatRefresh => 'Refresh';

  @override
  String get chatMarkRead => 'Mark as read';

  @override
  String get chatMarkAllRead => 'Mark all as read';

  @override
  String get chatMarkReadFailed =>
      'Couldn’t confirm all messages were marked as read.';

  @override
  String get chatAcceptRequest => 'Accept request';

  @override
  String get chatIgnoreRequest => 'Ignore';

  @override
  String get chatRequestExplanation =>
      'Accept this shared message request before sending a reply. Reading it does not accept it.';

  @override
  String get chatComposeLabel => 'Message';

  @override
  String get chatSend => 'Send message';

  @override
  String get chatSending => 'Sending…';

  @override
  String get chatSendFailed => 'This message was not sent.';

  @override
  String get chatSendUncertain =>
      'We could not confirm whether this message was sent. Your text is kept. It will not be sent again automatically.';

  @override
  String get chatCheckStatus => 'Check status';

  @override
  String get chatDiscardMessage => 'Discard message';

  @override
  String get chatRecoverySaveFailed =>
      'Could not save delivery recovery on this device.';

  @override
  String get chatMessageInvalid =>
      'Write a nonblank message with at most 1,000 characters and 10,000 UTF-8 bytes.';

  @override
  String get chatCannotSend =>
      'You cannot send to this conversation right now.';

  @override
  String get chatSendAgain => 'Send again';

  @override
  String get chatSendAgainWarning =>
      'The earlier message may already have been sent. Sending it again could create a duplicate. Any newer text in the message field will be kept.';

  @override
  String get chatIncomingTitle => 'Who can message me';

  @override
  String get chatIncomingExplanation =>
      'This setting is shared with Bluesky and other apps. Changes may take time to appear there and do not remove existing conversations.';

  @override
  String get chatIncomingEveryone => 'Everyone';

  @override
  String get chatIncomingFollowing => 'People I follow';

  @override
  String get chatIncomingNobody => 'Nobody';

  @override
  String get chatPolicyUnavailable =>
      'Reconnect with incoming-message settings permission to change this shared setting.';

  @override
  String get chatSearchCraftsky => 'Search CraftSky profiles';

  @override
  String get chatStartConversation => 'Start conversation';

  @override
  String get chatRecipientUnavailable =>
      'This person cannot receive a new message from you right now.';

  @override
  String get chatConversationActions => 'Conversation actions';

  @override
  String get chatMute => 'Mute conversation';

  @override
  String get chatUnmute => 'Unmute conversation';

  @override
  String get chatLeaveTitle => 'Leave conversation';

  @override
  String get chatLeave => 'Leave';

  @override
  String get chatDeleteForMe => 'Delete for me';

  @override
  String get chatDeleteMessageTitle => 'Delete message for me?';

  @override
  String get chatDeleteMessageBody =>
      'This removes the message from your view of the conversation. The other person will still be able to see it.';

  @override
  String get chatDeleteMessageSuccess => 'Message deleted for you.';

  @override
  String get chatLeaveExplanation =>
      'Leaving also affects your shared inbox in other apps. CraftSky will stop showing this conversation; this does not delete the other person’s messages.';

  @override
  String chatUnreadConversations(String count) {
    return '$count unread conversations';
  }

  @override
  String get chatSyncStale =>
      'Messages may be out of date. Your loaded messages and current text are kept.';

  @override
  String get chatSyncUpdating => 'Updating your shared inbox…';

  @override
  String get chatPreviewPost => 'CraftSky post';

  @override
  String get chatPreviewProfile => 'CraftSky profile';

  @override
  String get chatPreviewEvent => 'CraftSky event';

  @override
  String get chatReviewPermissions => 'Review messaging permissions';

  @override
  String chatLastUpdated(String time) {
    return 'Last updated $time';
  }

  @override
  String get projectComposerAdditionalCraftsLabel => 'Additional crafts';

  @override
  String get projectComposerAdditionalCraftsSearchHint =>
      'Find other crafts used in this project';

  @override
  String get serviceStatusUpdateTitle => 'Update required';

  @override
  String get serviceStatusUpdateDescription =>
      'Please update CraftSky to continue.';

  @override
  String get serviceStatusUpdate => 'Update';

  @override
  String get serviceStatusActionFailed =>
      'Could not open this action. Please try again.';

  @override
  String notificationMentionPostRow(String actor) {
    return '$actor mentioned you in a post';
  }

  @override
  String notificationMentionCommentRow(String actor) {
    return '$actor mentioned you in a comment';
  }

  @override
  String notificationMentionReplyRow(String actor) {
    return '$actor mentioned you in a reply';
  }

  @override
  String notificationQuoteCommentRow(String actor) {
    return '$actor quoted your comment';
  }

  @override
  String notificationQuoteReplyRow(String actor) {
    return '$actor quoted your reply';
  }

  @override
  String get profileLinksTitle => 'Links';

  @override
  String get profileLinksHelper => 'Add up to 10 links';

  @override
  String get profileLinkAdd => 'Add link';

  @override
  String get profileLinkEdit => 'Edit link';

  @override
  String get profileLinkUrl => 'URL';

  @override
  String get profileLinkTitle => 'Title (optional)';

  @override
  String get profileLinkInvalid =>
      'Enter an HTTPS link. URL shorteners are not supported.';

  @override
  String get profileLinkDuplicate => 'This link is already on your profile.';

  @override
  String get profileLinkUnreachable =>
      'We couldn’t reach this website. You can still save the link.';

  @override
  String get profileLinkSaveAnyway => 'Save anyway';

  @override
  String get profileLinkChecking => 'Checking link…';

  @override
  String get profileLinkMoveEarlier => 'Move up';

  @override
  String get profileLinkMoveLater => 'Move down';

  @override
  String get profileLinkRemove => 'Remove link';

  @override
  String get profileLinkOpen => 'Open link';

  @override
  String get profileLinkCopy => 'Copy link';

  @override
  String get profileLinkOpenFailed => 'Couldn’t open this link.';

  @override
  String get profileLinkReport => 'Report link';

  @override
  String get postEditSaveChanges => 'Save changes';

  @override
  String get postEditSuccess => 'Changes saved';

  @override
  String get postEditError => 'Could not save changes. Please try again.';

  @override
  String get postEditSaving => 'Saving changes…';

  @override
  String get postEditAction => 'Edit';

  @override
  String get postEditTitle => 'Edit post';

  @override
  String get postEditLoadError =>
      'Could not load this post for editing. Please try again.';

  @override
  String get postEditConflict =>
      'This post changed. Your changes are still here. Review the current version before saving.';

  @override
  String get postEditReviewCurrent => 'Review current version';

  @override
  String get postEditUnavailable =>
      'This post is no longer available. Your changes are still here.';

  @override
  String get postEditUnresolved =>
      'Saving is not confirmed. Retry to check the same save.';

  @override
  String get postEditRetrySave => 'Retry save';

  @override
  String get postEditCaptionLabel => 'Caption';

  @override
  String get postEditContentLabel => 'Post content';

  @override
  String postEditValidationFields(String fields) {
    return 'Check these fields and try again: $fields.';
  }

  @override
  String postEditTime(String timestamp) {
    return 'Edited $timestamp';
  }

  @override
  String chatTimeToday(String time) {
    return 'Today at $time';
  }

  @override
  String chatTimeYesterday(String time) {
    return 'Yesterday at $time';
  }

  @override
  String chatTimeDate(String date, String time) {
    return '$date at $time';
  }

  @override
  String get chatReportConversationTitle => 'Report conversation';

  @override
  String get chatConversationReportDisclosure =>
      'Conversation reports go to Bluesky only. CraftSky moderators do not receive these reports.';

  @override
  String get reportContactEmailLabel => 'Contact email (optional)';

  @override
  String get reportContactEmailHelp =>
      'Only CraftSky moderators can see this. Add it if you would like us to contact you about your report.';

  @override
  String get reportContactEmailInvalid => 'Enter a valid email address.';

  @override
  String get accountProviderTitle => 'Bluesky / account provider';

  @override
  String get accountProviderExplanation =>
      'Your handle, password and email belong to your shared AT Protocol account. Changes made with your provider also affect other apps that use this account.';

  @override
  String get accountHandleLabel => 'Handle';

  @override
  String get accountDidLabel => 'Account ID (DID)';

  @override
  String get accountHostingLabel => 'Hosting provider';

  @override
  String get accountManageProvider => 'Manage account with provider';

  @override
  String get accountChangePassword => 'Change password in Bluesky';

  @override
  String get accountProviderAvailability =>
      'Available settings vary by provider. You may need to sign in again. In Bluesky account settings, select Password to change it.';

  @override
  String get accountProviderUnavailable =>
      'Hosting details are unavailable. Try again to load your provider links.';

  @override
  String get accountCraftskyTitle => 'CraftSky account';

  @override
  String get accountDeleteBoundary =>
      'Deleting your CraftSky account removes your CraftSky data. It does not delete your Bluesky or AT Protocol account.';

  @override
  String get accountDeleteCraftskyAction => 'Delete CraftSky account';

  @override
  String get accountCopyDetail => 'Copy account detail';

  @override
  String get accountProviderAvailabilityGeneric =>
      'Available settings vary by provider. You may need to sign in again.';

  @override
  String get subscriptionsUpgrade => 'Upgrade';

  @override
  String get subscriptionsDowngrade => 'Downgrade';

  @override
  String get challengeInfo => 'Challenge info';

  @override
  String get challengeSearch => 'Search challenge projects';

  @override
  String get challengeUnavailable => 'This challenge is unavailable.';

  @override
  String get challengeOfficial => 'Official CraftSky challenge';

  @override
  String get challengeAll => 'All crafts';

  @override
  String get challengeHow => 'How to take part';

  @override
  String get challengeRules => 'Rules';

  @override
  String get challengePrizes => 'Prizes';

  @override
  String get challengeTerms => 'Terms';

  @override
  String get challengeClose => 'Close';

  @override
  String get challengeShare => 'Share';

  @override
  String get challengeEnter => 'Enter challenge';

  @override
  String get challengeRetryFeed => 'Retry challenge';

  @override
  String get challengeHome => 'Home';

  @override
  String get challengeRetry => 'Retry';

  @override
  String get challengeMore => 'Load more';

  @override
  String get challengeEmpty => 'No projects yet.';

  @override
  String get challengeView => 'View challenge';

  @override
  String challengeInvitation(String tag) {
    return 'What will you make? Share a project with #$tag to join in.';
  }

  @override
  String challengeClosedEmpty(String tag) {
    return 'This challenge has ended. There are no visible projects tagged #$tag.';
  }

  @override
  String challengeStarts(String date) {
    return 'Starts $date';
  }

  @override
  String challengeEnds(String date) {
    return 'Ends $date';
  }

  @override
  String challengeEnded(String date) {
    return 'Ended $date';
  }

  @override
  String challengeLimit(int limit) {
    return 'Maximum entries per person · $limit';
  }

  @override
  String challengeInstructions(String tag) {
    return 'Create a project or edit its current post to include #$tag. Hosts check rules and entry limits.';
  }

  @override
  String challengeBanner(String name) {
    return 'Entering $name';
  }

  @override
  String get challengeRetryDiscovery => 'Retry challenges';

  @override
  String get challengeGroup => 'CraftSky Challenges';
}
