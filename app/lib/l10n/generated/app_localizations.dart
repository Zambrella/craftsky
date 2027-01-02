import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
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
/// import 'generated/app_localizations.dart';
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
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en')];

  /// No description provided for @collectionProjectCount.
  ///
  /// In en, this message translates to:
  /// **'{count} projects selected'**
  String collectionProjectCount(int count);

  /// No description provided for @collectionLeaveCollectionPrompt.
  ///
  /// In en, this message translates to:
  /// **'Leave collection?'**
  String get collectionLeaveCollectionPrompt;

  /// No description provided for @collectionDiscardChangesPrompt.
  ///
  /// In en, this message translates to:
  /// **'Discard changes?'**
  String get collectionDiscardChangesPrompt;

  /// No description provided for @collectionPendingExitMessage.
  ///
  /// In en, this message translates to:
  /// **'Your change may already have been saved. Leaving will stop you from retrying it here.'**
  String get collectionPendingExitMessage;

  /// No description provided for @collectionDiscardMessage.
  ///
  /// In en, this message translates to:
  /// **'Your changes to this collection won’t be saved.'**
  String get collectionDiscardMessage;

  /// No description provided for @collectionLeave.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get collectionLeave;

  /// No description provided for @collectionDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get collectionDiscard;

  /// No description provided for @collectionStay.
  ///
  /// In en, this message translates to:
  /// **'Stay'**
  String get collectionStay;

  /// No description provided for @collectionKeepEditing.
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get collectionKeepEditing;

  /// No description provided for @collectionDeleteCollectionPrompt.
  ///
  /// In en, this message translates to:
  /// **'Delete collection?'**
  String get collectionDeleteCollectionPrompt;

  /// No description provided for @collectionDeleteMessage.
  ///
  /// In en, this message translates to:
  /// **'This removes the collection from your public repository. Your projects will stay.'**
  String get collectionDeleteMessage;

  /// No description provided for @collectionDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get collectionDelete;

  /// No description provided for @collectionPermissionError.
  ///
  /// In en, this message translates to:
  /// **'Sign in again and check your collection permissions.'**
  String get collectionPermissionError;

  /// No description provided for @collectionLimitError.
  ///
  /// In en, this message translates to:
  /// **'Collection limit reached. You can still edit existing collections.'**
  String get collectionLimitError;

  /// No description provided for @collectionRevisionConflict.
  ///
  /// In en, this message translates to:
  /// **'This collection changed. Reopen it before editing.'**
  String get collectionRevisionConflict;

  /// No description provided for @collectionValidationError.
  ///
  /// In en, this message translates to:
  /// **'Check the collection details and selected projects.'**
  String get collectionValidationError;

  /// No description provided for @collectionSaveError.
  ///
  /// In en, this message translates to:
  /// **'Save not confirmed. Retry without changing your choices.'**
  String get collectionSaveError;

  /// No description provided for @collectionAccountChanged.
  ///
  /// In en, this message translates to:
  /// **'Account changed. Reopen the collection.'**
  String get collectionAccountChanged;

  /// No description provided for @collectionConfirmChange.
  ///
  /// In en, this message translates to:
  /// **'Confirm change'**
  String get collectionConfirmChange;

  /// No description provided for @collectionUnknownOutcome.
  ///
  /// In en, this message translates to:
  /// **'The change could not be confirmed. Retry the same request to check its outcome.'**
  String get collectionUnknownOutcome;

  /// No description provided for @collectionDeleting.
  ///
  /// In en, this message translates to:
  /// **'Deleting…'**
  String get collectionDeleting;

  /// No description provided for @collectionSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get collectionSaving;

  /// No description provided for @collectionRetrySameDeletion.
  ///
  /// In en, this message translates to:
  /// **'Retry same deletion'**
  String get collectionRetrySameDeletion;

  /// No description provided for @collectionRetrySameSave.
  ///
  /// In en, this message translates to:
  /// **'Retry same save'**
  String get collectionRetrySameSave;

  /// No description provided for @collectionNewCollection.
  ///
  /// In en, this message translates to:
  /// **'New collection'**
  String get collectionNewCollection;

  /// No description provided for @collectionEditCollection.
  ///
  /// In en, this message translates to:
  /// **'Edit collection'**
  String get collectionEditCollection;

  /// No description provided for @collectionEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get collectionEdit;

  /// No description provided for @collectionPreview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get collectionPreview;

  /// No description provided for @collectionSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get collectionSave;

  /// No description provided for @collectionDiscardEditsAndReload.
  ///
  /// In en, this message translates to:
  /// **'Discard edits and reload'**
  String get collectionDiscardEditsAndReload;

  /// No description provided for @collectionIntroduction.
  ///
  /// In en, this message translates to:
  /// **'A collection groups your projects into a gallery on your profile. You can share it with a single link.'**
  String get collectionIntroduction;

  /// No description provided for @collectionName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get collectionName;

  /// No description provided for @collectionDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get collectionDescription;

  /// No description provided for @collectionProjects.
  ///
  /// In en, this message translates to:
  /// **'Projects'**
  String get collectionProjects;

  /// No description provided for @collectionChooseProjectsForYourCollection.
  ///
  /// In en, this message translates to:
  /// **'Choose projects for your collection'**
  String get collectionChooseProjectsForYourCollection;

  /// No description provided for @collectionOneSelected.
  ///
  /// In en, this message translates to:
  /// **'1 project selected'**
  String get collectionOneSelected;

  /// No description provided for @collectionCoverFallback.
  ///
  /// In en, this message translates to:
  /// **'Cover unavailable. Showing the automatic cover.'**
  String get collectionCoverFallback;

  /// No description provided for @collectionHorizontalFocus.
  ///
  /// In en, this message translates to:
  /// **'Horizontal focus'**
  String get collectionHorizontalFocus;

  /// No description provided for @collectionVerticalFocus.
  ///
  /// In en, this message translates to:
  /// **'Vertical focus'**
  String get collectionVerticalFocus;

  /// No description provided for @collectionAutomaticCover.
  ///
  /// In en, this message translates to:
  /// **'Automatic cover'**
  String get collectionAutomaticCover;

  /// No description provided for @collectionDeleteCollection.
  ///
  /// In en, this message translates to:
  /// **'Delete collection'**
  String get collectionDeleteCollection;

  /// No description provided for @collectionVideo.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get collectionVideo;

  /// No description provided for @collectionTitle.
  ///
  /// In en, this message translates to:
  /// **'Collection'**
  String get collectionTitle;

  /// No description provided for @collectionMoreCollectionActions.
  ///
  /// In en, this message translates to:
  /// **'More collection actions'**
  String get collectionMoreCollectionActions;

  /// No description provided for @collectionViewMakerProfile.
  ///
  /// In en, this message translates to:
  /// **'View maker profile'**
  String get collectionViewMakerProfile;

  /// No description provided for @collectionEditorLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load the collection. Try again.'**
  String get collectionEditorLoadError;

  /// No description provided for @collectionReportCollection.
  ///
  /// In en, this message translates to:
  /// **'Report collection'**
  String get collectionReportCollection;

  /// No description provided for @collectionGalleryLoadError.
  ///
  /// In en, this message translates to:
  /// **'Collection unavailable. Try again'**
  String get collectionGalleryLoadError;

  /// No description provided for @collectionCreateAShareImage.
  ///
  /// In en, this message translates to:
  /// **'Create a share image'**
  String get collectionCreateAShareImage;

  /// No description provided for @collectionEmptyGallery.
  ///
  /// In en, this message translates to:
  /// **'Only you can see this empty collection. Add a project to show it on your profile.'**
  String get collectionEmptyGallery;

  /// No description provided for @collectionCardCount.
  ///
  /// In en, this message translates to:
  /// **'Projects · {count} of 4'**
  String collectionCardCount(int count);

  /// No description provided for @collectionEditTile.
  ///
  /// In en, this message translates to:
  /// **'Edit project {index}, {name}'**
  String collectionEditTile(int index, String name);

  /// No description provided for @collectionExportError.
  ///
  /// In en, this message translates to:
  /// **'Refresh this collection and try again.'**
  String get collectionExportError;

  /// No description provided for @collectionEditProjects.
  ///
  /// In en, this message translates to:
  /// **'Edit projects'**
  String get collectionEditProjects;

  /// No description provided for @collectionChooseImagesHelp.
  ///
  /// In en, this message translates to:
  /// **'Choose up to four. The first photo gets the most space.'**
  String get collectionChooseImagesHelp;

  /// No description provided for @collectionProject.
  ///
  /// In en, this message translates to:
  /// **'Project'**
  String get collectionProject;

  /// No description provided for @collectionMoveEarlier.
  ///
  /// In en, this message translates to:
  /// **'Move earlier'**
  String get collectionMoveEarlier;

  /// No description provided for @collectionMoveLater.
  ///
  /// In en, this message translates to:
  /// **'Move later'**
  String get collectionMoveLater;

  /// No description provided for @collectionRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get collectionRemove;

  /// No description provided for @collectionAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get collectionAdd;

  /// No description provided for @collectionDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get collectionDone;

  /// No description provided for @collectionCopyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get collectionCopyLink;

  /// No description provided for @collectionShareImage.
  ///
  /// In en, this message translates to:
  /// **'Share image'**
  String get collectionShareImage;

  /// No description provided for @collectionShareCardPreview.
  ///
  /// In en, this message translates to:
  /// **'Share card preview'**
  String get collectionShareCardPreview;

  /// No description provided for @collectionPost45.
  ///
  /// In en, this message translates to:
  /// **'Post · 4:5'**
  String get collectionPost45;

  /// No description provided for @collectionStory916.
  ///
  /// In en, this message translates to:
  /// **'Story · 9:16'**
  String get collectionStory916;

  /// No description provided for @collectionShareCollection.
  ///
  /// In en, this message translates to:
  /// **'Share collection'**
  String get collectionShareCollection;

  /// No description provided for @collectionProfileUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Profile unavailable'**
  String get collectionProfileUnavailable;

  /// No description provided for @collectionLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get collectionLoading;

  /// No description provided for @collectionNoProjectPhotosAvailable.
  ///
  /// In en, this message translates to:
  /// **'No project photos available.'**
  String get collectionNoProjectPhotosAvailable;

  /// No description provided for @collectionSelectedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} of 200 selected'**
  String collectionSelectedCount(int count);

  /// No description provided for @collectionSearchError.
  ///
  /// In en, this message translates to:
  /// **'Could not load projects. Try searching again.'**
  String get collectionSearchError;

  /// No description provided for @collectionOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get collectionOther;

  /// No description provided for @collectionUnavailableProject.
  ///
  /// In en, this message translates to:
  /// **'Unavailable project'**
  String get collectionUnavailableProject;

  /// No description provided for @collectionChoosePhoto.
  ///
  /// In en, this message translates to:
  /// **'Choose photo'**
  String get collectionChoosePhoto;

  /// No description provided for @collectionFindYourProjects.
  ///
  /// In en, this message translates to:
  /// **'Find your projects'**
  String get collectionFindYourProjects;

  /// No description provided for @collectionCoverHelp.
  ///
  /// In en, this message translates to:
  /// **'The first project sets the collection cover.'**
  String get collectionCoverHelp;

  /// No description provided for @collectionMoreProjects.
  ///
  /// In en, this message translates to:
  /// **'More projects'**
  String get collectionMoreProjects;

  /// No description provided for @collectionNoMatchingProjectsFound.
  ///
  /// In en, this message translates to:
  /// **'No matching projects found.'**
  String get collectionNoMatchingProjectsFound;

  /// No description provided for @collectionPhotoIndex.
  ///
  /// In en, this message translates to:
  /// **'Photo {index} of {total}'**
  String collectionPhotoIndex(int index, int total);

  /// No description provided for @collectionUseForCover.
  ///
  /// In en, this message translates to:
  /// **'Use for cover'**
  String get collectionUseForCover;

  /// No description provided for @collectionPublicationStatus.
  ///
  /// In en, this message translates to:
  /// **'Your project is published. {name} · {status}'**
  String collectionPublicationStatus(String name, String status);

  /// No description provided for @collectionPublicationRefreshError.
  ///
  /// In en, this message translates to:
  /// **'Refresh the project to check the latest status.'**
  String get collectionPublicationRefreshError;

  /// No description provided for @collectionRetryLoadingCollections.
  ///
  /// In en, this message translates to:
  /// **'Retry loading collections'**
  String get collectionRetryLoadingCollections;

  /// No description provided for @collectionAddingProject.
  ///
  /// In en, this message translates to:
  /// **'Adding project…'**
  String get collectionAddingProject;

  /// No description provided for @collectionFull.
  ///
  /// In en, this message translates to:
  /// **'Collection is full'**
  String get collectionFull;

  /// No description provided for @collectionUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Collection unavailable'**
  String get collectionUnavailable;

  /// No description provided for @collectionAdditionNotConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Addition not confirmed'**
  String get collectionAdditionNotConfirmed;

  /// No description provided for @collectionRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get collectionRefresh;

  /// No description provided for @collectionRetryAddition.
  ///
  /// In en, this message translates to:
  /// **'Retry addition'**
  String get collectionRetryAddition;

  /// No description provided for @collectionDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get collectionDismiss;

  /// No description provided for @collectionPartOf.
  ///
  /// In en, this message translates to:
  /// **'Part of'**
  String get collectionPartOf;

  /// No description provided for @collectionAddToCollections.
  ///
  /// In en, this message translates to:
  /// **'Add to collections'**
  String get collectionAddToCollections;

  /// No description provided for @collectionCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get collectionCancel;

  /// No description provided for @collectionMembershipFull.
  ///
  /// In en, this message translates to:
  /// **'A collection is full. Remove a project and try again.'**
  String get collectionMembershipFull;

  /// No description provided for @collectionMembershipConflict.
  ///
  /// In en, this message translates to:
  /// **'A collection changed. Review the latest selections.'**
  String get collectionMembershipConflict;

  /// No description provided for @collectionMembershipUnknown.
  ///
  /// In en, this message translates to:
  /// **'Save not confirmed. Check your collections before trying again.'**
  String get collectionMembershipUnknown;

  /// No description provided for @collectionPartialSave.
  ///
  /// In en, this message translates to:
  /// **'Check which collections were saved.'**
  String get collectionPartialSave;

  /// No description provided for @collectionCheckTheSavedOrderAnd.
  ///
  /// In en, this message translates to:
  /// **'Check the saved order and try again.'**
  String get collectionCheckTheSavedOrderAnd;

  /// No description provided for @collectionRetryCollections.
  ///
  /// In en, this message translates to:
  /// **'Retry collections'**
  String get collectionRetryCollections;

  /// No description provided for @collectionArrangeCollections.
  ///
  /// In en, this message translates to:
  /// **'Arrange collections'**
  String get collectionArrangeCollections;

  /// No description provided for @collectionEmpty.
  ///
  /// In en, this message translates to:
  /// **'Empty'**
  String get collectionEmpty;

  /// No description provided for @collectionDestinationsTitle.
  ///
  /// In en, this message translates to:
  /// **'Collections'**
  String get collectionDestinationsTitle;

  /// No description provided for @collectionNoDestinations.
  ///
  /// In en, this message translates to:
  /// **'You don’t have any collections yet. Create one on your profile to group your projects.'**
  String get collectionNoDestinations;

  /// No description provided for @collectionDestinationCount.
  ///
  /// In en, this message translates to:
  /// **'Collections ({count})'**
  String collectionDestinationCount(int count);

  /// No description provided for @postQuoteUseCurrentImage.
  ///
  /// In en, this message translates to:
  /// **'Use current image ({current} of {total})'**
  String postQuoteUseCurrentImage(int current, int total);

  /// No description provided for @subscriptionsComplimentaryAccess.
  ///
  /// In en, this message translates to:
  /// **'Complimentary access'**
  String get subscriptionsComplimentaryAccess;

  /// No description provided for @subscriptionsComplimentaryUntil.
  ///
  /// In en, this message translates to:
  /// **'{tier} until {date}'**
  String subscriptionsComplimentaryUntil(String tier, String date);

  /// No description provided for @subscriptionsComplimentaryNoExpiry.
  ///
  /// In en, this message translates to:
  /// **'{tier} with no expiry date'**
  String subscriptionsComplimentaryNoExpiry(String tier);

  /// No description provided for @subscriptionsComplimentaryPurchaseTiming.
  ///
  /// In en, this message translates to:
  /// **'Subscribing starts paid billing immediately. Remaining complimentary time is not added to your paid subscription.'**
  String get subscriptionsComplimentaryPurchaseTiming;

  /// No description provided for @subscriptionsSubscribeTier.
  ///
  /// In en, this message translates to:
  /// **'Subscribe to {tier}'**
  String subscriptionsSubscribeTier(String tier);

  /// No description provided for @subscriptionsPlanChangeScheduled.
  ///
  /// In en, this message translates to:
  /// **'Your plan change is scheduled. Your current benefits continue until renewal.'**
  String get subscriptionsPlanChangeScheduled;

  /// No description provided for @subscriptionsScheduledPlan.
  ///
  /// In en, this message translates to:
  /// **'Your plan will change to {tier} at the next renewal.'**
  String subscriptionsScheduledPlan(String tier);

  /// No description provided for @subscriptionsPlanChangeUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This plan change is not available yet. Your existing subscription stays active.'**
  String get subscriptionsPlanChangeUnavailable;

  /// No description provided for @subscriptionsCheckoutPendingTitle.
  ///
  /// In en, this message translates to:
  /// **'Purchase pending'**
  String get subscriptionsCheckoutPendingTitle;

  /// No description provided for @subscriptionsCheckoutPendingBody.
  ///
  /// In en, this message translates to:
  /// **'A purchase is still pending for this account. Finish or cancel it before choosing a plan. Canceling an unpaid checkout does not cancel an active subscription.'**
  String get subscriptionsCheckoutPendingBody;

  /// No description provided for @subscriptionsCancelCheckout.
  ///
  /// In en, this message translates to:
  /// **'Cancel pending purchase'**
  String get subscriptionsCancelCheckout;

  /// No description provided for @subscriptionsStoreAccountConflictKnown.
  ///
  /// In en, this message translates to:
  /// **'This store purchase is linked to {account}. Switch to that CraftSky account to manage or restore it.'**
  String subscriptionsStoreAccountConflictKnown(String account);

  /// No description provided for @subscriptionsStoreAccountConflict.
  ///
  /// In en, this message translates to:
  /// **'This store purchase is linked to another CraftSky account. Switch to the account that originally subscribed to manage or restore it.'**
  String get subscriptionsStoreAccountConflict;

  /// An existing store subscription blocked another purchase.
  ///
  /// In en, this message translates to:
  /// **'Your store reports an existing subscription. Refresh status or restore purchases before changing plans.'**
  String get subscriptionsExistingStoreSubscription;

  /// Desktop discovery sidebar section copy.
  ///
  /// In en, this message translates to:
  /// **'Your crafts'**
  String get discoveryYourCrafts;

  /// Desktop discovery sidebar section copy.
  ///
  /// In en, this message translates to:
  /// **'New to CraftSky'**
  String get discoveryNewMembers;

  /// Desktop discovery sidebar section copy.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your crafts.'**
  String get discoveryCraftsError;

  /// Desktop discovery sidebar section copy.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load new members.'**
  String get discoveryMembersError;

  /// Desktop discovery sidebar section copy.
  ///
  /// In en, this message translates to:
  /// **'No new members to show yet.'**
  String get discoveryMembersEmpty;

  /// Sidebar action opening the existing profile craft editor.
  ///
  /// In en, this message translates to:
  /// **'Choose your crafts'**
  String get discoveryChooseCrafts;

  /// The app's title, used in MaterialApp.title and as an AppBar title.
  ///
  /// In en, this message translates to:
  /// **'CraftSky'**
  String get appTitle;

  /// Muted subtitle on the placeholder HomePage.
  ///
  /// In en, this message translates to:
  /// **'Scaffold ready'**
  String get homeSubtitle;

  /// Renders the running app version below the subtitle on HomePage.
  ///
  /// In en, this message translates to:
  /// **'v{version}'**
  String homeVersionLabel(String version);

  /// Title for Home, containing the following feed and project discovery tabs.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get homeTitle;

  /// Home tab showing posts by accounts followed by people you follow.
  ///
  /// In en, this message translates to:
  /// **'Extended network'**
  String get homeExtendedNetworkTab;

  /// Empty state for the extended network feed.
  ///
  /// In en, this message translates to:
  /// **'Posts from people followed by accounts you follow will appear here.'**
  String get feedExtendedNetworkEmpty;

  /// The followed account connecting the viewer to an extended network post author.
  ///
  /// In en, this message translates to:
  /// **'Followed by {name}'**
  String postFollowedBy(String name);

  /// Home tab showing the chronological timeline from followed accounts.
  ///
  /// In en, this message translates to:
  /// **'Following'**
  String get homeFollowingTab;

  /// Title and entry action for the Home feed editor.
  ///
  /// In en, this message translates to:
  /// **'Manage feeds'**
  String get homeManageFeedsTitle;

  /// Accessible loading state before Home has checked the account’s feed settings.
  ///
  /// In en, this message translates to:
  /// **'Loading feeds'**
  String get homeFeedsLoading;

  /// Shown beside Retry when the editor cannot load the saved configuration.
  ///
  /// In en, this message translates to:
  /// **'Could not load your feed settings.'**
  String get homeManageFeedsLoadError;

  /// Action to save changes to the Home feed order and visibility.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get homeManageFeedsSaveAction;

  /// Confirmation message when leaving with unsaved changes to Home feeds.
  ///
  /// In en, this message translates to:
  /// **'Your feed changes won’t be saved.'**
  String get homeManageFeedsDiscardMessage;

  /// Accessible status while a feed change saves.
  ///
  /// In en, this message translates to:
  /// **'Saving feed settings'**
  String get homeManageFeedsSaving;

  /// Shown when the current feed change could not be saved.
  ///
  /// In en, this message translates to:
  /// **'Could not save your feed settings. Try again.'**
  String get homeManageFeedsSaveError;

  /// Shown when a simultaneous change made this edit stale and the latest settings need to be loaded.
  ///
  /// In en, this message translates to:
  /// **'Your feed settings changed elsewhere. This edit wasn’t saved. Try again after the latest settings load.'**
  String get homeManageFeedsConflict;

  /// State label for a feed that is hidden from Home tabs.
  ///
  /// In en, this message translates to:
  /// **'Hidden'**
  String get homeFeedHiddenLabel;

  /// Tooltip for the disabled hide button on the last visible feed.
  ///
  /// In en, this message translates to:
  /// **'At least one feed must stay visible'**
  String get homeFeedLastVisible;

  /// Accessible action to restore a feed to Home tabs.
  ///
  /// In en, this message translates to:
  /// **'Show {name}'**
  String homeFeedShowAction(String name);

  /// Accessible action to hide a feed from Home tabs.
  ///
  /// In en, this message translates to:
  /// **'Hide {name}'**
  String homeFeedHideAction(String name);

  /// Title for the main chronological feed page.
  ///
  /// In en, this message translates to:
  /// **'Feed'**
  String get feedTitle;

  /// Empty-feed action that opens Instagram migration.
  ///
  /// In en, this message translates to:
  /// **'Connect Instagram'**
  String get feedConnectInstagramAction;

  /// Empty-feed action that opens the Search page.
  ///
  /// In en, this message translates to:
  /// **'Search CraftSky'**
  String get feedSearchAction;

  /// Empty-feed action that opens the Projects page.
  ///
  /// In en, this message translates to:
  /// **'View projects'**
  String get feedViewProjectsAction;

  /// Tooltip and accessible label for the button that opens the app navigation drawer.
  ///
  /// In en, this message translates to:
  /// **'Open navigation menu'**
  String get navigationMenuTooltip;

  /// Label for the signed-in member's Profile navigation destination.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get navigationProfile;

  /// Current identity label shown when an account has no bidirectionally valid handle.
  ///
  /// In en, this message translates to:
  /// **'Handle unavailable'**
  String get handleUnavailable;

  /// Compact label for the Saved posts navigation destination.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get navigationSaved;

  /// Compact label for the Scheduled posts navigation destination.
  ///
  /// In en, this message translates to:
  /// **'Scheduled'**
  String get navigationScheduled;

  /// Label for the external Terms link in app navigation.
  ///
  /// In en, this message translates to:
  /// **'Terms'**
  String get navigationTerms;

  /// Label for the external Privacy link in app navigation.
  ///
  /// In en, this message translates to:
  /// **'Privacy'**
  String get navigationPrivacy;

  /// Label for the in-app feedback and safety control in app navigation.
  ///
  /// In en, this message translates to:
  /// **'Feedback'**
  String get navigationFeedback;

  /// No description provided for @feedbackChild.
  ///
  /// In en, this message translates to:
  /// **'Report a child safety concern'**
  String get feedbackChild;

  /// No description provided for @feedbackSafety.
  ///
  /// In en, this message translates to:
  /// **'Report another safety concern'**
  String get feedbackSafety;

  /// No description provided for @feedbackBug.
  ///
  /// In en, this message translates to:
  /// **'Report a bug or share feedback'**
  String get feedbackBug;

  /// No description provided for @feedbackIntro.
  ///
  /// In en, this message translates to:
  /// **'Your message goes privately to CraftSky’s moderation team without your account details.'**
  String get feedbackIntro;

  /// No description provided for @feedbackWarning.
  ///
  /// In en, this message translates to:
  /// **'If someone is in immediate danger, contact local emergency services. Describe where the concern occurred. Never download, copy or share suspected abuse material.'**
  String get feedbackWarning;

  /// No description provided for @feedbackDetails.
  ///
  /// In en, this message translates to:
  /// **'Your message'**
  String get feedbackDetails;

  /// No description provided for @feedbackReceived.
  ///
  /// In en, this message translates to:
  /// **'Thank you. CraftSky has received your message.'**
  String get feedbackReceived;

  /// No description provided for @feedbackDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get feedbackDone;

  /// No description provided for @feedbackFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t send your message. Please try again.'**
  String get feedbackFailed;

  /// App version and build number shown below Feedback in app navigation.
  ///
  /// In en, this message translates to:
  /// **'{version} ({buildNumber})'**
  String navigationBuildVersion(String version, String buildNumber);

  /// Safe error shown when an external navigation link cannot be opened.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open that link.'**
  String get navigationLinkOpenError;

  /// Title of the external-link confirmation dialog.
  ///
  /// In en, this message translates to:
  /// **'Open link?'**
  String get externalLinkConfirmTitle;

  /// Body of the external-link confirmation dialog.
  ///
  /// In en, this message translates to:
  /// **'This will open outside CraftSky.'**
  String get externalLinkConfirmBody;

  /// Confirmation action for opening an external link.
  ///
  /// In en, this message translates to:
  /// **'Open link'**
  String get externalLinkConfirmAction;

  /// No description provided for @craftsDefaultLabel.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get craftsDefaultLabel;

  /// No description provided for @craftsMoveUp.
  ///
  /// In en, this message translates to:
  /// **'Move up'**
  String get craftsMoveUp;

  /// No description provided for @craftsMoveDown.
  ///
  /// In en, this message translates to:
  /// **'Move down'**
  String get craftsMoveDown;

  /// No description provided for @craftsReorderLabel.
  ///
  /// In en, this message translates to:
  /// **'Reorder {craft}'**
  String craftsReorderLabel(String craft);

  /// No description provided for @craftsDragLabel.
  ///
  /// In en, this message translates to:
  /// **'Drag to reorder {craft}'**
  String craftsDragLabel(String craft);

  /// Action below a crafts picker that opens the craft request form.
  ///
  /// In en, this message translates to:
  /// **'Request more'**
  String get craftsRequestMoreAction;

  /// Title for the in-app notifications page.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notificationsTitle;

  /// Empty state shown on the notifications tab when there is no social activity.
  ///
  /// In en, this message translates to:
  /// **'No notifications yet.'**
  String get notificationsEmpty;

  /// Error title shown on the notifications tab when notification fetching fails.
  ///
  /// In en, this message translates to:
  /// **'Notifications didn\'t load.'**
  String get notificationsLoadError;

  /// Button label for loading the next page of notifications.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get notificationsLoadMore;

  /// Notification row title for a follow activity.
  ///
  /// In en, this message translates to:
  /// **'{actor} followed you'**
  String notificationFollowRow(String actor);

  /// Notification row title for a like activity on the viewer's post.
  ///
  /// In en, this message translates to:
  /// **'{actor} liked your post'**
  String notificationLikeRow(String actor);

  /// Notification row title for a like activity on the viewer's direct comment.
  ///
  /// In en, this message translates to:
  /// **'{actor} liked your comment'**
  String notificationLikeCommentRow(String actor);

  /// Notification row title for a like activity on the viewer's nested reply.
  ///
  /// In en, this message translates to:
  /// **'{actor} liked your reply'**
  String notificationLikeReplyRow(String actor);

  /// Notification row title for a repost activity on the viewer's post.
  ///
  /// In en, this message translates to:
  /// **'{actor} reposted your post'**
  String notificationRepostRow(String actor);

  /// Notification row title for a repost activity on the viewer's direct comment.
  ///
  /// In en, this message translates to:
  /// **'{actor} reposted your comment'**
  String notificationRepostCommentRow(String actor);

  /// Notification row title for a repost activity on the viewer's nested reply.
  ///
  /// In en, this message translates to:
  /// **'{actor} reposted your reply'**
  String notificationRepostReplyRow(String actor);

  /// Single-line parent post context above a new comment preview.
  ///
  /// In en, this message translates to:
  /// **'↳ Your post: {context}'**
  String notificationPostContext(String context);

  /// Single-line immediate parent comment context above a new reply preview.
  ///
  /// In en, this message translates to:
  /// **'↳ You: “{context}”'**
  String notificationReplyContext(String context);

  /// Notification row title for a direct comment activity on the viewer's root post.
  ///
  /// In en, this message translates to:
  /// **'{actor} commented on your post'**
  String notificationReplyRow(String actor);

  /// Notification row title for a response to the viewer's direct comment.
  ///
  /// In en, this message translates to:
  /// **'{actor} replied to your comment'**
  String notificationReplyToCommentRow(String actor);

  /// Notification row title for a response to the viewer's nested reply.
  ///
  /// In en, this message translates to:
  /// **'{actor} replied to your reply'**
  String notificationReplyToReplyRow(String actor);

  /// Notification row title for a mention activity.
  ///
  /// In en, this message translates to:
  /// **'{actor} mentioned you'**
  String notificationMentionRow(String actor);

  /// Notification row title for a quote.
  ///
  /// In en, this message translates to:
  /// **'{actor} quoted your post'**
  String notificationQuoteRow(String actor);

  /// No description provided for @notificationGenericRow.
  ///
  /// In en, this message translates to:
  /// **'New activity'**
  String get notificationGenericRow;

  /// Accessibility label for a notification that is new since the previous visit.
  ///
  /// In en, this message translates to:
  /// **'New notification'**
  String get notificationNew;

  /// No description provided for @notificationModerationRow.
  ///
  /// In en, this message translates to:
  /// **'Review an update to your account standing'**
  String get notificationModerationRow;

  /// No description provided for @notificationUnavailableRow.
  ///
  /// In en, this message translates to:
  /// **'Activity unavailable'**
  String get notificationUnavailableRow;

  /// Notification shown when an Instagram following import matches a CraftSky account. It does not imply an automatic follow.
  ///
  /// In en, this message translates to:
  /// **'You found {actor} through your Instagram following'**
  String notificationInstagramMatchActorRow(String actor);

  /// No description provided for @notificationSettingsAction.
  ///
  /// In en, this message translates to:
  /// **'Notification settings'**
  String get notificationSettingsAction;

  /// No description provided for @notificationSettingsIntro.
  ///
  /// In en, this message translates to:
  /// **'Category preferences apply to all devices signed in to this account.'**
  String get notificationSettingsIntro;

  /// No description provided for @notificationDeviceDisabled.
  ///
  /// In en, this message translates to:
  /// **'Notifications are disabled on this device'**
  String get notificationDeviceDisabled;

  /// No description provided for @notificationDeviceDisabledDescription.
  ///
  /// In en, this message translates to:
  /// **'Account preferences still apply. Enable alerts in system settings.'**
  String get notificationDeviceDisabledDescription;

  /// No description provided for @notificationOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get notificationOpenSettings;

  /// No description provided for @notificationFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All categories'**
  String get notificationFilterAll;

  /// No description provided for @notificationFilterEmpty.
  ///
  /// In en, this message translates to:
  /// **'No notifications in this category yet.'**
  String get notificationFilterEmpty;

  /// No description provided for @notificationFilterShowAll.
  ///
  /// In en, this message translates to:
  /// **'Show all notifications'**
  String get notificationFilterShowAll;

  /// No description provided for @notificationCategoryLikes.
  ///
  /// In en, this message translates to:
  /// **'Likes'**
  String get notificationCategoryLikes;

  /// No description provided for @notificationCategoryFollows.
  ///
  /// In en, this message translates to:
  /// **'Follows'**
  String get notificationCategoryFollows;

  /// No description provided for @notificationCategoryReplies.
  ///
  /// In en, this message translates to:
  /// **'Comments & replies'**
  String get notificationCategoryReplies;

  /// No description provided for @notificationCategoryMentions.
  ///
  /// In en, this message translates to:
  /// **'Mentions'**
  String get notificationCategoryMentions;

  /// No description provided for @notificationCategoryQuotes.
  ///
  /// In en, this message translates to:
  /// **'Quotes'**
  String get notificationCategoryQuotes;

  /// No description provided for @notificationCategoryReposts.
  ///
  /// In en, this message translates to:
  /// **'Reposts'**
  String get notificationCategoryReposts;

  /// No description provided for @notificationCategoryInstagramMatches.
  ///
  /// In en, this message translates to:
  /// **'Instagram matches'**
  String get notificationCategoryInstagramMatches;

  /// No description provided for @notificationInstagramMatchPreferenceDescription.
  ///
  /// In en, this message translates to:
  /// **'Push alerts are based on your private Instagram matches and never name the matched account.'**
  String get notificationInstagramMatchPreferenceDescription;

  /// No description provided for @notificationCategoryModeration.
  ///
  /// In en, this message translates to:
  /// **'Moderation'**
  String get notificationCategoryModeration;

  /// No description provided for @notificationModerationPreferenceDescription.
  ///
  /// In en, this message translates to:
  /// **'Push alerts notify you about changes to your account standing. Turning them off does not change your standing, moderation history, or enforcement.'**
  String get notificationModerationPreferenceDescription;

  /// No description provided for @notificationCategoryEverythingElse.
  ///
  /// In en, this message translates to:
  /// **'Everything else'**
  String get notificationCategoryEverythingElse;

  /// No description provided for @notificationPreferenceFrom.
  ///
  /// In en, this message translates to:
  /// **'From'**
  String get notificationPreferenceFrom;

  /// No description provided for @notificationScopeEveryone.
  ///
  /// In en, this message translates to:
  /// **'Everyone'**
  String get notificationScopeEveryone;

  /// No description provided for @notificationScopePeopleIFollow.
  ///
  /// In en, this message translates to:
  /// **'People I follow'**
  String get notificationScopePeopleIFollow;

  /// No description provided for @notificationPushEnabled.
  ///
  /// In en, this message translates to:
  /// **'Push notifications'**
  String get notificationPushEnabled;

  /// No description provided for @notificationPreferenceSaveError.
  ///
  /// In en, this message translates to:
  /// **'Could not save notification preference'**
  String get notificationPreferenceSaveError;

  /// No description provided for @notificationBannerOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get notificationBannerOpen;

  /// Accessible in-app notification badge label.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 new activity} other{{count} new activities}}'**
  String notificationNewActivityCount(int count);

  /// Legacy title for the welcome route.
  ///
  /// In en, this message translates to:
  /// **'Welcome'**
  String get welcomeTitle;

  /// Main heading on the signed-out welcome page.
  ///
  /// In en, this message translates to:
  /// **'Join CraftSky'**
  String get welcomeJoinTitle;

  /// Short introduction beneath the welcome heading.
  ///
  /// In en, this message translates to:
  /// **'Share what you make. Find people who make what you love.'**
  String get welcomeSubtitle;

  /// Primary registration action on the welcome page.
  ///
  /// In en, this message translates to:
  /// **'Register'**
  String get welcomeRegisterAction;

  /// Disabled welcome-page action label while the browser redirect is being prepared.
  ///
  /// In en, this message translates to:
  /// **'Redirecting...'**
  String get welcomeRedirectingAction;

  /// Short note beneath Register explaining the external Bluesky account-creation handoff.
  ///
  /// In en, this message translates to:
  /// **'You\'ll create your account with Bluesky, then return to CraftSky.'**
  String get welcomeRegistrationHandoff;

  /// Divider between registration and sign-in on the welcome page.
  ///
  /// In en, this message translates to:
  /// **'Or'**
  String get welcomeOr;

  /// Primary button label on the welcome page that opens sign-in.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get welcomeSignInAction;

  /// Action that starts provider-first account registration.
  ///
  /// In en, this message translates to:
  /// **'Create an account'**
  String get welcomeCreateAccountAction;

  /// Provider disclosure shown immediately before each account-registration action.
  ///
  /// In en, this message translates to:
  /// **'Bluesky hosts your portable account, which you can use with Craftsky.'**
  String get registrationProviderDisclosure;

  /// Expandable explainer heading on the welcome page.
  ///
  /// In en, this message translates to:
  /// **'What is an Atmosphere account?'**
  String get welcomeAtmosphereTitle;

  /// Explains account portability and compatible providers on the welcome page.
  ///
  /// In en, this message translates to:
  /// **'CraftSky is built on the AT Protocol, so your account, posts and social graph are portable. You can use an existing Bluesky or compatible Atmosphere account, or register a new one.'**
  String get welcomeAtmosphereBody;

  /// Text before the Terms link on the welcome page.
  ///
  /// In en, this message translates to:
  /// **'By continuing, you agree to our'**
  String get welcomeLegalPrefix;

  /// Text joining the Terms and Privacy links on the welcome page.
  ///
  /// In en, this message translates to:
  /// **'and'**
  String get welcomeLegalAnd;

  /// Privacy policy link label on the welcome page.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get welcomePrivacyAction;

  /// App-bar title on the sign-in page.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signInTitle;

  /// App-bar title when adding another retained account.
  ///
  /// In en, this message translates to:
  /// **'Add account'**
  String get addAccountTitle;

  /// Explains that adding an account preserves the current account.
  ///
  /// In en, this message translates to:
  /// **'Sign in to another account. Your current account stays signed in.'**
  String get addAccountDescription;

  /// Action for starting another account sign-in.
  ///
  /// In en, this message translates to:
  /// **'Add account'**
  String get accountSwitcherAdd;

  /// Helper shown when the retained-account limit is reached.
  ///
  /// In en, this message translates to:
  /// **'Maximum of 5 accounts'**
  String get accountSwitcherMaximum;

  /// Accessible label for opening the account switcher.
  ///
  /// In en, this message translates to:
  /// **'Switch account'**
  String get accountSwitcherTooltip;

  /// Compact navigation hint for opening the account switcher.
  ///
  /// In en, this message translates to:
  /// **'Long press to switch account'**
  String get accountSwitcherLongPressHint;

  /// Accessible progress label during an account transition.
  ///
  /// In en, this message translates to:
  /// **'Switching account'**
  String get accountSwitchingLabel;

  /// Identity fallback when cached account metadata is unavailable.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get accountIdentityFallback;

  /// Label for the handle input on the sign-in page.
  ///
  /// In en, this message translates to:
  /// **'Your Atmosphere Handle'**
  String get signInHandleLabel;

  /// Primary button label on the sign-in page.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get signInContinueAction;

  /// Snackbar error when submitting sign-in without a handle.
  ///
  /// In en, this message translates to:
  /// **'Please enter a handle.'**
  String get signInHandleRequiredError;

  /// Snackbar error when the sign-in handle is malformed or cannot be resolved.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t recognise that handle.'**
  String get signInInvalidHandleError;

  /// Snackbar error when the auth server cannot be reached.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t reach the server. Please try again.'**
  String get signInServerUnavailableError;

  /// Shown when the browser cannot open or the sign-in session ends without a callback.
  ///
  /// In en, this message translates to:
  /// **'Sign-in didn’t finish. Please try again.'**
  String get signInBrowserLaunchError;

  /// Fallback snackbar error for sign-in failures.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get signInGenericError;

  /// Loading message shown while completing OAuth sign-in from a deep link.
  ///
  /// In en, this message translates to:
  /// **'Signing in…'**
  String get authCompleteSigningIn;

  /// Error shown when the OAuth handoff code or confirmation receipt is invalid or expired.
  ///
  /// In en, this message translates to:
  /// **'This sign-in link has already been used or has expired. Please sign in again.'**
  String get authCompleteTimedOutError;

  /// Action to start a fresh sign-in after an OAuth link is invalid or expired.
  ///
  /// In en, this message translates to:
  /// **'Sign in again'**
  String get authCompleteSignInAgain;

  /// Error shown when the completed OAuth session cannot be saved.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save your session securely. Please sign in again.'**
  String get authCompleteStorageError;

  /// Fallback error shown when OAuth completion fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t complete sign-in. Please sign in again.'**
  String get authCompleteGenericError;

  /// Safe callback message shown when provider-first registration is canceled.
  ///
  /// In en, this message translates to:
  /// **'Account creation was canceled.'**
  String get authRegistrationCanceledError;

  /// Safe callback message shown when the registration provider is temporarily unavailable.
  ///
  /// In en, this message translates to:
  /// **'Bluesky is temporarily unavailable. Please try again.'**
  String get authRegistrationProviderUnavailableError;

  /// Safe callback message shown when provider-first registration could not be verified or completed.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t verify or complete account creation.'**
  String get authRegistrationIncompleteError;

  /// Default label for the primary action button on a CraftskyDialog confirm helper when the caller does not provide one.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get dialogConfirmDefault;

  /// Default label for the secondary action button on a CraftskyDialog confirm helper when the caller does not provide one.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get dialogCancelDefault;

  /// Default label for the dismiss button on a CraftskyDialog alert helper when the caller does not provide one.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get dialogOkDefault;

  /// Generic accessibility label announced by the StitchProgressIndicator while content is loading.
  ///
  /// In en, this message translates to:
  /// **'Loading'**
  String get loading;

  /// Headline on InitializationErrorScreen when appDependenciesProvider fails.
  ///
  /// In en, this message translates to:
  /// **'Initialization Failed'**
  String get initializationFailedTitle;

  /// Retry-action button label on InitializationErrorScreen.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retryButton;

  /// Headline shown when account-critical initialization fails.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t load this account'**
  String get activeAccountInitializationFailedTitle;

  /// Recovery guidance shown when account-critical initialization fails.
  ///
  /// In en, this message translates to:
  /// **'Try again, switch accounts, or sign out.'**
  String get activeAccountInitializationFailedBody;

  /// Recovery action for choosing another retained account.
  ///
  /// In en, this message translates to:
  /// **'Switch account'**
  String get activeAccountSwitchAction;

  /// Recovery action for signing out the account that failed to initialize.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get activeAccountSignOutAction;

  /// Non-sensitive feedback when an account recovery action fails.
  ///
  /// In en, this message translates to:
  /// **'That didn’t work. Please try again.'**
  String get activeAccountRecoveryFailed;

  /// Generic button label for returning to the previous screen.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get backButton;

  /// Title shown when a post or profile opened from a notification is permanently unavailable.
  ///
  /// In en, this message translates to:
  /// **'This is no longer available'**
  String get notificationDestinationUnavailableTitle;

  /// Safe explanation shown when a notification destination is permanently unavailable.
  ///
  /// In en, this message translates to:
  /// **'This post or profile may have been deleted or hidden.'**
  String get notificationDestinationUnavailableBody;

  /// Action returning from an unavailable notification destination to the notifications list.
  ///
  /// In en, this message translates to:
  /// **'View notifications'**
  String get notificationDestinationViewNotifications;

  /// Title shown when a notification destination fails for a retryable reason.
  ///
  /// In en, this message translates to:
  /// **'That didn\'t load'**
  String get notificationDestinationRetryTitle;

  /// Safe explanation shown when loading a notification destination can be retried.
  ///
  /// In en, this message translates to:
  /// **'Check your connection and try again.'**
  String get notificationDestinationRetryBody;

  /// Empty state shown on the main chronological Feed tab when the home timeline has no posts.
  ///
  /// In en, this message translates to:
  /// **'Your feed is quiet.'**
  String get feedEmpty;

  /// Error title shown on the main chronological Feed tab when timeline fetching fails.
  ///
  /// In en, this message translates to:
  /// **'Feed didn\'t load.'**
  String get feedLoadError;

  /// Semantics label and tooltip on the close icon shown on sticky warning/error messages dispatched via AppMessenger.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get messengerDismiss;

  /// Transient confirmation shown after the member signs out their final retained account.
  ///
  /// In en, this message translates to:
  /// **'Signed out successfully.'**
  String get signOutSuccess;

  /// Transient confirmation shown after sign-out activates another retained account.
  ///
  /// In en, this message translates to:
  /// **'Signed out successfully. Now signed in as @{handle}.'**
  String signOutSuccessWithAccount(String handle);

  /// Headline on ErrorScreen (from GoRouter.errorBuilder).
  ///
  /// In en, this message translates to:
  /// **'Something went wrong'**
  String get routingErrorTitle;

  /// Button label on routing ErrorScreen returning to HomeRoute.
  ///
  /// In en, this message translates to:
  /// **'Go home'**
  String get goHomeButton;

  /// Safe generic error message shown when the app cannot reach the network.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline. Check your connection and try again.'**
  String get errorNetworkUnavailable;

  /// Safe generic error message shown when the CraftSky service is unavailable.
  ///
  /// In en, this message translates to:
  /// **'CraftSky is having trouble right now. Please try again.'**
  String get errorServiceUnavailable;

  /// Recovery guidance when an API request is rate limited.
  ///
  /// In en, this message translates to:
  /// **'Too many requests. Please wait a moment and try again.'**
  String get errorRateLimited;

  /// Safe generic error message shown when the user's session is no longer valid.
  ///
  /// In en, this message translates to:
  /// **'Please sign in again.'**
  String get errorSessionExpired;

  /// Safe generic error message shown when the user cannot access an action or resource.
  ///
  /// In en, this message translates to:
  /// **'You don\'t have permission to do that.'**
  String get errorPermissionDenied;

  /// Safe generic error message shown when a post, project, profile, or other content cannot be found.
  ///
  /// In en, this message translates to:
  /// **'That content is no longer available.'**
  String get errorContentUnavailable;

  /// Safe generic error message shown when local secure storage cannot be read or written.
  ///
  /// In en, this message translates to:
  /// **'CraftSky couldn\'t access secure storage. Please try again.'**
  String get errorStorageUnavailable;

  /// Safe generic error message shown on the initialization error screen.
  ///
  /// In en, this message translates to:
  /// **'CraftSky couldn\'t finish starting. Please try again.'**
  String get errorInitializationFailed;

  /// Safe generic error message shown on the routing error screen.
  ///
  /// In en, this message translates to:
  /// **'That page couldn\'t be opened.'**
  String get errorNavigationFailed;

  /// Safe generic error message shown when a user action fails.
  ///
  /// In en, this message translates to:
  /// **'That didn\'t work. Please try again.'**
  String get errorActionFailed;

  /// Safe generic error message shown for inline background-load failures.
  ///
  /// In en, this message translates to:
  /// **'This didn\'t load. Please try again.'**
  String get errorBackgroundLoadFailed;

  /// Safe generic fallback error message for unexpected failures.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get errorUnexpected;

  /// Action label shown when an error requires the user to sign in again.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get errorActionSignIn;

  /// Label on the primary action button shown on a self-profile, opens the edit-profile flow.
  ///
  /// In en, this message translates to:
  /// **'Edit profile'**
  String get profileEditAction;

  /// Accessibility hint for opening the full profile page.
  ///
  /// In en, this message translates to:
  /// **'Visit profile'**
  String get profileVisitAction;

  /// Tooltip on the settings icon button shown next to Edit profile on a self-profile, and on the collapsed-bar trailing action.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get profileSettingsAction;

  /// Post menu action to preview and share a project card.
  ///
  /// In en, this message translates to:
  /// **'Share as image'**
  String get projectShareGraphicAction;

  /// Preview heading for a project image.
  ///
  /// In en, this message translates to:
  /// **'Your project card'**
  String get projectShareGraphic;

  /// Shown when sharing a project image fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t share your project card. Please try again.'**
  String get projectShareGraphicFailed;

  /// Badge on a finished knitting project cover.
  ///
  /// In en, this message translates to:
  /// **'Finished knit'**
  String get projectCardFinishedKnit;

  /// Maker credit on project cover.
  ///
  /// In en, this message translates to:
  /// **'by @{handle}'**
  String projectCardMaker(String handle);

  /// Pattern on project cover.
  ///
  /// In en, this message translates to:
  /// **'Pattern · {name}'**
  String projectCardPattern(String name);

  /// Pattern and designer on project cover.
  ///
  /// In en, this message translates to:
  /// **'Pattern · {name} by {designer}'**
  String projectCardDesignedPattern(String name, String designer);

  /// Project cover photo unavailable.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load this photo. Please try again.'**
  String get projectCardLoadFailed;

  /// Profile context-menu action opening the downloadable QR profile card.
  ///
  /// In en, this message translates to:
  /// **'Share card'**
  String get profileShareCardAction;

  /// Heading above the profile share card overlay.
  ///
  /// In en, this message translates to:
  /// **'Your share card'**
  String get profileShareCardTitle;

  /// Caption beneath the profile QR code on a share card.
  ///
  /// In en, this message translates to:
  /// **'Meet me on CraftSky'**
  String get profileShareCardScan;

  /// Accessibility label for the QR image linking to the displayed profile.
  ///
  /// In en, this message translates to:
  /// **'Scan to open this CraftSky profile'**
  String get profileShareCardQrLabel;

  /// Tooltip on the share icon button shown on a visitor profile, and on the collapsed-bar trailing action.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get profileShareAction;

  /// Accessible tooltip for the visitor profile More menu.
  ///
  /// In en, this message translates to:
  /// **'More profile actions'**
  String get profileMoreActions;

  /// Action that privately mutes a profile.
  ///
  /// In en, this message translates to:
  /// **'Mute account'**
  String get profileMuteAction;

  /// Action that removes a private profile mute.
  ///
  /// In en, this message translates to:
  /// **'Unmute account'**
  String get profileUnmuteAction;

  /// Destructive action that publicly blocks a profile.
  ///
  /// In en, this message translates to:
  /// **'Block account'**
  String get profileBlockAction;

  /// Action that removes the viewer's public profile block.
  ///
  /// In en, this message translates to:
  /// **'Unblock account'**
  String get profileUnblockAction;

  /// Viewer-only annotation on a muted profile.
  ///
  /// In en, this message translates to:
  /// **'Muted account'**
  String get profileMuteAnnotation;

  /// Annotation on a profile the viewer has blocked.
  ///
  /// In en, this message translates to:
  /// **'Blocked by you'**
  String get profileBlockingAnnotation;

  /// Annotation on a profile whose owner blocked the viewer.
  ///
  /// In en, this message translates to:
  /// **'This account has blocked you'**
  String get profileBlockedByAnnotation;

  /// Annotation when both accounts own a block.
  ///
  /// In en, this message translates to:
  /// **'You have blocked each other'**
  String get profileMutualBlockAnnotation;

  /// Feedback after a mute or block mutation rolls back.
  ///
  /// In en, this message translates to:
  /// **'Could not update account relationship.'**
  String get profileRelationshipError;

  /// Feedback after muting a profile.
  ///
  /// In en, this message translates to:
  /// **'Account muted.'**
  String get profileMuteSuccess;

  /// Feedback after unmuting a profile.
  ///
  /// In en, this message translates to:
  /// **'Account unmuted.'**
  String get profileUnmuteSuccess;

  /// Feedback after blocking a profile.
  ///
  /// In en, this message translates to:
  /// **'Account blocked.'**
  String get profileBlockSuccess;

  /// Feedback after unblocking a profile.
  ///
  /// In en, this message translates to:
  /// **'Account unblocked.'**
  String get profileUnblockSuccess;

  /// Title of the public block confirmation.
  ///
  /// In en, this message translates to:
  /// **'Block this account?'**
  String get profileBlockConfirmTitle;

  /// Consequences and public visibility warning in the block confirmation.
  ///
  /// In en, this message translates to:
  /// **'Blocking is public on the AT Protocol. You will no longer see or interact with each other\'s content.'**
  String get profileBlockConfirmBody;

  /// Title of the unblock confirmation.
  ///
  /// In en, this message translates to:
  /// **'Unblock this account?'**
  String get profileUnblockConfirmTitle;

  /// Consequences shown in the unblock confirmation.
  ///
  /// In en, this message translates to:
  /// **'You may see and interact with each other\'s content again.'**
  String get profileUnblockConfirmBody;

  /// No description provided for @imageEditFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t edit that photo. Try again.'**
  String get imageEditFailed;

  /// No description provided for @imageEditAction.
  ///
  /// In en, this message translates to:
  /// **'Edit photo'**
  String get imageEditAction;

  /// No description provided for @imageEditRotate.
  ///
  /// In en, this message translates to:
  /// **'Rotate 90°'**
  String get imageEditRotate;

  /// No description provided for @imageEditCrop.
  ///
  /// In en, this message translates to:
  /// **'Crop'**
  String get imageEditCrop;

  /// No description provided for @imageEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit photo'**
  String get imageEditTitle;

  /// Generic cancel action.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get actionCancel;

  /// Generic confirmation action.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get actionConfirm;

  /// Accessibility hint for actions that can remove content or a public relationship.
  ///
  /// In en, this message translates to:
  /// **'Destructive action'**
  String get destructiveActionHint;

  /// Settings entry and page title for private mutes.
  ///
  /// In en, this message translates to:
  /// **'Muted accounts'**
  String get settingsMutedAccounts;

  /// Settings entry and page title for public blocks.
  ///
  /// In en, this message translates to:
  /// **'Blocked accounts'**
  String get settingsBlockedAccounts;

  /// Empty state for the muted-account list.
  ///
  /// In en, this message translates to:
  /// **'You have not muted any accounts.'**
  String get settingsMutedAccountsEmpty;

  /// Empty state for the blocked-account list.
  ///
  /// In en, this message translates to:
  /// **'You have not blocked any accounts.'**
  String get settingsBlockedAccountsEmpty;

  /// Safe load error for the muted-account list.
  ///
  /// In en, this message translates to:
  /// **'Could not load muted accounts.'**
  String get settingsMutedAccountsError;

  /// Safe load error for the blocked-account list.
  ///
  /// In en, this message translates to:
  /// **'Could not load blocked accounts.'**
  String get settingsBlockedAccountsError;

  /// Retry action for relationship-list load failures.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get relationshipListRetry;

  /// Pagination action for relationship lists.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get relationshipListLoadMore;

  /// Row action in the muted-account list.
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get relationshipListUnmute;

  /// Row action in the blocked-account list.
  ///
  /// In en, this message translates to:
  /// **'Unblock'**
  String get relationshipListUnblock;

  /// Safe row-level relationship mutation error.
  ///
  /// In en, this message translates to:
  /// **'Could not update this account.'**
  String get relationshipListMutationError;

  /// Content-free placeholder for a muted post or quote.
  ///
  /// In en, this message translates to:
  /// **'Post from a muted account'**
  String get postMutedPlaceholder;

  /// Content-free placeholder for a muted comment.
  ///
  /// In en, this message translates to:
  /// **'Comment from a muted account'**
  String get commentMutedPlaceholder;

  /// Content-free placeholder for a muted reply.
  ///
  /// In en, this message translates to:
  /// **'Reply from a muted account'**
  String get replyMutedPlaceholder;

  /// Generic content-free placeholder for blocked or unavailable content.
  ///
  /// In en, this message translates to:
  /// **'Post unavailable'**
  String get postUnavailablePlaceholder;

  /// Title of the accounts that liked a post page before its total is available.
  ///
  /// In en, this message translates to:
  /// **'Likes'**
  String get postInteractionLikesTitle;

  /// Title of the accounts that liked a post page with its authoritative total.
  ///
  /// In en, this message translates to:
  /// **'Likes ({count})'**
  String postInteractionLikesTitleWithCount(int count);

  /// Title of the accounts that reposted a post page before its total is available.
  ///
  /// In en, this message translates to:
  /// **'Reposts'**
  String get postInteractionRepostsTitle;

  /// Title of the accounts that reposted a post page with its authoritative total.
  ///
  /// In en, this message translates to:
  /// **'Reposts ({count})'**
  String postInteractionRepostsTitleWithCount(int count);

  /// Exact like count link in the post detail interaction summary.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 Like} other{{count} Likes}}'**
  String postInteractionLikesSummary(int count);

  /// Accessible destination hint for the post detail Likes summary link.
  ///
  /// In en, this message translates to:
  /// **'Open Likes for this post'**
  String get postInteractionLikesSummaryHint;

  /// Exact repost count link in the post detail interaction summary.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 Repost} other{{count} Reposts}}'**
  String postInteractionRepostsSummary(int count);

  /// Accessible destination hint for the post detail Reposts summary link.
  ///
  /// In en, this message translates to:
  /// **'Open Reposts for this post'**
  String get postInteractionRepostsSummaryHint;

  /// Exact quote count link in the post detail interaction summary.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 Quote} other{{count} Quotes}}'**
  String postInteractionQuotesSummary(int count);

  /// Accessible destination hint for the post detail Quotes summary link.
  ///
  /// In en, this message translates to:
  /// **'Open Quotes for this post'**
  String get postInteractionQuotesSummaryHint;

  /// Empty state for the accounts that liked a post page.
  ///
  /// In en, this message translates to:
  /// **'No likes yet.'**
  String get postInteractionLikesEmpty;

  /// Menu action for viewing the accounts that liked a comment or reply.
  ///
  /// In en, this message translates to:
  /// **'View likes'**
  String get postInteractionViewLikesAction;

  /// Empty state for the accounts that reposted a post page.
  ///
  /// In en, this message translates to:
  /// **'No reposts yet.'**
  String get postInteractionRepostsEmpty;

  /// Plain title of the posts quoting a post page.
  ///
  /// In en, this message translates to:
  /// **'Quotes'**
  String get postInteractionQuotesTitle;

  /// Empty state for the posts quoting a post page.
  ///
  /// In en, this message translates to:
  /// **'No quotes yet.'**
  String get postInteractionQuotesEmpty;

  /// Temporary reveal action for muted content.
  ///
  /// In en, this message translates to:
  /// **'Show post'**
  String get postRevealAction;

  /// Temporary reveal action for a muted comment.
  ///
  /// In en, this message translates to:
  /// **'Show comment'**
  String get commentRevealAction;

  /// Temporary reveal action for a muted reply.
  ///
  /// In en, this message translates to:
  /// **'Show reply'**
  String get replyRevealAction;

  /// Error feedback shown when temporarily revealing a muted post fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t show this post.'**
  String get postRevealError;

  /// Label on the follow button on a visitor profile when the viewer is not yet following them.
  ///
  /// In en, this message translates to:
  /// **'Follow'**
  String get profileFollowAction;

  /// Label on the follow button on a visitor profile when the viewer is already following them.
  ///
  /// In en, this message translates to:
  /// **'Unfollow'**
  String get profileFollowingAction;

  /// Marker shown on a profile page for an atproto account that does not have a CraftSky profile record.
  ///
  /// In en, this message translates to:
  /// **'Non CraftSky profile'**
  String get profileNonCraftskyMarker;

  /// Tab label for the Posts tab on the profile screen.
  ///
  /// In en, this message translates to:
  /// **'Posts'**
  String get profileTabPosts;

  /// Tab label for the Comments tab on the profile screen.
  ///
  /// In en, this message translates to:
  /// **'Comments & replies'**
  String get profileTabComments;

  /// Tab label for the Projects tab on the profile screen.
  ///
  /// In en, this message translates to:
  /// **'Projects'**
  String get profileTabProjects;

  /// Tab label for the Saved tab on the profile screen.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get profileTabSaved;

  /// Tab label for the Reposts tab on the profile screen.
  ///
  /// In en, this message translates to:
  /// **'Reposts'**
  String get profileTabReposts;

  /// Tab label for the About tab on the profile screen.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get profileTabAbout;

  /// Lower-case label paired with the following-count on the profile stats row.
  ///
  /// In en, this message translates to:
  /// **'following'**
  String get profileStatsFollowing;

  /// Lower-case label paired with the follower-count on the profile stats row.
  ///
  /// In en, this message translates to:
  /// **'followers'**
  String get profileStatsFollowers;

  /// Label paired with the project-count on the profile stats row.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Project} other{Projects}}'**
  String profileStatsProjects(int count);

  /// Headline on the full-screen profile-page error fallback when the profile fetch fails.
  ///
  /// In en, this message translates to:
  /// **'That didn\'t load.'**
  String get profileLoadErrorTitle;

  /// Retry-action button label on the full-screen profile-page error fallback.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get profileLoadErrorRetry;

  /// Muted placeholder shown in the About tab when the profile has no bio.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet.'**
  String get profileAboutEmpty;

  /// Section heading above the craft chips on the About tab.
  ///
  /// In en, this message translates to:
  /// **'Crafts'**
  String get profileAboutCraftsHeading;

  /// Section heading above the join-date on the About tab.
  ///
  /// In en, this message translates to:
  /// **'Joined'**
  String get profileAboutJoinedHeading;

  /// Muted placeholder shown in the Projects tab when the user has no project posts.
  ///
  /// In en, this message translates to:
  /// **'No projects yet.'**
  String get profileEmptyProjects;

  /// Muted placeholder shown in the Saved tab while saved-item data isn't wired.
  ///
  /// In en, this message translates to:
  /// **'Nothing saved yet.'**
  String get profileEmptySaved;

  /// Empty-state message shown in the profile Reposts tab.
  ///
  /// In en, this message translates to:
  /// **'No reposts yet.'**
  String get profileEmptyReposts;

  /// Error title shown in the profile Reposts tab when repost fetching fails.
  ///
  /// In en, this message translates to:
  /// **'Reposts didn\'t load.'**
  String get profileRepostsLoadError;

  /// Muted placeholder shown in the profile Posts tab when the user has not posted.
  ///
  /// In en, this message translates to:
  /// **'No posts yet.'**
  String get profilePostsEmpty;

  /// Error title shown in the profile Posts tab when post fetching fails.
  ///
  /// In en, this message translates to:
  /// **'Posts didn\'t load.'**
  String get profilePostsLoadError;

  /// Button label for loading the next page in the profile Posts tab.
  ///
  /// In en, this message translates to:
  /// **'Load more posts'**
  String get profilePostsLoadMore;

  /// Empty state shown in the profile Comments & replies tab when the user has not responded to a post.
  ///
  /// In en, this message translates to:
  /// **'No comments or replies yet.'**
  String get profileCommentsEmpty;

  /// Error title shown in the profile Comments & replies tab when response fetching fails.
  ///
  /// In en, this message translates to:
  /// **'Comments and replies didn\'t load.'**
  String get profileCommentsLoadError;

  /// Button label for loading the next page in the profile Comments tab.
  ///
  /// In en, this message translates to:
  /// **'Load more comments'**
  String get profileCommentsLoadMore;

  /// Title of the post thread screen.
  ///
  /// In en, this message translates to:
  /// **'Post'**
  String get postThreadTitle;

  /// Empty state shown on a post thread when the root post has no comments.
  ///
  /// In en, this message translates to:
  /// **'No comments yet.'**
  String get postThreadEmptyReplies;

  /// Supporting copy beneath the empty comment-thread title.
  ///
  /// In en, this message translates to:
  /// **'Start the conversation with a comment.'**
  String get postThreadEmptyCommentsSubtitle;

  /// Label shown when a thread response has additional replies that are not loaded yet.
  ///
  /// In en, this message translates to:
  /// **'Read more replies'**
  String get postThreadReadMoreReplies;

  /// Button label shown under a reply that has multiple hidden child replies.
  ///
  /// In en, this message translates to:
  /// **'Show more replies'**
  String get postThreadShowMoreReplies;

  /// Button label shown under a reply that continues into one hidden child reply.
  ///
  /// In en, this message translates to:
  /// **'Continue thread'**
  String get postThreadContinueThread;

  /// Button label for replying from the post thread screen.
  ///
  /// In en, this message translates to:
  /// **'Reply'**
  String get postThreadReplyAction;

  /// Button label for commenting on a root post from the post thread screen.
  ///
  /// In en, this message translates to:
  /// **'Comment'**
  String get postCommentAction;

  /// Accessibility label for a reply button on the thread screen. The author placeholder includes a display name or handle.
  ///
  /// In en, this message translates to:
  /// **'Reply to {author}'**
  String postThreadReplyToAuthor(String author);

  /// Accessibility label for a comment button on the thread screen. The author placeholder includes a display name or handle.
  ///
  /// In en, this message translates to:
  /// **'Comment on {author}'**
  String postCommentOnAuthor(String author);

  /// Accessibility label for the show-more-replies continuation button on the thread screen. The author placeholder identifies the post being continued.
  ///
  /// In en, this message translates to:
  /// **'Show more replies to {author}'**
  String postThreadShowMoreRepliesForAuthor(String author);

  /// Accessibility label for the continue-thread button on the thread screen. The author placeholder identifies the post being continued.
  ///
  /// In en, this message translates to:
  /// **'Continue thread from {author}'**
  String postThreadContinueThreadFromAuthor(String author);

  /// Comment-section sort option for oldest-first comment ordering.
  ///
  /// In en, this message translates to:
  /// **'Oldest'**
  String get postCommentsSortOldest;

  /// Helper text for the oldest-first comment sort option.
  ///
  /// In en, this message translates to:
  /// **'Conversation order'**
  String get postCommentsSortOldestDescription;

  /// Comment-section sort option for newest-first comment ordering.
  ///
  /// In en, this message translates to:
  /// **'Newest'**
  String get postCommentsSortNewest;

  /// Helper text for the newest-first comment sort option.
  ///
  /// In en, this message translates to:
  /// **'Most recent on top'**
  String get postCommentsSortNewestDescription;

  /// Comment-section sort option for follows-based ordering. Until follow ranking exists, this behaves like oldest-first.
  ///
  /// In en, this message translates to:
  /// **'Follows'**
  String get postCommentsSortFollows;

  /// Helper text for the follows-first comment sort option.
  ///
  /// In en, this message translates to:
  /// **'People you follow first'**
  String get postCommentsSortFollowsDescription;

  /// Control label shown under a comment before its replies are loaded.
  ///
  /// In en, this message translates to:
  /// **'View replies'**
  String get postCommentsViewReplies;

  /// Control label shown under a comment before its replies are loaded, including the total reply count.
  ///
  /// In en, this message translates to:
  /// **'Show {count, plural, =1{1 reply} other{{count} replies}}'**
  String postCommentsViewReplyCount(int count);

  /// Control label for loading another page of replies under an expanded comment.
  ///
  /// In en, this message translates to:
  /// **'Load more replies'**
  String get postCommentsLoadMoreReplies;

  /// Control label for collapsing an expanded comment reply list.
  ///
  /// In en, this message translates to:
  /// **'Hide replies'**
  String get postCommentsHideReplies;

  /// Message shown when a focused comment/reply link points to an item the AppView has not indexed or can no longer find.
  ///
  /// In en, this message translates to:
  /// **'That reply isn\'t available yet.'**
  String get postCommentsFocusNotFound;

  /// Message shown when a focused comment/reply link does not belong under the route's root post.
  ///
  /// In en, this message translates to:
  /// **'That reply belongs to a different post.'**
  String get postCommentsFocusMismatchedRoot;

  /// Button label that opens the text-only post composer.
  ///
  /// In en, this message translates to:
  /// **'New post'**
  String get postComposeAction;

  /// Inline action that expands truncated post text.
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get postShowMore;

  /// Inline action that collapses expanded post text.
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get postShowLess;

  /// Tooltip and accessibility label for returning a collection to its first item.
  ///
  /// In en, this message translates to:
  /// **'Back to top'**
  String get scrollToTopAction;

  /// Title of the text-only post composer sheet.
  ///
  /// In en, this message translates to:
  /// **'New post'**
  String get postComposeTitle;

  /// Title of the first-use post type explainer.
  ///
  /// In en, this message translates to:
  /// **'What would you like to share?'**
  String get postTypeExplainerTitle;

  /// Why someone would choose a regular post in the first-use explainer.
  ///
  /// In en, this message translates to:
  /// **'Share a quick update, ask a question, or show what’s inspiring you.'**
  String get postTypeExplainerRegularDescription;

  /// Why someone would choose a project post in the first-use explainer.
  ///
  /// In en, this message translates to:
  /// **'Document something you’re making, with details like the craft, pattern, materials, and progress.'**
  String get postTypeExplainerProjectDescription;

  /// Label for the regular-post option in the top-level post-type chooser.
  ///
  /// In en, this message translates to:
  /// **'Regular post'**
  String get postTypeRegularLabel;

  /// Brief description for the regular-post option in the top-level post-type chooser.
  ///
  /// In en, this message translates to:
  /// **'Share a quick update, thought or question.'**
  String get postTypeRegularDescription;

  /// Label for the project-post option in the top-level post-type chooser.
  ///
  /// In en, this message translates to:
  /// **'Project post'**
  String get postTypeProjectLabel;

  /// Brief description for the project-post option in the top-level post-type chooser.
  ///
  /// In en, this message translates to:
  /// **'Add photos and structured project details.'**
  String get postTypeProjectDescription;

  /// No description provided for @projectUpdateLabel.
  ///
  /// In en, this message translates to:
  /// **'Project update'**
  String get projectUpdateLabel;

  /// No description provided for @projectUpdateDescription.
  ///
  /// In en, this message translates to:
  /// **'Share progress on a project you already posted.'**
  String get projectUpdateDescription;

  /// No description provided for @projectSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search your projects'**
  String get projectSearchHint;

  /// No description provided for @projectSearchEmpty.
  ///
  /// In en, this message translates to:
  /// **'No projects match your search.'**
  String get projectSearchEmpty;

  /// No description provided for @projectSearchFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load your projects.'**
  String get projectSearchFailed;

  /// No description provided for @projectLoadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more projects'**
  String get projectLoadMore;

  /// No description provided for @projectUpdateUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This project is unavailable. Open a recent update and try again.'**
  String get projectUpdateUnavailable;

  /// No description provided for @projectUpdatesNewerDetails.
  ///
  /// In en, this message translates to:
  /// **'This project has a newer update.'**
  String get projectUpdatesNewerDetails;

  /// No description provided for @projectKeepDraftDetails.
  ///
  /// In en, this message translates to:
  /// **'Keep draft details'**
  String get projectKeepDraftDetails;

  /// No description provided for @projectLoadLatestDetails.
  ///
  /// In en, this message translates to:
  /// **'Load latest details'**
  String get projectLoadLatestDetails;

  /// No description provided for @projectLinkLabel.
  ///
  /// In en, this message translates to:
  /// **'Link to project'**
  String get projectLinkLabel;

  /// No description provided for @projectLinkLimit.
  ///
  /// In en, this message translates to:
  /// **'You can link up to 10 projects in one post.'**
  String get projectLinkLimit;

  /// No description provided for @projectAlreadyLinked.
  ///
  /// In en, this message translates to:
  /// **'This project is already linked.'**
  String get projectAlreadyLinked;

  /// No description provided for @projectLinkedPost.
  ///
  /// In en, this message translates to:
  /// **'Linked post'**
  String get projectLinkedPost;

  /// No description provided for @projectHistoryNewer.
  ///
  /// In en, this message translates to:
  /// **'Newer posts'**
  String get projectHistoryNewer;

  /// No description provided for @projectHistoryOlder.
  ///
  /// In en, this message translates to:
  /// **'Older posts'**
  String get projectHistoryOlder;

  /// No description provided for @projectHistoryLoadNewer.
  ///
  /// In en, this message translates to:
  /// **'Load newer posts'**
  String get projectHistoryLoadNewer;

  /// No description provided for @projectHistoryLoadOlder.
  ///
  /// In en, this message translates to:
  /// **'Load older posts'**
  String get projectHistoryLoadOlder;

  /// No description provided for @projectHistoryLoadingNewer.
  ///
  /// In en, this message translates to:
  /// **'Loading newer posts…'**
  String get projectHistoryLoadingNewer;

  /// No description provided for @projectHistoryLoadingOlder.
  ///
  /// In en, this message translates to:
  /// **'Loading older posts…'**
  String get projectHistoryLoadingOlder;

  /// No description provided for @projectHistoryFailedNewer.
  ///
  /// In en, this message translates to:
  /// **'Could not load newer posts.'**
  String get projectHistoryFailedNewer;

  /// No description provided for @projectHistoryFailedOlder.
  ///
  /// In en, this message translates to:
  /// **'Could not load older posts.'**
  String get projectHistoryFailedOlder;

  /// No description provided for @projectHistoryContentWarning.
  ///
  /// In en, this message translates to:
  /// **'Content warning'**
  String get projectHistoryContentWarning;

  /// Status badge for a finished project in the project timeline.
  ///
  /// In en, this message translates to:
  /// **'Finished'**
  String get projectHistoryFinishedBadge;

  /// Short status badge for a work in progress in the project timeline.
  ///
  /// In en, this message translates to:
  /// **'WIP'**
  String get projectHistoryWipBadge;

  /// Title of the project composer sheet.
  ///
  /// In en, this message translates to:
  /// **'Project post'**
  String get projectComposerTitle;

  /// No description provided for @projectBlueskyShare.
  ///
  /// In en, this message translates to:
  /// **'Share to Bluesky'**
  String get projectBlueskyShare;

  /// No description provided for @projectBlueskyCaption.
  ///
  /// In en, this message translates to:
  /// **'Bluesky caption'**
  String get projectBlueskyCaption;

  /// No description provided for @projectBlueskyUseCaption.
  ///
  /// In en, this message translates to:
  /// **'Use this caption'**
  String get projectBlueskyUseCaption;

  /// No description provided for @projectBlueskyRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove Bluesky'**
  String get projectBlueskyRemove;

  /// No description provided for @projectBlueskyCount.
  ///
  /// In en, this message translates to:
  /// **'{count} of {limit} characters'**
  String projectBlueskyCount(int count, int limit);

  /// No description provided for @projectBlueskyCaptionTooLong.
  ///
  /// In en, this message translates to:
  /// **'Use at most 300 characters and 3,000 UTF-8 bytes.'**
  String get projectBlueskyCaptionTooLong;

  /// No description provided for @projectBlueskyCardPreview.
  ///
  /// In en, this message translates to:
  /// **'Project card preview'**
  String get projectBlueskyCardPreview;

  /// No description provided for @projectBlueskyCardTitleFallback.
  ///
  /// In en, this message translates to:
  /// **'CraftSky project'**
  String get projectBlueskyCardTitleFallback;

  /// No description provided for @projectBlueskyConsentTitle.
  ///
  /// In en, this message translates to:
  /// **'Allow CraftSky to post to Bluesky?'**
  String get projectBlueskyConsentTitle;

  /// No description provided for @projectBlueskyConsentMessage.
  ///
  /// In en, this message translates to:
  /// **'Approve permission to create a Bluesky post from this account. You’ll return here to publish your project.'**
  String get projectBlueskyConsentMessage;

  /// No description provided for @projectBlueskyAuthorize.
  ///
  /// In en, this message translates to:
  /// **'Continue to authorization'**
  String get projectBlueskyAuthorize;

  /// No description provided for @projectBlueskyConsentCancel.
  ///
  /// In en, this message translates to:
  /// **'Keep CraftSky only'**
  String get projectBlueskyConsentCancel;

  /// No description provided for @projectBlueskyConsentUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Bluesky permission wasn’t granted. You can still publish to CraftSky.'**
  String get projectBlueskyConsentUnavailable;

  /// No description provided for @projectBlueskyConsentGranted.
  ///
  /// In en, this message translates to:
  /// **'Bluesky permission granted. Review your project and choose Post when ready.'**
  String get projectBlueskyConsentGranted;

  /// No description provided for @projectBlueskyConsentRestoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t reopen the project. You can find it in Drafts.'**
  String get projectBlueskyConsentRestoreFailed;

  /// No description provided for @projectBlueskyPosted.
  ///
  /// In en, this message translates to:
  /// **'Posted to CraftSky and Bluesky.'**
  String get projectBlueskyPosted;

  /// No description provided for @projectBlueskyFailed.
  ///
  /// In en, this message translates to:
  /// **'Posted to CraftSky. The Bluesky post failed.'**
  String get projectBlueskyFailed;

  /// No description provided for @projectBlueskyPermissionRequired.
  ///
  /// In en, this message translates to:
  /// **'Posted to CraftSky. The Bluesky post failed because permission is unavailable.'**
  String get projectBlueskyPermissionRequired;

  /// No description provided for @projectBlueskyProjectRestricted.
  ///
  /// In en, this message translates to:
  /// **'Posted to CraftSky. The Bluesky post failed because this project cannot be shared publicly.'**
  String get projectBlueskyProjectRestricted;

  /// No description provided for @projectBlueskyUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Posted to CraftSky. The Bluesky post couldn’t be confirmed.'**
  String get projectBlueskyUnconfirmed;

  /// Button label for advancing to the next project composer page.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get projectComposerNextAction;

  /// Small marker shown beside project composer field labels when the field is required.
  ///
  /// In en, this message translates to:
  /// **'required'**
  String get projectComposerRequiredLabel;

  /// Short helper text shown at the top of the optional details page in the project composer.
  ///
  /// In en, this message translates to:
  /// **'This information is optional but will help others find your project'**
  String get projectComposerOptionalDetailsPrompt;

  /// Label for the optional project-title field in the project composer.
  ///
  /// In en, this message translates to:
  /// **'Project name'**
  String get projectComposerProjectTitleLabel;

  /// No description provided for @projectComposerDurationLabel.
  ///
  /// In en, this message translates to:
  /// **'Duration'**
  String get projectComposerDurationLabel;

  /// No description provided for @projectComposerDurationHint.
  ///
  /// In en, this message translates to:
  /// **'e.g. 2 days or 4 weeks'**
  String get projectComposerDurationHint;

  /// Label above the main project description text field in the project composer.
  ///
  /// In en, this message translates to:
  /// **'Project description'**
  String get projectComposerDescriptionLabel;

  /// Hint text inside the main project description text field in the project composer.
  ///
  /// In en, this message translates to:
  /// **'Tell everyone about your project.'**
  String get projectComposerDescriptionHint;

  /// Label for the project composer craft-type field.
  ///
  /// In en, this message translates to:
  /// **'Primary craft'**
  String get projectComposerCraftTypeLabel;

  /// Label for the project composer status field.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get projectComposerStatusLabel;

  /// Label for the project composer materials field.
  ///
  /// In en, this message translates to:
  /// **'Materials'**
  String get projectComposerMaterialsLabel;

  /// Hint text for the free-text materials entry in the project composer.
  ///
  /// In en, this message translates to:
  /// **'Add material'**
  String get projectComposerMaterialsAddHint;

  /// Button label for adding a typed material in the project composer.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get projectComposerMaterialsAddAction;

  /// Tooltip for moving an existing material into the project composer input for editing.
  ///
  /// In en, this message translates to:
  /// **'Edit material'**
  String get projectComposerMaterialsEditAction;

  /// Tooltip explaining why material edit buttons are disabled while the material input contains text.
  ///
  /// In en, this message translates to:
  /// **'Add or clear the current material first'**
  String get projectComposerMaterialsEditBlockedHint;

  /// Title when leaving project details with uncommitted material input.
  ///
  /// In en, this message translates to:
  /// **'Discard material changes?'**
  String get projectComposerMaterialsDiscardTitle;

  /// Explains that discarding pending material input preserves committed material entries.
  ///
  /// In en, this message translates to:
  /// **'Your current material input won\'t be saved. Materials you\'ve already added will be kept.'**
  String get projectComposerMaterialsDiscardMessage;

  /// Validation error for a project composer material entry that is too long.
  ///
  /// In en, this message translates to:
  /// **'Keep each material to {max} characters or fewer.'**
  String projectComposerMaterialsMaxLengthError(int max);

  /// Small helper label shown by reusable project fields while create is loading and controls are disabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get projectComposerFieldDisabledLabel;

  /// Validation helper shown when a project multi-select field reaches its configured maximum.
  ///
  /// In en, this message translates to:
  /// **'You can choose up to {maxSelected}.'**
  String projectComposerMultiSelectMaxSelectedError(int maxSelected);

  /// Label for the project composer colours field.
  ///
  /// In en, this message translates to:
  /// **'Colours'**
  String get projectComposerColoursLabel;

  /// Placeholder text for searching known colour options in the project composer.
  ///
  /// In en, this message translates to:
  /// **'Search colours'**
  String get projectComposerColoursSearchHint;

  /// Label for the project composer design-tags field.
  ///
  /// In en, this message translates to:
  /// **'Design'**
  String get projectComposerDesignTagsLabel;

  /// Placeholder text for searching known design-tag options in the project composer.
  ///
  /// In en, this message translates to:
  /// **'Search designs'**
  String get projectComposerDesignTagsSearchHint;

  /// Action that reveals optional project pattern fields in the project composer.
  ///
  /// In en, this message translates to:
  /// **'Add pattern'**
  String get projectComposerAddPatternAction;

  /// Disclosure label for the optional pattern section in the project composer.
  ///
  /// In en, this message translates to:
  /// **'Pattern'**
  String get projectComposerPatternSectionLabel;

  /// Section title shown above optional pattern details after a pattern tag or name is entered.
  ///
  /// In en, this message translates to:
  /// **'Pattern info'**
  String get projectComposerPatternInfoSectionLabel;

  /// Disclosure label for optional craft-specific project detail fields.
  ///
  /// In en, this message translates to:
  /// **'More project details'**
  String get projectComposerMoreDetailsLabel;

  /// Title of the optional pattern details action and page.
  ///
  /// In en, this message translates to:
  /// **'Pattern details'**
  String get projectComposerPatternDetailsTitle;

  /// Description shown when no optional pattern details have been added.
  ///
  /// In en, this message translates to:
  /// **'Add patterns and their details'**
  String get projectComposerPatternDetailsDescription;

  /// No description provided for @projectComposerPatternOrDraftTitle.
  ///
  /// In en, this message translates to:
  /// **'Pattern or draft'**
  String get projectComposerPatternOrDraftTitle;

  /// No description provided for @projectComposerPatternOrDraftDescription.
  ///
  /// In en, this message translates to:
  /// **'Add patterns or weaving drafts'**
  String get projectComposerPatternOrDraftDescription;

  /// No description provided for @projectComposerPatternOrDraftName.
  ///
  /// In en, this message translates to:
  /// **'Pattern or draft name'**
  String get projectComposerPatternOrDraftName;

  /// No description provided for @projectComposerPatternOrTemplateTitle.
  ///
  /// In en, this message translates to:
  /// **'Pattern or template'**
  String get projectComposerPatternOrTemplateTitle;

  /// No description provided for @projectComposerPatternOrTemplateDescription.
  ///
  /// In en, this message translates to:
  /// **'Add patterns or felting templates'**
  String get projectComposerPatternOrTemplateDescription;

  /// No description provided for @projectComposerPatternOrTemplateName.
  ///
  /// In en, this message translates to:
  /// **'Pattern or template name'**
  String get projectComposerPatternOrTemplateName;

  /// Title of the common optional project metadata action and page.
  ///
  /// In en, this message translates to:
  /// **'Materials and style'**
  String get projectComposerCommonDetailsTitle;

  /// Description shown when no materials or style details have been added.
  ///
  /// In en, this message translates to:
  /// **'Help others discover projects like yours'**
  String get projectComposerCommonDetailsDescription;

  /// Title of the selected craft's optional detail action and page.
  ///
  /// In en, this message translates to:
  /// **'{craft} details'**
  String projectComposerCraftDetailsTitle(String craft);

  /// Title of the project composer craft details action when the craft name is unavailable.
  ///
  /// In en, this message translates to:
  /// **'Craft details'**
  String get projectComposerGenericCraftDetailsTitle;

  /// Description shown when no craft-specific details have been added.
  ///
  /// In en, this message translates to:
  /// **'Add other crafts and details about what you made'**
  String get projectComposerCraftDetailsDescription;

  /// Description for the craft details action when only additional crafts can be added.
  ///
  /// In en, this message translates to:
  /// **'Add other crafts used in this project'**
  String get projectComposerAdditionalCraftsDescription;

  /// Summary count for a populated optional project detail group.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 detail added} other{{count} details added}}'**
  String projectComposerDetailsAdded(int count);

  /// Notice shown after changing craft type clears populated craft-specific details.
  ///
  /// In en, this message translates to:
  /// **'Craft details cleared.'**
  String get projectComposerCraftCleared;

  /// Notice shown after removing a pattern name clears populated pattern details.
  ///
  /// In en, this message translates to:
  /// **'Pattern details cleared.'**
  String get projectComposerPatternCleared;

  /// Empty-state text shown in the craft-specific project details section before a craft type is selected.
  ///
  /// In en, this message translates to:
  /// **'Select Craft Type'**
  String get projectComposerSelectCraftTypeEmptyState;

  /// Label for the sewing project-type field in project details.
  ///
  /// In en, this message translates to:
  /// **'Project type'**
  String get projectComposerSewingProjectTypeLabel;

  /// Label for the craft-specific project subtype field in project details.
  ///
  /// In en, this message translates to:
  /// **'Project subtype'**
  String get projectComposerProjectSubtypeLabel;

  /// Label for the sewing size-made detail field.
  ///
  /// In en, this message translates to:
  /// **'Size made'**
  String get projectComposerSizeMadeLabel;

  /// Placeholder text for the sewing size-made detail field.
  ///
  /// In en, this message translates to:
  /// **'e.g. Medium or custom measurements'**
  String get projectComposerSizeMadeHint;

  /// Label for the sewing fit-notes detail field.
  ///
  /// In en, this message translates to:
  /// **'Fit notes'**
  String get projectComposerFitNotesLabel;

  /// Placeholder text for the sewing fit-notes detail field.
  ///
  /// In en, this message translates to:
  /// **'Add fit notes'**
  String get projectComposerFitNotesHint;

  /// Label for the knitting project-type field in project details.
  ///
  /// In en, this message translates to:
  /// **'Project type'**
  String get projectComposerKnittingProjectTypeLabel;

  /// Label for the crochet project-type field in project details.
  ///
  /// In en, this message translates to:
  /// **'Project type'**
  String get projectComposerCrochetProjectTypeLabel;

  /// Label for the quilting project-type field in project details.
  ///
  /// In en, this message translates to:
  /// **'Project type'**
  String get projectComposerQuiltingProjectTypeLabel;

  /// Label for yarn-weight detail fields.
  ///
  /// In en, this message translates to:
  /// **'Yarn weight'**
  String get projectComposerYarnWeightLabel;

  /// No description provided for @projectComposerNeedleSizesLabel.
  ///
  /// In en, this message translates to:
  /// **'Needle sizes'**
  String get projectComposerNeedleSizesLabel;

  /// Label for the knitting needle-size detail field.
  ///
  /// In en, this message translates to:
  /// **'Needle size'**
  String get projectComposerNeedleSizeLabel;

  /// No description provided for @projectComposerHookSizesLabel.
  ///
  /// In en, this message translates to:
  /// **'Hook sizes'**
  String get projectComposerHookSizesLabel;

  /// Label for the crochet hook-size detail field.
  ///
  /// In en, this message translates to:
  /// **'Hook size'**
  String get projectComposerHookSizeLabel;

  /// Label for gauge stitches input in project details.
  ///
  /// In en, this message translates to:
  /// **'Gauge stitches'**
  String get projectComposerGaugeStitchesLabel;

  /// Placeholder text for gauge stitch count fields.
  ///
  /// In en, this message translates to:
  /// **'Stitches'**
  String get projectComposerGaugeStitchesHint;

  /// Label for optional gauge rows input in project details.
  ///
  /// In en, this message translates to:
  /// **'Gauge rows'**
  String get projectComposerGaugeRowsLabel;

  /// Placeholder text for optional gauge row count fields.
  ///
  /// In en, this message translates to:
  /// **'Rows'**
  String get projectComposerGaugeRowsHint;

  /// Label for gauge measurement input in project details.
  ///
  /// In en, this message translates to:
  /// **'Gauge measurement'**
  String get projectComposerGaugeMeasurementLabel;

  /// Placeholder text for gauge measurement fields.
  ///
  /// In en, this message translates to:
  /// **'Measurement'**
  String get projectComposerGaugeMeasurementHint;

  /// Label for gauge unit selection in project details.
  ///
  /// In en, this message translates to:
  /// **'Gauge unit'**
  String get projectComposerGaugeUnitLabel;

  /// Label for the knitting size-made detail field.
  ///
  /// In en, this message translates to:
  /// **'Size made'**
  String get projectComposerKnittingSizeMadeLabel;

  /// Placeholder text for the knitting size-made detail field.
  ///
  /// In en, this message translates to:
  /// **'Add size made'**
  String get projectComposerKnittingSizeMadeHint;

  /// Label for finished-size detail fields.
  ///
  /// In en, this message translates to:
  /// **'Finished size'**
  String get projectComposerFinishedSizeLabel;

  /// Placeholder text for finished-size detail fields.
  ///
  /// In en, this message translates to:
  /// **'Add finished size'**
  String get projectComposerFinishedSizeHint;

  /// Label for the quilting size detail field.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get projectComposerSizeLabel;

  /// Label for the quilting piecing-technique detail field.
  ///
  /// In en, this message translates to:
  /// **'Piecing technique'**
  String get projectComposerPiecingTechniqueLabel;

  /// Label for the quilting method detail field.
  ///
  /// In en, this message translates to:
  /// **'Quilting method'**
  String get projectComposerQuiltingMethodLabel;

  /// Validation error shown when submitting a project post without body text.
  ///
  /// In en, this message translates to:
  /// **'Add body text.'**
  String get projectComposerBodyRequiredError;

  /// Validation error shown when submitting a project post without selecting a craft type.
  ///
  /// In en, this message translates to:
  /// **'Choose a craft type.'**
  String get projectComposerCraftRequiredError;

  /// Validation error shown when submitting a project post without selecting a status.
  ///
  /// In en, this message translates to:
  /// **'Choose a status.'**
  String get projectComposerStatusRequiredError;

  /// Validation error shown when submitting a project post without a photo.
  ///
  /// In en, this message translates to:
  /// **'Add at least one photo.'**
  String get projectComposerPhotoRequiredError;

  /// Validation error shown when gauge values are partial, missing a unit, or not positive whole numbers.
  ///
  /// In en, this message translates to:
  /// **'Complete the gauge or clear it.'**
  String get projectComposerGaugeInvalidError;

  /// No description provided for @projectComposerAddDetailEntry.
  ///
  /// In en, this message translates to:
  /// **'Add entry'**
  String get projectComposerAddDetailEntry;

  /// No description provided for @projectComposerRemoveDetailEntry.
  ///
  /// In en, this message translates to:
  /// **'Remove entry'**
  String get projectComposerRemoveDetailEntry;

  /// No description provided for @projectComposerInvalidCraftDetails.
  ///
  /// In en, this message translates to:
  /// **'Check the measurements and complete any added entries.'**
  String get projectComposerInvalidCraftDetails;

  /// No description provided for @projectComposerAddPattern.
  ///
  /// In en, this message translates to:
  /// **'Add another pattern'**
  String get projectComposerAddPattern;

  /// No description provided for @projectComposerRemovePattern.
  ///
  /// In en, this message translates to:
  /// **'Remove pattern'**
  String get projectComposerRemovePattern;

  /// No description provided for @projectComposerPatternNumber.
  ///
  /// In en, this message translates to:
  /// **'Pattern {number}'**
  String projectComposerPatternNumber(int number);

  /// No description provided for @projectComposerDyedItemLabel.
  ///
  /// In en, this message translates to:
  /// **'What did you dye?'**
  String get projectComposerDyedItemLabel;

  /// No description provided for @projectComposerCustomSubtypeLabel.
  ///
  /// In en, this message translates to:
  /// **'What did you make?'**
  String get projectComposerCustomSubtypeLabel;

  /// Label for the optional pattern name field in the project composer.
  ///
  /// In en, this message translates to:
  /// **'Pattern name'**
  String get projectComposerPatternNameLabel;

  /// Placeholder text for the optional pattern-name field in the project composer.
  ///
  /// In en, this message translates to:
  /// **'#PatternName'**
  String get projectComposerPatternNameHint;

  /// Label for the optional pattern URL field in the project composer.
  ///
  /// In en, this message translates to:
  /// **'Link'**
  String get projectComposerPatternUrlLabel;

  /// Shown below an invalid optional pattern link.
  ///
  /// In en, this message translates to:
  /// **'Enter a full link such as https://example.com/pattern, or leave this field blank.'**
  String get projectComposerPatternLinkInvalid;

  /// Shown when a project cannot be posted because a pattern link is invalid.
  ///
  /// In en, this message translates to:
  /// **'Check the link in pattern {number}. Enter a full link such as https://example.com/pattern, or leave it blank.'**
  String projectComposerPatternLinkInvalidAt(int number);

  /// Placeholder text for the optional pattern URL field in the project composer.
  ///
  /// In en, this message translates to:
  /// **'https://example.com/pattern'**
  String get projectComposerPatternUrlHint;

  /// Label for the optional pattern difficulty field in the project composer.
  ///
  /// In en, this message translates to:
  /// **'Difficulty'**
  String get projectComposerPatternDifficultyLabel;

  /// Title for the switch that marks a project pattern as drafted by the post author.
  ///
  /// In en, this message translates to:
  /// **'Self-drafted pattern'**
  String get projectComposerPatternSelfDraftedTitle;

  /// Description for the self-drafted pattern switch.
  ///
  /// In en, this message translates to:
  /// **'I drafted this pattern'**
  String get projectComposerPatternSelfDraftedDescription;

  /// Metadata label shown on a project card for a pattern drafted by the post author.
  ///
  /// In en, this message translates to:
  /// **'Self-drafted'**
  String get projectPatternSelfDraftedLabel;

  /// Label for the optional pattern designer field in the project composer.
  ///
  /// In en, this message translates to:
  /// **'Designer'**
  String get projectComposerPatternDesignerLabel;

  /// Placeholder text for the optional pattern designer field in the project composer.
  ///
  /// In en, this message translates to:
  /// **'Add or @mention pattern designer'**
  String get projectComposerPatternDesignerHint;

  /// Label for the optional pattern publisher field in the project composer.
  ///
  /// In en, this message translates to:
  /// **'Publisher'**
  String get projectComposerPatternPublisherLabel;

  /// Placeholder text for the optional pattern publisher field in the project composer.
  ///
  /// In en, this message translates to:
  /// **'Add or @mention pattern publisher'**
  String get projectComposerPatternPublisherHint;

  /// Text box label when composing a quote post.
  ///
  /// In en, this message translates to:
  /// **'Your thoughts'**
  String get postComposeQuoteLabel;

  /// Text box placeholder when composing a quote post.
  ///
  /// In en, this message translates to:
  /// **'Add your thoughts about this post…'**
  String get postComposeQuoteHint;

  /// Label above the text field in the text-only post composer.
  ///
  /// In en, this message translates to:
  /// **'What would you like to share?'**
  String get postComposeHint;

  /// Dismisses the keyboard in the post composer without publishing.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get postComposeDone;

  /// Hint text inside the main post composer text field.
  ///
  /// In en, this message translates to:
  /// **'Share what you\'re making, learning, or thinking...'**
  String get postComposeBodyHint;

  /// Second paragraph of the placeholder in regular and project post body fields.
  ///
  /// In en, this message translates to:
  /// **'You can @mention people, use #hashtags or add https://links.com.'**
  String get composerBodyInputHelp;

  /// Small marker shown beside required text fields in the regular post composer.
  ///
  /// In en, this message translates to:
  /// **'required'**
  String get postComposeRequiredLabel;

  /// Validation error shown after submitting a regular post without body text.
  ///
  /// In en, this message translates to:
  /// **'Add something to your post.'**
  String get postComposeBodyRequiredError;

  /// Title for the sponsorship disclosure switch in top-level post composers.
  ///
  /// In en, this message translates to:
  /// **'Sponsored'**
  String get postSponsoredToggleTitle;

  /// Description for the sponsorship disclosure switch.
  ///
  /// In en, this message translates to:
  /// **'This post includes sponsorship or other commercial consideration'**
  String get postSponsoredToggleDescription;

  /// Accessible disclosure label shown on sponsored full post cards and quote previews.
  ///
  /// In en, this message translates to:
  /// **'Sponsored'**
  String get postSponsoredLabel;

  /// Tooltip explaining what the Sponsored disclosure means.
  ///
  /// In en, this message translates to:
  /// **'The creator marked this post as sponsored because they received money, products, or another benefit.'**
  String get postSponsoredExplanation;

  /// Title of the reply composer sheet.
  ///
  /// In en, this message translates to:
  /// **'Reply'**
  String get postComposeReplyTitle;

  /// Title of the composer when commenting directly on a root post.
  ///
  /// In en, this message translates to:
  /// **'Comment'**
  String get postComposeCommentTitle;

  /// Label above the text field in reply mode.
  ///
  /// In en, this message translates to:
  /// **'Write your reply'**
  String get postComposeReplyHint;

  /// Label above the text field when commenting directly on a root post.
  ///
  /// In en, this message translates to:
  /// **'Write your comment'**
  String get postComposeCommentHint;

  /// Submit button label in the text-only post composer.
  ///
  /// In en, this message translates to:
  /// **'Post'**
  String get postComposeSubmit;

  /// Submit button label in reply mode.
  ///
  /// In en, this message translates to:
  /// **'Reply'**
  String get postComposeReplySubmit;

  /// Submit button label when commenting directly on a root post.
  ///
  /// In en, this message translates to:
  /// **'Comment'**
  String get postComposeCommentSubmit;

  /// Validation error when text exceeds the character or encoded-size limit.
  ///
  /// In en, this message translates to:
  /// **'This text is too long. Please shorten it.'**
  String get textInputTooLong;

  /// Validation error shown when the text-only post composer exceeds the post text limit.
  ///
  /// In en, this message translates to:
  /// **'Posts must be 2000 characters or fewer'**
  String get postComposeTooLong;

  /// Snackbar shown after successfully creating a post.
  ///
  /// In en, this message translates to:
  /// **'Posted.'**
  String get postCreateSuccess;

  /// Identifies the photo in display order that failed to upload.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t upload photo {number}. Try posting again or replace this photo.'**
  String postPhotoUploadFailed(int number);

  /// Shown when a composer image upload times out.
  ///
  /// In en, this message translates to:
  /// **'An image took too long to upload. Please try again.'**
  String get postImageUploadTimeout;

  /// Snackbar shown when creating a post fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t post.'**
  String get postCreateError;

  /// Title of the confirm-discard dialog shown when leaving the post composer with unsaved edits.
  ///
  /// In en, this message translates to:
  /// **'Discard draft?'**
  String get postComposeDiscardTitle;

  /// Body of the confirm-discard dialog shown when leaving the post composer with unsaved edits.
  ///
  /// In en, this message translates to:
  /// **'Your draft won\'t be saved.'**
  String get postComposeDiscardMessage;

  /// Confirm action in the post-composer confirm-discard dialog — closes the composer without saving.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get postComposeDiscardConfirm;

  /// Cancel action in the post-composer confirm-discard dialog — returns the user to the composer.
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get postComposeDiscardCancel;

  /// Snackbar error shown when the post composer image limit is reached.
  ///
  /// In en, this message translates to:
  /// **'You can add up to {maxImages} images'**
  String postComposeImageLimitError(int maxImages);

  /// Snackbar error shown when one or more selected composer images use an unsupported format.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Unsupported image type} other{{count} unsupported images}}'**
  String postComposeUnsupportedImagesError(int count);

  /// Snackbar error shown when the image picker cannot be opened.
  ///
  /// In en, this message translates to:
  /// **'Could not open image picker'**
  String get postComposeImagePickerError;

  /// Title of the confirm dialog shown before posting images that are missing alt text.
  ///
  /// In en, this message translates to:
  /// **'Some images do not have alt text'**
  String get postComposeMissingAltTitle;

  /// Body of the confirm dialog shown before posting images that are missing alt text.
  ///
  /// In en, this message translates to:
  /// **'Do you wish to post anyway?'**
  String get postComposeMissingAltMessage;

  /// Confirm button label for posting despite missing image alt text.
  ///
  /// In en, this message translates to:
  /// **'Post anyway'**
  String get postComposeMissingAltConfirm;

  /// Cancel button label for returning to the composer to add image alt text.
  ///
  /// In en, this message translates to:
  /// **'Go back'**
  String get postComposeMissingAltCancel;

  /// Heading above the empty composer media attachment picker.
  ///
  /// In en, this message translates to:
  /// **'Media'**
  String get postComposeMediaTitle;

  /// Heading above the post composer photo attachment controls.
  ///
  /// In en, this message translates to:
  /// **'Photos'**
  String get postComposePhotosTitle;

  /// Alt-text completion status shown before any composer photos are attached.
  ///
  /// In en, this message translates to:
  /// **'0 described'**
  String get postComposeNoImagesDescribed;

  /// Alt-text completion status for attached composer photos.
  ///
  /// In en, this message translates to:
  /// **'{describedCount} / {imageCount} described'**
  String postComposeImagesDescribed(int describedCount, int imageCount);

  /// Helper below an empty multi-photo composer picker.
  ///
  /// In en, this message translates to:
  /// **'Choose up to {maxImages} photos'**
  String postComposeChoosePhotosHelper(int maxImages);

  /// Helper text under the photo heading before photos are attached.
  ///
  /// In en, this message translates to:
  /// **'{maxImages, plural, =1{One photo} other{Up to {maxImages} photos}}'**
  String postComposePhotosLimitHelper(int maxImages);

  /// Helper text under the photo heading once photos are attached.
  ///
  /// In en, this message translates to:
  /// **'{imageCount}/{maxImages} · drag to reorder · first is the cover'**
  String postComposePhotosReorderHelper(int imageCount, int maxImages);

  /// Tooltip for moving an attached composer image earlier in the order.
  ///
  /// In en, this message translates to:
  /// **'Move image up'**
  String get postComposeMoveImageUp;

  /// Tooltip for moving an attached composer image later in the order.
  ///
  /// In en, this message translates to:
  /// **'Move image down'**
  String get postComposeMoveImageDown;

  /// Tooltip for removing an attached composer image.
  ///
  /// In en, this message translates to:
  /// **'Remove image'**
  String get postComposeRemoveImage;

  /// Tooltip for the composer image drag handle.
  ///
  /// In en, this message translates to:
  /// **'Drag to reorder'**
  String get postComposeDragToReorder;

  /// Uppercase label above an attached image alt-text field.
  ///
  /// In en, this message translates to:
  /// **'ALT TEXT'**
  String get postComposeAltTextLabel;

  /// Hint text inside an attached image alt-text field.
  ///
  /// In en, this message translates to:
  /// **'Describe the image for someone who cannot see it, including the craft, materials, colors, and important details.'**
  String get postComposeAltTextHint;

  /// Status text shown beside an image alt-text field once alt text is present.
  ///
  /// In en, this message translates to:
  /// **'Described'**
  String get postComposeImageDescribed;

  /// Status text shown beside an image alt-text field when alt text is missing.
  ///
  /// In en, this message translates to:
  /// **'Help screen readers'**
  String get postComposeImageNeedsAltText;

  /// Label on the composer card for adding the first photo.
  ///
  /// In en, this message translates to:
  /// **'Add a photo'**
  String get postComposeAddPhoto;

  /// Label on a video-capable empty composer attachment card.
  ///
  /// In en, this message translates to:
  /// **'Add photos or a video'**
  String get postComposeAddPhotosOrVideo;

  /// Media options shown by a video-capable composer.
  ///
  /// In en, this message translates to:
  /// **'Choose up to 8 photos or a video.'**
  String get postComposePhotosOrVideoHelper;

  /// Photo choice in the composer media picker.
  ///
  /// In en, this message translates to:
  /// **'Choose photos'**
  String get postComposeChoosePhotos;

  /// Camera choice in an image source picker.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get postComposeTakePhoto;

  /// Small limit text under the camera option in the post media picker.
  ///
  /// In en, this message translates to:
  /// **'1 photo · up to {megabytes} MB'**
  String postComposeCameraLimits(int megabytes);

  /// Small count and source-file size limits under the photo picker option.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 photo} other{Up to {count} photos}} · {megabytes} MB each'**
  String postComposePhotoPickerLimits(int count, int megabytes);

  /// Small format, duration and source-file size limits under the video picker option.
  ///
  /// In en, this message translates to:
  /// **'MP4 or MOV · up to {minutes} min · {megabytes} MB'**
  String postComposeVideoPickerLimits(int minutes, int megabytes);

  /// Existing-video choice in the composer media picker.
  ///
  /// In en, this message translates to:
  /// **'Choose a video'**
  String get postComposeChooseVideo;

  /// Heading above an attached composer video.
  ///
  /// In en, this message translates to:
  /// **'Selected video'**
  String get postComposeVideoSelected;

  /// Action for replacing an attached composer video.
  ///
  /// In en, this message translates to:
  /// **'Replace video'**
  String get postComposeReplaceVideo;

  /// Action for removing an attached composer video.
  ///
  /// In en, this message translates to:
  /// **'Remove video'**
  String get postComposeRemoveVideo;

  /// Hint inside the attached video alt-text field.
  ///
  /// In en, this message translates to:
  /// **'Describe the video for someone who cannot see it, including the craft, movement, materials, colors, and important details.'**
  String get postComposeVideoAltHint;

  /// Video publication upload stage.
  ///
  /// In en, this message translates to:
  /// **'Uploading video'**
  String get postVideoUploading;

  /// Video publication processing stage.
  ///
  /// In en, this message translates to:
  /// **'Processing video'**
  String get postVideoProcessing;

  /// Final video post publication stage.
  ///
  /// In en, this message translates to:
  /// **'Publishing post'**
  String get postVideoPublishing;

  /// Cancels an active video upload or processing attempt.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get postVideoCancel;

  /// Fallback shown when a native video cannot be played.
  ///
  /// In en, this message translates to:
  /// **'Video is unavailable. Try again later.'**
  String get postVideoUnavailable;

  /// Actionable video upload failure for an unverified account email.
  ///
  /// In en, this message translates to:
  /// **'Verify your email with your account provider before uploading video.'**
  String get postVideoEmailUnverified;

  /// Actionable video upload failure when daily quota is exhausted.
  ///
  /// In en, this message translates to:
  /// **'You\'ve reached your daily video limit. Try again after it resets.'**
  String get postVideoQuotaExhausted;

  /// Remaining daily video upload count shown when quota is constrained.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No videos remaining today} =1{1 video remaining today} other{{count} videos remaining today}}'**
  String postVideoRemainingVideos(int count);

  /// Remaining daily video upload bytes shown when quota is constrained.
  ///
  /// In en, this message translates to:
  /// **'{count} bytes remaining today'**
  String postVideoRemainingBytes(int count);

  /// Remaining daily video count and bytes shown when both quotas are available and constrained.
  ///
  /// In en, this message translates to:
  /// **'{videos, plural, =0{No videos} =1{1 video} other{{videos} videos}} and {bytes} bytes remaining today'**
  String postVideoRemainingQuota(int videos, int bytes);

  /// Actionable video upload failure for an unsupported provider.
  ///
  /// In en, this message translates to:
  /// **'Your account provider doesn\'t support video uploads yet.'**
  String get postVideoProviderUnsupported;

  /// Shown when a selected video exceeds the source file size limit.
  ///
  /// In en, this message translates to:
  /// **'This video is too large. Videos must be 300 MB or smaller. Choose a smaller file or export a smaller copy.'**
  String get postVideoSourceTooLarge;

  /// Shown when a selected video exceeds the duration limit.
  ///
  /// In en, this message translates to:
  /// **'This video is too long. Videos must be ten minutes or shorter. Trim it and try again.'**
  String get postVideoSourceTooLong;

  /// Shown when the selected video's file header is not a supported container.
  ///
  /// In en, this message translates to:
  /// **'This video format isn\'t supported. Choose an MP4 or MOV file.'**
  String get postVideoSourceUnsupported;

  /// Safe fallback when video selection or metadata preparation fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t add this video. Try again, or choose another MP4 or MOV file.'**
  String get postVideoSelectionFailed;

  /// Actionable failure for service-side video validation.
  ///
  /// In en, this message translates to:
  /// **'The video service couldn\'t accept this video. Check its size and duration, then try another file.'**
  String get postVideoValidationFailed;

  /// Video selection is unavailable because the backend has video uploads disabled.
  ///
  /// In en, this message translates to:
  /// **'Video uploads aren’t available right now. You can still add photos.'**
  String get postVideoUploadsUnavailable;

  /// No processed video rendition fits the account provider blob limit.
  ///
  /// In en, this message translates to:
  /// **'The processed video exceeds your account provider’s upload limit. Choose a shorter video or reduce its size. Your draft is safe.'**
  String get postVideoProviderSizeLimit;

  /// PDS upload timed out after successful video encoding.
  ///
  /// In en, this message translates to:
  /// **'The video was processed, but saving it to your account timed out. Your draft is safe. Please try posting again.'**
  String get postVideoUploadTimedOut;

  /// Actionable failure for video processing.
  ///
  /// In en, this message translates to:
  /// **'The video couldn\'t be processed. Retry or choose another video.'**
  String get postVideoProcessingFailed;

  /// Safe retryable fallback for video publication failures.
  ///
  /// In en, this message translates to:
  /// **'The video couldn\'t be published. Check your connection and retry.'**
  String get postVideoRetryableFailure;

  /// Tooltip for selecting a native video's caption track.
  ///
  /// In en, this message translates to:
  /// **'Captions'**
  String get postVideoCaptions;

  /// Action that disables native video captions.
  ///
  /// In en, this message translates to:
  /// **'Captions off'**
  String get postVideoCaptionsOff;

  /// Accessible label on a static video thumbnail in quoted and saved post summaries.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get postVideoPreviewLabel;

  /// Tooltip for playing a native video.
  ///
  /// In en, this message translates to:
  /// **'Play video'**
  String get nativeVideoPlay;

  /// Tooltip for pausing a native video.
  ///
  /// In en, this message translates to:
  /// **'Pause video'**
  String get nativeVideoPause;

  /// Tooltip for replaying a completed native video.
  ///
  /// In en, this message translates to:
  /// **'Replay video'**
  String get nativeVideoReplay;

  /// Tooltip for muting a native video.
  ///
  /// In en, this message translates to:
  /// **'Mute video'**
  String get nativeVideoMute;

  /// Tooltip for unmuting a native video.
  ///
  /// In en, this message translates to:
  /// **'Unmute video'**
  String get nativeVideoUnmute;

  /// Tooltip for opening a native video in full screen.
  ///
  /// In en, this message translates to:
  /// **'Enter full screen'**
  String get nativeVideoEnterFullscreen;

  /// Tooltip for returning a native video from full screen.
  ///
  /// In en, this message translates to:
  /// **'Exit full screen'**
  String get nativeVideoExitFullscreen;

  /// Explains that an attached video will be public and stored with its public post.
  ///
  /// In en, this message translates to:
  /// **'Published videos are public and stored with your post on your account provider.'**
  String get postComposeVideoPublicNotice;

  /// Label on the composer card for adding another photo.
  ///
  /// In en, this message translates to:
  /// **'Add another photo'**
  String get postComposeAddAnotherPhoto;

  /// Subtitle on the add-photo card showing how many more photos can be attached.
  ///
  /// In en, this message translates to:
  /// **'Up to {remainingCount} more'**
  String postComposePhotosRemaining(int remainingCount);

  /// Status shown while a composer image file is being read.
  ///
  /// In en, this message translates to:
  /// **'Reading image'**
  String get postComposeReadingImage;

  /// Status shown while a composer image is being resized or encoded.
  ///
  /// In en, this message translates to:
  /// **'Preparing image'**
  String get postComposePreparingImage;

  /// Status shown while a composer image is uploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading image'**
  String get postComposeUploadingImage;

  /// Status shown after a composer image upload succeeds.
  ///
  /// In en, this message translates to:
  /// **'Uploaded'**
  String get postComposeUploadedImage;

  /// Status shown after a composer image upload fails.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get postComposeImageFailed;

  /// Overlay label shown while the server is finalizing a composer image upload.
  ///
  /// In en, this message translates to:
  /// **'Processing'**
  String get postComposeProcessingImage;

  /// Overlay label showing composer image upload progress percentage.
  ///
  /// In en, this message translates to:
  /// **'Uploading {percent}%'**
  String postComposeUploadingProgress(int percent);

  /// Tooltip for liking a post.
  ///
  /// In en, this message translates to:
  /// **'Like'**
  String get postLikeAction;

  /// Tooltip for removing a like from a post.
  ///
  /// In en, this message translates to:
  /// **'Unlike'**
  String get postUnlikeAction;

  /// Snackbar shown when liking or unliking a post fails and the previous state is restored.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t update like.'**
  String get postLikeError;

  /// Tooltip and optional label for replying to a post.
  ///
  /// In en, this message translates to:
  /// **'Reply'**
  String get postReplyAction;

  /// Tooltip for reposting a post.
  ///
  /// In en, this message translates to:
  /// **'Repost'**
  String get postRepostAction;

  /// Tooltip for removing a repost.
  ///
  /// In en, this message translates to:
  /// **'Unrepost'**
  String get postUnrepostAction;

  /// Error feedback shown when reposting or removing a repost fails and the previous state is restored.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t update repost.'**
  String get postRepostError;

  /// Menu label for creating a quote post.
  ///
  /// In en, this message translates to:
  /// **'Quote'**
  String get postQuoteAction;

  /// Tooltip for opening repost and quote actions for a post.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get postShareAction;

  /// Subtle provenance label for a post created by the Instagram historical importer. It does not imply account ownership verification.
  ///
  /// In en, this message translates to:
  /// **'Imported from Instagram'**
  String get postImportedFromInstagram;

  /// Timeline attribution shown above a post when a followed account reposted it.
  ///
  /// In en, this message translates to:
  /// **'Reposted by {name}'**
  String postRepostedBy(String name);

  /// Placeholder shown when a quoted post is hidden by moderation or policy.
  ///
  /// In en, this message translates to:
  /// **'Quoted post hidden'**
  String get postQuoteHidden;

  /// Placeholder shown when a quoted post is missing, deleted, or unavailable.
  ///
  /// In en, this message translates to:
  /// **'Quoted post unavailable'**
  String get postQuoteUnavailable;

  /// Tooltip and menu label for deleting a post.
  ///
  /// In en, this message translates to:
  /// **'Delete post'**
  String get postDeleteAction;

  /// Menu label for reporting a post.
  ///
  /// In en, this message translates to:
  /// **'Report post'**
  String get postReportAction;

  /// Menu and sheet title for reporting a top-level comment.
  ///
  /// In en, this message translates to:
  /// **'Report comment'**
  String get commentReportAction;

  /// Menu and sheet title for reporting a nested reply.
  ///
  /// In en, this message translates to:
  /// **'Report reply'**
  String get replyReportAction;

  /// Menu label for pinning an eligible post to its owner's profile.
  ///
  /// In en, this message translates to:
  /// **'Pin post'**
  String get postPinAction;

  /// Menu label for removing the current profile pin.
  ///
  /// In en, this message translates to:
  /// **'Unpin post'**
  String get postUnpinAction;

  /// Non-interactive profile-card attribution identifying the visible pinned post.
  ///
  /// In en, this message translates to:
  /// **'Pinned post'**
  String get postPinnedAnnotation;

  /// Confirmation shown after a post is pinned.
  ///
  /// In en, this message translates to:
  /// **'Post pinned'**
  String get postPinSuccess;

  /// Confirmation shown after a post is unpinned.
  ///
  /// In en, this message translates to:
  /// **'Post unpinned'**
  String get postUnpinSuccess;

  /// Retry message shown when pinning a post fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t pin post. Try again.'**
  String get postPinError;

  /// Retry message shown when unpinning a post fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t unpin post. Try again.'**
  String get postUnpinError;

  /// Tooltip for opening a post, comment, or reply context menu when no destructive action label applies.
  ///
  /// In en, this message translates to:
  /// **'More actions'**
  String get postMoreActions;

  /// Menu label for deleting a comment.
  ///
  /// In en, this message translates to:
  /// **'Delete comment'**
  String get commentDeleteAction;

  /// Menu label for deleting a reply.
  ///
  /// In en, this message translates to:
  /// **'Delete reply'**
  String get replyDeleteAction;

  /// Title of the delete-post confirmation dialog.
  ///
  /// In en, this message translates to:
  /// **'Delete post?'**
  String get postDeleteTitle;

  /// Title of the delete-comment confirmation dialog.
  ///
  /// In en, this message translates to:
  /// **'Delete comment?'**
  String get commentDeleteTitle;

  /// Title of the delete-reply confirmation dialog.
  ///
  /// In en, this message translates to:
  /// **'Delete reply?'**
  String get replyDeleteTitle;

  /// Body text of the delete-post confirmation dialog.
  ///
  /// In en, this message translates to:
  /// **'This removes the post from CraftSky.'**
  String get postDeleteMessage;

  /// Body text of the delete-comment confirmation dialog.
  ///
  /// In en, this message translates to:
  /// **'This removes the comment from CraftSky.'**
  String get commentDeleteMessage;

  /// Body text of the delete-reply confirmation dialog.
  ///
  /// In en, this message translates to:
  /// **'This removes the reply from CraftSky.'**
  String get replyDeleteMessage;

  /// Confirm button label in the delete-post confirmation dialog.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get postDeleteConfirm;

  /// Snackbar shown after successfully deleting a post.
  ///
  /// In en, this message translates to:
  /// **'Post deleted.'**
  String get postDeleteSuccess;

  /// Snackbar shown after successfully deleting a top-level comment.
  ///
  /// In en, this message translates to:
  /// **'Comment deleted.'**
  String get commentDeleteSuccess;

  /// Snackbar shown after successfully deleting a nested reply.
  ///
  /// In en, this message translates to:
  /// **'Reply deleted.'**
  String get replyDeleteSuccess;

  /// Snackbar shown when deleting a comment or reply fails and its exact role is unavailable.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t delete that comment or reply.'**
  String get responseDeleteError;

  /// Snackbar shown when deleting a post fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t delete post.'**
  String get postDeleteError;

  /// Snackbar shown when tapping Follow while follow wiring isn't implemented yet.
  ///
  /// In en, this message translates to:
  /// **'Follow coming soon.'**
  String get profileFollowComingSoon;

  /// Snackbar shown when a follow or unfollow request fails and the previous state is restored.
  ///
  /// In en, this message translates to:
  /// **'Could not update follow state.'**
  String get profileFollowToggleError;

  /// Share card button label while preparing or sharing the card image.
  ///
  /// In en, this message translates to:
  /// **'Loading...'**
  String get profileShareCardLoading;

  /// Retry message when creating or sharing a profile card image fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t share your card. Please try again.'**
  String get profileShareCardFailed;

  /// Tooltip/action label for reporting a visitor profile.
  ///
  /// In en, this message translates to:
  /// **'Report profile'**
  String get profileReportAction;

  /// Generic inline warning copy for a warned post.
  ///
  /// In en, this message translates to:
  /// **'This post may not follow CraftSky community guidelines.'**
  String get moderationWarningPost;

  /// Generic inline warning copy for a warned profile.
  ///
  /// In en, this message translates to:
  /// **'This profile may not follow CraftSky community guidelines.'**
  String get moderationWarningProfile;

  /// Generic inline warning copy for posts by a warned author.
  ///
  /// In en, this message translates to:
  /// **'This author may not follow CraftSky community guidelines.'**
  String get moderationWarningAuthor;

  /// Primary action label in the report dialog/sheet.
  ///
  /// In en, this message translates to:
  /// **'Submit'**
  String get reportSubmit;

  /// Primary action label while a report submission is in flight.
  ///
  /// In en, this message translates to:
  /// **'Submitting…'**
  String get reportSubmitting;

  /// Safety and support guide navigation or resource information.
  ///
  /// In en, this message translates to:
  /// **'Safety and support'**
  String get safetyTitle;

  /// Safety and support guide navigation or resource information.
  ///
  /// In en, this message translates to:
  /// **'Find support'**
  String get safetyFindSupport;

  /// Safety and support guide navigation or resource information.
  ///
  /// In en, this message translates to:
  /// **'Resources reviewed: {date}'**
  String safetyResourcesReviewed(String date);

  /// Confirmation after a CraftSky report succeeds; explains review, routine decision estimate and urgent prioritisation. Not used for Bluesky DM reports.
  ///
  /// In en, this message translates to:
  /// **'Report received. We’ll review it and take action if needed. We aim to decide routine reports within ten UK business days. Urgent safety concerns take priority.'**
  String get reportSubmitSuccess;

  /// Inline error shown when a report submission fails and can be retried.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t submit report. Please try again.'**
  String get reportSubmitError;

  /// Label for private optional details text field in the report dialog/sheet.
  ///
  /// In en, this message translates to:
  /// **'Details'**
  String get reportDetailsLabel;

  /// Validation error when optional report details exceed the maximum length.
  ///
  /// In en, this message translates to:
  /// **'Details must be 1000 characters or fewer.'**
  String get reportDetailsTooLong;

  /// Section title above the report reason choices.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get reportReasonTitle;

  /// Heading for broad report categories.
  ///
  /// In en, this message translates to:
  /// **'What is the concern about?'**
  String get reportGroupTitle;

  /// Broad report group for child-safety concerns.
  ///
  /// In en, this message translates to:
  /// **'Child safety'**
  String get reportGroupChildSafety;

  /// Broad report group for sexual or intimate-content concerns.
  ///
  /// In en, this message translates to:
  /// **'Sexual or intimate content'**
  String get reportGroupSexualIntimate;

  /// Broad report group for immediate danger and violence concerns.
  ///
  /// In en, this message translates to:
  /// **'Threats, violence or self-harm'**
  String get reportGroupDanger;

  /// Broad report group for harassment and privacy concerns.
  ///
  /// In en, this message translates to:
  /// **'Harassment, hate or privacy'**
  String get reportGroupHarassmentPrivacy;

  /// Broad report group for fraud and identity concerns.
  ///
  /// In en, this message translates to:
  /// **'Fraud, scams or impersonation'**
  String get reportGroupFraudIdentity;

  /// Broad report group for content-integrity concerns.
  ///
  /// In en, this message translates to:
  /// **'Spam, misleading or off-topic content'**
  String get reportGroupContentIntegrity;

  /// Broad report group for intellectual-property concerns.
  ///
  /// In en, this message translates to:
  /// **'Copyright or trade marks'**
  String get reportGroupIntellectualProperty;

  /// Broad report group for other concerns.
  ///
  /// In en, this message translates to:
  /// **'Something else'**
  String get reportGroupOther;

  /// Button returning to broad report categories.
  ///
  /// In en, this message translates to:
  /// **'Change category'**
  String get reportChangeCategory;

  /// Safe handling guidance shown for child-safety reports.
  ///
  /// In en, this message translates to:
  /// **'Identify where the concern is. Do not download, attach, forward or redistribute suspected material.'**
  String get reportChildSafetyGuidance;

  /// Emergency-services-first guidance for immediate-danger reports.
  ///
  /// In en, this message translates to:
  /// **'If someone is in immediate danger, contact local emergency services first. CraftSky is not an emergency service, but you can still send this report.'**
  String get reportImmediateDangerGuidance;

  /// Dedicated route guidance for intellectual-property reports.
  ///
  /// In en, this message translates to:
  /// **'Copyright and trade mark concerns use our dedicated email process. Identify the work, your authority and the CraftSky URL or AT URI. Do not attach media.'**
  String get reportIntellectualPropertyGuidance;

  /// Report reason for child sexual exploitation.
  ///
  /// In en, this message translates to:
  /// **'Child sexual exploitation'**
  String get reportReasonChildSexualExploitation;

  /// Report reason for grooming.
  ///
  /// In en, this message translates to:
  /// **'Grooming'**
  String get reportReasonGrooming;

  /// Report reason for suspected child sexual abuse material.
  ///
  /// In en, this message translates to:
  /// **'Suspected child sexual abuse material'**
  String get reportReasonChildAbuseMaterial;

  /// Report reason for intimate-image abuse.
  ///
  /// In en, this message translates to:
  /// **'Intimate-image abuse or cyberflashing'**
  String get reportReasonIntimateImageAbuse;

  /// Report reason for sexual exploitation.
  ///
  /// In en, this message translates to:
  /// **'Sexual exploitation'**
  String get reportReasonSexualExploitation;

  /// Report reason for adult content.
  ///
  /// In en, this message translates to:
  /// **'Pornographic or adult content'**
  String get reportReasonAdultContent;

  /// Report reason for graphic content.
  ///
  /// In en, this message translates to:
  /// **'Graphic content'**
  String get reportReasonGraphicContent;

  /// Report reason for immediate danger.
  ///
  /// In en, this message translates to:
  /// **'Someone is in immediate danger'**
  String get reportReasonImmediateDanger;

  /// Report reason for a credible threat.
  ///
  /// In en, this message translates to:
  /// **'Credible threat'**
  String get reportReasonCredibleThreat;

  /// Report reason for terrorism content.
  ///
  /// In en, this message translates to:
  /// **'Terrorism'**
  String get reportReasonTerrorism;

  /// Report reason for violence.
  ///
  /// In en, this message translates to:
  /// **'Violence'**
  String get reportReasonViolence;

  /// Report reason for encouragement of serious self-harm.
  ///
  /// In en, this message translates to:
  /// **'Encouraging serious self-harm'**
  String get reportReasonSelfHarm;

  /// Report reason label for harassment.
  ///
  /// In en, this message translates to:
  /// **'Harassment'**
  String get reportReasonHarassment;

  /// Report reason label for hate.
  ///
  /// In en, this message translates to:
  /// **'Hate'**
  String get reportReasonHate;

  /// Report reason label for spam.
  ///
  /// In en, this message translates to:
  /// **'Spam'**
  String get reportReasonSpam;

  /// Report reason label for misleading content.
  ///
  /// In en, this message translates to:
  /// **'Misleading'**
  String get reportReasonMisleading;

  /// Report reason label for suspected AI-generated content.
  ///
  /// In en, this message translates to:
  /// **'Suspected AI-generated'**
  String get reportReasonSuspectedAiGenerated;

  /// Report reason label for adult or graphic content.
  ///
  /// In en, this message translates to:
  /// **'Adult or graphic'**
  String get reportReasonAdultOrGraphic;

  /// Report reason label for impersonation.
  ///
  /// In en, this message translates to:
  /// **'Impersonation'**
  String get reportReasonImpersonation;

  /// Report reason label for off-topic content.
  ///
  /// In en, this message translates to:
  /// **'Off-topic'**
  String get reportReasonOffTopic;

  /// Report reason label for intellectual-property concerns.
  ///
  /// In en, this message translates to:
  /// **'Intellectual property'**
  String get reportReasonIntellectualProperty;

  /// Report reason label for other concerns.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get reportReasonOther;

  /// App-bar title on the profile-edit page.
  ///
  /// In en, this message translates to:
  /// **'Edit profile'**
  String get editProfileTitle;

  /// Label on the save action in the profile-edit app bar.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get editProfileSave;

  /// Tooltip on the close (back) action in the profile-edit app bar.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get editProfileCancel;

  /// Label above the display-name field on the profile-edit page.
  ///
  /// In en, this message translates to:
  /// **'Display name'**
  String get editProfileDisplayNameLabel;

  /// Hint text inside the display-name field on the profile-edit page.
  ///
  /// In en, this message translates to:
  /// **'How your name appears on your profile'**
  String get editProfileDisplayNameHint;

  /// Label above the optional pronouns field in profile forms.
  ///
  /// In en, this message translates to:
  /// **'Pronouns'**
  String get editProfilePronounsLabel;

  /// Hint text inside the free-form pronouns field in profile forms.
  ///
  /// In en, this message translates to:
  /// **'For example, she/her or they/them'**
  String get editProfilePronounsHint;

  /// Label above the bio field on the profile-edit page.
  ///
  /// In en, this message translates to:
  /// **'Bio'**
  String get editProfileBioLabel;

  /// Hint text inside the bio field on the profile-edit page.
  ///
  /// In en, this message translates to:
  /// **'Tell people about yourself'**
  String get editProfileBioHint;

  /// Form-validation error shown below the display-name field on the profile-edit page when the user enters more than 64 characters (the AppView profile lexicon's grapheme limit).
  ///
  /// In en, this message translates to:
  /// **'Display name must be 64 characters or fewer'**
  String get editProfileDisplayNameTooLong;

  /// Form-validation error shown below the pronouns field when the user exceeds the Bluesky profile lexicon's 20-grapheme limit.
  ///
  /// In en, this message translates to:
  /// **'Pronouns must be 20 characters or fewer'**
  String get editProfilePronounsTooLong;

  /// Form-validation error shown below the bio field on the profile-edit page when the user enters more than 256 characters (the AppView profile lexicon's grapheme limit).
  ///
  /// In en, this message translates to:
  /// **'Bio must be 256 characters or fewer'**
  String get editProfileBioTooLong;

  /// Section heading above the crafts picker on the profile-edit page.
  ///
  /// In en, this message translates to:
  /// **'Crafts'**
  String get editProfileCraftsLabel;

  /// Helper text below the crafts heading on the profile-edit page, hinting that the user should pick from the list.
  ///
  /// In en, this message translates to:
  /// **'Pick the crafts you make'**
  String get editProfileCraftsHelper;

  /// Tooltip/action label for choosing a new profile avatar image.
  ///
  /// In en, this message translates to:
  /// **'Change avatar'**
  String get editProfileChangeAvatar;

  /// Action label for choosing a new profile cover/banner image.
  ///
  /// In en, this message translates to:
  /// **'Change cover'**
  String get editProfileChangeCover;

  /// Shown when an original profile photo exceeds 48 million pixels, before resizing.
  ///
  /// In en, this message translates to:
  /// **'That photo is over 48 megapixels. Choose a smaller photo or reduce its resolution and try again.'**
  String get profilePhotoTooManyPixels;

  /// Shown when an original profile photo exceeds the 100 MB file limit.
  ///
  /// In en, this message translates to:
  /// **'That photo is over 100 MB. Choose a smaller file and try again.'**
  String get profilePhotoFileTooLarge;

  /// Snackbar shown when a selected profile avatar or cover image cannot be prepared or uploaded.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t upload that photo.'**
  String get editProfilePhotoUploadError;

  /// Snackbar shown when the profile-edit save request fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save your profile.'**
  String get editProfileSaveError;

  /// Shown when business profile confirmation is still pending.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t confirm your business profile yet. Check your profile before trying again.'**
  String get editProfileBusinessPending;

  /// Shown when the merged business record cannot be published.
  ///
  /// In en, this message translates to:
  /// **'Check your business links and product details. If they look right, contact support.'**
  String get editProfileBusinessInvalidRecord;

  /// Snackbar identifying the business portion of a profile save as failed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save your business details.'**
  String get editProfileBusinessSaveError;

  /// Snackbar shown when both records in a combined profile save fail.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save your profile or business details.'**
  String get editProfileBothSaveError;

  /// Shown after fetching a newer business profile following a save conflict.
  ///
  /// In en, this message translates to:
  /// **'Your business details changed elsewhere. Your edits have been kept; review the updated details and save again.'**
  String get editProfileBusinessRefreshedError;

  /// Shown when the server rejects featured products during a business save.
  ///
  /// In en, this message translates to:
  /// **'Check your featured products in Settings before saving your business details again.'**
  String get editProfileBusinessProductsInvalidError;

  /// Snackbar shown when the business declaration CID is stale. Full reload conflict UX is implemented later.
  ///
  /// In en, this message translates to:
  /// **'Your business details changed elsewhere. Reload before saving them again.'**
  String get editProfileBusinessConflictError;

  /// Heading for business-only fields in Edit Profile.
  ///
  /// In en, this message translates to:
  /// **'Business details'**
  String get editProfileBusinessHeading;

  /// No description provided for @editProfileBusinessTypesHint.
  ///
  /// In en, this message translates to:
  /// **'Select Business types'**
  String get editProfileBusinessTypesHint;

  /// No description provided for @editProfileBusinessOfferingsHint.
  ///
  /// In en, this message translates to:
  /// **'Select Offerings'**
  String get editProfileBusinessOfferingsHint;

  /// No description provided for @editProfileBusinessTaglineHint.
  ///
  /// In en, this message translates to:
  /// **'Hand-dyed yarn inspired by nature'**
  String get editProfileBusinessTaglineHint;

  /// No description provided for @editProfileBusinessHoursHint.
  ///
  /// In en, this message translates to:
  /// **'Mon–Fri, 9am–5pm; Sat, 10am–2pm'**
  String get editProfileBusinessHoursHint;

  /// No description provided for @editProfileBusinessServiceAreaHint.
  ///
  /// In en, this message translates to:
  /// **'UK-wide shipping and local workshops'**
  String get editProfileBusinessServiceAreaHint;

  /// No description provided for @editProfileBusinessCountryHint.
  ///
  /// In en, this message translates to:
  /// **'GB or US'**
  String get editProfileBusinessCountryHint;

  /// No description provided for @editProfileBusinessLocalityHint.
  ///
  /// In en, this message translates to:
  /// **'Bristol'**
  String get editProfileBusinessLocalityHint;

  /// No description provided for @editProfileBusinessActionHelper.
  ///
  /// In en, this message translates to:
  /// **'Choose what visitors can do on your profile.'**
  String get editProfileBusinessActionHelper;

  /// No description provided for @editProfileBusinessActionSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Select Primary action'**
  String get editProfileBusinessActionSearchHint;

  /// No description provided for @editProfileBusinessShopUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'Shop URL'**
  String get editProfileBusinessShopUrlLabel;

  /// No description provided for @editProfileBusinessPatternsUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'Patterns URL'**
  String get editProfileBusinessPatternsUrlLabel;

  /// No description provided for @editProfileBusinessCustomOrderUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'Custom order URL'**
  String get editProfileBusinessCustomOrderUrlLabel;

  /// No description provided for @editProfileBusinessBookingUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'Booking URL'**
  String get editProfileBusinessBookingUrlLabel;

  /// No description provided for @editProfileBusinessCalendarUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'Event calendar URL'**
  String get editProfileBusinessCalendarUrlLabel;

  /// No description provided for @editProfileBusinessEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'Email address'**
  String get editProfileBusinessEmailLabel;

  /// No description provided for @editProfileBusinessWebsiteUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'Website URL'**
  String get editProfileBusinessWebsiteUrlLabel;

  /// No description provided for @editProfileBusinessWholesaleUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'Wholesale enquiries URL'**
  String get editProfileBusinessWholesaleUrlLabel;

  /// No description provided for @editProfileBusinessPatternsUrlHint.
  ///
  /// In en, this message translates to:
  /// **'https://example.com/patterns'**
  String get editProfileBusinessPatternsUrlHint;

  /// No description provided for @editProfileBusinessCustomOrderUrlHint.
  ///
  /// In en, this message translates to:
  /// **'https://example.com/custom-orders'**
  String get editProfileBusinessCustomOrderUrlHint;

  /// No description provided for @editProfileBusinessBookingUrlHint.
  ///
  /// In en, this message translates to:
  /// **'https://example.com/book'**
  String get editProfileBusinessBookingUrlHint;

  /// No description provided for @editProfileBusinessCalendarUrlHint.
  ///
  /// In en, this message translates to:
  /// **'https://example.com/events'**
  String get editProfileBusinessCalendarUrlHint;

  /// No description provided for @editProfileBusinessWebsiteUrlHint.
  ///
  /// In en, this message translates to:
  /// **'https://example.com'**
  String get editProfileBusinessWebsiteUrlHint;

  /// No description provided for @editProfileBusinessWholesaleUrlHint.
  ///
  /// In en, this message translates to:
  /// **'https://example.com/wholesale'**
  String get editProfileBusinessWholesaleUrlHint;

  /// No description provided for @editProfileBusinessActionUrlHint.
  ///
  /// In en, this message translates to:
  /// **'https://example.com/shop'**
  String get editProfileBusinessActionUrlHint;

  /// No description provided for @editProfileBusinessActionEmailHint.
  ///
  /// In en, this message translates to:
  /// **'hello@example.com'**
  String get editProfileBusinessActionEmailHint;

  /// Helper text for business-only profile fields.
  ///
  /// In en, this message translates to:
  /// **'These details appear on your public business profile.'**
  String get editProfileBusinessHelper;

  /// Label for the business type selector.
  ///
  /// In en, this message translates to:
  /// **'Business types'**
  String get editProfileBusinessTypesLabel;

  /// Limit guidance for business types.
  ///
  /// In en, this message translates to:
  /// **'Choose up to 5.'**
  String get editProfileBusinessTypesHelper;

  /// Validation error for too many business types.
  ///
  /// In en, this message translates to:
  /// **'Choose no more than 5 business types.'**
  String get editProfileBusinessTypesLimit;

  /// Label for the business offerings selector.
  ///
  /// In en, this message translates to:
  /// **'Offerings'**
  String get editProfileBusinessOfferingsLabel;

  /// Limit guidance for business offerings.
  ///
  /// In en, this message translates to:
  /// **'Choose up to 10.'**
  String get editProfileBusinessOfferingsHelper;

  /// Validation error for too many offerings.
  ///
  /// In en, this message translates to:
  /// **'Choose no more than 10 offerings.'**
  String get editProfileBusinessOfferingsLimit;

  /// Label for the business tagline field.
  ///
  /// In en, this message translates to:
  /// **'Tagline'**
  String get editProfileBusinessTaglineLabel;

  /// Validation error for the business tagline bounds.
  ///
  /// In en, this message translates to:
  /// **'Tagline must be 100 characters or fewer.'**
  String get editProfileBusinessTaglineTooLong;

  /// Label for the free-text business hours note.
  ///
  /// In en, this message translates to:
  /// **'Hours'**
  String get editProfileBusinessHoursLabel;

  /// Validation error for the business hours bounds.
  ///
  /// In en, this message translates to:
  /// **'Hours must be 300 characters or fewer.'**
  String get editProfileBusinessHoursTooLong;

  /// Label for the display-only service area.
  ///
  /// In en, this message translates to:
  /// **'Service area'**
  String get editProfileBusinessServiceAreaLabel;

  /// Validation error for the business service-area bounds.
  ///
  /// In en, this message translates to:
  /// **'Service area must be 200 characters or fewer.'**
  String get editProfileBusinessServiceAreaTooLong;

  /// Label for the ISO alpha-2 country code field.
  ///
  /// In en, this message translates to:
  /// **'Country code'**
  String get editProfileBusinessCountryLabel;

  /// Validation error for an unsupported business country.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid two-letter country code.'**
  String get editProfileBusinessCountryInvalid;

  /// Label for the optional business locality.
  ///
  /// In en, this message translates to:
  /// **'Town or locality'**
  String get editProfileBusinessLocalityLabel;

  /// Validation error for the business locality bounds.
  ///
  /// In en, this message translates to:
  /// **'Town or locality must be 100 characters or fewer.'**
  String get editProfileBusinessLocalityTooLong;

  /// Label for the approved business primary-action selector.
  ///
  /// In en, this message translates to:
  /// **'Primary action'**
  String get editProfileBusinessActionLabel;

  /// Selector option that removes the business primary action.
  ///
  /// In en, this message translates to:
  /// **'No primary action'**
  String get editProfileBusinessActionNone;

  /// Label for the business primary action HTTPS or mailto destination.
  ///
  /// In en, this message translates to:
  /// **'Action URL'**
  String get editProfileBusinessActionDestinationLabel;

  /// Validation error for a malformed business action destination.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid HTTPS or email destination.'**
  String get editProfileBusinessActionDestinationInvalid;

  /// Title of the confirm-discard dialog shown when leaving the profile-edit page with unsaved changes.
  ///
  /// In en, this message translates to:
  /// **'Discard changes?'**
  String get editProfileDiscardTitle;

  /// Body of the confirm-discard dialog on the profile-edit page.
  ///
  /// In en, this message translates to:
  /// **'Your edits won\'t be saved.'**
  String get editProfileDiscardMessage;

  /// Confirm action in the confirm-discard dialog — closes the edit page without saving.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get editProfileDiscardConfirm;

  /// Cancel action in the confirm-discard dialog — returns the user to the edit form.
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get editProfileDiscardCancel;

  /// Title for the profile customisation settings page and settings tile.
  ///
  /// In en, this message translates to:
  /// **'Customisation'**
  String get profileCustomisationTitle;

  /// Accessible heading for the live profile customisation preview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get profileCustomisationPreview;

  /// Heading for the fixed profile colour choices.
  ///
  /// In en, this message translates to:
  /// **'Colour'**
  String get profileCustomisationColour;

  /// Heading for profile background texture choices.
  ///
  /// In en, this message translates to:
  /// **'Profile background'**
  String get profileCustomisationBackground;

  /// Action that saves profile customisation choices.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get profileCustomisationSave;

  /// Success feedback shown after saving profile customisation.
  ///
  /// In en, this message translates to:
  /// **'Profile customisation saved'**
  String get profileCustomisationSaved;

  /// Retryable failure feedback shown when profile customisation cannot be saved.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save your profile customisation.'**
  String get profileCustomisationSaveError;

  /// Error shown when the customisation editor cannot load.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load your profile customisation.'**
  String get profileCustomisationLoadError;

  /// Retries loading profile customisation.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get profileCustomisationRetry;

  /// Title of the customisation discard confirmation.
  ///
  /// In en, this message translates to:
  /// **'Discard customisation changes?'**
  String get profileCustomisationDiscardTitle;

  /// Body of the customisation discard confirmation.
  ///
  /// In en, this message translates to:
  /// **'Your customisation changes won\'t be saved.'**
  String get profileCustomisationDiscardMessage;

  /// Label for no profile background texture.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get profileCustomisationNone;

  /// Label for the cobalt profile colour.
  ///
  /// In en, this message translates to:
  /// **'Cobalt'**
  String get profileCustomisationColourCobalt;

  /// Label for the orchid profile colour.
  ///
  /// In en, this message translates to:
  /// **'Orchid'**
  String get profileCustomisationColourOrchid;

  /// Label for the rose profile colour.
  ///
  /// In en, this message translates to:
  /// **'Rose'**
  String get profileCustomisationColourRose;

  /// Label for the amber profile colour.
  ///
  /// In en, this message translates to:
  /// **'Amber'**
  String get profileCustomisationColourAmber;

  /// Label for the green profile colour stored under the stable lime key.
  ///
  /// In en, this message translates to:
  /// **'Green'**
  String get profileCustomisationColourGreen;

  /// Label for the profile colour that uses the CraftSky theme Ink colour.
  ///
  /// In en, this message translates to:
  /// **'Ink'**
  String get profileCustomisationColourInk;

  /// Label for the terracotta profile colour.
  ///
  /// In en, this message translates to:
  /// **'Terracotta'**
  String get profileCustomisationColourTerracotta;

  /// Label for the denim profile colour.
  ///
  /// In en, this message translates to:
  /// **'Denim'**
  String get profileCustomisationColourDenim;

  /// Label for the forest profile colour.
  ///
  /// In en, this message translates to:
  /// **'Forest'**
  String get profileCustomisationColourForest;

  /// Label for the plum profile colour.
  ///
  /// In en, this message translates to:
  /// **'Plum'**
  String get profileCustomisationColourPlum;

  /// Label for the seafoam profile colour.
  ///
  /// In en, this message translates to:
  /// **'Seafoam'**
  String get profileCustomisationColourSeafoam;

  /// Label for the dusty pink profile colour.
  ///
  /// In en, this message translates to:
  /// **'Dusty pink'**
  String get profileCustomisationColourDustyPink;

  /// Label for the chocolate profile colour.
  ///
  /// In en, this message translates to:
  /// **'Chocolate'**
  String get profileCustomisationColourChocolate;

  /// Label for the animated aurora gradient profile background.
  ///
  /// In en, this message translates to:
  /// **'Aurora'**
  String get profileCustomisationBackgroundFlow;

  /// Label for the animated colour pools profile background.
  ///
  /// In en, this message translates to:
  /// **'Colour pools'**
  String get profileCustomisationBackgroundWaves;

  /// Label for the animated sunset gradient profile background.
  ///
  /// In en, this message translates to:
  /// **'Sunset'**
  String get profileCustomisationBackgroundWeave;

  /// Label for the animated textured pigment gradient background.
  ///
  /// In en, this message translates to:
  /// **'Pigment'**
  String get profileCustomisationBackgroundGrain;

  /// Label for the animated textured marble gradient background.
  ///
  /// In en, this message translates to:
  /// **'Marble'**
  String get profileCustomisationBackgroundMarble;

  /// Label for the animated textured woven gradient background.
  ///
  /// In en, this message translates to:
  /// **'Woven'**
  String get profileCustomisationBackgroundTextile;

  /// Label for the animated ribbon bands reference-inspired background.
  ///
  /// In en, this message translates to:
  /// **'Ribbon bands'**
  String get profileCustomisationBackgroundRibbons;

  /// Label for the animated liquid silk reference-inspired background.
  ///
  /// In en, this message translates to:
  /// **'Liquid silk'**
  String get profileCustomisationBackgroundSilk;

  /// Label for the animated light bloom reference-inspired background.
  ///
  /// In en, this message translates to:
  /// **'Light bloom'**
  String get profileCustomisationBackgroundBloom;

  /// Label for the animated sunbeams reference-inspired background.
  ///
  /// In en, this message translates to:
  /// **'Sunbeams'**
  String get profileCustomisationBackgroundSunbeams;

  /// Label for the animated lagoon reference-inspired background.
  ///
  /// In en, this message translates to:
  /// **'Lagoon'**
  String get profileCustomisationBackgroundLagoon;

  /// Label for the animated nebula reference-inspired background.
  ///
  /// In en, this message translates to:
  /// **'Nebula'**
  String get profileCustomisationBackgroundNebula;

  /// Label for the animated prism reference-inspired background.
  ///
  /// In en, this message translates to:
  /// **'Prism'**
  String get profileCustomisationBackgroundPrism;

  /// Display label for the 'sewing' craft option in the crafts picker.
  ///
  /// In en, this message translates to:
  /// **'Sewing'**
  String get craftSewing;

  /// Display label for the 'quilting' craft option.
  ///
  /// In en, this message translates to:
  /// **'Quilting'**
  String get craftQuilting;

  /// Display label for the 'knitting' craft option.
  ///
  /// In en, this message translates to:
  /// **'Knitting'**
  String get craftKnitting;

  /// Display label for the 'crochet' craft option.
  ///
  /// In en, this message translates to:
  /// **'Crochet'**
  String get craftCrochet;

  /// Display label for the 'embroidery' craft option.
  ///
  /// In en, this message translates to:
  /// **'Embroidery'**
  String get craftEmbroidery;

  /// Display label for the 'cross-stitch' craft option.
  ///
  /// In en, this message translates to:
  /// **'Cross-stitch'**
  String get craftCrossStitch;

  /// Display label for the 'weaving' craft option.
  ///
  /// In en, this message translates to:
  /// **'Weaving'**
  String get craftWeaving;

  /// No description provided for @craftDyeing.
  ///
  /// In en, this message translates to:
  /// **'Dyeing'**
  String get craftDyeing;

  /// No description provided for @craftPunchNeedle.
  ///
  /// In en, this message translates to:
  /// **'Punch Needle'**
  String get craftPunchNeedle;

  /// No description provided for @projectsFilterKnittingMethod.
  ///
  /// In en, this message translates to:
  /// **'Knitting method'**
  String get projectsFilterKnittingMethod;

  /// No description provided for @projectsFilterFeltingMethod.
  ///
  /// In en, this message translates to:
  /// **'Felting method'**
  String get projectsFilterFeltingMethod;

  /// Display label for the 'spinning' craft option.
  ///
  /// In en, this message translates to:
  /// **'Spinning'**
  String get craftSpinning;

  /// Display label for the 'felting' craft option.
  ///
  /// In en, this message translates to:
  /// **'Felting'**
  String get craftFelting;

  /// Display label for the 'macrame' craft option.
  ///
  /// In en, this message translates to:
  /// **'Macramé'**
  String get craftMacrame;

  /// Display label for the 'pottery' craft option.
  ///
  /// In en, this message translates to:
  /// **'Pottery'**
  String get craftPottery;

  /// Display label for the 'woodworking' craft option.
  ///
  /// In en, this message translates to:
  /// **'Woodworking'**
  String get craftWoodworking;

  /// Display label for the 'leatherwork' craft option.
  ///
  /// In en, this message translates to:
  /// **'Leatherwork'**
  String get craftLeatherwork;

  /// Display label for the 'jewellery' craft option.
  ///
  /// In en, this message translates to:
  /// **'Jewellery'**
  String get craftJewellery;

  /// Display label for the 'bookbinding' craft option.
  ///
  /// In en, this message translates to:
  /// **'Bookbinding'**
  String get craftBookbinding;

  /// Display label for the 'calligraphy' craft option.
  ///
  /// In en, this message translates to:
  /// **'Calligraphy'**
  String get craftCalligraphy;

  /// Display label for the 'printmaking' craft option.
  ///
  /// In en, this message translates to:
  /// **'Printmaking'**
  String get craftPrintmaking;

  /// Display label for the 'papercraft' craft option (covers origami, kirigami, card-making).
  ///
  /// In en, this message translates to:
  /// **'Paper craft'**
  String get craftPapercraft;

  /// Display label for the 'painting' craft option.
  ///
  /// In en, this message translates to:
  /// **'Painting'**
  String get craftPainting;

  /// Display label for the 'drawing' craft option.
  ///
  /// In en, this message translates to:
  /// **'Drawing'**
  String get craftDrawing;

  /// Display label for the 'candlemaking' craft option.
  ///
  /// In en, this message translates to:
  /// **'Candle making'**
  String get craftCandleMaking;

  /// Display label for the 'soapmaking' craft option.
  ///
  /// In en, this message translates to:
  /// **'Soap making'**
  String get craftSoapMaking;

  /// Title for the search page.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get searchTitle;

  /// Placeholder text in the search field.
  ///
  /// In en, this message translates to:
  /// **'Search hashtags, people or projects...'**
  String get searchHint;

  /// Action next to the focused search input that returns to the blank search page.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get searchCancelAction;

  /// Tooltip for clearing the current search text.
  ///
  /// In en, this message translates to:
  /// **'Clear search text'**
  String get searchClearAction;

  /// Heading above the user's recent searches on the blank search page.
  ///
  /// In en, this message translates to:
  /// **'Recent searches'**
  String get searchRecentHeading;

  /// Tooltip for deleting one recent search.
  ///
  /// In en, this message translates to:
  /// **'Delete recent search'**
  String get searchDeleteRecentAction;

  /// Heading above craft-grouped trending hashtags on the blank search page.
  ///
  /// In en, this message translates to:
  /// **'Trending hashtags'**
  String get searchTrendingHashtagsHeading;

  /// Heading above recently joined makers on the blank search page.
  ///
  /// In en, this message translates to:
  /// **'New makers'**
  String get searchNewMakersHeading;

  /// Heading for profile suggestions or profile results.
  ///
  /// In en, this message translates to:
  /// **'Profiles'**
  String get searchProfilesHeading;

  /// Heading for hashtag suggestions or hashtag results.
  ///
  /// In en, this message translates to:
  /// **'Hashtags'**
  String get searchHashtagsHeading;

  /// Action that opens the full results tab for a suggestion section.
  ///
  /// In en, this message translates to:
  /// **'View all'**
  String get searchViewAllAction;

  /// Tab label for submitted search post results.
  ///
  /// In en, this message translates to:
  /// **'Posts'**
  String get searchTabPosts;

  /// Tab label for submitted search project results.
  ///
  /// In en, this message translates to:
  /// **'Projects'**
  String get searchTabProjects;

  /// Tab label for submitted search profile results.
  ///
  /// In en, this message translates to:
  /// **'Profiles'**
  String get searchTabProfiles;

  /// Tab label for submitted search hashtag results.
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get searchTabTags;

  /// Empty state for submitted search Posts tab.
  ///
  /// In en, this message translates to:
  /// **'No posts found.'**
  String get searchEmptyPosts;

  /// Empty state for submitted search Projects tab.
  ///
  /// In en, this message translates to:
  /// **'No projects found.'**
  String get searchEmptyProjects;

  /// Empty state for submitted search Profiles tab.
  ///
  /// In en, this message translates to:
  /// **'No profiles found.'**
  String get searchEmptyProfiles;

  /// Empty state for submitted search Tags tab.
  ///
  /// In en, this message translates to:
  /// **'No tags found.'**
  String get searchEmptyTags;

  /// Error title shown when search results fail to load.
  ///
  /// In en, this message translates to:
  /// **'Search didn\'t load.'**
  String get searchLoadError;

  /// Snackbar shown when saving a recent search fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t save recent search.'**
  String get searchRecentSaveError;

  /// Snackbar shown when deleting a recent search fails.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t delete recent search.'**
  String get searchRecentDeleteError;

  /// Post count label for a hashtag suggestion or result.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 post} other{{count} posts}}'**
  String searchTagPostCount(int count);

  /// Subtitle for a profile suggestion combining display name and craft labels.
  ///
  /// In en, this message translates to:
  /// **'{name} • {crafts}'**
  String searchProfileCraftSubtitle(String name, String crafts);

  /// Sort label for chronological/newest search and project results.
  ///
  /// In en, this message translates to:
  /// **'Newest'**
  String get searchSortNewest;

  /// Description for the newest sort menu item.
  ///
  /// In en, this message translates to:
  /// **'Show the newest items first.'**
  String get searchSortNewestDescription;

  /// Sort label for popular search and project results.
  ///
  /// In en, this message translates to:
  /// **'Popular'**
  String get searchSortPopular;

  /// Description for the popular sort menu item.
  ///
  /// In en, this message translates to:
  /// **'Show the most popular items first.'**
  String get searchSortPopularDescription;

  /// Title for an exact hashtag search page.
  ///
  /// In en, this message translates to:
  /// **'#{tag}'**
  String tagSearchTitle(String tag);

  /// Empty state for an exact hashtag feed.
  ///
  /// In en, this message translates to:
  /// **'No posts found for this tag.'**
  String get tagSearchEmpty;

  /// Title for the Projects browse page.
  ///
  /// In en, this message translates to:
  /// **'Projects'**
  String get projectsTitle;

  /// Button label opening the project filters sheet.
  ///
  /// In en, this message translates to:
  /// **'Filters'**
  String get projectsFilterAction;

  /// Title for the project filters sheet scoped to the selected craft.
  ///
  /// In en, this message translates to:
  /// **'Filter {craft} projects'**
  String projectsFiltersTitle(String craft);

  /// Read-only craft context label in the project filters sheet.
  ///
  /// In en, this message translates to:
  /// **'Browsing {craft}'**
  String projectsCraftContext(String craft);

  /// Project filter group label for project type.
  ///
  /// In en, this message translates to:
  /// **'Project type'**
  String get projectsFilterProjectType;

  /// Project filter group label for project status.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get projectsFilterStatus;

  /// Project filter group label for project subtype.
  ///
  /// In en, this message translates to:
  /// **'Project subtype'**
  String get projectsFilterProjectSubtype;

  /// Project filter group label for pattern difficulty.
  ///
  /// In en, this message translates to:
  /// **'Pattern difficulty'**
  String get projectsFilterDifficulty;

  /// Project filter group label for colors.
  ///
  /// In en, this message translates to:
  /// **'Color'**
  String get projectsFilterColor;

  /// Project filter group label for design tags.
  ///
  /// In en, this message translates to:
  /// **'Design'**
  String get projectsFilterDesignTag;

  /// Project filter group label for yarn weight.
  ///
  /// In en, this message translates to:
  /// **'Yarn weight'**
  String get projectsFilterYarnWeight;

  /// Quilting project filter group label for piecing technique.
  ///
  /// In en, this message translates to:
  /// **'Piecing technique'**
  String get projectsFilterPiecingTechnique;

  /// Quilting project filter group label for quilting method.
  ///
  /// In en, this message translates to:
  /// **'Quilting method'**
  String get projectsFilterQuiltingMethod;

  /// Project filter label for self-drafted patterns.
  ///
  /// In en, this message translates to:
  /// **'Self drafted'**
  String get projectsFilterSelfDrafted;

  /// Primary action in the project filters sheet.
  ///
  /// In en, this message translates to:
  /// **'Apply filters'**
  String get projectsApplyFiltersAction;

  /// Action clearing all project filters.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get projectsClearFiltersAction;

  /// Empty state on the Projects browse page.
  ///
  /// In en, this message translates to:
  /// **'No projects found.'**
  String get projectsEmpty;

  /// Error title shown when the Projects browse feed fails to load.
  ///
  /// In en, this message translates to:
  /// **'Projects didn\'t load.'**
  String get projectsLoadError;

  /// No description provided for @instagramMigrationTitle.
  ///
  /// In en, this message translates to:
  /// **'Instagram'**
  String get instagramMigrationTitle;

  /// No description provided for @instagramMigrationSettingsSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Verify your account and import posts or accounts you follow.'**
  String get instagramMigrationSettingsSubtitle;

  /// No description provided for @instagramMigrationLoadError.
  ///
  /// In en, this message translates to:
  /// **'Instagram migration data didn\'t load.'**
  String get instagramMigrationLoadError;

  /// No description provided for @instagramMigrationNoActiveAccount.
  ///
  /// In en, this message translates to:
  /// **'Sign in to an account to use Instagram migration.'**
  String get instagramMigrationNoActiveAccount;

  /// No description provided for @instagramVerificationTitle.
  ///
  /// In en, this message translates to:
  /// **'Verify your Instagram account'**
  String get instagramVerificationTitle;

  /// No description provided for @instagramVerificationDescription.
  ///
  /// In en, this message translates to:
  /// **'Send a one-time challenge to CraftSky\'s official Instagram account. You will confirm the username here before it is verified.'**
  String get instagramVerificationDescription;

  /// No description provided for @instagramVerificationUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Instagram verification is unavailable right now.'**
  String get instagramVerificationUnavailable;

  /// No description provided for @instagramVerificationUnavailableImports.
  ///
  /// In en, this message translates to:
  /// **'Imports become available after Instagram verification is configured and your account is verified.'**
  String get instagramVerificationUnavailableImports;

  /// No description provided for @instagramVerificationRequiredForImport.
  ///
  /// In en, this message translates to:
  /// **'Complete verification to import the accounts you follow.'**
  String get instagramVerificationRequiredForImport;

  /// No description provided for @instagramVerificationStart.
  ///
  /// In en, this message translates to:
  /// **'Create verification challenge'**
  String get instagramVerificationStart;

  /// No description provided for @instagramVerificationSendChallenge.
  ///
  /// In en, this message translates to:
  /// **'Send this exact one-time challenge in an Instagram DM:'**
  String get instagramVerificationSendChallenge;

  /// No description provided for @instagramVerificationChallengeLabel.
  ///
  /// In en, this message translates to:
  /// **'Instagram verification challenge'**
  String get instagramVerificationChallengeLabel;

  /// No description provided for @instagramVerificationProcessing.
  ///
  /// In en, this message translates to:
  /// **'Checking your message…'**
  String get instagramVerificationProcessing;

  /// No description provided for @instagramCopyChallenge.
  ///
  /// In en, this message translates to:
  /// **'Copy challenge'**
  String get instagramCopyChallenge;

  /// No description provided for @instagramChallengeCopied.
  ///
  /// In en, this message translates to:
  /// **'Challenge copied'**
  String get instagramChallengeCopied;

  /// No description provided for @instagramOpenDm.
  ///
  /// In en, this message translates to:
  /// **'Open Instagram DM'**
  String get instagramOpenDm;

  /// No description provided for @instagramCancelVerification.
  ///
  /// In en, this message translates to:
  /// **'Cancel verification'**
  String get instagramCancelVerification;

  /// No description provided for @instagramVerificationCandidate.
  ///
  /// In en, this message translates to:
  /// **'Account: @{username}'**
  String instagramVerificationCandidate(String username);

  /// No description provided for @instagramUnknownUsername.
  ///
  /// In en, this message translates to:
  /// **'unknown'**
  String get instagramUnknownUsername;

  /// No description provided for @instagramVerificationCandidateWarning.
  ///
  /// In en, this message translates to:
  /// **'Confirm only if this is your Instagram username.'**
  String get instagramVerificationCandidateWarning;

  /// No description provided for @instagramDiscoverableLabel.
  ///
  /// In en, this message translates to:
  /// **'Let others find me by my Instagram username'**
  String get instagramDiscoverableLabel;

  /// No description provided for @instagramDiscoverableDescription.
  ///
  /// In en, this message translates to:
  /// **'When enabled, eligible CraftSky members who imported your Instagram username may see a private suggestion to follow you.'**
  String get instagramDiscoverableDescription;

  /// No description provided for @instagramDiscoverableAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow discovery'**
  String get instagramDiscoverableAllow;

  /// No description provided for @instagramDiscoverablePrivate.
  ///
  /// In en, this message translates to:
  /// **'Keep private'**
  String get instagramDiscoverablePrivate;

  /// No description provided for @instagramDiscoverablePrivateDescription.
  ///
  /// In en, this message translates to:
  /// **'Your Instagram account remains verified, but CraftSky will not match it with people who imported your username.'**
  String get instagramDiscoverablePrivateDescription;

  /// No description provided for @instagramVerificationConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm this account'**
  String get instagramVerificationConfirm;

  /// No description provided for @instagramVerificationConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Instagram account confirmed.'**
  String get instagramVerificationConfirmed;

  /// No description provided for @instagramVerificationExpired.
  ///
  /// In en, this message translates to:
  /// **'This verification challenge expired.'**
  String get instagramVerificationExpired;

  /// No description provided for @instagramVerificationCancelled.
  ///
  /// In en, this message translates to:
  /// **'This verification challenge is no longer active.'**
  String get instagramVerificationCancelled;

  /// No description provided for @instagramVerificationRejected.
  ///
  /// In en, this message translates to:
  /// **'Instagram could not verify this message. Create a new challenge to try again.'**
  String get instagramVerificationRejected;

  /// No description provided for @instagramVerificationProfileUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Instagram profile lookup is temporarily unavailable. Create a new challenge to try again.'**
  String get instagramVerificationProfileUnavailable;

  /// No description provided for @instagramVerificationProfileInvalid.
  ///
  /// In en, this message translates to:
  /// **'Instagram returned an invalid profile result. Create a new challenge to try again.'**
  String get instagramVerificationProfileInvalid;

  /// No description provided for @instagramVerificationMembershipInactive.
  ///
  /// In en, this message translates to:
  /// **'Your CraftSky membership is inactive. Restore membership before trying again.'**
  String get instagramVerificationMembershipInactive;

  /// No description provided for @instagramVerificationConflict.
  ///
  /// In en, this message translates to:
  /// **'This Instagram account cannot be verified automatically. Your existing verified account remains unchanged.'**
  String get instagramVerificationConflict;

  /// No description provided for @instagramActionError.
  ///
  /// In en, this message translates to:
  /// **'That Instagram action didn\'t complete. Try again.'**
  String get instagramActionError;

  /// No description provided for @instagramRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get instagramRetry;

  /// No description provided for @instagramLoadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get instagramLoadMore;

  /// No description provided for @instagramAccountTitle.
  ///
  /// In en, this message translates to:
  /// **'Instagram account'**
  String get instagramAccountTitle;

  /// No description provided for @instagramManageAccount.
  ///
  /// In en, this message translates to:
  /// **'Manage account'**
  String get instagramManageAccount;

  /// No description provided for @instagramVerificationUnavailableLinked.
  ///
  /// In en, this message translates to:
  /// **'Instagram verification is temporarily unavailable. Your saved account and imports are still available.'**
  String get instagramVerificationUnavailableLinked;

  /// No description provided for @instagramImportAccountBlocked.
  ///
  /// In en, this message translates to:
  /// **'Resolve your Instagram account issue before starting a new import.'**
  String get instagramImportAccountBlocked;

  /// No description provided for @instagramPostImportAlreadyPublished.
  ///
  /// In en, this message translates to:
  /// **'This Instagram post has already been imported. Return to the import list to check its status.'**
  String get instagramPostImportAlreadyPublished;

  /// No description provided for @instagramPostImportHistoricalNote.
  ///
  /// In en, this message translates to:
  /// **'This post keeps its original Instagram date and appears on your profile and in search.'**
  String get instagramPostImportHistoricalNote;

  /// No description provided for @instagramPostImportPendingPublication.
  ///
  /// In en, this message translates to:
  /// **'CraftSky couldn’t confirm whether this Instagram post was published. Retrying uses your original submission.'**
  String get instagramPostImportPendingPublication;

  /// No description provided for @instagramPostImportRetryPublication.
  ///
  /// In en, this message translates to:
  /// **'Retry publication'**
  String get instagramPostImportRetryPublication;

  /// No description provided for @instagramLinkedAs.
  ///
  /// In en, this message translates to:
  /// **'Verified as @{username}'**
  String instagramLinkedAs(String username);

  /// No description provided for @instagramConflictPending.
  ///
  /// In en, this message translates to:
  /// **'There is a private account conflict to resolve. No ownership was transferred.'**
  String get instagramConflictPending;

  /// No description provided for @instagramAccountReactivationRequired.
  ///
  /// In en, this message translates to:
  /// **'Reactivate your Instagram account to start a new import.'**
  String get instagramAccountReactivationRequired;

  /// No description provided for @instagramReactivateAccount.
  ///
  /// In en, this message translates to:
  /// **'Reactivate Instagram account'**
  String get instagramReactivateAccount;

  /// No description provided for @instagramReactivateAccountDisclosure.
  ///
  /// In en, this message translates to:
  /// **'Reactivation keeps discovery off until you choose to turn it on again.'**
  String get instagramReactivateAccountDisclosure;

  /// No description provided for @instagramRevokeAccount.
  ///
  /// In en, this message translates to:
  /// **'Revoke Instagram verification'**
  String get instagramRevokeAccount;

  /// No description provided for @instagramRevokeAccountConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Revoke Instagram verification?'**
  String get instagramRevokeAccountConfirmTitle;

  /// No description provided for @instagramRevokeAccountConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'This removes your Instagram verification and deletes your imported handles. Existing CraftSky follows will not be affected.'**
  String get instagramRevokeAccountConfirmMessage;

  /// No description provided for @instagramImportTitle.
  ///
  /// In en, this message translates to:
  /// **'Import accounts you follow'**
  String get instagramImportTitle;

  /// No description provided for @instagramImportJsonDescription.
  ///
  /// In en, this message translates to:
  /// **'Choose JSON format and All time when exporting from Instagram, then select the downloaded ZIP here. CraftSky processes it on this device and uploads only the usernames of accounts you follow. Everything else stays on your device.'**
  String get instagramImportJsonDescription;

  /// Accessible label for the link to CraftSky's Instagram following export guide.
  ///
  /// In en, this message translates to:
  /// **'How to export your Instagram following'**
  String get instagramImportHelp;

  /// Visible label for the compact Instagram export guide buttons.
  ///
  /// In en, this message translates to:
  /// **'How to export'**
  String get instagramImportHelpShort;

  /// No description provided for @instagramPostImportTitle.
  ///
  /// In en, this message translates to:
  /// **'Import posts'**
  String get instagramPostImportTitle;

  /// Accessible label for the link to CraftSky's Instagram posts export guide.
  ///
  /// In en, this message translates to:
  /// **'How to export your Instagram posts'**
  String get instagramPostImportHelp;

  /// No description provided for @instagramPostImportInstructions.
  ///
  /// In en, this message translates to:
  /// **'In your Instagram export, select Media, JSON format, and All time. Then choose the downloaded ZIP.'**
  String get instagramPostImportInstructions;

  /// No description provided for @instagramPostImportPrivacy.
  ///
  /// In en, this message translates to:
  /// **'Your archive stays on this device. CraftSky checks a reference for each post to identify duplicates. Only the posts you publish share their caption, selected media and original date.'**
  String get instagramPostImportPrivacy;

  /// No description provided for @instagramPostImportVerificationRequired.
  ///
  /// In en, this message translates to:
  /// **'Verify or reactivate your Instagram account to import posts and projects.'**
  String get instagramPostImportVerificationRequired;

  /// No description provided for @instagramPostImportClear.
  ///
  /// In en, this message translates to:
  /// **'Clear export'**
  String get instagramPostImportClear;

  /// No description provided for @instagramPostImportReading.
  ///
  /// In en, this message translates to:
  /// **'Reading your export…'**
  String get instagramPostImportReading;

  /// No description provided for @instagramPostImportPreparing.
  ///
  /// In en, this message translates to:
  /// **'Preparing your post…'**
  String get instagramPostImportPreparing;

  /// No description provided for @instagramPostImportChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking previous imports…'**
  String get instagramPostImportChecking;

  /// No description provided for @instagramPostImportLookupError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t check previous imports. Try again before opening a composer.'**
  String get instagramPostImportLookupError;

  /// No description provided for @instagramPostImportOpenError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t prepare this post. Check your export or choose different media.'**
  String get instagramPostImportOpenError;

  /// No description provided for @instagramPostImportReadError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read this posts export. Choose an Instagram JSON export that includes Media.'**
  String get instagramPostImportReadError;

  /// No description provided for @instagramPostImportEmpty.
  ///
  /// In en, this message translates to:
  /// **'No supported posts were found in this export.'**
  String get instagramPostImportEmpty;

  /// No description provided for @instagramPostImportNoCaption.
  ///
  /// In en, this message translates to:
  /// **'No caption'**
  String get instagramPostImportNoCaption;

  /// No description provided for @instagramPostImportCreatePost.
  ///
  /// In en, this message translates to:
  /// **'Create post'**
  String get instagramPostImportCreatePost;

  /// No description provided for @instagramPostImportCreateProject.
  ///
  /// In en, this message translates to:
  /// **'Create project'**
  String get instagramPostImportCreateProject;

  /// No description provided for @instagramPostImportPosted.
  ///
  /// In en, this message translates to:
  /// **'Posted'**
  String get instagramPostImportPosted;

  /// No description provided for @instagramPostImportProjectCreated.
  ///
  /// In en, this message translates to:
  /// **'Project created'**
  String get instagramPostImportProjectCreated;

  /// No description provided for @instagramPostImportViewPost.
  ///
  /// In en, this message translates to:
  /// **'View post'**
  String get instagramPostImportViewPost;

  /// No description provided for @instagramPostImportViewProject.
  ///
  /// In en, this message translates to:
  /// **'View project'**
  String get instagramPostImportViewProject;

  /// No description provided for @instagramPostImportMore.
  ///
  /// In en, this message translates to:
  /// **'Show more posts'**
  String get instagramPostImportMore;

  /// No description provided for @instagramPostImportMediaTitle.
  ///
  /// In en, this message translates to:
  /// **'Choose media'**
  String get instagramPostImportMediaTitle;

  /// No description provided for @instagramPostImportMediaHelp.
  ///
  /// In en, this message translates to:
  /// **'Choose up to eight photos or one video. Only the selected media will be added.'**
  String get instagramPostImportMediaHelp;

  /// No description provided for @instagramPostImportPhotos.
  ///
  /// In en, this message translates to:
  /// **'Photos'**
  String get instagramPostImportPhotos;

  /// No description provided for @instagramPostImportVideo.
  ///
  /// In en, this message translates to:
  /// **'One video'**
  String get instagramPostImportVideo;

  /// No description provided for @instagramPostImportContinue.
  ///
  /// In en, this message translates to:
  /// **'Open composer'**
  String get instagramPostImportContinue;

  /// No description provided for @instagramPostImportMediaRecoveryTitle.
  ///
  /// In en, this message translates to:
  /// **'Some media couldn\'t be added'**
  String get instagramPostImportMediaRecoveryTitle;

  /// No description provided for @instagramPostImportMediaRecoveryMessage.
  ///
  /// In en, this message translates to:
  /// **'You can add replacement media in the composer.'**
  String get instagramPostImportMediaRecoveryMessage;

  /// No description provided for @instagramPostImportContinueWithoutMedia.
  ///
  /// In en, this message translates to:
  /// **'Continue without media'**
  String get instagramPostImportContinueWithoutMedia;

  /// No description provided for @instagramPostImportContinueWithPhotos.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Continue with 1 photo} other{Continue with {count} photos}}'**
  String instagramPostImportContinueWithPhotos(int count);

  /// No description provided for @instagramPostImportContinueWithVideo.
  ///
  /// In en, this message translates to:
  /// **'Continue with video'**
  String get instagramPostImportContinueWithVideo;

  /// No description provided for @instagramPostImportPhotoLabel.
  ///
  /// In en, this message translates to:
  /// **'Photo {number}'**
  String instagramPostImportPhotoLabel(int number);

  /// No description provided for @instagramPostImportVideoLabel.
  ///
  /// In en, this message translates to:
  /// **'Video {number}'**
  String instagramPostImportVideoLabel(int number);

  /// No description provided for @instagramPostImportCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 post} other{{count} posts}}'**
  String instagramPostImportCount(int count);

  /// No description provided for @instagramPostImportSkipped.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 unsupported or invalid entry skipped} other{{count} unsupported or invalid entries skipped}}'**
  String instagramPostImportSkipped(int count);

  /// No description provided for @instagramPostImportMediaSummary.
  ///
  /// In en, this message translates to:
  /// **'{photos, plural, =1{1 photo} other{{photos} photos}} · {videos, plural, =1{1 video} other{{videos} videos}} · {characters, plural, =1{1 character} other{{characters} characters}}'**
  String instagramPostImportMediaSummary(
    int photos,
    int videos,
    int characters,
  );

  /// No description provided for @instagramPostImportCaptionLimit.
  ///
  /// In en, this message translates to:
  /// **'Shorten the caption to 2,000 characters or fewer before publishing.'**
  String get instagramPostImportCaptionLimit;

  /// No description provided for @instagramPostImportPhotoLimit.
  ///
  /// In en, this message translates to:
  /// **'Choose up to eight photos for this post.'**
  String get instagramPostImportPhotoLimit;

  /// No description provided for @instagramPostImportMultipleVideos.
  ///
  /// In en, this message translates to:
  /// **'Choose one video for this post.'**
  String get instagramPostImportMultipleVideos;

  /// No description provided for @instagramPostImportMixedMedia.
  ///
  /// In en, this message translates to:
  /// **'This post contains photos and videos. Choose one type to import.'**
  String get instagramPostImportMixedMedia;

  /// No description provided for @instagramPostImportUnavailableMedia.
  ///
  /// In en, this message translates to:
  /// **'Some media is missing, unsupported or too large to import.'**
  String get instagramPostImportUnavailableMedia;

  /// No description provided for @instagramImportSelectJson.
  ///
  /// In en, this message translates to:
  /// **'Select Instagram export'**
  String get instagramImportSelectJson;

  /// No description provided for @instagramImportFilePickerError.
  ///
  /// In en, this message translates to:
  /// **'The Instagram export couldn\'t be opened on this device.'**
  String get instagramImportFilePickerError;

  /// No description provided for @instagramImportInvalidJson.
  ///
  /// In en, this message translates to:
  /// **'This file is not valid JSON.'**
  String get instagramImportInvalidJson;

  /// No description provided for @instagramImportUnsupportedShape.
  ///
  /// In en, this message translates to:
  /// **'This is not a supported Instagram accounts-followed export. Choose an export containing Accounts you follow.'**
  String get instagramImportUnsupportedShape;

  /// No description provided for @instagramImportUnsupportedFormat.
  ///
  /// In en, this message translates to:
  /// **'This Instagram export uses a format CraftSky can\'t read.'**
  String get instagramImportUnsupportedFormat;

  /// No description provided for @instagramImportInvalidArchive.
  ///
  /// In en, this message translates to:
  /// **'This Instagram ZIP is incomplete or damaged. Download a new export and try again.'**
  String get instagramImportInvalidArchive;

  /// No description provided for @instagramImportArchiveTooLarge.
  ///
  /// In en, this message translates to:
  /// **'This Instagram ZIP contains too many files to process safely.'**
  String get instagramImportArchiveTooLarge;

  /// No description provided for @instagramImportFileTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The accounts-followed data is larger than 20 MiB.'**
  String get instagramImportFileTooLarge;

  /// No description provided for @instagramImportTooManyEntries.
  ///
  /// In en, this message translates to:
  /// **'This import contains more than 10,000 unique handles.'**
  String get instagramImportTooManyEntries;

  /// No description provided for @instagramImportFollowingPreviewCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 account you follow ready} other{{count} accounts you follow ready}}'**
  String instagramImportFollowingPreviewCount(int count);

  /// No description provided for @instagramImportIgnoredCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 unsupported entry ignored} other{{count} unsupported entries ignored}}'**
  String instagramImportIgnoredCount(int count);

  /// No description provided for @instagramImportDuplicateCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 duplicate removed} other{{count} duplicates removed}}'**
  String instagramImportDuplicateCount(int count);

  /// No description provided for @instagramImportUploadSuccess.
  ///
  /// In en, this message translates to:
  /// **'Instagram import created'**
  String get instagramImportUploadSuccess;

  /// No description provided for @instagramImportUploadError.
  ///
  /// In en, this message translates to:
  /// **'Instagram import wasn\'t created. Try again.'**
  String get instagramImportUploadError;

  /// No description provided for @instagramImportsTitle.
  ///
  /// In en, this message translates to:
  /// **'Your imports'**
  String get instagramImportsTitle;

  /// No description provided for @instagramImportsLoadError.
  ///
  /// In en, this message translates to:
  /// **'Your Instagram imports didn\'t load.'**
  String get instagramImportsLoadError;

  /// No description provided for @instagramImportsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No Instagram imports yet.'**
  String get instagramImportsEmpty;

  /// No description provided for @instagramImportManualSource.
  ///
  /// In en, this message translates to:
  /// **'Manual handles'**
  String get instagramImportManualSource;

  /// No description provided for @instagramImportJsonSource.
  ///
  /// In en, this message translates to:
  /// **'Instagram export'**
  String get instagramImportJsonSource;

  /// No description provided for @instagramImportUnknownSource.
  ///
  /// In en, this message translates to:
  /// **'Instagram import'**
  String get instagramImportUnknownSource;

  /// No description provided for @instagramImportCounts.
  ///
  /// In en, this message translates to:
  /// **'{followingCount, plural, =1{1 account imported} other{{followingCount} accounts imported}}'**
  String instagramImportCounts(int followingCount);

  /// No description provided for @instagramImportReactivationDisclosure.
  ///
  /// In en, this message translates to:
  /// **'This import paused when your CraftSky membership changed. Reactivate it to resume matching.'**
  String get instagramImportReactivationDisclosure;

  /// No description provided for @instagramImportReactivate.
  ///
  /// In en, this message translates to:
  /// **'Reactivate import'**
  String get instagramImportReactivate;

  /// No description provided for @instagramImportDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete import'**
  String get instagramImportDelete;

  /// No description provided for @instagramImportSuggestionDisclosure.
  ///
  /// In en, this message translates to:
  /// **'Importing creates private suggestions only. You choose whether to follow each account.'**
  String get instagramImportSuggestionDisclosure;

  /// No description provided for @instagramShareTitle.
  ///
  /// In en, this message translates to:
  /// **'Help your Instagram followers find you'**
  String get instagramShareTitle;

  /// No description provided for @instagramShareDescription.
  ///
  /// In en, this message translates to:
  /// **'Share your profile card on Instagram so your followers can find you on CraftSky.'**
  String get instagramShareDescription;

  /// No description provided for @instagramShareAction.
  ///
  /// In en, this message translates to:
  /// **'Share profile card'**
  String get instagramShareAction;

  /// No description provided for @instagramSuggestionsPausedHint.
  ///
  /// In en, this message translates to:
  /// **'Reactivate a paused import to resume matching.'**
  String get instagramSuggestionsPausedHint;

  /// No description provided for @instagramViewImports.
  ///
  /// In en, this message translates to:
  /// **'View imports'**
  String get instagramViewImports;

  /// No description provided for @instagramSuggestionsImportedHint.
  ///
  /// In en, this message translates to:
  /// **'Check back later for new matches.'**
  String get instagramSuggestionsImportedHint;

  /// No description provided for @instagramSuggestionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Suggested accounts'**
  String get instagramSuggestionsTitle;

  /// No description provided for @instagramSuggestionsDescription.
  ///
  /// In en, this message translates to:
  /// **'Your imports find possible CraftSky accounts privately. Nobody is followed until you choose Follow.'**
  String get instagramSuggestionsDescription;

  /// No description provided for @instagramSuggestionsLoadError.
  ///
  /// In en, this message translates to:
  /// **'Possible CraftSky accounts didn\'t load.'**
  String get instagramSuggestionsLoadError;

  /// No description provided for @instagramSuggestionsEmpty.
  ///
  /// In en, this message translates to:
  /// **'No possible CraftSky accounts yet.'**
  String get instagramSuggestionsEmpty;

  /// No description provided for @instagramSuggestionsEmptyHint.
  ///
  /// In en, this message translates to:
  /// **'Import the accounts you follow on Instagram to look for matches.'**
  String get instagramSuggestionsEmptyHint;

  /// No description provided for @instagramSuggestionFollow.
  ///
  /// In en, this message translates to:
  /// **'Follow'**
  String get instagramSuggestionFollow;

  /// No description provided for @instagramSuggestionDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get instagramSuggestionDismiss;

  /// No description provided for @instagramSuggestionsActionError.
  ///
  /// In en, this message translates to:
  /// **'That suggestion action didn\'t complete. Try again.'**
  String get instagramSuggestionsActionError;

  /// Tooltip and action label for saving a post.
  ///
  /// In en, this message translates to:
  /// **'Save post'**
  String get savedPostSaveAction;

  /// Tooltip for removing a post from the viewer's private saved collection.
  ///
  /// In en, this message translates to:
  /// **'Remove from saved posts'**
  String get savedPostUnsaveAction;

  /// Safe retryable feedback after removing a saved post fails.
  ///
  /// In en, this message translates to:
  /// **'This post couldn\'t be removed. Try again.'**
  String get savedPostUnsaveError;

  /// Title for the chooser used to move an existing saved post.
  ///
  /// In en, this message translates to:
  /// **'Move saved post'**
  String get savedPostMoveTitle;

  /// Action opening the folder chooser for an existing saved post.
  ///
  /// In en, this message translates to:
  /// **'Move'**
  String get savedPostMoveAction;

  /// Row action removing a post from saved posts.
  ///
  /// In en, this message translates to:
  /// **'Unsave'**
  String get savedPostRowUnsaveAction;

  /// Chooser option that leaves a saved post outside a folder.
  ///
  /// In en, this message translates to:
  /// **'No folder'**
  String get savedPostNoFolder;

  /// Label for the saved-post folder selector.
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get savedPostFolderSelectionLabel;

  /// Safe inline error after a save or move request fails.
  ///
  /// In en, this message translates to:
  /// **'That change couldn\'t be saved. Try again.'**
  String get savedPostConfirmError;

  /// Safe inline error when saved-post folders cannot load.
  ///
  /// In en, this message translates to:
  /// **'Folders couldn\'t load.'**
  String get savedPostFoldersLoadError;

  /// Action loading the next page of saved-post folders.
  ///
  /// In en, this message translates to:
  /// **'Load more folders'**
  String get savedPostLoadMoreFolders;

  /// Action opening inline saved-folder creation.
  ///
  /// In en, this message translates to:
  /// **'New folder'**
  String get savedPostNewFolder;

  /// Input label for a saved-post folder name.
  ///
  /// In en, this message translates to:
  /// **'Folder name'**
  String get savedPostFolderNameHint;

  /// Action submitting a new saved-post folder.
  ///
  /// In en, this message translates to:
  /// **'Create folder'**
  String get savedPostCreateFolderAction;

  /// Safe inline error after saved-folder creation fails.
  ///
  /// In en, this message translates to:
  /// **'That folder couldn\'t be created. Try again.'**
  String get savedPostCreateFolderError;

  /// Title for the viewer's private saved-post collection.
  ///
  /// In en, this message translates to:
  /// **'Saved posts'**
  String get savedPostsTitle;

  /// Heading above saved-post folders.
  ///
  /// In en, this message translates to:
  /// **'Folders'**
  String get savedPostsFoldersHeading;

  /// Heading above saved posts that have no folder.
  ///
  /// In en, this message translates to:
  /// **'Unfiled'**
  String get savedPostsUnfiledHeading;

  /// Empty state when the viewer has no saved posts or folders.
  ///
  /// In en, this message translates to:
  /// **'Nothing saved yet'**
  String get savedPostsEmpty;

  /// Sort label showing the oldest saves first.
  ///
  /// In en, this message translates to:
  /// **'Oldest'**
  String get savedPostsSortOldest;

  /// Helper text for newest-first saved-post ordering.
  ///
  /// In en, this message translates to:
  /// **'Most recently saved first'**
  String get savedPostsSortNewestDescription;

  /// Helper text for oldest-first saved-post ordering.
  ///
  /// In en, this message translates to:
  /// **'Earliest saved first'**
  String get savedPostsSortOldestDescription;

  /// Safe initial error for the saved-post collection.
  ///
  /// In en, this message translates to:
  /// **'Saved posts couldn\'t load.'**
  String get savedPostsLoadError;

  /// Action loading the next page of saved posts.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get savedPostsLoadMore;

  /// Tooltip opening saved-folder actions.
  ///
  /// In en, this message translates to:
  /// **'Folder actions'**
  String get savedPostFolderActions;

  /// Tooltip opening move and unsave actions for one saved post.
  ///
  /// In en, this message translates to:
  /// **'Saved post actions'**
  String get savedPostRowActions;

  /// Action and dialog title for renaming a saved folder.
  ///
  /// In en, this message translates to:
  /// **'Rename folder'**
  String get savedPostRenameFolder;

  /// Destructive action and dialog title for deleting a saved folder.
  ///
  /// In en, this message translates to:
  /// **'Delete folder'**
  String get savedPostDeleteFolder;

  /// Prompt explaining the two scopes of saved-folder deletion.
  ///
  /// In en, this message translates to:
  /// **'What should happen to the posts in this folder?'**
  String get savedPostDeleteFolderBody;

  /// Deletes a folder while moving its saves to Unfiled.
  ///
  /// In en, this message translates to:
  /// **'Keep saved posts'**
  String get savedPostKeepSaves;

  /// Deletes a folder and all private saves assigned to it.
  ///
  /// In en, this message translates to:
  /// **'Delete saved posts'**
  String get savedPostDeleteSaves;

  /// Settings destination for App, Primary, and Content language preferences.
  ///
  /// In en, this message translates to:
  /// **'Languages'**
  String get settingsLanguages;

  /// Title of the Languages settings page.
  ///
  /// In en, this message translates to:
  /// **'Languages'**
  String get languagesTitle;

  /// Heading for the language used by the CraftSky interface.
  ///
  /// In en, this message translates to:
  /// **'App language'**
  String get appLanguageTitle;

  /// Explanation of the App language setting.
  ///
  /// In en, this message translates to:
  /// **'Select which language to use for the app\'s user interface.'**
  String get appLanguageDescription;

  /// English option in the App language setting.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get appLanguageEnglish;

  /// Explains that English is currently the only App language.
  ///
  /// In en, this message translates to:
  /// **'More app languages are coming.'**
  String get appLanguageMoreComing;

  /// Heading for the default language used by new posts.
  ///
  /// In en, this message translates to:
  /// **'Primary language'**
  String get primaryLanguageTitle;

  /// Explanation of the Primary language setting.
  ///
  /// In en, this message translates to:
  /// **'Select the default language used when you create a post.'**
  String get primaryLanguageDescription;

  /// Heading for languages included in browsing and discovery.
  ///
  /// In en, this message translates to:
  /// **'Content languages'**
  String get contentLanguagesTitle;

  /// Explanation of Content languages, including empty selection behavior.
  ///
  /// In en, this message translates to:
  /// **'Select which languages you want posts in your feeds and discovery results to include. If none are selected, all languages will be shown.'**
  String get contentLanguagesDescription;

  /// Hint for finding a language in the full catalogue.
  ///
  /// In en, this message translates to:
  /// **'Search languages'**
  String get languageSearchHint;

  /// Action opening the Content language selector.
  ///
  /// In en, this message translates to:
  /// **'Add more languages…'**
  String get languageAddMore;

  /// Action dismissing a language selector without saving.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get languageCancel;

  /// Action confirming selected Content languages.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get languageDone;

  /// Safe feedback after a private language preference replacement fails.
  ///
  /// In en, this message translates to:
  /// **'That change could not be saved. Try again.'**
  String get languageSaveError;

  /// Accessibility label for the post language selector.
  ///
  /// In en, this message translates to:
  /// **'Post languages'**
  String get postLanguagesSemantics;

  /// Action adding another language to a post.
  ///
  /// In en, this message translates to:
  /// **'Add language'**
  String get postLanguageAdd;

  /// Visible and accessible explanation when a post has the maximum three languages.
  ///
  /// In en, this message translates to:
  /// **'Up to three languages'**
  String get postLanguageLimit;

  /// Title of the searchable post-language dialog.
  ///
  /// In en, this message translates to:
  /// **'Add post language'**
  String get postLanguageDialogTitle;

  /// Action retrying a composer's Primary-language preference load.
  ///
  /// In en, this message translates to:
  /// **'Retry loading languages'**
  String get postLanguageRetryLoading;

  /// Title for scheduled-post settings and management.
  ///
  /// In en, this message translates to:
  /// **'Scheduled posts'**
  String get scheduledPostsTitle;

  /// Empty state on the scheduled-post management page.
  ///
  /// In en, this message translates to:
  /// **'No scheduled posts'**
  String get scheduledPostsEmpty;

  /// Title for scheduled-post deletion confirmation.
  ///
  /// In en, this message translates to:
  /// **'Delete scheduled post?'**
  String get scheduledPostsDeleteTitle;

  /// Explanation shown before deleting a scheduled post.
  ///
  /// In en, this message translates to:
  /// **'This removes the unpublished post and its private media.'**
  String get scheduledPostsDeleteMessage;

  /// Confirmation action for deleting a scheduled post.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get scheduledPostsDeleteAction;

  /// Safe failure feedback when an owner cannot delete a scheduled post.
  ///
  /// In en, this message translates to:
  /// **'Could not delete the scheduled post. Try again.'**
  String get scheduledPostDeleteError;

  /// Project-post type label in scheduled-post management.
  ///
  /// In en, this message translates to:
  /// **'Project'**
  String get scheduledPostsKindProject;

  /// Standard-post type label in scheduled-post management.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get scheduledPostsKindStandard;

  /// Scheduled-post type and local publication date and time.
  ///
  /// In en, this message translates to:
  /// **'{kind} · {date}, {time}'**
  String scheduledPostsRowDateTime(String kind, String date, String time);

  /// Status label for a post waiting for publication.
  ///
  /// In en, this message translates to:
  /// **'Scheduled'**
  String get scheduledPostsStatusScheduled;

  /// Status label for a post currently publishing.
  ///
  /// In en, this message translates to:
  /// **'Publishing'**
  String get scheduledPostsStatusPublishing;

  /// Status label for a scheduled post that will retry.
  ///
  /// In en, this message translates to:
  /// **'Retrying'**
  String get scheduledPostsStatusRetrying;

  /// Status label for a scheduled post requiring user action.
  ///
  /// In en, this message translates to:
  /// **'Needs attention'**
  String get scheduledPostsStatusNeedsAttention;

  /// Explanation shown while a scheduled post is locked for publication.
  ///
  /// In en, this message translates to:
  /// **'Editing is unavailable while publishing'**
  String get scheduledPostsPublishingLocked;

  /// Accessibility label for the publishing lock icon.
  ///
  /// In en, this message translates to:
  /// **'Publishing lock'**
  String get scheduledPostsPublishingLockSemantics;

  /// Tooltip for editing a scheduled post.
  ///
  /// In en, this message translates to:
  /// **'Edit scheduled post'**
  String get scheduledPostsEditTooltip;

  /// Tooltip for deleting a scheduled post.
  ///
  /// In en, this message translates to:
  /// **'Delete scheduled post'**
  String get scheduledPostsDeleteTooltip;

  /// Accessibility label for an authenticated scheduled-post thumbnail.
  ///
  /// In en, this message translates to:
  /// **'Scheduled post image'**
  String get scheduledPostsThumbnailSemantics;

  /// Deletion deadline shown for a scheduled post that needs attention.
  ///
  /// In en, this message translates to:
  /// **'Deleted on {date}'**
  String scheduledPostsDeletedOn(String date);

  /// Safe error shown when the scheduled-post list cannot load.
  ///
  /// In en, this message translates to:
  /// **'Could not load scheduled posts'**
  String get scheduledPostsLoadError;

  /// Action retrying a scheduled-post list load.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get scheduledPostsRetryAction;

  /// Label for selecting when to publish.
  ///
  /// In en, this message translates to:
  /// **'When'**
  String get scheduledPostWhenTitle;

  /// Default option to publish immediately.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get scheduledPostNow;

  /// Option to choose a future publication time.
  ///
  /// In en, this message translates to:
  /// **'Schedule for later'**
  String get scheduledPostLater;

  /// Compact local date and time shown on an active composer schedule control.
  ///
  /// In en, this message translates to:
  /// **'{date}, {time}'**
  String scheduledPostCompactTime(String date, String time);

  /// Error shown when a selected schedule time falls outside the supported window.
  ///
  /// In en, this message translates to:
  /// **'Choose a whole-minute time from 5 minutes through 28 days from now'**
  String get scheduledPostTimeRangeError;

  /// Composer action that saves a post for future publication.
  ///
  /// In en, this message translates to:
  /// **'Schedule'**
  String get scheduledPostAction;

  /// Visible and announced private-media staging progress.
  ///
  /// In en, this message translates to:
  /// **'Preparing image {current} of {total}'**
  String scheduledPostStagingProgress(int current, int total);

  /// Sets expectations for scheduled video publication.
  ///
  /// In en, this message translates to:
  /// **'Video processing starts at the scheduled time. Your post may appear a few minutes later.'**
  String get scheduledVideoTiming;

  /// Visible and announced progress while a schedule is saved.
  ///
  /// In en, this message translates to:
  /// **'Saving scheduled post'**
  String get scheduledPostCreating;

  /// Action opening scheduled-post management.
  ///
  /// In en, this message translates to:
  /// **'Manage scheduled posts'**
  String get scheduledPostManageAction;

  /// Warning shown when all three scheduled-post slots are occupied.
  ///
  /// In en, this message translates to:
  /// **'You can\'t schedule another post because you already have 3 scheduled posts.'**
  String get scheduledPostCapacityWarning;

  /// Selected publication time in the device's local timezone.
  ///
  /// In en, this message translates to:
  /// **'{date} at {time} ({zone}, UTC{offset})'**
  String scheduledPostLocalTime(
    String date,
    String time,
    String zone,
    String offset,
  );

  /// Original missed publication time shown while Post now is selected for a Needs attention item.
  ///
  /// In en, this message translates to:
  /// **'Missed schedule: {time}'**
  String scheduledPostMissedTime(String time);

  /// Success feedback after scheduling a standard post.
  ///
  /// In en, this message translates to:
  /// **'Post scheduled'**
  String get scheduledPostSaved;

  /// Safe failure feedback when a standard post cannot be scheduled.
  ///
  /// In en, this message translates to:
  /// **'Could not schedule post. Your draft is still here.'**
  String get scheduledPostSaveError;

  /// Safe failure feedback when publishing an edited scheduled standard post now fails.
  ///
  /// In en, this message translates to:
  /// **'Could not post now. Your draft is still here.'**
  String get scheduledPostNowError;

  /// Success feedback after scheduling a project post.
  ///
  /// In en, this message translates to:
  /// **'Project scheduled'**
  String get scheduledProjectSaved;

  /// Safe failure feedback when a project post cannot be scheduled.
  ///
  /// In en, this message translates to:
  /// **'Could not schedule project. Your draft is still here.'**
  String get scheduledProjectSaveError;

  /// Safe failure feedback when publishing an edited scheduled project now fails.
  ///
  /// In en, this message translates to:
  /// **'Could not post now. Your project is still here.'**
  String get scheduledProjectNowError;

  /// Title for local draft settings and management.
  ///
  /// In en, this message translates to:
  /// **'Drafts'**
  String get draftsTitle;

  /// Empty state on the local draft management page.
  ///
  /// In en, this message translates to:
  /// **'No drafts'**
  String get draftsEmpty;

  /// Title for local draft deletion confirmation.
  ///
  /// In en, this message translates to:
  /// **'Delete draft?'**
  String get draftsDeleteTitle;

  /// Explanation shown before deleting a local draft.
  ///
  /// In en, this message translates to:
  /// **'This removes the draft and its saved images from this device.'**
  String get draftsDeleteMessage;

  /// Confirmation action for deleting a local draft.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get draftsDeleteAction;

  /// Project-post type label in local draft management.
  ///
  /// In en, this message translates to:
  /// **'Project'**
  String get draftsKindProject;

  /// Standard-post type label in local draft management.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get draftsKindStandard;

  /// Kind and last-saved local date/time shown for a draft.
  ///
  /// In en, this message translates to:
  /// **'{kind} · {date}, {time}'**
  String draftsRowDateTime(String kind, String date, String time);

  /// Safe row label for a damaged or unsupported local draft.
  ///
  /// In en, this message translates to:
  /// **'Draft unavailable'**
  String get draftsUnavailable;

  /// Preview label when a valid draft has no text or title.
  ///
  /// In en, this message translates to:
  /// **'Untitled draft'**
  String get draftsUntitled;

  /// Placeholder label for missing or damaged draft media.
  ///
  /// In en, this message translates to:
  /// **'Image unavailable'**
  String get draftsImageUnavailable;

  /// Safe error shown when local drafts cannot load.
  ///
  /// In en, this message translates to:
  /// **'Could not load drafts'**
  String get draftsLoadError;

  /// Action retrying a local draft list load.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get draftsRetryAction;

  /// Tooltip for editing a local draft.
  ///
  /// In en, this message translates to:
  /// **'Edit draft'**
  String get draftsEditTooltip;

  /// Tooltip for deleting a local draft.
  ///
  /// In en, this message translates to:
  /// **'Delete draft'**
  String get draftsDeleteTooltip;

  /// Accessibility label for a local draft thumbnail.
  ///
  /// In en, this message translates to:
  /// **'Draft image'**
  String get draftsThumbnailSemantics;

  /// Blocking immediate-submission status.
  ///
  /// In en, this message translates to:
  /// **'Publishing your post…'**
  String get submissionPublishingPost;

  /// Blocking status when publishing a comment on a root post.
  ///
  /// In en, this message translates to:
  /// **'Publishing your comment…'**
  String get submissionPublishingComment;

  /// Blocking status when publishing a reply to a comment.
  ///
  /// In en, this message translates to:
  /// **'Publishing your reply…'**
  String get submissionPublishingReply;

  /// Blocking scheduled-submission status.
  ///
  /// In en, this message translates to:
  /// **'Scheduling your post…'**
  String get submissionSchedulingPost;

  /// Action saving a new local post draft.
  ///
  /// In en, this message translates to:
  /// **'Save draft'**
  String get draftSaveAction;

  /// Action overwriting an existing local post draft.
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get draftSaveChangesAction;

  /// Success feedback after saving a local draft.
  ///
  /// In en, this message translates to:
  /// **'Draft saved'**
  String get draftSavedMessage;

  /// Safe retryable local draft save error.
  ///
  /// In en, this message translates to:
  /// **'Could not save draft'**
  String get draftSaveError;

  /// Title shown when closing a dirty draft-eligible composer.
  ///
  /// In en, this message translates to:
  /// **'Save your draft?'**
  String get draftCloseTitle;

  /// Explanation shown when closing a draft-eligible composer.
  ///
  /// In en, this message translates to:
  /// **'You can save this work on this device before closing.'**
  String get draftCloseMessage;

  /// Action returning to the composer.
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get draftKeepEditingAction;

  /// Action discarding a never-saved composer.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get draftDiscardAction;

  /// Action closing without overwriting an existing draft.
  ///
  /// In en, this message translates to:
  /// **'Discard changes'**
  String get draftDiscardChangesAction;

  /// Safe warning after remote success and local draft cleanup failure.
  ///
  /// In en, this message translates to:
  /// **'Your post was submitted, but the local draft could not be removed. You can delete it from Drafts.'**
  String get draftCleanupError;

  /// Action replacing unavailable media in an editable local draft.
  ///
  /// In en, this message translates to:
  /// **'Replace image'**
  String get draftsReplaceImageAction;

  /// Settings page title.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// Settings row and page title for choosing the app theme.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearanceTitle;

  /// Theme choice that follows the device light or dark setting.
  ///
  /// In en, this message translates to:
  /// **'Use device setting'**
  String get appearanceUseDeviceSetting;

  /// Theme choice that always uses light mode.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get appearanceLight;

  /// Theme choice that always uses dark mode.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get appearanceDark;

  /// Action opening the retained-account switcher.
  ///
  /// In en, this message translates to:
  /// **'Switch account'**
  String get settingsSwitchAccount;

  /// Subscription callout heading for accounts without confirmed paid access.
  ///
  /// In en, this message translates to:
  /// **'Make more with CraftSky'**
  String get settingsSubscriptionCalloutTitle;

  /// Short subscription callout for accounts without confirmed paid access.
  ///
  /// In en, this message translates to:
  /// **'Unlock scheduling, saved folders and more with Plus or Business.'**
  String get settingsSubscriptionCalloutDescription;

  /// Subscription callout action for accounts without confirmed paid access.
  ///
  /// In en, this message translates to:
  /// **'Explore subscriptions'**
  String get settingsSubscriptionCalloutExplore;

  /// Subscription callout heading for accounts with confirmed paid access.
  ///
  /// In en, this message translates to:
  /// **'Your CraftSky subscription'**
  String get settingsSubscriptionCalloutActiveTitle;

  /// Short subscription callout for accounts with confirmed paid access.
  ///
  /// In en, this message translates to:
  /// **'Review your access and subscription details.'**
  String get settingsSubscriptionCalloutActiveDescription;

  /// Subscription callout action for accounts with confirmed paid access.
  ///
  /// In en, this message translates to:
  /// **'View subscription'**
  String get settingsSubscriptionCalloutView;

  /// Settings section containing app preferences.
  ///
  /// In en, this message translates to:
  /// **'Preferences'**
  String get settingsSectionPreferences;

  /// Settings section containing relationship lists.
  ///
  /// In en, this message translates to:
  /// **'Connections'**
  String get settingsSectionConnections;

  /// Settings section containing account discovery.
  ///
  /// In en, this message translates to:
  /// **'Discovery'**
  String get settingsSectionDiscovery;

  /// Settings section containing Account and About.
  ///
  /// In en, this message translates to:
  /// **'General'**
  String get settingsSectionGeneral;

  /// Settings section containing business owner tools.
  ///
  /// In en, this message translates to:
  /// **'Business'**
  String get settingsSectionBusiness;

  /// Settings row opening business event management.
  ///
  /// In en, this message translates to:
  /// **'Events'**
  String get settingsBusinessEvents;

  /// Settings row opening featured product management.
  ///
  /// In en, this message translates to:
  /// **'Products'**
  String get settingsBusinessProducts;

  /// Settings row opening notification settings.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get settingsNotifications;

  /// Settings row and page title for follower growth.
  ///
  /// In en, this message translates to:
  /// **'Growth'**
  String get settingsGrowth;

  /// Follower growth metric heading.
  ///
  /// In en, this message translates to:
  /// **'Followers'**
  String get growthMetricLabel;

  /// Follower growth chart section heading.
  ///
  /// In en, this message translates to:
  /// **'Trend'**
  String get growthTrendLabel;

  /// Explains the follower metric scope.
  ///
  /// In en, this message translates to:
  /// **'Craftsky followers.'**
  String get growthScopeCopy;

  /// Explains follower metric freshness and date timezone.
  ///
  /// In en, this message translates to:
  /// **'Updated daily. Dates are UTC.'**
  String get growthFreshnessCopy;

  /// Seven-day follower growth period.
  ///
  /// In en, this message translates to:
  /// **'7 days'**
  String get growthPeriodSevenDays;

  /// Thirty-day follower growth period.
  ///
  /// In en, this message translates to:
  /// **'30 days'**
  String get growthPeriodThirtyDays;

  /// One-year follower growth period.
  ///
  /// In en, this message translates to:
  /// **'1 year'**
  String get growthPeriodOneYear;

  /// Latest persisted follower count.
  ///
  /// In en, this message translates to:
  /// **'{count} followers'**
  String growthLatestCount(String count);

  /// Positive follower change.
  ///
  /// In en, this message translates to:
  /// **'Up {count}'**
  String growthChangeUp(String count);

  /// Negative follower change.
  ///
  /// In en, this message translates to:
  /// **'Down {count}'**
  String growthChangeDown(String count);

  /// Flat follower change.
  ///
  /// In en, this message translates to:
  /// **'No change'**
  String get growthNoChange;

  /// Follower change cannot yet be calculated.
  ///
  /// In en, this message translates to:
  /// **'Not enough history'**
  String get growthInsufficientHistory;

  /// Date of the latest persisted follower snapshot.
  ///
  /// In en, this message translates to:
  /// **'Latest snapshot: {date}'**
  String growthLatestSnapshot(String date);

  /// No follower snapshots exist for the owner.
  ///
  /// In en, this message translates to:
  /// **'No follower history yet'**
  String get growthNoHistory;

  /// Older follower history exists but the selected period is empty.
  ///
  /// In en, this message translates to:
  /// **'No observations in this period'**
  String get growthNoObservationsInPeriod;

  /// Explains when trustworthy follower history begins.
  ///
  /// In en, this message translates to:
  /// **'History available since {date}'**
  String growthHistoryAvailableSince(String date);

  /// Date range included in the follower growth chart summary.
  ///
  /// In en, this message translates to:
  /// **'From {start} to {end}'**
  String growthChartRange(String start, String end);

  /// Explains dates with no persisted follower observation.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 day has no observation} other{{count} days have no observation}}'**
  String growthMissingDays(int count);

  /// Safe follower growth loading error.
  ///
  /// In en, this message translates to:
  /// **'Could not load follower growth.'**
  String get growthLoadError;

  /// Settings row opening followers.
  ///
  /// In en, this message translates to:
  /// **'Followers'**
  String get settingsFollowers;

  /// Settings row opening followed accounts.
  ///
  /// In en, this message translates to:
  /// **'Following'**
  String get settingsFollowing;

  /// Title shown when the viewer's follower collection is empty.
  ///
  /// In en, this message translates to:
  /// **'No one follows you yet'**
  String get followersEmptyTitle;

  /// Explanation shown when the viewer's follower collection is empty.
  ///
  /// In en, this message translates to:
  /// **'When someone follows you, they will appear here.'**
  String get followersEmptySubtitle;

  /// Title shown when the viewer's following collection is empty.
  ///
  /// In en, this message translates to:
  /// **'You are not following anyone'**
  String get followingEmptyTitle;

  /// Explanation shown when the viewer's following collection is empty.
  ///
  /// In en, this message translates to:
  /// **'Accounts you follow will appear here.'**
  String get followingEmptySubtitle;

  /// Title shown when a mutual-follower sheet opens after its summary became stale.
  ///
  /// In en, this message translates to:
  /// **'No mutual followers'**
  String get mutualFollowersEmptyTitle;

  /// Explanation for a stale-empty mutual-follower list.
  ///
  /// In en, this message translates to:
  /// **'This list may have changed since the profile loaded.'**
  String get mutualFollowersEmptySubtitle;

  /// Settings row opening account settings.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get settingsAccount;

  /// Settings link to CraftSky’s help guides.
  ///
  /// In en, this message translates to:
  /// **'Help Centre'**
  String get settingsHelpCentre;

  /// Settings row opening About.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsAbout;

  /// External Terms link on About.
  ///
  /// In en, this message translates to:
  /// **'Terms'**
  String get settingsTerms;

  /// External Privacy policy link on About.
  ///
  /// In en, this message translates to:
  /// **'Privacy policy'**
  String get settingsPrivacyPolicy;

  /// Immediate action clearing downloaded image caches.
  ///
  /// In en, this message translates to:
  /// **'Clear image cache'**
  String get settingsClearImageCache;

  /// Success feedback after clearing image caches.
  ///
  /// In en, this message translates to:
  /// **'Image cache cleared'**
  String get settingsImageCacheCleared;

  /// Read-only app version label on About.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get settingsVersion;

  /// Immediate action signing out the active account.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get settingsSignOut;

  /// Account settings page title.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get accountTitle;

  /// Heading for the regular or business account type selector.
  ///
  /// In en, this message translates to:
  /// **'Account type'**
  String get accountTypeTitle;

  /// Regular account type selector option.
  ///
  /// In en, this message translates to:
  /// **'Regular'**
  String get accountTypeRegular;

  /// Business account type selector option.
  ///
  /// In en, this message translates to:
  /// **'Business'**
  String get accountTypeBusiness;

  /// A request to cancel an unconfirmed deletion is awaiting server acknowledgement.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t confirm cancellation yet. Your account hasn’t been deleted. We’ll keep trying while the app is open.'**
  String get deletionCancellationPending;

  /// First permanent CraftSky deletion dialog title.
  ///
  /// In en, this message translates to:
  /// **'Delete CraftSky account?'**
  String get deleteAccountTitle;

  /// Destructive account deletion action.
  ///
  /// In en, this message translates to:
  /// **'Delete account'**
  String get deleteAccountAction;

  /// Action continuing to fresh reauthentication.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get deleteAccountContinue;

  /// Typed-handle confirmation dialog title.
  ///
  /// In en, this message translates to:
  /// **'Confirm account deletion'**
  String get deleteAccountConfirmTitle;

  /// Label for exact-DID deletion confirmation input.
  ///
  /// In en, this message translates to:
  /// **'Type your DID'**
  String get deleteAccountTypeDidLabel;

  /// Prompt for exact-DID deletion confirmation.
  ///
  /// In en, this message translates to:
  /// **'Type {did} exactly to permanently delete this CraftSky account.'**
  String deleteAccountDidConfirmationPrompt(String did);

  /// Coarse sign-in outcome while durable account deletion is active.
  ///
  /// In en, this message translates to:
  /// **'Your CraftSky account deletion is already in progress. You cannot sign in again until it has finished.'**
  String get accountDeletionAlreadyInProgress;

  /// Permanent CraftSky deletion boundary shown before typed-DID confirmation.
  ///
  /// In en, this message translates to:
  /// **'Deleting the CraftSky account identified by {did} permanently removes all your CraftSky data from your PDS and all private data held by CraftSky. It won’t delete your PDS, DID, or wider AT Protocol account.\n\nTo continue, you’ll need to authenticate with your PDS again.'**
  String deleteAccountDidBoundary(String did);

  /// Accessible label while the composer fetches a link preview.
  ///
  /// In en, this message translates to:
  /// **'Loading link preview'**
  String get linkPreviewLoading;

  /// Tooltip and semantics label for the previous preview action.
  ///
  /// In en, this message translates to:
  /// **'Previous link preview'**
  String get linkPreviewPrevious;

  /// Tooltip and semantics label for the next preview action.
  ///
  /// In en, this message translates to:
  /// **'Next link preview'**
  String get linkPreviewNext;

  /// Tooltip and semantics label for dismissing composer previews.
  ///
  /// In en, this message translates to:
  /// **'Dismiss link previews'**
  String get linkPreviewDismiss;

  /// Snackbar text after previews are dismissed for the composer session.
  ///
  /// In en, this message translates to:
  /// **'Link previews hidden'**
  String get linkPreviewHidden;

  /// Snackbar action restoring dismissed previews.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get linkPreviewUndo;

  /// Position label for the composer preview carousel.
  ///
  /// In en, this message translates to:
  /// **'Link preview {current} of {total}'**
  String linkPreviewPosition(int current, int total);

  /// Accessible action label for an external link card.
  ///
  /// In en, this message translates to:
  /// **'Open link to {host}'**
  String externalCardOpen(String host);

  /// Accessible label for an external card thumbnail.
  ///
  /// In en, this message translates to:
  /// **'Preview image for {title}'**
  String externalCardThumbnail(String title);

  /// Accessible action label for a playable YouTube external card.
  ///
  /// In en, this message translates to:
  /// **'Play YouTube video: {title}'**
  String youtubePlayVideo(String title);

  /// Accessible label for an active YouTube video player.
  ///
  /// In en, this message translates to:
  /// **'YouTube video player: {title}'**
  String youtubeVideoPlayer(String title);

  /// Title of the privacy disclosure shown before loading YouTube.
  ///
  /// In en, this message translates to:
  /// **'Play video from YouTube?'**
  String get youtubeConsentTitle;

  /// Privacy disclosure shown before loading the third-party YouTube player.
  ///
  /// In en, this message translates to:
  /// **'Playing this video connects to YouTube. YouTube may receive your IP address and device information.'**
  String get youtubeConsentMessage;

  /// Button that permits loading one YouTube player without remembering consent.
  ///
  /// In en, this message translates to:
  /// **'Allow once'**
  String get youtubeAllowOnce;

  /// Button that permits YouTube players and remembers the preference on this device.
  ///
  /// In en, this message translates to:
  /// **'Always allow YouTube'**
  String get youtubeAlwaysAllow;

  /// Button that opens the original YouTube URL outside CraftSky.
  ///
  /// In en, this message translates to:
  /// **'Open in YouTube'**
  String get youtubeOpenExternally;

  /// Tooltip for opening an inline YouTube video in a full-screen route.
  ///
  /// In en, this message translates to:
  /// **'Enter full screen'**
  String get youtubeEnterFullscreen;

  /// Stable fallback shown when the YouTube iframe reports a playback error.
  ///
  /// In en, this message translates to:
  /// **'This video can’t be played here. It may be private, unavailable, or restricted from embedded playback.'**
  String get youtubePlaybackUnavailable;

  /// No description provided for @onboardingTitle.
  ///
  /// In en, this message translates to:
  /// **'Set up your CraftSky profile'**
  String get onboardingTitle;

  /// No description provided for @profileSyncTitle.
  ///
  /// In en, this message translates to:
  /// **'Keep in sync with Bluesky'**
  String get profileSyncTitle;

  /// No description provided for @profileSyncEnabled.
  ///
  /// In en, this message translates to:
  /// **'Your name, pronouns, bio, images and links come from Bluesky. Turn this off to edit them here.'**
  String get profileSyncEnabled;

  /// No description provided for @profileSyncDisabled.
  ///
  /// In en, this message translates to:
  /// **'Turning this on replaces your CraftSky details when you save.'**
  String get profileSyncDisabled;

  /// No description provided for @onboardingSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get onboardingSaving;

  /// No description provided for @onboardingFinishing.
  ///
  /// In en, this message translates to:
  /// **'Finishing…'**
  String get onboardingFinishing;

  /// No description provided for @onboardingNext.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get onboardingNext;

  /// No description provided for @onboardingSaveNext.
  ///
  /// In en, this message translates to:
  /// **'Save & next'**
  String get onboardingSaveNext;

  /// No description provided for @onboardingFinish.
  ///
  /// In en, this message translates to:
  /// **'Finish'**
  String get onboardingFinish;

  /// No description provided for @onboardingStepProgress.
  ///
  /// In en, this message translates to:
  /// **'Step {current} of {total}'**
  String onboardingStepProgress(int current, int total);

  /// No description provided for @onboardingProfileTitle.
  ///
  /// In en, this message translates to:
  /// **'Make it yours'**
  String get onboardingProfileTitle;

  /// No description provided for @onboardingProfileDescription.
  ///
  /// In en, this message translates to:
  /// **'Add a name, pronouns, bio, and photo so other crafters can recognize you.'**
  String get onboardingProfileDescription;

  /// No description provided for @onboardingAvatarUploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading photo...'**
  String get onboardingAvatarUploading;

  /// No description provided for @onboardingAvatarUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Photo upload failed. Try again.'**
  String get onboardingAvatarUploadFailed;

  /// No description provided for @onboardingHandleLabel.
  ///
  /// In en, this message translates to:
  /// **'Signed in as @{handle}'**
  String onboardingHandleLabel(String handle);

  /// No description provided for @onboardingCraftsTitle.
  ///
  /// In en, this message translates to:
  /// **'What do you make?'**
  String get onboardingCraftsTitle;

  /// No description provided for @onboardingCraftsDescription.
  ///
  /// In en, this message translates to:
  /// **'Choose as many crafts as you like. You can change these later.'**
  String get onboardingCraftsDescription;

  /// No description provided for @onboardingGuidelinesTitle.
  ///
  /// In en, this message translates to:
  /// **'Our community guidelines'**
  String get onboardingGuidelinesTitle;

  /// No description provided for @onboardingGuidelinesWelcomeHeading.
  ///
  /// In en, this message translates to:
  /// **'A welcoming place to make and share'**
  String get onboardingGuidelinesWelcomeHeading;

  /// No description provided for @onboardingGuidelinesWelcomeBody.
  ///
  /// In en, this message translates to:
  /// **'CraftSky is an inclusive space for textile and fibre crafters. Share your projects, ask questions, learn from each other, and express what matters to you through your makes.'**
  String get onboardingGuidelinesWelcomeBody;

  /// No description provided for @onboardingGuidelinesRespectHeading.
  ///
  /// In en, this message translates to:
  /// **'Be kind and keep CraftSky safe'**
  String get onboardingGuidelinesRespectHeading;

  /// No description provided for @onboardingGuidelinesRespectBody.
  ///
  /// In en, this message translates to:
  /// **'Respect other people and help keep CraftSky safe for everyone. We do not allow harassment, hate speech, scams, spam, sexually explicit content or content materially created by generative AI. Businesses are welcome when they are transparent about commercial relationships and follow the same rules as everyone else.'**
  String get onboardingGuidelinesRespectBody;

  /// No description provided for @onboardingGuidelinesCraftHeading.
  ///
  /// In en, this message translates to:
  /// **'Keep it craft-focused'**
  String get onboardingGuidelinesCraftHeading;

  /// No description provided for @onboardingGuidelinesCraftBody.
  ///
  /// In en, this message translates to:
  /// **'Most posts should relate to textile and fibre craft projects, materials, techniques, tools or the wider crafting community. Occasional off-topic posts are fine, but should remain secondary. Political and social expression is welcome when it connects to craft or the wider craft community.'**
  String get onboardingGuidelinesCraftBody;

  /// No description provided for @onboardingGuidelinesCheckHeading.
  ///
  /// In en, this message translates to:
  /// **'A useful check'**
  String get onboardingGuidelinesCheckHeading;

  /// No description provided for @onboardingGuidelinesCheckBody.
  ///
  /// In en, this message translates to:
  /// **'If you are unsure whether something belongs on CraftSky, ask: Does this make the community a better place? If the answer is yes, you are probably on the right track.'**
  String get onboardingGuidelinesCheckBody;

  /// No description provided for @onboardingGuidelinesViewFull.
  ///
  /// In en, this message translates to:
  /// **'View full guidelines'**
  String get onboardingGuidelinesViewFull;

  /// No description provided for @privacyTitle.
  ///
  /// In en, this message translates to:
  /// **'Privacy'**
  String get privacyTitle;

  /// No description provided for @errorReportingTitle.
  ///
  /// In en, this message translates to:
  /// **'Error reporting'**
  String get errorReportingTitle;

  /// No description provided for @errorReportingOptIn.
  ///
  /// In en, this message translates to:
  /// **'Enable error reporting (optional)'**
  String get errorReportingOptIn;

  /// No description provided for @errorReportingDescription.
  ///
  /// In en, this message translates to:
  /// **'Send crash reports and diagnostic logs to help improve CraftSky.'**
  String get errorReportingDescription;

  /// No description provided for @errorReportingSaveError.
  ///
  /// In en, this message translates to:
  /// **'Could not update error reporting. Please try again.'**
  String get errorReportingSaveError;

  /// No description provided for @onboardingMinimumAgeDeclaration.
  ///
  /// In en, this message translates to:
  /// **'I confirm that I am at least 16 years old and accept the current CraftSky policies.'**
  String get onboardingMinimumAgeDeclaration;

  /// No description provided for @accountEligibilityTitle.
  ///
  /// In en, this message translates to:
  /// **'Account eligibility'**
  String get accountEligibilityTitle;

  /// No description provided for @accountEligibilityHeading.
  ///
  /// In en, this message translates to:
  /// **'Your account access is limited'**
  String get accountEligibilityHeading;

  /// No description provided for @accountEligibilityAppealGuidance.
  ///
  /// In en, this message translates to:
  /// **'You can appeal this decision. Safety and account-management controls remain available while we review your appeal.'**
  String get accountEligibilityAppealGuidance;

  /// No description provided for @accountEligibilityViewStanding.
  ///
  /// In en, this message translates to:
  /// **'View decision and appeal options'**
  String get accountEligibilityViewStanding;

  /// No description provided for @accountEligibilityManageAccount.
  ///
  /// In en, this message translates to:
  /// **'Manage account'**
  String get accountEligibilityManageAccount;

  /// No description provided for @onboardingSaveError.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t save your profile. Your changes are still here; try again.'**
  String get onboardingSaveError;

  /// No description provided for @onboardingLoadError.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t load your profile.'**
  String get onboardingLoadError;

  /// No description provided for @onboardingRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get onboardingRetry;

  /// No description provided for @onboardingProgressSemantics.
  ///
  /// In en, this message translates to:
  /// **'Onboarding step {current} of {total}'**
  String onboardingProgressSemantics(int current, int total);

  /// Plain self-declared business label on a full profile.
  ///
  /// In en, this message translates to:
  /// **'Business'**
  String get businessProfileLabel;

  /// Tab label for featured business products.
  ///
  /// In en, this message translates to:
  /// **'Products'**
  String get profileTabProducts;

  /// Tab label for upcoming business events.
  ///
  /// In en, this message translates to:
  /// **'Upcoming Events'**
  String get profileTabUpcomingEvents;

  /// About section heading for business types.
  ///
  /// In en, this message translates to:
  /// **'Business types'**
  String get businessTypesHeading;

  /// About section heading for business offerings.
  ///
  /// In en, this message translates to:
  /// **'Offerings'**
  String get businessOfferingsHeading;

  /// About section heading for hydrated business locality and country.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get businessLocationHeading;

  /// About section heading for authored service area text.
  ///
  /// In en, this message translates to:
  /// **'Service area'**
  String get businessServiceAreaHeading;

  /// About section heading for authored hours text.
  ///
  /// In en, this message translates to:
  /// **'Hours'**
  String get businessHoursHeading;

  /// Bounded readable fallback for an unknown safe federated business catalog value.
  ///
  /// In en, this message translates to:
  /// **'Other: {value}'**
  String businessUnknownValue(String value);

  /// Hydrated business locality followed by localized country.
  ///
  /// In en, this message translates to:
  /// **'{locality}, {country}'**
  String businessLocationValue(String locality, String country);

  /// No description provided for @businessTypeDyer.
  ///
  /// In en, this message translates to:
  /// **'Dyer'**
  String get businessTypeDyer;

  /// No description provided for @businessTypeFiberProducer.
  ///
  /// In en, this message translates to:
  /// **'Fiber producer'**
  String get businessTypeFiberProducer;

  /// No description provided for @businessTypeFiberProcessor.
  ///
  /// In en, this message translates to:
  /// **'Fiber processor'**
  String get businessTypeFiberProcessor;

  /// No description provided for @businessTypeYarnShop.
  ///
  /// In en, this message translates to:
  /// **'Yarn shop'**
  String get businessTypeYarnShop;

  /// No description provided for @businessTypeFabricShop.
  ///
  /// In en, this message translates to:
  /// **'Fabric shop'**
  String get businessTypeFabricShop;

  /// No description provided for @businessTypeCraftSupplyShop.
  ///
  /// In en, this message translates to:
  /// **'Craft supply shop'**
  String get businessTypeCraftSupplyShop;

  /// No description provided for @businessTypePatternDesigner.
  ///
  /// In en, this message translates to:
  /// **'Pattern designer'**
  String get businessTypePatternDesigner;

  /// No description provided for @businessTypeFinishedGoodsMaker.
  ///
  /// In en, this message translates to:
  /// **'Finished goods maker'**
  String get businessTypeFinishedGoodsMaker;

  /// No description provided for @businessTypeToolMaker.
  ///
  /// In en, this message translates to:
  /// **'Tool maker'**
  String get businessTypeToolMaker;

  /// No description provided for @businessTypeTeacher.
  ///
  /// In en, this message translates to:
  /// **'Teacher'**
  String get businessTypeTeacher;

  /// No description provided for @businessTypeCraftStudio.
  ///
  /// In en, this message translates to:
  /// **'Craft studio'**
  String get businessTypeCraftStudio;

  /// No description provided for @businessTypeRepairService.
  ///
  /// In en, this message translates to:
  /// **'Repair service'**
  String get businessTypeRepairService;

  /// No description provided for @businessTypeTechnicalEditor.
  ///
  /// In en, this message translates to:
  /// **'Technical editor'**
  String get businessTypeTechnicalEditor;

  /// No description provided for @businessTypePhotographer.
  ///
  /// In en, this message translates to:
  /// **'Photographer'**
  String get businessTypePhotographer;

  /// No description provided for @businessTypePublisher.
  ///
  /// In en, this message translates to:
  /// **'Publisher'**
  String get businessTypePublisher;

  /// No description provided for @businessTypeOtherCraftBusiness.
  ///
  /// In en, this message translates to:
  /// **'Other craft business'**
  String get businessTypeOtherCraftBusiness;

  /// No description provided for @businessOfferingYarn.
  ///
  /// In en, this message translates to:
  /// **'Yarn'**
  String get businessOfferingYarn;

  /// No description provided for @businessOfferingFiber.
  ///
  /// In en, this message translates to:
  /// **'Fiber'**
  String get businessOfferingFiber;

  /// No description provided for @businessOfferingFabric.
  ///
  /// In en, this message translates to:
  /// **'Fabric'**
  String get businessOfferingFabric;

  /// No description provided for @businessOfferingPatterns.
  ///
  /// In en, this message translates to:
  /// **'Patterns'**
  String get businessOfferingPatterns;

  /// No description provided for @businessOfferingKits.
  ///
  /// In en, this message translates to:
  /// **'Kits'**
  String get businessOfferingKits;

  /// No description provided for @businessOfferingNotions.
  ///
  /// In en, this message translates to:
  /// **'Notions'**
  String get businessOfferingNotions;

  /// No description provided for @businessOfferingTools.
  ///
  /// In en, this message translates to:
  /// **'Tools'**
  String get businessOfferingTools;

  /// No description provided for @businessOfferingFinishedGoods.
  ///
  /// In en, this message translates to:
  /// **'Finished goods'**
  String get businessOfferingFinishedGoods;

  /// No description provided for @businessOfferingCustomWork.
  ///
  /// In en, this message translates to:
  /// **'Custom work'**
  String get businessOfferingCustomWork;

  /// No description provided for @businessOfferingRepairs.
  ///
  /// In en, this message translates to:
  /// **'Repairs'**
  String get businessOfferingRepairs;

  /// No description provided for @businessOfferingClasses.
  ///
  /// In en, this message translates to:
  /// **'Classes'**
  String get businessOfferingClasses;

  /// No description provided for @businessOfferingStudioHire.
  ///
  /// In en, this message translates to:
  /// **'Studio hire'**
  String get businessOfferingStudioHire;

  /// No description provided for @businessOfferingWholesale.
  ///
  /// In en, this message translates to:
  /// **'Wholesale'**
  String get businessOfferingWholesale;

  /// No description provided for @businessOfferingDigitalProducts.
  ///
  /// In en, this message translates to:
  /// **'Digital products'**
  String get businessOfferingDigitalProducts;

  /// No description provided for @businessOfferingTechnicalEditing.
  ///
  /// In en, this message translates to:
  /// **'Technical editing'**
  String get businessOfferingTechnicalEditing;

  /// No description provided for @businessOfferingPhotographyServices.
  ///
  /// In en, this message translates to:
  /// **'Photography services'**
  String get businessOfferingPhotographyServices;

  /// No description provided for @businessOfferingFiberProcessing.
  ///
  /// In en, this message translates to:
  /// **'Fiber processing'**
  String get businessOfferingFiberProcessing;

  /// No description provided for @businessActionShop.
  ///
  /// In en, this message translates to:
  /// **'Shop'**
  String get businessActionShop;

  /// No description provided for @businessActionBrowsePatterns.
  ///
  /// In en, this message translates to:
  /// **'Browse patterns'**
  String get businessActionBrowsePatterns;

  /// No description provided for @businessActionRequestCustomOrder.
  ///
  /// In en, this message translates to:
  /// **'Request custom order'**
  String get businessActionRequestCustomOrder;

  /// No description provided for @businessActionBookClass.
  ///
  /// In en, this message translates to:
  /// **'Book class'**
  String get businessActionBookClass;

  /// No description provided for @businessActionBookAppointment.
  ///
  /// In en, this message translates to:
  /// **'Book appointment'**
  String get businessActionBookAppointment;

  /// No description provided for @businessActionViewEventCalendar.
  ///
  /// In en, this message translates to:
  /// **'View event calendar'**
  String get businessActionViewEventCalendar;

  /// No description provided for @businessActionEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get businessActionEmail;

  /// No description provided for @businessActionVisitWebsite.
  ///
  /// In en, this message translates to:
  /// **'Visit website'**
  String get businessActionVisitWebsite;

  /// No description provided for @businessActionWholesaleEnquiries.
  ///
  /// In en, this message translates to:
  /// **'Wholesale enquiries'**
  String get businessActionWholesaleEnquiries;

  /// Owner empty state in the Products profile tab.
  ///
  /// In en, this message translates to:
  /// **'Add featured products to help visitors find your work.'**
  String get businessProductsOwnerEmpty;

  /// Visitor empty state in the Products profile tab.
  ///
  /// In en, this message translates to:
  /// **'No featured products yet.'**
  String get businessProductsVisitorEmpty;

  /// Owner setup action in the Products profile tab.
  ///
  /// In en, this message translates to:
  /// **'Manage products'**
  String get businessProductsManageAction;

  /// Accessible label for a featured product external-link card.
  ///
  /// In en, this message translates to:
  /// **'Open {title} outside CraftSky'**
  String businessProductOpen(String title);

  /// Owner placeholder empty state in Upcoming Events.
  ///
  /// In en, this message translates to:
  /// **'Add an event appearance to share what’s coming up.'**
  String get businessEventsOwnerEmpty;

  /// Visitor placeholder empty state in Upcoming Events.
  ///
  /// In en, this message translates to:
  /// **'No upcoming events yet.'**
  String get businessEventsVisitorEmpty;

  /// Owner placeholder setup action in Upcoming Events.
  ///
  /// In en, this message translates to:
  /// **'Manage events'**
  String get businessEventsManageAction;

  /// Initial error in the Upcoming Events profile tab.
  ///
  /// In en, this message translates to:
  /// **'Upcoming events could not be loaded.'**
  String get businessEventsLoadError;

  /// Incremental pagination error in the Upcoming Events profile tab.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t load more events.'**
  String get businessEventsLoadMoreError;

  /// Refresh error shown while confirmed upcoming events remain visible.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t refresh upcoming events.'**
  String get businessEventsRefreshError;

  /// Action retrying an event list request.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get businessEventsRetryAction;

  /// Action requesting the next public event page.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get businessEventsLoadMoreAction;

  /// Action refreshing public upcoming events from the first page.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get businessEventsRefreshAction;

  /// Public upcoming event end-of-list state.
  ///
  /// In en, this message translates to:
  /// **'You’ve reached the end.'**
  String get businessEventsEnd;

  /// Compact display-only time label for an all-day event.
  ///
  /// In en, this message translates to:
  /// **'All day'**
  String get businessEventAllDayDisplay;

  /// Localized time range for an event.
  ///
  /// In en, this message translates to:
  /// **'{start}–{end}'**
  String businessEventTimeRange(String start, String end);

  /// Localized inclusive date range for an all-day event whose wire end is exclusive.
  ///
  /// In en, this message translates to:
  /// **'{start}–{end}, {year}'**
  String businessEventDateRange(String start, String end, int year);

  /// No description provided for @businessEventRoleOrganizer.
  ///
  /// In en, this message translates to:
  /// **'Organizer'**
  String get businessEventRoleOrganizer;

  /// No description provided for @businessEventRoleInstructor.
  ///
  /// In en, this message translates to:
  /// **'Instructor'**
  String get businessEventRoleInstructor;

  /// No description provided for @businessEventRoleVendor.
  ///
  /// In en, this message translates to:
  /// **'Vendor'**
  String get businessEventRoleVendor;

  /// No description provided for @businessEventRoleExhibitor.
  ///
  /// In en, this message translates to:
  /// **'Exhibitor'**
  String get businessEventRoleExhibitor;

  /// No description provided for @businessEventRoleSpeaker.
  ///
  /// In en, this message translates to:
  /// **'Speaker'**
  String get businessEventRoleSpeaker;

  /// No description provided for @businessEventRoleDemonstrator.
  ///
  /// In en, this message translates to:
  /// **'Demonstrator'**
  String get businessEventRoleDemonstrator;

  /// No description provided for @businessEventModeInPerson.
  ///
  /// In en, this message translates to:
  /// **'In person'**
  String get businessEventModeInPerson;

  /// No description provided for @businessEventModeOnline.
  ///
  /// In en, this message translates to:
  /// **'Online'**
  String get businessEventModeOnline;

  /// No description provided for @businessEventModeHybrid.
  ///
  /// In en, this message translates to:
  /// **'Hybrid'**
  String get businessEventModeHybrid;

  /// App bar title on event detail.
  ///
  /// In en, this message translates to:
  /// **'Event'**
  String get businessEventDetailTitle;

  /// Safe title when an event is absent, blocked, or moderated.
  ///
  /// In en, this message translates to:
  /// **'Event unavailable'**
  String get businessEventUnavailableTitle;

  /// Safe body when event detail is unavailable.
  ///
  /// In en, this message translates to:
  /// **'This event can’t be viewed.'**
  String get businessEventUnavailableBody;

  /// Title for reporting a visible business event.
  ///
  /// In en, this message translates to:
  /// **'Report event'**
  String get businessEventReportAction;

  /// Action label for reporting a visible business event.
  ///
  /// In en, this message translates to:
  /// **'Report'**
  String get businessEventReportActionShort;

  /// Generic retryable event detail error.
  ///
  /// In en, this message translates to:
  /// **'Event details could not be loaded.'**
  String get businessEventDetailLoadError;

  /// No description provided for @businessEventStatusScheduled.
  ///
  /// In en, this message translates to:
  /// **'Scheduled'**
  String get businessEventStatusScheduled;

  /// No description provided for @businessEventStatusCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get businessEventStatusCancelled;

  /// No description provided for @businessEventStatusPostponed.
  ///
  /// In en, this message translates to:
  /// **'Postponed'**
  String get businessEventStatusPostponed;

  /// No description provided for @businessEventLifecycleUpcoming.
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get businessEventLifecycleUpcoming;

  /// No description provided for @businessEventLifecyclePast.
  ///
  /// In en, this message translates to:
  /// **'Past'**
  String get businessEventLifecyclePast;

  /// No description provided for @businessEventDateLabel.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get businessEventDateLabel;

  /// No description provided for @businessEventTimeLabel.
  ///
  /// In en, this message translates to:
  /// **'Time'**
  String get businessEventTimeLabel;

  /// Business event role selector heading.
  ///
  /// In en, this message translates to:
  /// **'Your role'**
  String get businessEventRolesLabel;

  /// Event attendance mode selector label.
  ///
  /// In en, this message translates to:
  /// **'Attendance mode'**
  String get businessEventModeLabel;

  /// Event lifecycle status selector label.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get businessEventStatusLabel;

  /// No description provided for @businessEventLifecycleLabel.
  ///
  /// In en, this message translates to:
  /// **'Lifecycle'**
  String get businessEventLifecycleLabel;

  /// Event timezone selector label.
  ///
  /// In en, this message translates to:
  /// **'Timezone'**
  String get businessEventTimeZoneLabel;

  /// Optional event venue field label.
  ///
  /// In en, this message translates to:
  /// **'Venue'**
  String get businessEventVenueLabel;

  /// No description provided for @businessEventPublishedLabel.
  ///
  /// In en, this message translates to:
  /// **'Published'**
  String get businessEventPublishedLabel;

  /// Friendly event publication date copy.
  ///
  /// In en, this message translates to:
  /// **'Published {date}'**
  String businessEventPublishedOn(String date);

  /// External action opening hydrated event information.
  ///
  /// In en, this message translates to:
  /// **'Event website'**
  String get businessEventWebsiteAction;

  /// External action opening hydrated event registration.
  ///
  /// In en, this message translates to:
  /// **'Register'**
  String get businessEventRegistrationAction;

  /// Title of the business product management page.
  ///
  /// In en, this message translates to:
  /// **'Products'**
  String get businessProductsSettingsTitle;

  /// Action for adding a featured product.
  ///
  /// In en, this message translates to:
  /// **'Add product'**
  String get businessProductsAdd;

  /// Empty state on the product management page.
  ///
  /// In en, this message translates to:
  /// **'No featured products yet.'**
  String get businessProductsEmpty;

  /// Owner guard shown when a regular account reaches product management.
  ///
  /// In en, this message translates to:
  /// **'Product management is available to business accounts.'**
  String get businessProductsUnavailable;

  /// Error shown when product management cannot load.
  ///
  /// In en, this message translates to:
  /// **'Products could not be loaded.'**
  String get businessProductsLoadError;

  /// Action for retrying product management loading.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get businessProductsRetry;

  /// Conflict warning for a stale complete business declaration.
  ///
  /// In en, this message translates to:
  /// **'These business details changed elsewhere. Reload the complete current profile before trying again.'**
  String get businessProductsConflict;

  /// Action that replaces a stale product draft with the complete current profile.
  ///
  /// In en, this message translates to:
  /// **'Reload current profile'**
  String get businessProductsReload;

  /// Bounded error shown after product validation or save failure.
  ///
  /// In en, this message translates to:
  /// **'Products could not be saved. Check the fields and try again.'**
  String get businessProductsSaveError;

  /// Recoverable product image upload failure.
  ///
  /// In en, this message translates to:
  /// **'The image could not be uploaded. Try again.'**
  String get businessProductsUploadError;

  /// Accessible busy label while a business surface loads.
  ///
  /// In en, this message translates to:
  /// **'Loading business information'**
  String get businessLoading;

  /// Accessible busy label while business changes are saved.
  ///
  /// In en, this message translates to:
  /// **'Saving business information'**
  String get businessSaving;

  /// Accessible busy label while a business image uploads.
  ///
  /// In en, this message translates to:
  /// **'Uploading image'**
  String get businessImageUploading;

  /// Accessible authored product count and limit.
  ///
  /// In en, this message translates to:
  /// **'{count} of {limit} products'**
  String businessProductsCount(int count, int limit);

  /// Accessible action for editing a product.
  ///
  /// In en, this message translates to:
  /// **'Edit {title}'**
  String businessProductEdit(String title);

  /// Accessible action for removing a product.
  ///
  /// In en, this message translates to:
  /// **'Remove {title}'**
  String businessProductRemove(String title);

  /// Title for confirming immediate product removal.
  ///
  /// In en, this message translates to:
  /// **'Remove product?'**
  String get businessProductRemoveConfirmTitle;

  /// Message for confirming immediate product removal.
  ///
  /// In en, this message translates to:
  /// **'Remove {title} from your featured products? This change is saved immediately.'**
  String businessProductRemoveConfirmMessage(String title);

  /// Destructive confirmation action for removing a product.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get businessProductRemoveConfirm;

  /// Cancellation action for retaining a product.
  ///
  /// In en, this message translates to:
  /// **'Keep product'**
  String get businessProductRemoveCancel;

  /// Accessible action for moving a product earlier.
  ///
  /// In en, this message translates to:
  /// **'Move {title} up'**
  String businessProductMoveUp(String title);

  /// Accessible action for moving a product later.
  ///
  /// In en, this message translates to:
  /// **'Move {title} down'**
  String businessProductMoveDown(String title);

  /// Heading for the new product editor.
  ///
  /// In en, this message translates to:
  /// **'Add product'**
  String get businessProductEditorAddTitle;

  /// Heading for the existing product editor.
  ///
  /// In en, this message translates to:
  /// **'Edit product'**
  String get businessProductEditorEditTitle;

  /// Product title field label.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get businessProductTitleLabel;

  /// Product HTTPS destination field label.
  ///
  /// In en, this message translates to:
  /// **'Destination'**
  String get businessProductDestinationLabel;

  /// Example HTTPS destination in the product editor.
  ///
  /// In en, this message translates to:
  /// **'https://example.com/product'**
  String get businessProductDestinationHint;

  /// Optional canonical product price amount field label.
  ///
  /// In en, this message translates to:
  /// **'Amount'**
  String get businessProductAmountLabel;

  /// Optional ISO currency code field label.
  ///
  /// In en, this message translates to:
  /// **'Currency'**
  String get businessProductCurrencyLabel;

  /// Optional product image alt text field label.
  ///
  /// In en, this message translates to:
  /// **'Image description'**
  String get businessProductAltLabel;

  /// Action for selecting a required product image.
  ///
  /// In en, this message translates to:
  /// **'Add image'**
  String get businessProductAddImage;

  /// Action for replacing a saved product image.
  ///
  /// In en, this message translates to:
  /// **'Replace image'**
  String get businessProductReplaceImage;

  /// Action for explicitly removing a product image draft.
  ///
  /// In en, this message translates to:
  /// **'Remove image'**
  String get businessProductRemoveImage;

  /// Action for applying one product editor draft to the manager.
  ///
  /// In en, this message translates to:
  /// **'Save product'**
  String get businessProductSave;

  /// Action for closing the product editor without applying changes.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get businessProductCancel;

  /// Required product title validation.
  ///
  /// In en, this message translates to:
  /// **'Add a title.'**
  String get businessProductTitleRequired;

  /// Product title limit validation.
  ///
  /// In en, this message translates to:
  /// **'Use 150 characters or fewer.'**
  String get businessProductTitleTooLong;

  /// Product destination validation.
  ///
  /// In en, this message translates to:
  /// **'Enter a credential-free HTTPS link.'**
  String get businessProductDestinationInvalid;

  /// Validation shown when another featured product already uses this destination.
  ///
  /// In en, this message translates to:
  /// **'Use a different destination. Each product must link to a unique page.'**
  String get businessProductDestinationDuplicate;

  /// Required product image validation.
  ///
  /// In en, this message translates to:
  /// **'Add an image.'**
  String get businessProductImageRequired;

  /// Canonical optional product price validation.
  ///
  /// In en, this message translates to:
  /// **'Enter a canonical amount and uppercase ISO currency code, or clear both.'**
  String get businessProductPriceInvalid;

  /// Title and submit action for a new business event.
  ///
  /// In en, this message translates to:
  /// **'Create event'**
  String get businessEventCreateTitle;

  /// Title for editing a business event.
  ///
  /// In en, this message translates to:
  /// **'Edit event'**
  String get businessEventEditTitle;

  /// Submit action for an existing business event.
  ///
  /// In en, this message translates to:
  /// **'Save event'**
  String get businessEventSave;

  /// Event composer field guidance.
  ///
  /// In en, this message translates to:
  /// **'Autumn yarn fair'**
  String get businessEventNameHint;

  /// Event composer field guidance.
  ///
  /// In en, this message translates to:
  /// **'Meet local makers, browse handmade goods and join a workshop.'**
  String get businessEventSummaryHint;

  /// Event composer field guidance.
  ///
  /// In en, this message translates to:
  /// **'Bristol Craft Hall'**
  String get businessEventVenueHint;

  /// Event composer field guidance.
  ///
  /// In en, this message translates to:
  /// **'https://your-business.com/events/autumn-fair'**
  String get businessEventUriHint;

  /// Event composer field guidance.
  ///
  /// In en, this message translates to:
  /// **'https://your-business.com/events/autumn-fair/book'**
  String get businessEventRegistrationUriHint;

  /// Event composer field guidance.
  ///
  /// In en, this message translates to:
  /// **'Select Timezone'**
  String get businessEventTimeZoneHint;

  /// Event composer field guidance.
  ///
  /// In en, this message translates to:
  /// **'Select Attendance mode'**
  String get businessEventModeHint;

  /// Event composer field guidance.
  ///
  /// In en, this message translates to:
  /// **'Select Status'**
  String get businessEventStatusHint;

  /// Placeholder for the event role multi-select.
  ///
  /// In en, this message translates to:
  /// **'Select roles'**
  String get businessEventRolesSearchHint;

  /// Event composer field guidance.
  ///
  /// In en, this message translates to:
  /// **'Choose up to 4 roles.'**
  String get businessEventRolesHint;

  /// Event composer field guidance.
  ///
  /// In en, this message translates to:
  /// **'Select date'**
  String get businessEventDateHint;

  /// Event composer field guidance.
  ///
  /// In en, this message translates to:
  /// **'End is the first date after the event, in the selected timezone.'**
  String get businessEventAllDayHint;

  /// Event name field label.
  ///
  /// In en, this message translates to:
  /// **'Event name'**
  String get businessEventNameLabel;

  /// Required event name validation.
  ///
  /// In en, this message translates to:
  /// **'Add an event name.'**
  String get businessEventNameRequired;

  /// Event start date and time field label.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get businessEventStartLabel;

  /// Event end date and time field label.
  ///
  /// In en, this message translates to:
  /// **'End'**
  String get businessEventEndLabel;

  /// Placeholder for an event date and time picker.
  ///
  /// In en, this message translates to:
  /// **'Select date and time'**
  String get businessEventDateTimeHint;

  /// Hint for local event boundary input.
  ///
  /// In en, this message translates to:
  /// **'YYYY-MM-DD HH:MM'**
  String get businessEventTimeHint;

  /// Invalid event boundary validation.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid start and end.'**
  String get businessEventTimeInvalid;

  /// Validation shown when an event end is not after its start.
  ///
  /// In en, this message translates to:
  /// **'End must be after start.'**
  String get businessEventEndAfterStart;

  /// All-day event toggle label.
  ///
  /// In en, this message translates to:
  /// **'All-day event'**
  String get businessEventAllDay;

  /// Required event role validation.
  ///
  /// In en, this message translates to:
  /// **'Choose at least one role.'**
  String get businessEventRolesRequired;

  /// Optional event summary field label.
  ///
  /// In en, this message translates to:
  /// **'Summary'**
  String get businessEventSummaryLabel;

  /// Optional event information link field label.
  ///
  /// In en, this message translates to:
  /// **'Event link'**
  String get businessEventUriLabel;

  /// Optional event registration link field label.
  ///
  /// In en, this message translates to:
  /// **'Registration link'**
  String get businessEventRegistrationUriLabel;

  /// Optional event image alt text label.
  ///
  /// In en, this message translates to:
  /// **'Image description'**
  String get businessEventImageDescriptionLabel;

  /// Action for adding an optional event image.
  ///
  /// In en, this message translates to:
  /// **'Add image'**
  String get businessEventAddImage;

  /// Action for replacing an event image.
  ///
  /// In en, this message translates to:
  /// **'Replace image'**
  String get businessEventReplaceImage;

  /// Action for removing an event image.
  ///
  /// In en, this message translates to:
  /// **'Remove image'**
  String get businessEventRemoveImage;

  /// Recoverable event image upload failure.
  ///
  /// In en, this message translates to:
  /// **'The image could not be uploaded. Try again.'**
  String get businessEventUploadError;

  /// Bounded event form validation message.
  ///
  /// In en, this message translates to:
  /// **'Check the event details and try again.'**
  String get businessEventValidationError;

  /// Event boundary falls in a skipped daylight-saving time.
  ///
  /// In en, this message translates to:
  /// **'This time does not exist in the selected time zone. Choose another time.'**
  String get businessEventTimeDoesNotExist;

  /// Link to the account that published an event.
  ///
  /// In en, this message translates to:
  /// **'View creator profile'**
  String get businessEventCreatorProfileAction;

  /// Label explaining another account's roles at an event.
  ///
  /// In en, this message translates to:
  /// **'Creator\'s roles'**
  String get businessEventCreatorRolesLabel;

  /// Event detail mutation failure message.
  ///
  /// In en, this message translates to:
  /// **'The action could not be completed. Try again.'**
  String get businessEventActionError;

  /// Event mutation failure message.
  ///
  /// In en, this message translates to:
  /// **'The event could not be saved. Try again.'**
  String get businessEventSaveError;

  /// Stale event conflict warning.
  ///
  /// In en, this message translates to:
  /// **'This event changed elsewhere. Reload the current event before trying again.'**
  String get businessEventConflict;

  /// Action for reloading an event after conflict.
  ///
  /// In en, this message translates to:
  /// **'Reload current event'**
  String get businessEventReload;

  /// Unsaved event confirmation title.
  ///
  /// In en, this message translates to:
  /// **'Discard event changes?'**
  String get businessEventDiscardTitle;

  /// Unsaved event confirmation body.
  ///
  /// In en, this message translates to:
  /// **'Your unsaved event changes will be lost.'**
  String get businessEventDiscardMessage;

  /// Confirm discarding event edits.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get businessEventDiscard;

  /// Cancel discarding event edits.
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get businessEventKeepEditing;

  /// Owner explanation for an event suppressed because the account is not a business.
  ///
  /// In en, this message translates to:
  /// **'Your account is not currently presented as a business.'**
  String get businessEventDiagnosticOwnerNotBusiness;

  /// Owner explanation for an invalid event time range.
  ///
  /// In en, this message translates to:
  /// **'The event’s time range is invalid.'**
  String get businessEventDiagnosticInvalidTimeRange;

  /// Owner explanation for an event exceeding the duration limit.
  ///
  /// In en, this message translates to:
  /// **'The event is longer than the supported limit.'**
  String get businessEventDiagnosticDurationExceedsLimit;

  /// Owner explanation for a moderated event record.
  ///
  /// In en, this message translates to:
  /// **'This event is hidden by moderation.'**
  String get businessEventDiagnosticRecordModerated;

  /// Owner explanation for an event excluded because it ended.
  ///
  /// In en, this message translates to:
  /// **'This event has ended.'**
  String get businessEventDiagnosticEnded;

  /// Owner explanation for a cancelled event.
  ///
  /// In en, this message translates to:
  /// **'This event is cancelled.'**
  String get businessEventDiagnosticCancelled;

  /// Owner explanation for a postponed event.
  ///
  /// In en, this message translates to:
  /// **'This event is postponed.'**
  String get businessEventDiagnosticPostponed;

  /// Title of the owner event management page.
  ///
  /// In en, this message translates to:
  /// **'Events'**
  String get businessEventsSettingsTitle;

  /// Owner event management upcoming tab.
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get businessEventsUpcomingTab;

  /// Owner event management history tab.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get businessEventsHistoryTab;

  /// Owner guard shown when a regular account reaches event management.
  ///
  /// In en, this message translates to:
  /// **'Event management is available to business accounts.'**
  String get businessEventsUnavailable;

  /// Initial owner event management loading error.
  ///
  /// In en, this message translates to:
  /// **'Events could not be loaded.'**
  String get businessEventsOwnerLoadError;

  /// Owner event refresh error retaining confirmed rows.
  ///
  /// In en, this message translates to:
  /// **'Events could not be refreshed.'**
  String get businessEventsOwnerRefreshError;

  /// Empty state for owner upcoming events.
  ///
  /// In en, this message translates to:
  /// **'No upcoming events yet.'**
  String get businessEventsUpcomingEmpty;

  /// Empty state for owner event history.
  ///
  /// In en, this message translates to:
  /// **'No event history yet.'**
  String get businessEventsHistoryEmpty;

  /// Accessible menu label for managing one owner event.
  ///
  /// In en, this message translates to:
  /// **'Manage {name}'**
  String businessEventManage(String name);

  /// Owner action opening event editing.
  ///
  /// In en, this message translates to:
  /// **'Edit event'**
  String get businessEventEditAction;

  /// Owner lifecycle action setting an event to cancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancel event'**
  String get businessEventCancelAction;

  /// Owner lifecycle action setting an event to postponed.
  ///
  /// In en, this message translates to:
  /// **'Postpone event'**
  String get businessEventPostponeAction;

  /// Owner action starting destructive event deletion.
  ///
  /// In en, this message translates to:
  /// **'Delete event'**
  String get businessEventDeleteAction;

  /// Destructive event deletion confirmation title.
  ///
  /// In en, this message translates to:
  /// **'Delete this event?'**
  String get businessEventDeleteConfirmTitle;

  /// Destructive event deletion confirmation body.
  ///
  /// In en, this message translates to:
  /// **'This permanently deletes the event record from your account.'**
  String get businessEventDeleteConfirmMessage;

  /// Action confirming permanent event deletion.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get businessEventDeleteConfirmAction;

  /// Title for subscription settings and management.
  ///
  /// In en, this message translates to:
  /// **'Subscriptions'**
  String get subscriptionsTitle;

  /// Label for a locked Plus feature.
  ///
  /// In en, this message translates to:
  /// **'{feature} requires Plus'**
  String plusFeatureRequired(String feature);

  /// Title and accessibility label for a paid feature before subscriptions launch.
  ///
  /// In en, this message translates to:
  /// **'{feature} is coming soon'**
  String plusFeatureComingSoon(String feature);

  /// Explanation for a paid feature before subscriptions launch.
  ///
  /// In en, this message translates to:
  /// **'{feature} isn\'t available yet. We\'ll let you know when it launches.'**
  String plusFeatureComingSoonExplanation(String feature);

  /// Feature-specific upgrade explanation.
  ///
  /// In en, this message translates to:
  /// **'Subscribe to Plus or Business to use {feature}.'**
  String plusFeatureExplanation(String feature);

  /// Button opening the subscription settings page from a locked feature.
  ///
  /// In en, this message translates to:
  /// **'Learn about subscriptions'**
  String get plusFeatureLearnMore;

  /// Shown while paid access cannot be confirmed.
  ///
  /// In en, this message translates to:
  /// **'Subscription access is unavailable. Try again before using {feature}.'**
  String plusFeatureAccessUnavailable(String feature);

  /// Owner notice while a future scheduled post lacks effective Plus access.
  ///
  /// In en, this message translates to:
  /// **'Plus is required before this scheduled post can publish.'**
  String get scheduledPostSubscriptionPending;

  /// Owner error for a due scheduled post blocked by subscription lapse.
  ///
  /// In en, this message translates to:
  /// **'This post was not published because Plus access ended. Edit it to schedule again after subscribing.'**
  String get scheduledPostSubscriptionMissed;

  /// Standard subscription tier label.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get subscriptionsTierFree;

  /// Plus subscription tier label.
  ///
  /// In en, this message translates to:
  /// **'Plus'**
  String get subscriptionsTierPlus;

  /// Business subscription tier label.
  ///
  /// In en, this message translates to:
  /// **'Business'**
  String get subscriptionsTierBusiness;

  /// Localized monthly tier price.
  ///
  /// In en, this message translates to:
  /// **'{price} / month'**
  String subscriptionsTierPrice(String price);

  /// Fallback when the store price cannot be loaded.
  ///
  /// In en, this message translates to:
  /// **'Price unavailable'**
  String get subscriptionsPriceUnavailable;

  /// Short Plus feature summary shown on every Plus subscription card.
  ///
  /// In en, this message translates to:
  /// **'Schedule posts, Saved folders, Profile customisation, Pinned posts, Follower growth.'**
  String get subscriptionsPlusBenefits;

  /// Short Business feature summary shown on every Business subscription card.
  ///
  /// In en, this message translates to:
  /// **'Everything in Plus, Featured products, Profile action button, Business details and events.'**
  String get subscriptionsBusinessBenefits;

  /// Open a tier paywall or its subscription management details.
  ///
  /// In en, this message translates to:
  /// **'View details'**
  String get subscriptionsViewDetails;

  /// Tier badge loading label.
  ///
  /// In en, this message translates to:
  /// **'Loading tier'**
  String get subscriptionsTierLoading;

  /// Tier badge error label.
  ///
  /// In en, this message translates to:
  /// **'Tier unavailable'**
  String get subscriptionsTierUnavailable;

  /// Current AppView-authoritative access tier.
  ///
  /// In en, this message translates to:
  /// **'Current access: {tier}'**
  String subscriptionsEffectiveAccess(String tier);

  /// Dormant assignment explanation.
  ///
  /// In en, this message translates to:
  /// **'Your {tier} subscription is currently inactive.'**
  String subscriptionsDormantAssignment(String tier);

  /// Privacy explanation shown to a beneficiary.
  ///
  /// In en, this message translates to:
  /// **'Subscription access is managed by the billing owner. Billing details stay private.'**
  String get subscriptionsBeneficiaryExplanation;

  /// Action switching to the retained billing owner.
  ///
  /// In en, this message translates to:
  /// **'Switch to billing owner'**
  String get subscriptionsSwitchToOwner;

  /// First-time billing owner setup heading.
  ///
  /// In en, this message translates to:
  /// **'Choose a billing owner'**
  String get subscriptionsChooseOwnerTitle;

  /// Permanent billing owner warning.
  ///
  /// In en, this message translates to:
  /// **'Use this account to manage subscriptions on this device. If it already owns a Craftsky subscription, we\'ll reconnect it here. Billing ownership can\'t be moved to a different account.'**
  String get subscriptionsChooseOwnerBody;

  /// Action confirming permanent billing ownership.
  ///
  /// In en, this message translates to:
  /// **'Use this account'**
  String get subscriptionsChooseOwnerAction;

  /// Interrupted setup state.
  ///
  /// In en, this message translates to:
  /// **'Billing setup is incomplete for this account.'**
  String get subscriptionsSetupIncomplete;

  /// Retry interrupted owner setup.
  ///
  /// In en, this message translates to:
  /// **'Retry setup'**
  String get subscriptionsRetrySetup;

  /// Inactive owner guidance.
  ///
  /// In en, this message translates to:
  /// **'Switch to the billing owner to review or manage subscriptions.'**
  String get subscriptionsOwnerInactive;

  /// Missing retained owner guidance.
  ///
  /// In en, this message translates to:
  /// **'The billing owner must sign in again before subscriptions can be managed.'**
  String get subscriptionsOwnerReauthenticate;

  /// Safe recovery guidance after an owner billing account is missing or mismatched.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t confirm this account\'s billing details. Subscription changes are paused. Please contact support for help.'**
  String get subscriptionsOwnerRecoveryLocked;

  /// Shown when the billing account request requires reauthentication, not billing recovery.
  ///
  /// In en, this message translates to:
  /// **'Your sign-in has expired. Sign in to this account again to manage subscriptions.'**
  String get subscriptionsOwnerSignInRequired;

  /// Owner explanation of independent licenses and assignments.
  ///
  /// In en, this message translates to:
  /// **'Plus and Business are separate account licenses. After puchase, assign each license to a CraftSky account.'**
  String get subscriptionsIndependentLicenses;

  /// Tier has no license.
  ///
  /// In en, this message translates to:
  /// **'Available to purchase'**
  String get subscriptionsStatusAvailable;

  /// Tier currently gives access.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get subscriptionsStatusActive;

  /// Canceled subscription retaining access.
  ///
  /// In en, this message translates to:
  /// **'Canceled; access continues until the current period ends'**
  String get subscriptionsStatusCanceledAccessible;

  /// Dormant license status.
  ///
  /// In en, this message translates to:
  /// **'Not currently providing access'**
  String get subscriptionsStatusDormant;

  /// Stale AppView reconciliation state.
  ///
  /// In en, this message translates to:
  /// **'Subscription status needs refreshing'**
  String get subscriptionsStatusStale;

  /// Pending subscription state.
  ///
  /// In en, this message translates to:
  /// **'Payment or reconciliation is pending'**
  String get subscriptionsStatusPending;

  /// Safe anomaly status.
  ///
  /// In en, this message translates to:
  /// **'Subscription state needs support'**
  String get subscriptionsStatusAnomaly;

  /// Safe fallback for unknown provider status.
  ///
  /// In en, this message translates to:
  /// **'Status unavailable'**
  String get subscriptionsStatusUnavailable;

  /// Current license assignment.
  ///
  /// In en, this message translates to:
  /// **'Assigned to {account}'**
  String subscriptionsAssignedTo(String account);

  /// Unassigned license status.
  ///
  /// In en, this message translates to:
  /// **'Not assigned'**
  String get subscriptionsUnassigned;

  /// Safe store and product context.
  ///
  /// In en, this message translates to:
  /// **'Store: {store} · Product: {product}'**
  String subscriptionsProductContext(String store, String product);

  /// Current subscription period dates.
  ///
  /// In en, this message translates to:
  /// **'Current period: {start} to {end}'**
  String subscriptionsCurrentPeriod(String start, String end);

  /// Subscription access end date.
  ///
  /// In en, this message translates to:
  /// **'Access ends: {date}'**
  String subscriptionsAccessEnds(String date);

  /// Next renewal date for an active subscription.
  ///
  /// In en, this message translates to:
  /// **'Renews on {date}'**
  String subscriptionsRenewsOn(String date);

  /// Last access date for a subscription that will not renew.
  ///
  /// In en, this message translates to:
  /// **'Access until {date}'**
  String subscriptionsAccessUntil(String date);

  /// Assignable license status.
  ///
  /// In en, this message translates to:
  /// **'License can be assigned'**
  String get subscriptionsLicenseAssignable;

  /// Non-assignable license status.
  ///
  /// In en, this message translates to:
  /// **'License cannot currently be assigned'**
  String get subscriptionsLicenseNotAssignable;

  /// Most recent reconciliation request date.
  ///
  /// In en, this message translates to:
  /// **'Reconciliation requested: {date}'**
  String subscriptionsReconciliationRequested(String date);

  /// Most recent completed reconciliation date.
  ///
  /// In en, this message translates to:
  /// **'Last reconciled: {date}'**
  String subscriptionsLastReconciled(String date);

  /// Tier purchase action.
  ///
  /// In en, this message translates to:
  /// **'Purchase {tier}'**
  String subscriptionsPurchase(String tier);

  /// Safe repurchase action after lapse.
  ///
  /// In en, this message translates to:
  /// **'Purchase {tier} again'**
  String subscriptionsRepurchase(String tier);

  /// License assignment action.
  ///
  /// In en, this message translates to:
  /// **'Assign license'**
  String get subscriptionsAssign;

  /// Helpful empty state when no signed-in account is eligible to receive a licence assignment.
  ///
  /// In en, this message translates to:
  /// **'There’s no other account available to assign this licence to. Add another account using the account switcher, then try again.'**
  String get subscriptionsNoAssignmentTargets;

  /// License unassignment action.
  ///
  /// In en, this message translates to:
  /// **'Remove assignment'**
  String get subscriptionsUnassign;

  /// Provider restore action.
  ///
  /// In en, this message translates to:
  /// **'Restore purchases'**
  String get subscriptionsRestore;

  /// Open Customer Center action.
  ///
  /// In en, this message translates to:
  /// **'Manage'**
  String get subscriptionsManage;

  /// Management instructions for a subscription purchased through the App Store.
  ///
  /// In en, this message translates to:
  /// **'Manage or change your subscription in the App Store using the Apple Account you subscribed with.'**
  String get subscriptionsManageAppStore;

  /// Management instructions for a subscription purchased through Google Play.
  ///
  /// In en, this message translates to:
  /// **'Manage or change your subscription in Google Play using the Google Account you subscribed with.'**
  String get subscriptionsManageGooglePlay;

  /// Management instructions for a subscription purchased through Stripe.
  ///
  /// In en, this message translates to:
  /// **'Manage or change your subscription through the Stripe billing portal.'**
  String get subscriptionsManageStripe;

  /// Management information for a RevenueCat Test Store subscription.
  ///
  /// In en, this message translates to:
  /// **'This RevenueCat Test Store subscription expires automatically after its test renewals.'**
  String get subscriptionsManageTestStore;

  /// Management instructions when the billing provider has no specific guidance.
  ///
  /// In en, this message translates to:
  /// **'Manage your subscription through the store or service where you subscribed.'**
  String get subscriptionsManageOriginalProvider;

  /// Refresh AppView subscription state.
  ///
  /// In en, this message translates to:
  /// **'Refresh status'**
  String get subscriptionsRefresh;

  /// Optional billing fallback explanation.
  ///
  /// In en, this message translates to:
  /// **'Purchases and subscription management are unavailable on this device. Your CraftSky account remains fully usable.'**
  String get subscriptionsBillingUnavailable;

  /// Missing offering or package message.
  ///
  /// In en, this message translates to:
  /// **'This subscription option is unavailable right now.'**
  String get subscriptionsOfferingUnavailable;

  /// Safe provider failure message.
  ///
  /// In en, this message translates to:
  /// **'The subscription provider could not complete that action.'**
  String get subscriptionsProviderFailure;

  /// Assignment conflict message.
  ///
  /// In en, this message translates to:
  /// **'That license is already assigned. Refresh to see its current assignment.'**
  String get subscriptionsAssignmentConflict;

  /// Assignment cooldown message.
  ///
  /// In en, this message translates to:
  /// **'That license cannot be reassigned yet. Try again after the reassignment wait ends.'**
  String get subscriptionsAssignmentCooldown;

  /// Missing license message.
  ///
  /// In en, this message translates to:
  /// **'That license is no longer available. Refresh to update this page.'**
  String get subscriptionsLicenseNotFound;

  /// Ineligible assignment target message.
  ///
  /// In en, this message translates to:
  /// **'That account cannot receive this license.'**
  String get subscriptionsTargetIneligible;

  /// Unauthorized billing action message.
  ///
  /// In en, this message translates to:
  /// **'Your session can no longer make that billing change. Sign in again and retry.'**
  String get subscriptionsUnauthorized;

  /// Generic non-provider billing action failure.
  ///
  /// In en, this message translates to:
  /// **'That subscription change could not be completed. Refresh and try again.'**
  String get subscriptionsActionFailed;

  /// Reconciliation timeout message.
  ///
  /// In en, this message translates to:
  /// **'Your provider action completed. CraftSky is waiting for confirmed subscription status.'**
  String get subscriptionsPendingRefresh;

  /// Combined accessible tier card action label.
  ///
  /// In en, this message translates to:
  /// **'{tier}: {status}. {action}'**
  String subscriptionsActionSemantic(String tier, String status, String action);

  /// Assignment confirmation title.
  ///
  /// In en, this message translates to:
  /// **'Assign this license?'**
  String get subscriptionsAssignmentConfirmTitle;

  /// Assignment target confirmation.
  ///
  /// In en, this message translates to:
  /// **'Assign {tier} to {account}?'**
  String subscriptionsAssignmentConfirmBody(String tier, String account);

  /// Cooldown warning shown before changing a license target.
  ///
  /// In en, this message translates to:
  /// **'After this change, the license cannot be assigned to another account for seven days.'**
  String get subscriptionsReassignmentCooldown;

  /// Move an assigned license to another retained account.
  ///
  /// In en, this message translates to:
  /// **'Change assignment'**
  String get subscriptionsReassign;

  /// Reassignment confirmation title.
  ///
  /// In en, this message translates to:
  /// **'Change this assignment?'**
  String get subscriptionsReassignmentConfirmTitle;

  /// Unassignment confirmation title.
  ///
  /// In en, this message translates to:
  /// **'Remove this assignment?'**
  String get subscriptionsUnassignmentConfirmTitle;

  /// Unassignment access and cooldown warning.
  ///
  /// In en, this message translates to:
  /// **'The assigned account will lose paid access. Changing it again may require a seven-day wait.'**
  String get subscriptionsUnassignmentConfirmBody;

  /// Settings row and owner moderation page title.
  ///
  /// In en, this message translates to:
  /// **'Account standing'**
  String get accountStandingTitle;

  /// Current account state when there is no active enforcement.
  ///
  /// In en, this message translates to:
  /// **'Your account is in good standing'**
  String get moderationStandingGood;

  /// Current account state when strikes are active without suspension.
  ///
  /// In en, this message translates to:
  /// **'Your account has active moderation action'**
  String get moderationStandingActionRequired;

  /// Current account state during moderation suspension.
  ///
  /// In en, this message translates to:
  /// **'Your account is suspended'**
  String get moderationStandingSuspended;

  /// Active strike count and policy threshold.
  ///
  /// In en, this message translates to:
  /// **'Active strikes: {count} of the {threshold} strike suspension threshold.'**
  String moderationStandingCount(int count, int threshold);

  /// Threshold suspension explanation.
  ///
  /// In en, this message translates to:
  /// **'The account is suspended because the active-strike threshold has been reached.'**
  String get moderationStandingThresholdDetail;

  /// Severe suspension explanation.
  ///
  /// In en, this message translates to:
  /// **'The account is suspended because of a severe policy decision.'**
  String get moderationStandingSevereDetail;

  /// Safe standing load failure.
  ///
  /// In en, this message translates to:
  /// **'Account standing could not be loaded.'**
  String get moderationStandingLoadError;

  /// Owner moderation history heading.
  ///
  /// In en, this message translates to:
  /// **'Moderation history'**
  String get moderationHistoryTitle;

  /// Owner moderation history empty-state title.
  ///
  /// In en, this message translates to:
  /// **'No moderation history'**
  String get moderationHistoryEmptyTitle;

  /// Owner moderation history empty-state explanation.
  ///
  /// In en, this message translates to:
  /// **'There are no moderation decisions to show for this account.'**
  String get moderationHistoryEmptyBody;

  /// Safe owner moderation history load failure.
  ///
  /// In en, this message translates to:
  /// **'Moderation history could not be loaded.'**
  String get moderationHistoryLoadError;

  /// Action retrying a moderation request.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get moderationRetryAction;

  /// Action loading another moderation history page.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get moderationHistoryLoadMore;

  /// Progress label while loading another moderation history page.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get moderationHistoryLoadingMore;

  /// Action retrying failed moderation history pagination.
  ///
  /// In en, this message translates to:
  /// **'Try loading more again'**
  String get moderationHistoryRetryMore;

  /// Accessible owner moderation entry label.
  ///
  /// In en, this message translates to:
  /// **'Moderation history entry {reference}'**
  String moderationHistoryEntrySemantics(String reference);

  /// Local date and time of a moderation event.
  ///
  /// In en, this message translates to:
  /// **'{date} at {time}'**
  String moderationHistoryOccurredAt(String date, String time);

  /// Heading for moderation effects.
  ///
  /// In en, this message translates to:
  /// **'Consequences'**
  String get moderationConsequencesTitle;

  /// Moderation effect, state, and stored expiry date.
  ///
  /// In en, this message translates to:
  /// **'{effect} · {state} · Until {date}'**
  String moderationEffectWithExpiry(String effect, String state, String date);

  /// Formal account warning effect.
  ///
  /// In en, this message translates to:
  /// **'Formal warning'**
  String get moderationEffectFormalWarning;

  /// Viewer-facing content warning effect.
  ///
  /// In en, this message translates to:
  /// **'Viewer warning'**
  String get moderationEffectViewerWarning;

  /// Content visibility hide effect.
  ///
  /// In en, this message translates to:
  /// **'Content hidden'**
  String get moderationEffectHidden;

  /// App View content takedown effect.
  ///
  /// In en, this message translates to:
  /// **'Content removed from CraftSky'**
  String get moderationEffectRemoved;

  /// Account strike effect.
  ///
  /// In en, this message translates to:
  /// **'Account strike'**
  String get moderationEffectStrike;

  /// Severe account suspension effect.
  ///
  /// In en, this message translates to:
  /// **'Severe suspension'**
  String get moderationEffectSevereSuspension;

  /// Forward-compatible unknown moderation effect label.
  ///
  /// In en, this message translates to:
  /// **'Policy action'**
  String get moderationEffectPolicyAction;

  /// Active moderation effect state.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get moderationEffectActive;

  /// Historical moderation effect application action.
  ///
  /// In en, this message translates to:
  /// **'Applied'**
  String get moderationEffectApplied;

  /// Expired moderation effect state.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get moderationEffectExpired;

  /// Negated moderation effect state.
  ///
  /// In en, this message translates to:
  /// **'Overturned'**
  String get moderationEffectOverturned;

  /// Restored suspension state.
  ///
  /// In en, this message translates to:
  /// **'Access restored'**
  String get moderationEffectRestored;

  /// Inactive moderation effect state.
  ///
  /// In en, this message translates to:
  /// **'No longer active'**
  String get moderationEffectNoLongerActive;

  /// Controlled moderation reason.
  ///
  /// In en, this message translates to:
  /// **'Harassment'**
  String get moderationReasonHarassment;

  /// Controlled moderation reason.
  ///
  /// In en, this message translates to:
  /// **'Hate or hateful conduct'**
  String get moderationReasonHate;

  /// Controlled moderation reason.
  ///
  /// In en, this message translates to:
  /// **'Spam'**
  String get moderationReasonSpam;

  /// Controlled moderation reason.
  ///
  /// In en, this message translates to:
  /// **'Misleading content'**
  String get moderationReasonMisleading;

  /// Controlled moderation reason.
  ///
  /// In en, this message translates to:
  /// **'Suspected AI-generated content'**
  String get moderationReasonSuspectedAi;

  /// Controlled moderation reason.
  ///
  /// In en, this message translates to:
  /// **'Adult or graphic content'**
  String get moderationReasonAdultOrGraphic;

  /// Controlled moderation reason.
  ///
  /// In en, this message translates to:
  /// **'Impersonation'**
  String get moderationReasonImpersonation;

  /// Controlled moderation reason.
  ///
  /// In en, this message translates to:
  /// **'Off-topic content'**
  String get moderationReasonOffTopic;

  /// Controlled moderation reason.
  ///
  /// In en, this message translates to:
  /// **'Intellectual property'**
  String get moderationReasonIntellectualProperty;

  /// Controlled moderation reason.
  ///
  /// In en, this message translates to:
  /// **'Other illegal content'**
  String get moderationReasonIllegalContent;

  /// Controlled moderation reason.
  ///
  /// In en, this message translates to:
  /// **'Fraud or scam'**
  String get moderationReasonFraudOrScam;

  /// Controlled moderation reason; not ordinary distress or help-seeking.
  ///
  /// In en, this message translates to:
  /// **'Self-harm policy violation'**
  String get moderationReasonSelfHarm;

  /// Controlled moderation reason.
  ///
  /// In en, this message translates to:
  /// **'Other policy issue'**
  String get moderationReasonOther;

  /// Forward-compatible moderation reason label.
  ///
  /// In en, this message translates to:
  /// **'Policy decision'**
  String get moderationReasonPolicy;

  /// Account snapshot label.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get moderationSubjectAccount;

  /// Post snapshot label.
  ///
  /// In en, this message translates to:
  /// **'Post'**
  String get moderationSubjectPost;

  /// Action opening the moderated post inside CraftSky.
  ///
  /// In en, this message translates to:
  /// **'View post'**
  String get moderationViewPost;

  /// Business-event snapshot label.
  ///
  /// In en, this message translates to:
  /// **'Event'**
  String get moderationSubjectEvent;

  /// Safe snapshot fallback label.
  ///
  /// In en, this message translates to:
  /// **'Subject reference unavailable'**
  String get moderationSubjectUnavailable;

  /// Action opening a prefilled moderation appeal email.
  ///
  /// In en, this message translates to:
  /// **'Appeal by email'**
  String get moderationAppealAction;

  /// Appeal email address clipboard fallback.
  ///
  /// In en, this message translates to:
  /// **'Copy email address'**
  String get moderationCopyAppealAddress;

  /// Public moderation reference clipboard fallback.
  ///
  /// In en, this message translates to:
  /// **'Copy case reference'**
  String get moderationCopyCaseReference;

  /// Appeal availability state.
  ///
  /// In en, this message translates to:
  /// **'An appeal can be requested by email.'**
  String get moderationAppealAvailable;

  /// Confirmed pending appeal state.
  ///
  /// In en, this message translates to:
  /// **'Appeal under review'**
  String get moderationAppealPending;

  /// Upheld appeal outcome.
  ///
  /// In en, this message translates to:
  /// **'Decision upheld after appeal'**
  String get moderationAppealUpheld;

  /// Changed appeal outcome.
  ///
  /// In en, this message translates to:
  /// **'Decision changed after appeal'**
  String get moderationAppealChanged;

  /// Forward-compatible appeal state.
  ///
  /// In en, this message translates to:
  /// **'Appeal status updated'**
  String get moderationAppealUpdated;

  /// Safe mailto failure with fallback guidance.
  ///
  /// In en, this message translates to:
  /// **'No email app opened. You can copy the address and case reference instead.'**
  String get moderationAppealError;

  /// Clipboard success feedback.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get moderationCopied;

  /// Safe clipboard failure feedback.
  ///
  /// In en, this message translates to:
  /// **'Could not copy. The text remains selectable.'**
  String get moderationCopyError;

  /// Report reason for stalking.
  ///
  /// In en, this message translates to:
  /// **'Stalking'**
  String get reportReasonStalking;

  /// Report reason for doxxing.
  ///
  /// In en, this message translates to:
  /// **'Doxxing'**
  String get reportReasonDoxxing;

  /// Report reason for block evasion.
  ///
  /// In en, this message translates to:
  /// **'Block evasion'**
  String get reportReasonBlockEvasion;

  /// Report reason for a privacy violation.
  ///
  /// In en, this message translates to:
  /// **'Privacy violation'**
  String get reportReasonPrivacy;

  /// Report reason for fraud.
  ///
  /// In en, this message translates to:
  /// **'Fraud'**
  String get reportReasonFraud;

  /// Report reason for a scam.
  ///
  /// In en, this message translates to:
  /// **'Scam'**
  String get reportReasonScam;

  /// Report reason for phishing.
  ///
  /// In en, this message translates to:
  /// **'Phishing'**
  String get reportReasonPhishing;

  /// Report reason for counterfeit goods.
  ///
  /// In en, this message translates to:
  /// **'Counterfeit goods'**
  String get reportReasonCounterfeit;

  /// Report reason for platform manipulation.
  ///
  /// In en, this message translates to:
  /// **'Platform manipulation'**
  String get reportReasonPlatformManipulation;

  /// Refresh independently hosted service status.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get serviceStatusTryAgain;

  /// Dismiss the current general announcement.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get serviceStatusDismiss;

  /// Informational local-time recovery estimate.
  ///
  /// In en, this message translates to:
  /// **'Estimated recovery: {time}'**
  String serviceStatusEstimatedRecovery(String time);

  /// No description provided for @chatSendViaChat.
  ///
  /// In en, this message translates to:
  /// **'Send via chat'**
  String get chatSendViaChat;

  /// No description provided for @chatShareRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent conversations'**
  String get chatShareRecent;

  /// No description provided for @chatShareSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search for someone to send this link to.'**
  String get chatShareSearchHint;

  /// No description provided for @chatShareNoResults.
  ///
  /// In en, this message translates to:
  /// **'No profiles found.'**
  String get chatShareNoResults;

  /// No description provided for @chatShareEnable.
  ///
  /// In en, this message translates to:
  /// **'Open Messages to enable direct messages'**
  String get chatShareEnable;

  /// No description provided for @recordCopyLinkAction.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get recordCopyLinkAction;

  /// Opens the native share sheet for the record link.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get recordShareLinkAction;

  /// No description provided for @recordShareLinkFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open sharing options. Please try again.'**
  String get recordShareLinkFailed;

  /// No description provided for @recordLinkCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied'**
  String get recordLinkCopied;

  /// No description provided for @recordCopyLinkFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not copy link. Please try again.'**
  String get recordCopyLinkFailed;

  /// No description provided for @postVideoThumbnailUpload.
  ///
  /// In en, this message translates to:
  /// **'Add custom thumbnail'**
  String get postVideoThumbnailUpload;

  /// Screen reader label for a thumbnail choice at a percentage of the video's duration.
  ///
  /// In en, this message translates to:
  /// **'Frame at {percent}%'**
  String postVideoThumbnailFrame(int percent);

  /// No description provided for @postVideoThumbnailRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove custom thumbnail'**
  String get postVideoThumbnailRemove;

  /// No description provided for @postVideoThumbnailPreview.
  ///
  /// In en, this message translates to:
  /// **'Video thumbnail preview'**
  String get postVideoThumbnailPreview;

  /// No description provided for @postVideoThumbnailInvalid.
  ///
  /// In en, this message translates to:
  /// **'Could not prepare the thumbnail. Choose another image.'**
  String get postVideoThumbnailInvalid;

  /// No description provided for @postVideoThumbnailUploadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not upload the thumbnail. Try again or remove it to use the automatic cover.'**
  String get postVideoThumbnailUploadFailed;

  /// Title of the local video inspection and description page.
  ///
  /// In en, this message translates to:
  /// **'Video details'**
  String get postComposeVideoDetailsTitle;

  /// No description provided for @postComposeVideoPreviewHeading.
  ///
  /// In en, this message translates to:
  /// **'Video'**
  String get postComposeVideoPreviewHeading;

  /// No description provided for @postComposeVideoThumbnailHeading.
  ///
  /// In en, this message translates to:
  /// **'Thumbnail'**
  String get postComposeVideoThumbnailHeading;

  /// No description provided for @postComposeVideoAltTextHeading.
  ///
  /// In en, this message translates to:
  /// **'Alt text'**
  String get postComposeVideoAltTextHeading;

  /// Shown when local preview preparation fails without removing the selected attachment.
  ///
  /// In en, this message translates to:
  /// **'This video can’t be previewed here. You can still add a description and publish it.'**
  String get postVideoLocalPreviewUnavailable;

  /// Title of the photo attachment editing page.
  ///
  /// In en, this message translates to:
  /// **'Photo details'**
  String get postComposePhotoDetailsTitle;

  /// Summary guidance for a single attached composer photo.
  ///
  /// In en, this message translates to:
  /// **'Edit photo, remove it or add alt text'**
  String get postComposeEditSinglePhotoHelper;

  /// Hint on the attached photo thumbnail card.
  ///
  /// In en, this message translates to:
  /// **'Reorder photos, remove them or add alt text'**
  String get postComposeEditPhotosHelper;

  /// Action to remove all attached photos from the composer.
  ///
  /// In en, this message translates to:
  /// **'Clear all'**
  String get postComposeClearPhotos;

  /// No description provided for @chatEnableTitle.
  ///
  /// In en, this message translates to:
  /// **'Enable messaging'**
  String get chatEnableTitle;

  /// No description provided for @chatEnableExplanation.
  ///
  /// In en, this message translates to:
  /// **'Use messaging in CraftSky. Turning it off stops CraftSky message access and push notifications.'**
  String get chatEnableExplanation;

  /// No description provided for @chatOpenMessages.
  ///
  /// In en, this message translates to:
  /// **'Open messages'**
  String get chatOpenMessages;

  /// No description provided for @chatAuthorizationNeeded.
  ///
  /// In en, this message translates to:
  /// **'Approve messaging permissions to use direct messages in CraftSky.'**
  String get chatAuthorizationNeeded;

  /// No description provided for @chatSharedInboxDisclosure.
  ///
  /// In en, this message translates to:
  /// **'This is your shared Bluesky inbox, showing conversations with CraftSky members, including those started in other apps. Read, accept, mute and leave actions also affect those apps.'**
  String get chatSharedInboxDisclosure;

  /// No description provided for @chatStorageDisclosure.
  ///
  /// In en, this message translates to:
  /// **'Messages are stored by Bluesky, outside public PDS records. They are not end-to-end encrypted.'**
  String get chatStorageDisclosure;

  /// No description provided for @chatReportDisclosure.
  ///
  /// In en, this message translates to:
  /// **'Message reports go to Bluesky only. CraftSky moderators do not receive these reports.'**
  String get chatReportDisclosure;

  /// No description provided for @chatPushTitle.
  ///
  /// In en, this message translates to:
  /// **'CraftSky push notifications'**
  String get chatPushTitle;

  /// No description provided for @chatPushDisclosure.
  ///
  /// In en, this message translates to:
  /// **'Receive CraftSky push notifications about new messages.'**
  String get chatPushDisclosure;

  /// No description provided for @chatSharedNotifications.
  ///
  /// In en, this message translates to:
  /// **'Bluesky notification preferences'**
  String get chatSharedNotifications;

  /// No description provided for @chatSharedNotificationsExplanation.
  ///
  /// In en, this message translates to:
  /// **'These preferences are shared with Bluesky.'**
  String get chatSharedNotificationsExplanation;

  /// No description provided for @chatSharedNotificationsUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Could not load Bluesky notification preferences.'**
  String get chatSharedNotificationsUnavailable;

  /// No description provided for @chatSharedPushFor.
  ///
  /// In en, this message translates to:
  /// **'Push notifications for {category}'**
  String chatSharedPushFor(String category);

  /// No description provided for @chatReportTitle.
  ///
  /// In en, this message translates to:
  /// **'Report message'**
  String get chatReportTitle;

  /// No description provided for @chatReportEvidenceDisclosure.
  ///
  /// In en, this message translates to:
  /// **'Bluesky will receive a reference to this message, your selected reason and any explanation. CraftSky does not send a copied transcript.'**
  String get chatReportEvidenceDisclosure;

  /// No description provided for @chatReportReasonLabel.
  ///
  /// In en, this message translates to:
  /// **'Reason'**
  String get chatReportReasonLabel;

  /// No description provided for @chatReportReasonSpam.
  ///
  /// In en, this message translates to:
  /// **'Spam'**
  String get chatReportReasonSpam;

  /// No description provided for @chatReportReasonViolation.
  ///
  /// In en, this message translates to:
  /// **'Illegal or prohibited content'**
  String get chatReportReasonViolation;

  /// No description provided for @chatReportReasonMisleading.
  ///
  /// In en, this message translates to:
  /// **'Misleading content'**
  String get chatReportReasonMisleading;

  /// No description provided for @chatReportReasonSexual.
  ///
  /// In en, this message translates to:
  /// **'Sexual content'**
  String get chatReportReasonSexual;

  /// No description provided for @chatReportReasonRude.
  ///
  /// In en, this message translates to:
  /// **'Harassment or abuse'**
  String get chatReportReasonRude;

  /// No description provided for @chatReportReasonOther.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get chatReportReasonOther;

  /// No description provided for @chatReportExplanationLabel.
  ///
  /// In en, this message translates to:
  /// **'Explanation (optional)'**
  String get chatReportExplanationLabel;

  /// No description provided for @chatReportInvalidExplanation.
  ///
  /// In en, this message translates to:
  /// **'Use at most 2,000 characters and 20,000 UTF-8 bytes. Your explanation has been kept for editing.'**
  String get chatReportInvalidExplanation;

  /// No description provided for @chatReportAction.
  ///
  /// In en, this message translates to:
  /// **'Report to Bluesky'**
  String get chatReportAction;

  /// No description provided for @chatReportConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Report sent to Bluesky.'**
  String get chatReportConfirmed;

  /// No description provided for @chatReportFailed.
  ///
  /// In en, this message translates to:
  /// **'Bluesky did not accept this report. Your explanation has been kept.'**
  String get chatReportFailed;

  /// No description provided for @chatReportUncertain.
  ///
  /// In en, this message translates to:
  /// **'We could not confirm whether Bluesky received this report. Your explanation has been kept; it will not be sent again automatically.'**
  String get chatReportUncertain;

  /// No description provided for @chatMessageDeleted.
  ///
  /// In en, this message translates to:
  /// **'Message deleted'**
  String get chatMessageDeleted;

  /// No description provided for @chatMessageUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Unsupported message'**
  String get chatMessageUnsupported;

  /// No description provided for @chatSharedRecord.
  ///
  /// In en, this message translates to:
  /// **'Shared link'**
  String get chatSharedRecord;

  /// No description provided for @chatOpenSharedRecord.
  ///
  /// In en, this message translates to:
  /// **'Open shared link'**
  String get chatOpenSharedRecord;

  /// No description provided for @chatReplyAction.
  ///
  /// In en, this message translates to:
  /// **'Reply'**
  String get chatReplyAction;

  /// No description provided for @chatReplyContext.
  ///
  /// In en, this message translates to:
  /// **'Reply to message'**
  String get chatReplyContext;

  /// No description provided for @chatReplyContextSender.
  ///
  /// In en, this message translates to:
  /// **'Reply to {name}'**
  String chatReplyContextSender(String name);

  /// No description provided for @chatYou.
  ///
  /// In en, this message translates to:
  /// **'you'**
  String get chatYou;

  /// No description provided for @chatReplyUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Original message unavailable'**
  String get chatReplyUnavailable;

  /// No description provided for @chatCancelReply.
  ///
  /// In en, this message translates to:
  /// **'Cancel reply'**
  String get chatCancelReply;

  /// No description provided for @chatJumpToReply.
  ///
  /// In en, this message translates to:
  /// **'Jump to original message'**
  String get chatJumpToReply;

  /// No description provided for @chatReactAction.
  ///
  /// In en, this message translates to:
  /// **'React'**
  String get chatReactAction;

  /// No description provided for @chatAddReaction.
  ///
  /// In en, this message translates to:
  /// **'Add {emoji} reaction'**
  String chatAddReaction(String emoji);

  /// No description provided for @chatRemoveReaction.
  ///
  /// In en, this message translates to:
  /// **'Remove {emoji} reaction'**
  String chatRemoveReaction(String emoji);

  /// No description provided for @chatYouReacted.
  ///
  /// In en, this message translates to:
  /// **'You reacted {emoji}'**
  String chatYouReacted(String emoji);

  /// No description provided for @chatPeerReacted.
  ///
  /// In en, this message translates to:
  /// **'{name} reacted {emoji}'**
  String chatPeerReacted(String name, String emoji);

  /// No description provided for @chatReactionWithSnippet.
  ///
  /// In en, this message translates to:
  /// **'{activity} to {snippet}'**
  String chatReactionWithSnippet(String activity, String snippet);

  /// No description provided for @chatLoadingOlder.
  ///
  /// In en, this message translates to:
  /// **'Loading older messages'**
  String get chatLoadingOlder;

  /// No description provided for @chatInboxTitle.
  ///
  /// In en, this message translates to:
  /// **'Messages'**
  String get chatInboxTitle;

  /// No description provided for @chatInboxTab.
  ///
  /// In en, this message translates to:
  /// **'Inbox'**
  String get chatInboxTab;

  /// No description provided for @chatRequestsTab.
  ///
  /// In en, this message translates to:
  /// **'Requests'**
  String get chatRequestsTab;

  /// No description provided for @chatNewMessage.
  ///
  /// In en, this message translates to:
  /// **'New message'**
  String get chatNewMessage;

  /// No description provided for @chatSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Direct messages'**
  String get chatSettingsTitle;

  /// No description provided for @chatUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Messaging is temporarily unavailable. Try again.'**
  String get chatUnavailable;

  /// No description provided for @chatRestricted.
  ///
  /// In en, this message translates to:
  /// **'Messaging is restricted by Bluesky. Other CraftSky features are still available.'**
  String get chatRestricted;

  /// No description provided for @chatEmptyInbox.
  ///
  /// In en, this message translates to:
  /// **'No messages yet.'**
  String get chatEmptyInbox;

  /// No description provided for @chatEmptyRequests.
  ///
  /// In en, this message translates to:
  /// **'No message requests.'**
  String get chatEmptyRequests;

  /// No description provided for @chatSomeone.
  ///
  /// In en, this message translates to:
  /// **'Someone'**
  String get chatSomeone;

  /// No description provided for @chatMuted.
  ///
  /// In en, this message translates to:
  /// **'Conversation muted'**
  String get chatMuted;

  /// No description provided for @chatLoadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get chatLoadMore;

  /// No description provided for @chatRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get chatRefresh;

  /// No description provided for @chatMarkRead.
  ///
  /// In en, this message translates to:
  /// **'Mark as read'**
  String get chatMarkRead;

  /// No description provided for @chatMarkAllRead.
  ///
  /// In en, this message translates to:
  /// **'Mark all as read'**
  String get chatMarkAllRead;

  /// No description provided for @chatMarkReadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t confirm all messages were marked as read.'**
  String get chatMarkReadFailed;

  /// No description provided for @chatAcceptRequest.
  ///
  /// In en, this message translates to:
  /// **'Accept request'**
  String get chatAcceptRequest;

  /// No description provided for @chatIgnoreRequest.
  ///
  /// In en, this message translates to:
  /// **'Ignore'**
  String get chatIgnoreRequest;

  /// No description provided for @chatRequestExplanation.
  ///
  /// In en, this message translates to:
  /// **'Accept this shared message request before sending a reply. Reading it does not accept it.'**
  String get chatRequestExplanation;

  /// No description provided for @chatComposeLabel.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get chatComposeLabel;

  /// No description provided for @chatSend.
  ///
  /// In en, this message translates to:
  /// **'Send message'**
  String get chatSend;

  /// No description provided for @chatSending.
  ///
  /// In en, this message translates to:
  /// **'Sending…'**
  String get chatSending;

  /// No description provided for @chatSendFailed.
  ///
  /// In en, this message translates to:
  /// **'This message was not sent.'**
  String get chatSendFailed;

  /// No description provided for @chatSendUncertain.
  ///
  /// In en, this message translates to:
  /// **'We could not confirm whether this message was sent. Your text is kept. It will not be sent again automatically.'**
  String get chatSendUncertain;

  /// No description provided for @chatCheckStatus.
  ///
  /// In en, this message translates to:
  /// **'Check status'**
  String get chatCheckStatus;

  /// No description provided for @chatDiscardMessage.
  ///
  /// In en, this message translates to:
  /// **'Discard message'**
  String get chatDiscardMessage;

  /// No description provided for @chatRecoverySaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save delivery recovery on this device.'**
  String get chatRecoverySaveFailed;

  /// No description provided for @chatMessageInvalid.
  ///
  /// In en, this message translates to:
  /// **'Write a nonblank message with at most 1,000 characters and 10,000 UTF-8 bytes.'**
  String get chatMessageInvalid;

  /// No description provided for @chatCannotSend.
  ///
  /// In en, this message translates to:
  /// **'You cannot send to this conversation right now.'**
  String get chatCannotSend;

  /// No description provided for @chatSendAgain.
  ///
  /// In en, this message translates to:
  /// **'Send again'**
  String get chatSendAgain;

  /// No description provided for @chatSendAgainWarning.
  ///
  /// In en, this message translates to:
  /// **'The earlier message may already have been sent. Sending it again could create a duplicate. Any newer text in the message field will be kept.'**
  String get chatSendAgainWarning;

  /// No description provided for @chatIncomingTitle.
  ///
  /// In en, this message translates to:
  /// **'Who can message me'**
  String get chatIncomingTitle;

  /// No description provided for @chatIncomingExplanation.
  ///
  /// In en, this message translates to:
  /// **'This setting is shared with Bluesky and other apps. Changes may take time to appear there and do not remove existing conversations.'**
  String get chatIncomingExplanation;

  /// No description provided for @chatIncomingEveryone.
  ///
  /// In en, this message translates to:
  /// **'Everyone'**
  String get chatIncomingEveryone;

  /// No description provided for @chatIncomingFollowing.
  ///
  /// In en, this message translates to:
  /// **'People I follow'**
  String get chatIncomingFollowing;

  /// No description provided for @chatIncomingNobody.
  ///
  /// In en, this message translates to:
  /// **'Nobody'**
  String get chatIncomingNobody;

  /// No description provided for @chatPolicyUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Reconnect with incoming-message settings permission to change this shared setting.'**
  String get chatPolicyUnavailable;

  /// No description provided for @chatSearchCraftsky.
  ///
  /// In en, this message translates to:
  /// **'Search CraftSky profiles'**
  String get chatSearchCraftsky;

  /// No description provided for @chatStartConversation.
  ///
  /// In en, this message translates to:
  /// **'Start conversation'**
  String get chatStartConversation;

  /// No description provided for @chatRecipientUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This person cannot receive a new message from you right now.'**
  String get chatRecipientUnavailable;

  /// No description provided for @chatConversationActions.
  ///
  /// In en, this message translates to:
  /// **'Conversation actions'**
  String get chatConversationActions;

  /// No description provided for @chatMute.
  ///
  /// In en, this message translates to:
  /// **'Mute conversation'**
  String get chatMute;

  /// No description provided for @chatUnmute.
  ///
  /// In en, this message translates to:
  /// **'Unmute conversation'**
  String get chatUnmute;

  /// No description provided for @chatLeaveTitle.
  ///
  /// In en, this message translates to:
  /// **'Leave conversation'**
  String get chatLeaveTitle;

  /// No description provided for @chatLeave.
  ///
  /// In en, this message translates to:
  /// **'Leave'**
  String get chatLeave;

  /// Deletes a message from the viewer's inbox only.
  ///
  /// In en, this message translates to:
  /// **'Delete for me'**
  String get chatDeleteForMe;

  /// Confirmation title for deleting a message from the viewer's inbox.
  ///
  /// In en, this message translates to:
  /// **'Delete message for me?'**
  String get chatDeleteMessageTitle;

  /// Clarifies that message deletion does not unsend or delete the recipient's copy.
  ///
  /// In en, this message translates to:
  /// **'This removes the message from your view of the conversation. The other person will still be able to see it.'**
  String get chatDeleteMessageBody;

  /// Feedback only after confirmed message deletion.
  ///
  /// In en, this message translates to:
  /// **'Message deleted for you.'**
  String get chatDeleteMessageSuccess;

  /// No description provided for @chatLeaveExplanation.
  ///
  /// In en, this message translates to:
  /// **'Leaving also affects your shared inbox in other apps. CraftSky will stop showing this conversation; this does not delete the other person’s messages.'**
  String get chatLeaveExplanation;

  /// No description provided for @chatUnreadConversations.
  ///
  /// In en, this message translates to:
  /// **'{count} unread conversations'**
  String chatUnreadConversations(String count);

  /// No description provided for @chatSyncStale.
  ///
  /// In en, this message translates to:
  /// **'Messages may be out of date. Your loaded messages and current text are kept.'**
  String get chatSyncStale;

  /// No description provided for @chatSyncUpdating.
  ///
  /// In en, this message translates to:
  /// **'Updating your shared inbox…'**
  String get chatSyncUpdating;

  /// No description provided for @chatPreviewPost.
  ///
  /// In en, this message translates to:
  /// **'CraftSky post'**
  String get chatPreviewPost;

  /// No description provided for @chatPreviewProfile.
  ///
  /// In en, this message translates to:
  /// **'CraftSky profile'**
  String get chatPreviewProfile;

  /// No description provided for @chatPreviewEvent.
  ///
  /// In en, this message translates to:
  /// **'CraftSky event'**
  String get chatPreviewEvent;

  /// No description provided for @chatReviewPermissions.
  ///
  /// In en, this message translates to:
  /// **'Review messaging permissions'**
  String get chatReviewPermissions;

  /// No description provided for @chatLastUpdated.
  ///
  /// In en, this message translates to:
  /// **'Last updated {time}'**
  String chatLastUpdated(String time);

  /// No description provided for @projectComposerAdditionalCraftsLabel.
  ///
  /// In en, this message translates to:
  /// **'Additional crafts'**
  String get projectComposerAdditionalCraftsLabel;

  /// No description provided for @projectComposerAdditionalCraftsSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Find other crafts used in this project'**
  String get projectComposerAdditionalCraftsSearchHint;

  /// No description provided for @serviceStatusUpdateTitle.
  ///
  /// In en, this message translates to:
  /// **'Update required'**
  String get serviceStatusUpdateTitle;

  /// No description provided for @serviceStatusUpdateDescription.
  ///
  /// In en, this message translates to:
  /// **'Please update CraftSky to continue.'**
  String get serviceStatusUpdateDescription;

  /// No description provided for @serviceStatusUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get serviceStatusUpdate;

  /// No description provided for @serviceStatusActionFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open this action. Please try again.'**
  String get serviceStatusActionFailed;

  /// No description provided for @notificationMentionPostRow.
  ///
  /// In en, this message translates to:
  /// **'{actor} mentioned you in a post'**
  String notificationMentionPostRow(String actor);

  /// No description provided for @notificationMentionCommentRow.
  ///
  /// In en, this message translates to:
  /// **'{actor} mentioned you in a comment'**
  String notificationMentionCommentRow(String actor);

  /// No description provided for @notificationMentionReplyRow.
  ///
  /// In en, this message translates to:
  /// **'{actor} mentioned you in a reply'**
  String notificationMentionReplyRow(String actor);

  /// No description provided for @notificationQuoteCommentRow.
  ///
  /// In en, this message translates to:
  /// **'{actor} quoted your comment'**
  String notificationQuoteCommentRow(String actor);

  /// No description provided for @notificationQuoteReplyRow.
  ///
  /// In en, this message translates to:
  /// **'{actor} quoted your reply'**
  String notificationQuoteReplyRow(String actor);

  /// No description provided for @profileLinksTitle.
  ///
  /// In en, this message translates to:
  /// **'Links'**
  String get profileLinksTitle;

  /// No description provided for @profileLinksHelper.
  ///
  /// In en, this message translates to:
  /// **'Add up to 10 links'**
  String get profileLinksHelper;

  /// No description provided for @profileLinkAdd.
  ///
  /// In en, this message translates to:
  /// **'Add link'**
  String get profileLinkAdd;

  /// No description provided for @profileLinkEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit link'**
  String get profileLinkEdit;

  /// No description provided for @profileLinkUrl.
  ///
  /// In en, this message translates to:
  /// **'URL'**
  String get profileLinkUrl;

  /// No description provided for @profileLinkTitle.
  ///
  /// In en, this message translates to:
  /// **'Title (optional)'**
  String get profileLinkTitle;

  /// No description provided for @profileLinkInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter an HTTPS link. URL shorteners are not supported.'**
  String get profileLinkInvalid;

  /// No description provided for @profileLinkDuplicate.
  ///
  /// In en, this message translates to:
  /// **'This link is already on your profile.'**
  String get profileLinkDuplicate;

  /// No description provided for @profileLinkUnreachable.
  ///
  /// In en, this message translates to:
  /// **'We couldn’t reach this website. You can still save the link.'**
  String get profileLinkUnreachable;

  /// No description provided for @profileLinkSaveAnyway.
  ///
  /// In en, this message translates to:
  /// **'Save anyway'**
  String get profileLinkSaveAnyway;

  /// No description provided for @profileLinkChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking link…'**
  String get profileLinkChecking;

  /// No description provided for @profileLinkMoveEarlier.
  ///
  /// In en, this message translates to:
  /// **'Move up'**
  String get profileLinkMoveEarlier;

  /// No description provided for @profileLinkMoveLater.
  ///
  /// In en, this message translates to:
  /// **'Move down'**
  String get profileLinkMoveLater;

  /// No description provided for @profileLinkRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove link'**
  String get profileLinkRemove;

  /// No description provided for @profileLinkOpen.
  ///
  /// In en, this message translates to:
  /// **'Open link'**
  String get profileLinkOpen;

  /// No description provided for @profileLinkCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get profileLinkCopy;

  /// No description provided for @profileLinkOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t open this link.'**
  String get profileLinkOpenFailed;

  /// No description provided for @profileLinkReport.
  ///
  /// In en, this message translates to:
  /// **'Report link'**
  String get profileLinkReport;

  /// No description provided for @postEditSaveChanges.
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get postEditSaveChanges;

  /// No description provided for @postEditSuccess.
  ///
  /// In en, this message translates to:
  /// **'Changes saved'**
  String get postEditSuccess;

  /// No description provided for @postEditError.
  ///
  /// In en, this message translates to:
  /// **'Could not save changes. Please try again.'**
  String get postEditError;

  /// No description provided for @postEditSaving.
  ///
  /// In en, this message translates to:
  /// **'Saving changes…'**
  String get postEditSaving;

  /// No description provided for @postEditAction.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get postEditAction;

  /// No description provided for @postEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit post'**
  String get postEditTitle;

  /// No description provided for @postEditLoadError.
  ///
  /// In en, this message translates to:
  /// **'Could not load this post for editing. Please try again.'**
  String get postEditLoadError;

  /// No description provided for @postEditConflict.
  ///
  /// In en, this message translates to:
  /// **'This post changed. Your changes are still here. Review the current version before saving.'**
  String get postEditConflict;

  /// No description provided for @postEditReviewCurrent.
  ///
  /// In en, this message translates to:
  /// **'Review current version'**
  String get postEditReviewCurrent;

  /// No description provided for @postEditUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This post is no longer available. Your changes are still here.'**
  String get postEditUnavailable;

  /// No description provided for @postEditUnresolved.
  ///
  /// In en, this message translates to:
  /// **'Saving is not confirmed. Retry to check the same save.'**
  String get postEditUnresolved;

  /// No description provided for @postEditRetrySave.
  ///
  /// In en, this message translates to:
  /// **'Retry save'**
  String get postEditRetrySave;

  /// No description provided for @postEditCaptionLabel.
  ///
  /// In en, this message translates to:
  /// **'Caption'**
  String get postEditCaptionLabel;

  /// No description provided for @postEditContentLabel.
  ///
  /// In en, this message translates to:
  /// **'Post content'**
  String get postEditContentLabel;

  /// Actionable edit validation feedback using localized control names.
  ///
  /// In en, this message translates to:
  /// **'Check these fields and try again: {fields}.'**
  String postEditValidationFields(String fields);

  /// Accessible tooltip for the current record edit timestamp.
  ///
  /// In en, this message translates to:
  /// **'Edited {timestamp}'**
  String postEditTime(String timestamp);

  /// Chat time section for today's messages.
  ///
  /// In en, this message translates to:
  /// **'Today at {time}'**
  String chatTimeToday(String time);

  /// Chat time section for yesterday's messages.
  ///
  /// In en, this message translates to:
  /// **'Yesterday at {time}'**
  String chatTimeYesterday(String time);

  /// Chat time section with a localized date and time.
  ///
  /// In en, this message translates to:
  /// **'{date} at {time}'**
  String chatTimeDate(String date, String time);

  /// Action and form title for reporting a direct conversation to Bluesky.
  ///
  /// In en, this message translates to:
  /// **'Report conversation'**
  String get chatReportConversationTitle;

  /// Names the destination of conversation reports.
  ///
  /// In en, this message translates to:
  /// **'Conversation reports go to Bluesky only. CraftSky moderators do not receive these reports.'**
  String get chatConversationReportDisclosure;

  /// No description provided for @reportContactEmailLabel.
  ///
  /// In en, this message translates to:
  /// **'Contact email (optional)'**
  String get reportContactEmailLabel;

  /// No description provided for @reportContactEmailHelp.
  ///
  /// In en, this message translates to:
  /// **'Only CraftSky moderators can see this. Add it if you would like us to contact you about your report.'**
  String get reportContactEmailHelp;

  /// No description provided for @reportContactEmailInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid email address.'**
  String get reportContactEmailInvalid;

  /// No description provided for @accountProviderTitle.
  ///
  /// In en, this message translates to:
  /// **'Bluesky / account provider'**
  String get accountProviderTitle;

  /// No description provided for @accountProviderExplanation.
  ///
  /// In en, this message translates to:
  /// **'Your handle, password and email belong to your shared AT Protocol account. Changes made with your provider also affect other apps that use this account.'**
  String get accountProviderExplanation;

  /// No description provided for @accountHandleLabel.
  ///
  /// In en, this message translates to:
  /// **'Handle'**
  String get accountHandleLabel;

  /// No description provided for @accountDidLabel.
  ///
  /// In en, this message translates to:
  /// **'Account ID (DID)'**
  String get accountDidLabel;

  /// No description provided for @accountHostingLabel.
  ///
  /// In en, this message translates to:
  /// **'Hosting provider'**
  String get accountHostingLabel;

  /// No description provided for @accountManageProvider.
  ///
  /// In en, this message translates to:
  /// **'Manage account with provider'**
  String get accountManageProvider;

  /// No description provided for @accountChangePassword.
  ///
  /// In en, this message translates to:
  /// **'Change password in Bluesky'**
  String get accountChangePassword;

  /// No description provided for @accountProviderAvailability.
  ///
  /// In en, this message translates to:
  /// **'Available settings vary by provider. You may need to sign in again. In Bluesky account settings, select Password to change it.'**
  String get accountProviderAvailability;

  /// No description provided for @accountProviderUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Hosting details are unavailable. Try again to load your provider links.'**
  String get accountProviderUnavailable;

  /// No description provided for @accountCraftskyTitle.
  ///
  /// In en, this message translates to:
  /// **'CraftSky account'**
  String get accountCraftskyTitle;

  /// No description provided for @accountDeleteBoundary.
  ///
  /// In en, this message translates to:
  /// **'Deleting your CraftSky account removes your CraftSky data. It does not delete your Bluesky or AT Protocol account.'**
  String get accountDeleteBoundary;

  /// No description provided for @accountDeleteCraftskyAction.
  ///
  /// In en, this message translates to:
  /// **'Delete CraftSky account'**
  String get accountDeleteCraftskyAction;

  /// No description provided for @accountCopyDetail.
  ///
  /// In en, this message translates to:
  /// **'Copy account detail'**
  String get accountCopyDetail;

  /// No description provided for @accountProviderAvailabilityGeneric.
  ///
  /// In en, this message translates to:
  /// **'Available settings vary by provider. You may need to sign in again.'**
  String get accountProviderAvailabilityGeneric;

  /// Open the existing billing provider to upgrade the subscription.
  ///
  /// In en, this message translates to:
  /// **'Upgrade'**
  String get subscriptionsUpgrade;

  /// Open the existing billing provider to downgrade the subscription.
  ///
  /// In en, this message translates to:
  /// **'Downgrade'**
  String get subscriptionsDowngrade;

  /// No description provided for @challengeInfo.
  ///
  /// In en, this message translates to:
  /// **'Challenge info'**
  String get challengeInfo;

  /// No description provided for @challengeSearch.
  ///
  /// In en, this message translates to:
  /// **'Search challenge projects'**
  String get challengeSearch;

  /// No description provided for @challengeUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This challenge is unavailable.'**
  String get challengeUnavailable;

  /// No description provided for @challengeOfficial.
  ///
  /// In en, this message translates to:
  /// **'Official CraftSky challenge'**
  String get challengeOfficial;

  /// No description provided for @challengeAll.
  ///
  /// In en, this message translates to:
  /// **'All crafts'**
  String get challengeAll;

  /// No description provided for @challengeHow.
  ///
  /// In en, this message translates to:
  /// **'How to take part'**
  String get challengeHow;

  /// No description provided for @challengeRules.
  ///
  /// In en, this message translates to:
  /// **'Rules'**
  String get challengeRules;

  /// No description provided for @challengePrizes.
  ///
  /// In en, this message translates to:
  /// **'Prizes'**
  String get challengePrizes;

  /// No description provided for @challengeTerms.
  ///
  /// In en, this message translates to:
  /// **'Terms'**
  String get challengeTerms;

  /// No description provided for @challengeClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get challengeClose;

  /// No description provided for @challengeShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get challengeShare;

  /// No description provided for @challengeEnter.
  ///
  /// In en, this message translates to:
  /// **'Enter challenge'**
  String get challengeEnter;

  /// No description provided for @challengeRetryFeed.
  ///
  /// In en, this message translates to:
  /// **'Retry challenge'**
  String get challengeRetryFeed;

  /// No description provided for @challengeHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get challengeHome;

  /// No description provided for @challengeRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get challengeRetry;

  /// No description provided for @challengeMore.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get challengeMore;

  /// No description provided for @challengeEmpty.
  ///
  /// In en, this message translates to:
  /// **'No projects yet.'**
  String get challengeEmpty;

  /// No description provided for @challengeView.
  ///
  /// In en, this message translates to:
  /// **'View challenge'**
  String get challengeView;

  /// No description provided for @challengeInvitation.
  ///
  /// In en, this message translates to:
  /// **'What will you make? Share a project with #{tag} to join in.'**
  String challengeInvitation(String tag);

  /// No description provided for @challengeClosedEmpty.
  ///
  /// In en, this message translates to:
  /// **'This challenge has ended. There are no visible projects tagged #{tag}.'**
  String challengeClosedEmpty(String tag);

  /// No description provided for @challengeStarts.
  ///
  /// In en, this message translates to:
  /// **'Starts {date}'**
  String challengeStarts(String date);

  /// No description provided for @challengeEnds.
  ///
  /// In en, this message translates to:
  /// **'Ends {date}'**
  String challengeEnds(String date);

  /// No description provided for @challengeEnded.
  ///
  /// In en, this message translates to:
  /// **'Ended {date}'**
  String challengeEnded(String date);

  /// No description provided for @challengeLimit.
  ///
  /// In en, this message translates to:
  /// **'Maximum entries per person · {limit}'**
  String challengeLimit(int limit);

  /// No description provided for @challengeInstructions.
  ///
  /// In en, this message translates to:
  /// **'Create a project or edit its current post to include #{tag}. Hosts check rules and entry limits.'**
  String challengeInstructions(String tag);

  /// No description provided for @challengeBanner.
  ///
  /// In en, this message translates to:
  /// **'Entering {name}'**
  String challengeBanner(String name);

  /// No description provided for @challengeRetryDiscovery.
  ///
  /// In en, this message translates to:
  /// **'Retry challenges'**
  String get challengeRetryDiscovery;

  /// No description provided for @challengeGroup.
  ///
  /// In en, this message translates to:
  /// **'CraftSky Challenges'**
  String get challengeGroup;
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
