import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_as.dart';
import 'app_localizations_bn.dart';
import 'app_localizations_en.dart';
import 'app_localizations_gu.dart';
import 'app_localizations_hi.dart';
import 'app_localizations_kn.dart';
import 'app_localizations_ml.dart';
import 'app_localizations_ta.dart';
import 'app_localizations_ur.dart';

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
  static const List<Locale> supportedLocales = <Locale>[
    Locale('as'),
    Locale('bn'),
    Locale('en'),
    Locale('gu'),
    Locale('hi'),
    Locale('kn'),
    Locale('ml'),
    Locale('ta'),
    Locale('ur'),
  ];

  /// App interface text; do not translate saved user content. English: A fictional example to explore the layout.
  ///
  /// In en, this message translates to:
  /// **'A fictional example to explore the layout.'**
  String get msgAFictionalExampleToExploreTheLayout;

  /// App interface text; do not translate saved user content. English: About traveller IDs
  ///
  /// In en, this message translates to:
  /// **'About traveller IDs'**
  String get msgAboutTravellerIDs;

  /// App interface text; do not translate saved user content. English: Account
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get msgAccount;

  /// App interface text; do not translate saved user content. English: Add
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get msgAdd;

  /// App interface text; do not translate saved user content. English: Add document
  ///
  /// In en, this message translates to:
  /// **'Add document'**
  String get msgAddDocument;

  /// App interface text; do not translate saved user content. English: Add document type
  ///
  /// In en, this message translates to:
  /// **'Add document type'**
  String get msgAddDocumentType;

  /// App interface text; do not translate saved user content. English: Add documents to folder
  ///
  /// In en, this message translates to:
  /// **'Add documents to folder'**
  String get msgAddDocumentsToFolder;

  /// App interface text; do not translate saved user content. English: Add documents to trip
  ///
  /// In en, this message translates to:
  /// **'Add documents to trip'**
  String get msgAddDocumentsToTrip;

  /// App interface text; do not translate saved user content. English: Add family member
  ///
  /// In en, this message translates to:
  /// **'Add family member'**
  String get msgAddFamilyMember;

  /// App interface text; do not translate saved user content. English: Add family member coming later
  ///
  /// In en, this message translates to:
  /// **'Add family member coming later'**
  String get msgAddFamilyMemberComingLater;

  /// App interface text; do not translate saved user content. English: Add photo
  ///
  /// In en, this message translates to:
  /// **'Add photo'**
  String get msgAddPhoto;

  /// App interface text; do not translate saved user content. English: Add selected documents
  ///
  /// In en, this message translates to:
  /// **'Add selected documents'**
  String get msgAddSelectedDocuments;

  /// App interface text; do not translate saved user content. English: Add to trip coming later
  ///
  /// In en, this message translates to:
  /// **'Add to trip coming later'**
  String get msgAddToTripComingLater;

  /// App interface text; do not translate saved user content. English: Add to wallet
  ///
  /// In en, this message translates to:
  /// **'Add to wallet'**
  String get msgAddToWallet;

  /// App interface text; do not translate saved user content. English: All types
  ///
  /// In en, this message translates to:
  /// **'All types'**
  String get msgAllTypes;

  /// App interface text; do not translate saved user content. English: Available after a document is uploaded.
  ///
  /// In en, this message translates to:
  /// **'Available after a document is uploaded.'**
  String get msgAvailableAfterADocumentIsUploaded;

  /// App interface text; do not translate saved user content. English: Back to wallet
  ///
  /// In en, this message translates to:
  /// **'Back to wallet'**
  String get msgBackToWallet;

  /// App interface text; do not translate saved user content. English: Backup
  ///
  /// In en, this message translates to:
  /// **'Backup'**
  String get msgBackup;

  /// App interface text; do not translate saved user content. English: Backup & recovery
  ///
  /// In en, this message translates to:
  /// **'Backup & recovery'**
  String get msgBackupRecovery;

  /// App interface text; do not translate saved user content. English: Backup reminders
  ///
  /// In en, this message translates to:
  /// **'Backup reminders'**
  String get msgBackupReminders;

  /// App interface text; do not translate saved user content. English: Belongs to
  ///
  /// In en, this message translates to:
  /// **'Belongs to'**
  String get msgBelongsTo;

  /// App interface text; do not translate saved user content. English: Camera not connected
  ///
  /// In en, this message translates to:
  /// **'Camera not connected'**
  String get msgCameraNotConnected;

  /// App interface text; do not translate saved user content. English: Cancel
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get msgCancel;

  /// App interface text; do not translate saved user content. English: Capture
  ///
  /// In en, this message translates to:
  /// **'Capture'**
  String get msgCapture;

  /// App interface text; do not translate saved user content. English: Capture a new trip photo
  ///
  /// In en, this message translates to:
  /// **'Capture a new trip photo'**
  String get msgCaptureANewTripPhoto;

  /// App interface text; do not translate saved user content. English: Capture family photo
  ///
  /// In en, this message translates to:
  /// **'Capture family photo'**
  String get msgCaptureFamilyPhoto;

  /// App interface text; do not translate saved user content. English: Capture photo
  ///
  /// In en, this message translates to:
  /// **'Capture photo'**
  String get msgCapturePhoto;

  /// App interface text; do not translate saved user content. English: Capture photo coming soon
  ///
  /// In en, this message translates to:
  /// **'Capture photo coming soon'**
  String get msgCapturePhotoComingSoon;

  /// App interface text; do not translate saved user content. English: Capture profile photo
  ///
  /// In en, this message translates to:
  /// **'Capture profile photo'**
  String get msgCaptureProfilePhoto;

  /// App interface text; do not translate saved user content. English: Change profile photo
  ///
  /// In en, this message translates to:
  /// **'Change profile photo'**
  String get msgChangeProfilePhoto;

  /// App interface text; do not translate saved user content. English: Changes not saved. Try again.
  ///
  /// In en, this message translates to:
  /// **'Changes not saved. Try again.'**
  String get msgChangesNotSavedTryAgain;

  /// App interface text; do not translate saved user content. English: Check
  ///
  /// In en, this message translates to:
  /// **'Check'**
  String get msgCheck;

  /// App interface text; do not translate saved user content. English: Check recovery key
  ///
  /// In en, this message translates to:
  /// **'Check recovery key'**
  String get msgCheckRecoveryKey;

  /// App interface text; do not translate saved user content. English: Check saved wallets
  ///
  /// In en, this message translates to:
  /// **'Check saved wallets'**
  String get msgCheckSavedWallets;

  /// App interface text; do not translate saved user content. English: Choose the exact test wallet
  ///
  /// In en, this message translates to:
  /// **'Choose the exact test wallet'**
  String get msgChooseTheExactTestWallet;

  /// App interface text; do not translate saved user content. English: Choose wallet documents
  ///
  /// In en, this message translates to:
  /// **'Choose wallet documents'**
  String get msgChooseWalletDocuments;

  /// App interface text; do not translate saved user content. English: Clear search
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get msgClearSearch;

  /// App interface text; do not translate saved user content. English: Close document types
  ///
  /// In en, this message translates to:
  /// **'Close document types'**
  String get msgCloseDocumentTypes;

  /// App interface text; do not translate saved user content. English: Close photo preview
  ///
  /// In en, this message translates to:
  /// **'Close photo preview'**
  String get msgClosePhotoPreview;

  /// App interface text; do not translate saved user content. English: Collection
  ///
  /// In en, this message translates to:
  /// **'Collection'**
  String get msgCollection;

  /// App interface text; do not translate saved user content. English: Continue
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get msgContinue;

  /// App interface text; do not translate saved user content. English: Copy
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get msgCopy;

  /// App interface text; do not translate saved user content. English: Create
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get msgCreate;

  /// App interface text; do not translate saved user content. English: Create custom folder
  ///
  /// In en, this message translates to:
  /// **'Create custom folder'**
  String get msgCreateCustomFolder;

  /// App interface text; do not translate saved user content. English: Create encrypted wallet
  ///
  /// In en, this message translates to:
  /// **'Create encrypted wallet'**
  String get msgCreateEncryptedWallet;

  /// App interface text; do not translate saved user content. English: Create trip
  ///
  /// In en, this message translates to:
  /// **'Create trip'**
  String get msgCreateTrip;

  /// App interface text; do not translate saved user content. English: Create trip for VISA
  ///
  /// In en, this message translates to:
  /// **'Create trip for VISA'**
  String get msgCreateTripForVISA;

  /// App interface text; do not translate saved user content. English: Create wallet
  ///
  /// In en, this message translates to:
  /// **'Create wallet'**
  String get msgCreateWallet;

  /// App interface text; do not translate saved user content. English: Create your encrypted wallet on this phone.
  ///
  /// In en, this message translates to:
  /// **'Create your encrypted wallet on this phone.'**
  String get msgCreateYourEncryptedWalletOnThisPhone;

  /// App interface text; do not translate saved user content. English: DETAILS
  ///
  /// In en, this message translates to:
  /// **'DETAILS'**
  String get msgDETAILS;

  /// App interface text; do not translate saved user content. English: Daily
  ///
  /// In en, this message translates to:
  /// **'Daily'**
  String get msgDaily;

  /// App interface text; do not translate saved user content. English: Default sorting
  ///
  /// In en, this message translates to:
  /// **'Default sorting'**
  String get msgDefaultSorting;

  /// App interface text; do not translate saved user content. English: Delete
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get msgDelete;

  /// App interface text; do not translate saved user content. English: Delete document
  ///
  /// In en, this message translates to:
  /// **'Delete document'**
  String get msgDeleteDocument;

  /// App interface text; do not translate saved user content. English: Delete document?
  ///
  /// In en, this message translates to:
  /// **'Delete document?'**
  String get msgDeleteDocument1ac5665;

  /// App interface text; do not translate saved user content. English: Delete folder
  ///
  /// In en, this message translates to:
  /// **'Delete folder'**
  String get msgDeleteFolder;

  /// App interface text; do not translate saved user content. English: Delete folder?
  ///
  /// In en, this message translates to:
  /// **'Delete folder?'**
  String get msgDeleteFolder28b4629;

  /// App interface text; do not translate saved user content. English: Delete trip
  ///
  /// In en, this message translates to:
  /// **'Delete trip'**
  String get msgDeleteTrip;

  /// App interface text; do not translate saved user content. English: Delete trip?
  ///
  /// In en, this message translates to:
  /// **'Delete trip?'**
  String get msgDeleteTripe64fce6;

  /// App interface text; do not translate saved user content. English: Developer test · fictional files only
  ///
  /// In en, this message translates to:
  /// **'Developer test · fictional files only'**
  String get msgDeveloperTestFictionalFilesOnly;

  /// App interface text; do not translate saved user content. English: Discard
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get msgDiscard;

  /// App interface text; do not translate saved user content. English: Discard unsaved changes?
  ///
  /// In en, this message translates to:
  /// **'Discard unsaved changes?'**
  String get msgDiscardUnsavedChanges;

  /// App interface text; do not translate saved user content. English: DocSafe, refresh wallet
  ///
  /// In en, this message translates to:
  /// **'DocSafe, refresh wallet'**
  String get msgDocSafeRefreshWallet;

  /// App interface text; do not translate saved user content. English: Document
  ///
  /// In en, this message translates to:
  /// **'Document'**
  String get msgDocument;

  /// App interface text; do not translate saved user content. English: Document name
  ///
  /// In en, this message translates to:
  /// **'Document name'**
  String get msgDocumentName;

  /// App interface text; do not translate saved user content. English: Document type
  ///
  /// In en, this message translates to:
  /// **'Document type'**
  String get msgDocumentType;

  /// App interface text; do not translate saved user content. English: Done
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get msgDone;

  /// App interface text; do not translate saved user content. English: Download
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get msgDownload;

  /// App interface text; do not translate saved user content. English: Download not connected
  ///
  /// In en, this message translates to:
  /// **'Download not connected'**
  String get msgDownloadNotConnected;

  /// App interface text; do not translate saved user content. English: Download original document
  ///
  /// In en, this message translates to:
  /// **'Download original document'**
  String get msgDownloadOriginalDocument;

  /// App interface text; do not translate saved user content. English: Download original?
  ///
  /// In en, this message translates to:
  /// **'Download original?'**
  String get msgDownloadOriginal;

  /// App interface text; do not translate saved user content. English: Edit
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get msgEdit;

  /// App interface text; do not translate saved user content. English: Edit document name
  ///
  /// In en, this message translates to:
  /// **'Edit document name'**
  String get msgEditDocumentName;

  /// App interface text; do not translate saved user content. English: Edit family member
  ///
  /// In en, this message translates to:
  /// **'Edit family member'**
  String get msgEditFamilyMember;

  /// App interface text; do not translate saved user content. English: Edit folder
  ///
  /// In en, this message translates to:
  /// **'Edit folder'**
  String get msgEditFolder;

  /// App interface text; do not translate saved user content. English: Edit trip
  ///
  /// In en, this message translates to:
  /// **'Edit trip'**
  String get msgEditTrip;

  /// App interface text; do not translate saved user content. English: Encrypted storage
  ///
  /// In en, this message translates to:
  /// **'Encrypted storage'**
  String get msgEncryptedStorage;

  /// App interface text; do not translate saved user content. English: English is available. More languages are coming later.
  ///
  /// In en, this message translates to:
  /// **'English is available. More languages are coming later.'**
  String get msgEnglishIsAvailableMoreLanguagesAreComingLater;

  /// App interface text; do not translate saved user content. English: English · translations in progress
  ///
  /// In en, this message translates to:
  /// **'English · translations in progress'**
  String get msgEnglishTranslationsInProgress;

  /// App interface text; do not translate saved user content. English: Everyone
  ///
  /// In en, this message translates to:
  /// **'Everyone'**
  String get msgEveryone;

  /// App interface text; do not translate saved user content. English: Expiry date
  ///
  /// In en, this message translates to:
  /// **'Expiry date'**
  String get msgExpiryDate;

  /// App interface text; do not translate saved user content. English: Export encrypted backup
  ///
  /// In en, this message translates to:
  /// **'Export encrypted backup'**
  String get msgExportEncryptedBackup;

  /// App interface text; do not translate saved user content. English: Family members
  ///
  /// In en, this message translates to:
  /// **'Family members'**
  String get msgFamilyMembers;

  /// App interface text; do not translate saved user content. English: File selection and camera capture are coming soon.
  ///
  /// In en, this message translates to:
  /// **'File selection and camera capture are coming soon.'**
  String get msgFileSelectionAndCameraCaptureAreComingSoon;

  /// App interface text; do not translate saved user content. English: File selection not connected
  ///
  /// In en, this message translates to:
  /// **'File selection not connected'**
  String get msgFileSelectionNotConnected;

  /// App interface text; do not translate saved user content. English: Filter by family member
  ///
  /// In en, this message translates to:
  /// **'Filter by family member'**
  String get msgFilterByFamilyMember;

  /// App interface text; do not translate saved user content. English: Filter by person
  ///
  /// In en, this message translates to:
  /// **'Filter by person'**
  String get msgFilterByPerson;

  /// App interface text; do not translate saved user content. English: Filter document type
  ///
  /// In en, this message translates to:
  /// **'Filter document type'**
  String get msgFilterDocumentType;

  /// App interface text; do not translate saved user content. English: Finish
  ///
  /// In en, this message translates to:
  /// **'Finish'**
  String get msgFinish;

  /// App interface text; do not translate saved user content. English: Finish closing Download
  ///
  /// In en, this message translates to:
  /// **'Finish closing Download'**
  String get msgFinishClosingDownload;

  /// App interface text; do not translate saved user content. English: Finish closing document input
  ///
  /// In en, this message translates to:
  /// **'Finish closing document input'**
  String get msgFinishClosingDocumentInput;

  /// App interface text; do not translate saved user content. English: Finish wallet setup cleanup
  ///
  /// In en, this message translates to:
  /// **'Finish wallet setup cleanup'**
  String get msgFinishWalletSetupCleanup;

  /// App interface text; do not translate saved user content. English: Folder
  ///
  /// In en, this message translates to:
  /// **'Folder'**
  String get msgFolder;

  /// App interface text; do not translate saved user content. English: Folder name
  ///
  /// In en, this message translates to:
  /// **'Folder name'**
  String get msgFolderName;

  /// App interface text; do not translate saved user content. English: Friendly name (optional)
  ///
  /// In en, this message translates to:
  /// **'Friendly name (optional)'**
  String get msgFriendlyNameOptional;

  /// App interface text; do not translate saved user content. English: Full name
  ///
  /// In en, this message translates to:
  /// **'Full name'**
  String get msgFullName;

  /// App interface text; do not translate saved user content. English: Full number unavailable in preview
  ///
  /// In en, this message translates to:
  /// **'Full number unavailable in preview'**
  String get msgFullNumberUnavailableInPreview;

  /// App interface text; do not translate saved user content. English: In-app reminders
  ///
  /// In en, this message translates to:
  /// **'In-app reminders'**
  String get msgInAppReminders;

  /// App interface text; do not translate saved user content. English: Keep DocSafe available
  ///
  /// In en, this message translates to:
  /// **'Keep DocSafe available'**
  String get msgKeepDocSafeAvailable;

  /// App interface text; do not translate saved user content. English: Keep VISA without a trip
  ///
  /// In en, this message translates to:
  /// **'Keep VISA without a trip'**
  String get msgKeepVISAWithoutATrip;

  /// App interface text; do not translate saved user content. English: Keep editing
  ///
  /// In en, this message translates to:
  /// **'Keep editing'**
  String get msgKeepEditing;

  /// App interface text; do not translate saved user content. English: Keep editing, or return to the last saved name.
  ///
  /// In en, this message translates to:
  /// **'Keep editing, or return to the last saved name.'**
  String get msgKeepEditingOrReturnToTheLastSavedName;

  /// App interface text; do not translate saved user content. English: Keep going
  ///
  /// In en, this message translates to:
  /// **'Keep going'**
  String get msgKeepGoing;

  /// App interface text; do not translate saved user content. English: Keep your recovery key separate from your encrypted backup. Both are needed on a new phone.
  ///
  /// In en, this message translates to:
  /// **'Keep your recovery key separate from your encrypted backup. Both are needed on a new phone.'**
  String get msgKeepYourRecoveryKeySeparateFromYourEncryptedBackup;

  /// App interface text; do not translate saved user content. English: Key
  ///
  /// In en, this message translates to:
  /// **'Key'**
  String get msgKey;

  /// App interface text; do not translate saved user content. English: Language
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get msgLanguage;

  /// App interface text; do not translate saved user content. English: Language changed
  ///
  /// In en, this message translates to:
  /// **'Language changed'**
  String get msgLanguageChanged;

  /// App interface text; do not translate saved user content. English: Language preferences
  ///
  /// In en, this message translates to:
  /// **'Language preferences'**
  String get msgLanguagePreferences;

  /// App interface text; do not translate saved user content. English: Last verified backup
  ///
  /// In en, this message translates to:
  /// **'Last verified backup'**
  String get msgLastVerifiedBackup;

  /// App interface text; do not translate saved user content. English: Later
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get msgLater;

  /// App interface text; do not translate saved user content. English: Manage folder members
  ///
  /// In en, this message translates to:
  /// **'Manage folder members'**
  String get msgManageFolderMembers;

  /// App interface text; do not translate saved user content. English: Manage trip members
  ///
  /// In en, this message translates to:
  /// **'Manage trip members'**
  String get msgManageTripMembers;

  /// App interface text; do not translate saved user content. English: Member
  ///
  /// In en, this message translates to:
  /// **'Member'**
  String get msgMember;

  /// App interface text; do not translate saved user content. English: Monthly
  ///
  /// In en, this message translates to:
  /// **'Monthly'**
  String get msgMonthly;

  /// App interface text; do not translate saved user content. English: Myself
  ///
  /// In en, this message translates to:
  /// **'Myself'**
  String get msgMyself;

  /// App interface text; do not translate saved user content. English: Name
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get msgName;

  /// App interface text; do not translate saved user content. English: Name not saved
  ///
  /// In en, this message translates to:
  /// **'Name not saved'**
  String get msgNameNotSaved;

  /// App interface text; do not translate saved user content. English: New document
  ///
  /// In en, this message translates to:
  /// **'New document'**
  String get msgNewDocument;

  /// App interface text; do not translate saved user content. English: New trip
  ///
  /// In en, this message translates to:
  /// **'New trip'**
  String get msgNewTrip;

  /// App interface text; do not translate saved user content. English: Newest first
  ///
  /// In en, this message translates to:
  /// **'Newest first'**
  String get msgNewestFirst;

  /// App interface text; do not translate saved user content. English: Next
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get msgNext;

  /// App interface text; do not translate saved user content. English: Next page
  ///
  /// In en, this message translates to:
  /// **'Next page'**
  String get msgNextPage;

  /// App interface text; do not translate saved user content. English: No documents yet
  ///
  /// In en, this message translates to:
  /// **'No documents yet'**
  String get msgNoDocumentsYet;

  /// App interface text; do not translate saved user content. English: No generated test wallet yet. Prepare an enrollment with the storage probe first.
  ///
  /// In en, this message translates to:
  /// **'No generated test wallet yet. Prepare an enrollment with the storage probe first.'**
  String get msgNoGeneratedTestWalletYetPrepareAnEnrollmentWith;

  /// App interface text; do not translate saved user content. English: No languages found
  ///
  /// In en, this message translates to:
  /// **'No languages found'**
  String get msgNoLanguagesFound;

  /// App interface text; do not translate saved user content. English: No reminders
  ///
  /// In en, this message translates to:
  /// **'No reminders'**
  String get msgNoReminders;

  /// App interface text; do not translate saved user content. English: No verified backup yet
  ///
  /// In en, this message translates to:
  /// **'No verified backup yet'**
  String get msgNoVerifiedBackupYet;

  /// App interface text; do not translate saved user content. English: Notification permission is needed for phone reminders.
  ///
  /// In en, this message translates to:
  /// **'Notification permission is needed for phone reminders.'**
  String get msgNotificationPermissionIsNeededForPhoneReminders;

  /// App interface text; do not translate saved user content. English: Notifications
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get msgNotifications;

  /// App interface text; do not translate saved user content. English: Off
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get msgOff;

  /// App interface text; do not translate saved user content. English: Oldest first
  ///
  /// In en, this message translates to:
  /// **'Oldest first'**
  String get msgOldestFirst;

  /// App interface text; do not translate saved user content. English: On Android this opens the system app chooser. This browser review simulates the handoff and sends no file.
  ///
  /// In en, this message translates to:
  /// **'On Android this opens the system app chooser. This browser review simulates the handoff and sends no file.'**
  String get msgOnAndroidThisOpensTheSystemAppChooserThis;

  /// App interface text; do not translate saved user content. English: On the day
  ///
  /// In en, this message translates to:
  /// **'On the day'**
  String get msgOnTheDay;

  /// App interface text; do not translate saved user content. English: Once
  ///
  /// In en, this message translates to:
  /// **'Once'**
  String get msgOnce;

  /// App interface text; do not translate saved user content. English: One day before
  ///
  /// In en, this message translates to:
  /// **'One day before'**
  String get msgOneDayBefore;

  /// App interface text; do not translate saved user content. English: One month before
  ///
  /// In en, this message translates to:
  /// **'One month before'**
  String get msgOneMonthBefore;

  /// App interface text; do not translate saved user content. English: One week before
  ///
  /// In en, this message translates to:
  /// **'One week before'**
  String get msgOneWeekBefore;

  /// App interface text; do not translate saved user content. English: Open
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get msgOpen;

  /// App interface text; do not translate saved user content. English: Open phone settings
  ///
  /// In en, this message translates to:
  /// **'Open phone settings'**
  String get msgOpenPhoneSettings;

  /// App interface text; do not translate saved user content. English: Open restored wallet
  ///
  /// In en, this message translates to:
  /// **'Open restored wallet'**
  String get msgOpenRestoredWallet;

  /// App interface text; do not translate saved user content. English: Open wallet
  ///
  /// In en, this message translates to:
  /// **'Open wallet'**
  String get msgOpenWallet;

  /// App interface text; do not translate saved user content. English: Optional. Your document is already saved in the wallet.
  ///
  /// In en, this message translates to:
  /// **'Optional. Your document is already saved in the wallet.'**
  String get msgOptionalYourDocumentIsAlreadySavedInTheWallet;

  /// App interface text; do not translate saved user content. English: Original file sizes
  ///
  /// In en, this message translates to:
  /// **'Original file sizes'**
  String get msgOriginalFileSizes;

  /// App interface text; do not translate saved user content. English: Phone notifications
  ///
  /// In en, this message translates to:
  /// **'Phone notifications'**
  String get msgPhoneNotifications;

  /// App interface text; do not translate saved user content. English: Photo
  ///
  /// In en, this message translates to:
  /// **'Photo'**
  String get msgPhoto;

  /// App interface text; do not translate saved user content. English: Preferences
  ///
  /// In en, this message translates to:
  /// **'Preferences'**
  String get msgPreferences;

  /// App interface text; do not translate saved user content. English: Preview only · Nothing is saved
  ///
  /// In en, this message translates to:
  /// **'Preview only · Nothing is saved'**
  String get msgPreviewOnlyNothingIsSaved;

  /// App interface text; do not translate saved user content. English: Preview only · Sample information · Nothing is saved
  ///
  /// In en, this message translates to:
  /// **'Preview only · Sample information · Nothing is saved'**
  String get msgPreviewOnlySampleInformationNothingIsSaved;

  /// App interface text; do not translate saved user content. English: Preview only. File selection and saving are not available yet. Please use fictional information.
  ///
  /// In en, this message translates to:
  /// **'Preview only. File selection and saving are not available yet. Please use fictional information.'**
  String get msgPreviewOnlyFileSelectionAndSavingAreNotAvailable;

  /// App interface text; do not translate saved user content. English: Previous
  ///
  /// In en, this message translates to:
  /// **'Previous'**
  String get msgPrevious;

  /// App interface text; do not translate saved user content. English: Previous page
  ///
  /// In en, this message translates to:
  /// **'Previous page'**
  String get msgPreviousPage;

  /// App interface text; do not translate saved user content. English: Private document preview
  ///
  /// In en, this message translates to:
  /// **'Private document preview'**
  String get msgPrivateDocumentPreview;

  /// App interface text; do not translate saved user content. English: Private viewer not connected
  ///
  /// In en, this message translates to:
  /// **'Private viewer not connected'**
  String get msgPrivateViewerNotConnected;

  /// App interface text; do not translate saved user content. English: Profile
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get msgProfile;

  /// App interface text; do not translate saved user content. English: Re-upload
  ///
  /// In en, this message translates to:
  /// **'Re-upload'**
  String get msgReUpload;

  /// App interface text; do not translate saved user content. English: Recover
  ///
  /// In en, this message translates to:
  /// **'Recover'**
  String get msgRecover;

  /// App interface text; do not translate saved user content. English: Recover files on this phone
  ///
  /// In en, this message translates to:
  /// **'Recover files on this phone'**
  String get msgRecoverFilesOnThisPhone;

  /// App interface text; do not translate saved user content. English: Recovery
  ///
  /// In en, this message translates to:
  /// **'Recovery'**
  String get msgRecovery;

  /// App interface text; do not translate saved user content. English: Recovery file access is not enabled in this build.
  ///
  /// In en, this message translates to:
  /// **'Recovery file access is not enabled in this build.'**
  String get msgRecoveryFileAccessIsNotEnabledInThisBuild;

  /// App interface text; do not translate saved user content. English: Refresh wallet
  ///
  /// In en, this message translates to:
  /// **'Refresh wallet'**
  String get msgRefreshWallet;

  /// App interface text; do not translate saved user content. English: Relationship (optional)
  ///
  /// In en, this message translates to:
  /// **'Relationship (optional)'**
  String get msgRelationshipOptional;

  /// App interface text; do not translate saved user content. English: Remind me
  ///
  /// In en, this message translates to:
  /// **'Remind me'**
  String get msgRemindMe;

  /// App interface text; do not translate saved user content. English: Remove
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get msgRemove;

  /// App interface text; do not translate saved user content. English: Remove family member
  ///
  /// In en, this message translates to:
  /// **'Remove family member'**
  String get msgRemoveFamilyMember;

  /// App interface text; do not translate saved user content. English: Remove family member?
  ///
  /// In en, this message translates to:
  /// **'Remove family member?'**
  String get msgRemoveFamilyMemberd55bfdc;

  /// App interface text; do not translate saved user content. English: Remove reminder
  ///
  /// In en, this message translates to:
  /// **'Remove reminder'**
  String get msgRemoveReminder;

  /// App interface text; do not translate saved user content. English: Remove this document from your wallet?
  ///
  /// In en, this message translates to:
  /// **'Remove this document from your wallet?'**
  String get msgRemoveThisDocumentFromYourWallet;

  /// App interface text; do not translate saved user content. English: Repeat
  ///
  /// In en, this message translates to:
  /// **'Repeat'**
  String get msgRepeat;

  /// App interface text; do not translate saved user content. English: Replace
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get msgReplace;

  /// App interface text; do not translate saved user content. English: Replace document file
  ///
  /// In en, this message translates to:
  /// **'Replace document file'**
  String get msgReplaceDocumentFile;

  /// App interface text; do not translate saved user content. English: Replace file?
  ///
  /// In en, this message translates to:
  /// **'Replace file?'**
  String get msgReplaceFile;

  /// App interface text; do not translate saved user content. English: Reset filters
  ///
  /// In en, this message translates to:
  /// **'Reset filters'**
  String get msgResetFilters;

  /// App interface text; do not translate saved user content. English: Restore
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get msgRestore;

  /// App interface text; do not translate saved user content. English: Restore a separate wallet
  ///
  /// In en, this message translates to:
  /// **'Restore a separate wallet'**
  String get msgRestoreASeparateWallet;

  /// App interface text; do not translate saved user content. English: Restore encrypted backup
  ///
  /// In en, this message translates to:
  /// **'Restore encrypted backup'**
  String get msgRestoreEncryptedBackup;

  /// App interface text; do not translate saved user content. English: Retry
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get msgRetry;

  /// App interface text; do not translate saved user content. English: Retry wallet release
  ///
  /// In en, this message translates to:
  /// **'Retry wallet release'**
  String get msgRetryWalletRelease;

  /// App interface text; do not translate saved user content. English: Review unused-app and archiving settings for DocSafe.
  ///
  /// In en, this message translates to:
  /// **'Review unused-app and archiving settings for DocSafe.'**
  String get msgReviewUnusedAppAndArchivingSettingsForDocSafe;

  /// App interface text; do not translate saved user content. English: SAMPLE DOCUMENT
  ///
  /// In en, this message translates to:
  /// **'SAMPLE DOCUMENT'**
  String get msgSAMPLEDOCUMENT;

  /// App interface text; do not translate saved user content. English: Sample document
  ///
  /// In en, this message translates to:
  /// **'Sample document'**
  String get msgSampleDocument;

  /// App interface text; do not translate saved user content. English: Save
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get msgSave;

  /// App interface text; do not translate saved user content. English: Save a new recovery key
  ///
  /// In en, this message translates to:
  /// **'Save a new recovery key'**
  String get msgSaveANewRecoveryKey;

  /// App interface text; do not translate saved user content. English: Save a recovery key
  ///
  /// In en, this message translates to:
  /// **'Save a recovery key'**
  String get msgSaveARecoveryKey;

  /// App interface text; do not translate saved user content. English: Save document
  ///
  /// In en, this message translates to:
  /// **'Save document'**
  String get msgSaveDocument;

  /// App interface text; do not translate saved user content. English: Save document changes
  ///
  /// In en, this message translates to:
  /// **'Save document changes'**
  String get msgSaveDocumentChanges;

  /// App interface text; do not translate saved user content. English: Save family member
  ///
  /// In en, this message translates to:
  /// **'Save family member'**
  String get msgSaveFamilyMember;

  /// App interface text; do not translate saved user content. English: Save folder
  ///
  /// In en, this message translates to:
  /// **'Save folder'**
  String get msgSaveFolder;

  /// App interface text; do not translate saved user content. English: Save generated document
  ///
  /// In en, this message translates to:
  /// **'Save generated document'**
  String get msgSaveGeneratedDocument;

  /// App interface text; do not translate saved user content. English: Save recovery key
  ///
  /// In en, this message translates to:
  /// **'Save recovery key'**
  String get msgSaveRecoveryKey;

  /// App interface text; do not translate saved user content. English: Save reminder
  ///
  /// In en, this message translates to:
  /// **'Save reminder'**
  String get msgSaveReminder;

  /// App interface text; do not translate saved user content. English: Save to file
  ///
  /// In en, this message translates to:
  /// **'Save to file'**
  String get msgSaveToFile;

  /// App interface text; do not translate saved user content. English: Save trip
  ///
  /// In en, this message translates to:
  /// **'Save trip'**
  String get msgSaveTrip;

  /// App interface text; do not translate saved user content. English: Save trip members
  ///
  /// In en, this message translates to:
  /// **'Save trip members'**
  String get msgSaveTripMembers;

  /// App interface text; do not translate saved user content. English: Search document types
  ///
  /// In en, this message translates to:
  /// **'Search document types'**
  String get msgSearchDocumentTypes;

  /// App interface text; do not translate saved user content. English: Search documents or family
  ///
  /// In en, this message translates to:
  /// **'Search documents or family'**
  String get msgSearchDocumentsOrFamily;

  /// App interface text; do not translate saved user content. English: Search documents or people
  ///
  /// In en, this message translates to:
  /// **'Search documents or people'**
  String get msgSearchDocumentsOrPeople;

  /// App interface text; do not translate saved user content. English: Search languages
  ///
  /// In en, this message translates to:
  /// **'Search languages'**
  String get msgSearchLanguages;

  /// App interface text; do not translate saved user content. English: Search names, file types, members or trips
  ///
  /// In en, this message translates to:
  /// **'Search names, file types, members or trips'**
  String get msgSearchNamesFileTypesMembersOrTrips;

  /// App interface text; do not translate saved user content. English: Search or select a type
  ///
  /// In en, this message translates to:
  /// **'Search or select a type'**
  String get msgSearchOrSelectAType;

  /// App interface text; do not translate saved user content. English: Select
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get msgSelect;

  /// App interface text; do not translate saved user content. English: Select a new trip file
  ///
  /// In en, this message translates to:
  /// **'Select a new trip file'**
  String get msgSelectANewTripFile;

  /// App interface text; do not translate saved user content. English: Select family photo
  ///
  /// In en, this message translates to:
  /// **'Select family photo'**
  String get msgSelectFamilyPhoto;

  /// App interface text; do not translate saved user content. English: Select file
  ///
  /// In en, this message translates to:
  /// **'Select file'**
  String get msgSelectFile;

  /// App interface text; do not translate saved user content. English: Select file coming soon
  ///
  /// In en, this message translates to:
  /// **'Select file coming soon'**
  String get msgSelectFileComingSoon;

  /// App interface text; do not translate saved user content. English: Select profile photo
  ///
  /// In en, this message translates to:
  /// **'Select profile photo'**
  String get msgSelectProfilePhoto;

  /// App interface text; do not translate saved user content. English: Share
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get msgShare;

  /// App interface text; do not translate saved user content. English: Share document
  ///
  /// In en, this message translates to:
  /// **'Share document'**
  String get msgShareDocument;

  /// App interface text; do not translate saved user content. English: Share original?
  ///
  /// In en, this message translates to:
  /// **'Share original?'**
  String get msgShareOriginal;

  /// App interface text; do not translate saved user content. English: Sharing not connected
  ///
  /// In en, this message translates to:
  /// **'Sharing not connected'**
  String get msgSharingNotConnected;

  /// App interface text; do not translate saved user content. English: Show document types
  ///
  /// In en, this message translates to:
  /// **'Show document types'**
  String get msgShowDocumentTypes;

  /// App interface text; do not translate saved user content. English: Simulated authentication for fictional data. No biometric or device credential is checked.
  ///
  /// In en, this message translates to:
  /// **'Simulated authentication for fictional data. No biometric or device credential is checked.'**
  String get msgSimulatedAuthenticationForFictionalDataNoBiometricOrDevice;

  /// App interface text; do not translate saved user content. English: Skip
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get msgSkip;

  /// App interface text; do not translate saved user content. English: Sort documents
  ///
  /// In en, this message translates to:
  /// **'Sort documents'**
  String get msgSortDocuments;

  /// App interface text; do not translate saved user content. English: Stop
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get msgStop;

  /// App interface text; do not translate saved user content. English: Stop backup?
  ///
  /// In en, this message translates to:
  /// **'Stop backup?'**
  String get msgStopBackup;

  /// App interface text; do not translate saved user content. English: Stop key check?
  ///
  /// In en, this message translates to:
  /// **'Stop key check?'**
  String get msgStopKeyCheck;

  /// App interface text; do not translate saved user content. English: Stop key setup?
  ///
  /// In en, this message translates to:
  /// **'Stop key setup?'**
  String get msgStopKeySetup;

  /// App interface text; do not translate saved user content. English: Stop recovery?
  ///
  /// In en, this message translates to:
  /// **'Stop recovery?'**
  String get msgStopRecovery;

  /// App interface text; do not translate saved user content. English: Stop restore?
  ///
  /// In en, this message translates to:
  /// **'Stop restore?'**
  String get msgStopRestore;

  /// App interface text; do not translate saved user content. English: Storage usage
  ///
  /// In en, this message translates to:
  /// **'Storage usage'**
  String get msgStorageUsage;

  /// App interface text; do not translate saved user content. English: Tap to unlock
  ///
  /// In en, this message translates to:
  /// **'Tap to unlock'**
  String get msgTapToUnlock;

  /// App interface text; do not translate saved user content. English: This is a design preview. Document storage and security are still being built.
  ///
  /// In en, this message translates to:
  /// **'This is a design preview. Document storage and security are still being built.'**
  String get msgThisIsADesignPreviewDocumentStorageAndSecurity;

  /// App interface text; do not translate saved user content. English: This is a preview. Nothing you enter will be saved.
  ///
  /// In en, this message translates to:
  /// **'This is a preview. Nothing you enter will be saved.'**
  String get msgThisIsAPreviewNothingYouEnterWillBe;

  /// App interface text; do not translate saved user content. English: This saves a decrypted copy outside DocSafe. Other apps may be able to read it.
  ///
  /// In en, this message translates to:
  /// **'This saves a decrypted copy outside DocSafe. Other apps may be able to read it.'**
  String get msgThisSavesADecryptedCopyOutsideDocSafeOtherApps;

  /// App interface text; do not translate saved user content. English: Travelers
  ///
  /// In en, this message translates to:
  /// **'Travelers'**
  String get msgTravelers;

  /// App interface text; do not translate saved user content. English: Traveller IDs
  ///
  /// In en, this message translates to:
  /// **'Traveller IDs'**
  String get msgTravellerIDs;

  /// App interface text; do not translate saved user content. English: Trip
  ///
  /// In en, this message translates to:
  /// **'Trip'**
  String get msgTrip;

  /// App interface text; do not translate saved user content. English: Trip name
  ///
  /// In en, this message translates to:
  /// **'Trip name'**
  String get msgTripName;

  /// App interface text; do not translate saved user content. English: Type
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get msgType;

  /// App interface text; do not translate saved user content. English: Unlock
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get msgUnlock;

  /// App interface text; do not translate saved user content. English: Unlock private profile
  ///
  /// In en, this message translates to:
  /// **'Unlock private profile'**
  String get msgUnlockPrivateProfile;

  /// App interface text; do not translate saved user content. English: Unlock wallet
  ///
  /// In en, this message translates to:
  /// **'Unlock wallet'**
  String get msgUnlockWallet;

  /// App interface text; do not translate saved user content. English: Unlock your wallet to open your private profile.
  ///
  /// In en, this message translates to:
  /// **'Unlock your wallet to open your private profile.'**
  String get msgUnlockYourWalletToOpenYourPrivateProfile;

  /// App interface text; do not translate saved user content. English: Use an account or continue on this device. Your documents stay local.
  ///
  /// In en, this message translates to:
  /// **'Use an account or continue on this device. Your documents stay local.'**
  String get msgUseAnAccountOrContinueOnThisDeviceYour;

  /// App interface text; do not translate saved user content. English: Use saved name
  ///
  /// In en, this message translates to:
  /// **'Use saved name'**
  String get msgUseSavedName;

  /// App interface text; do not translate saved user content. English: User
  ///
  /// In en, this message translates to:
  /// **'User'**
  String get msgUser;

  /// App interface text; do not translate saved user content. English: View
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get msgView;

  /// App interface text; do not translate saved user content. English: View closed. Return to your wallet.
  ///
  /// In en, this message translates to:
  /// **'View closed. Return to your wallet.'**
  String get msgViewClosedReturnToYourWallet;

  /// App interface text; do not translate saved user content. English: View document
  ///
  /// In en, this message translates to:
  /// **'View document'**
  String get msgViewDocument;

  /// App interface text; do not translate saved user content. English: Wallet
  ///
  /// In en, this message translates to:
  /// **'Wallet'**
  String get msgWallet;

  /// App interface text; do not translate saved user content. English: Wallet changed
  ///
  /// In en, this message translates to:
  /// **'Wallet changed'**
  String get msgWalletChanged;

  /// App interface text; do not translate saved user content. English: Wallet locked
  ///
  /// In en, this message translates to:
  /// **'Wallet locked'**
  String get msgWalletLocked;

  /// App interface text; do not translate saved user content. English: Weekly
  ///
  /// In en, this message translates to:
  /// **'Weekly'**
  String get msgWeekly;

  /// App interface text; do not translate saved user content. English: Your documents will stay in your wallet.
  ///
  /// In en, this message translates to:
  /// **'Your documents will stay in your wallet.'**
  String get msgYourDocumentsWillStayInYourWallet;

  /// App interface text; do not translate saved user content. English: Your existing wallet will be kept. A file already created may remain.
  ///
  /// In en, this message translates to:
  /// **'Your existing wallet will be kept. A file already created may remain.'**
  String get msgYourExistingWalletWillBeKeptAFileAlready;

  /// App interface text; do not translate saved user content. English: Your wallet is locked
  ///
  /// In en, this message translates to:
  /// **'Your wallet is locked'**
  String get msgYourWalletIsLocked;

  /// App interface text; do not translate saved user content. English: e.g. Family holiday
  ///
  /// In en, this message translates to:
  /// **'e.g. Family holiday'**
  String get msgEGFamilyHoliday;

  /// App interface text; do not translate saved user content. English: e.g. Insurance policy
  ///
  /// In en, this message translates to:
  /// **'e.g. Insurance policy'**
  String get msgEGInsurancePolicy;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'1 day before'**
  String get msg1DayBefore;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'30 days before'**
  String get msg30DaysBefore;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'7 days before'**
  String get msg7DaysBefore;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'90 days before'**
  String get msg90DaysBefore;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Add VISA to a trip?'**
  String get msgAddVISAToATrip;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Add an optional name you’ll recognise.'**
  String get msgAddAnOptionalNameYouLlRecognise;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Add family members in User → Family to include them here.'**
  String get msgAddFamilyMembersInUserFamilyToIncludeThemHere;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Add family to link their documents.'**
  String get msgAddFamilyToLinkTheirDocuments;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Add generated document'**
  String get msgAddGeneratedDocument;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Add the people whose documents you keep. Choose their name when saving a document or grouping files in a trip or folder.'**
  String
  get msgAddThePeopleWhoseDocumentsYouKeepChooseTheirNameWhenSavingADocumentOrGroupingFilesInATripOrFolder;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'All wallet documents are already in this trip.'**
  String get msgAllWalletDocumentsAreAlreadyInThisTrip;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Anyone with this key and your backup can open your documents. Save it somewhere safe, separately from the backup.'**
  String
  get msgAnyoneWithThisKeyAndYourBackupCanOpenYourDocumentsSaveItSomewhereSafeSeparatelyFromTheBackup;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Backup due'**
  String get msgBackupDue;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Changes not saved yet'**
  String get msgChangesNotSavedYet;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Checking notification permission…'**
  String get msgCheckingNotificationPermission;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Choose a JPEG or PNG photo up to 16 MiB. Your previous photo was kept.'**
  String get msgChooseAJPEGOrPNGPhotoUpTo16MiBYourPreviousPhotoWasKept;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Choose an app to share with'**
  String get msgChooseAnAppToShareWith;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Confirm with your phone when asked.'**
  String get msgConfirmWithYourPhoneWhenAsked;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Could not finish document input. Reopen the wallet to check saved documents.'**
  String get msgCouldNotFinishDocumentInputReopenTheWalletToCheckSavedDocuments;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Could not finish. Unlock again to check your saved wallet.'**
  String get msgCouldNotFinishUnlockAgainToCheckYourSavedWallet;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Creating your encrypted wallet…'**
  String get msgCreatingYourEncryptedWallet;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Development · Generated documents only'**
  String get msgDevelopmentGeneratedDocumentsOnly;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Document saved in your wallet. Add it from the trip when ready.'**
  String get msgDocumentSavedInYourWalletAddItFromTheTripWhenReady;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Downloaded'**
  String get msgDownloaded;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Draft cancelled'**
  String get msgDraftCancelled;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Edit document'**
  String get msgEditDocument;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Enter the date on your document. DocSafe does not read it automatically.'**
  String get msgEnterTheDateOnYourDocumentDocSafeDoesNotReadItAutomatically;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Enter your name to get started'**
  String get msgEnterYourNameToGetStarted;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Existing wallet could not be loaded. Nothing was reset.'**
  String get msgExistingWalletCouldNotBeLoadedNothingWasReset;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Expiry reminder'**
  String get msgExpiryReminder;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Family'**
  String get msgFamily;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'File replaced · confirm the date'**
  String get msgFileReplacedConfirmTheDate;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'File replaced. Save to confirm the date for this file.'**
  String get msgFileReplacedSaveToConfirmTheDateForThisFile;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Finish closing the previous Download.'**
  String get msgFinishClosingThePreviousDownload;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Give your document a name you’ll recognise.'**
  String get msgGiveYourDocumentANameYouLlRecognise;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Local account · stored on this device'**
  String get msgLocalAccountStoredOnThisDevice;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Members'**
  String get msgMembers;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'New folder'**
  String get msgNewFolder;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Next backup reminder'**
  String get msgNextBackupReminder;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'No linked documents'**
  String get msgNoLinkedDocuments;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'No matching documents'**
  String get msgNoMatchingDocuments;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'No matching documents. Try another search or reset filters.'**
  String get msgNoMatchingDocumentsTryAnotherSearchOrResetFilters;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'No matching results'**
  String get msgNoMatchingResults;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'No reminders yet'**
  String get msgNoRemindersYet;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'No sample documents found.'**
  String get msgNoSampleDocumentsFound;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'No verified backup recorded'**
  String get msgNoVerifiedBackupRecorded;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Older backups still need their matching keys. Keep those files. Save the new key separately from your backup.'**
  String
  get msgOlderBackupsStillNeedTheirMatchingKeysKeepThoseFilesSaveTheNewKeySeparatelyFromYourBackup;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'On the date'**
  String get msgOnTheDate;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'On your phone, open DocSafe app settings and review unused-app or archiving settings. Your phone controls these options.'**
  String
  get msgOnYourPhoneOpenDocSafeAppSettingsAndReviewUnusedAppOrArchivingSettingsYourPhoneControlsTheseOptions;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Only Aadhar, PAN, driving licence and passport documents linked to each traveller appear here. Other documents stay in the trip’s document list.'**
  String
  get msgOnlyAadharPANDrivingLicenceAndPassportDocumentsLinkedToEachTravellerAppearHereOtherDocumentsStayIef2d833176;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Optional · set a date'**
  String get msgOptionalSetADate;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Permission allowed · private text only'**
  String get msgPermissionAllowedPrivateTextOnly;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Phone notifications are available in the Android app.'**
  String get msgPhoneNotificationsAreAvailableInTheAndroidApp;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Phone notifications are blocked. The reminder will be saved in DocSafe. Enable notifications in Preferences.'**
  String
  get msgPhoneNotificationsAreBlockedTheReminderWillBeSavedInDocSafeEnableNotificationsInPreferences;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Phone permission blocked · in-app reminders remain available'**
  String get msgPhonePermissionBlockedInAppRemindersRemainAvailable;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Photo preview unavailable'**
  String get msgPhotoPreviewUnavailable;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Private phone notifications'**
  String get msgPrivatePhoneNotifications;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Profile photos'**
  String get msgProfilePhotos;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Recover your wallet'**
  String get msgRecoverYourWallet;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Recovery key set up'**
  String get msgRecoveryKeySetUp;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Reminder changes were not confirmed. Reopen the document before retrying.'**
  String get msgReminderChangesWereNotConfirmedReopenTheDocumentBeforeRetrying;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Reminder enabled'**
  String get msgReminderEnabled;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Reminder saved in DocSafe. Phone notifications are blocked. Enable them in Preferences.'**
  String
  get msgReminderSavedInDocSafePhoneNotificationsAreBlockedEnableThemInPreferences;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Reminders'**
  String get msgReminders;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Renewal date'**
  String get msgRenewalDate;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Renewal reminder'**
  String get msgRenewalReminder;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Reopen this document'**
  String get msgReopenThisDocument;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Restore uses a backup file. Recover checks encrypted files already on this phone.'**
  String
  get msgRestoreUsesABackupFileRecoverChecksEncryptedFilesAlreadyOnThisPhone;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Restore your wallet'**
  String get msgRestoreYourWallet;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Retry cleanup'**
  String get msgRetryCleanup;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Sample trip · Nothing is saved'**
  String get msgSampleTripNothingIsSaved;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Save creates a fictional test image. The name is its label.'**
  String get msgSaveCreatesAFictionalTestImageTheNameIsItsLabel;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Saved encrypted files'**
  String get msgSavedEncryptedFiles;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get msgSaving;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Set an expiry date on an eligible document, or enable backup reminders in Preferences.'**
  String
  get msgSetAnExpiryDateOnAnEligibleDocumentOrEnableBackupRemindersInPreferences;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Set up your recovery key'**
  String get msgSetUpYourRecoveryKey;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Sort'**
  String get msgSort;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'The camera is simulated here. Use this fictional image to review the upload flow.'**
  String
  get msgTheCameraIsSimulatedHereUseThisFictionalImageToReviewTheUploadFlow;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'The file is saved in your wallet. Reopen the trip to check its links.'**
  String get msgTheFileIsSavedInYourWalletReopenTheTripToCheckItsLinks;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'These are saved file sizes. Retained history, metadata and app files also use space.'**
  String
  get msgTheseAreSavedFileSizesRetainedHistoryMetadataAndAppFilesAlsoUseSpace;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'This wallet needs a compatible version of DocSafe. Your files have been kept.'**
  String get msgThisWalletNeedsACompatibleVersionOfDocSafeYourFilesHaveBeenKept;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'This wallet needs a storage update. Your existing files have been kept.'**
  String get msgThisWalletNeedsAStorageUpdateYourExistingFilesHaveBeenKept;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Trip members'**
  String get msgTripMembers;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Use this fictional image. Real-file selection is tested separately on Android.'**
  String
  get msgUseThisFictionalImageRealFileSelectionIsTestedSeparatelyOnAndroid;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'VISA is saved in your wallet. Reopen the trip to check its links.'**
  String get msgVISAIsSavedInYourWalletReopenTheTripToCheckItsLinks;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'View documents'**
  String get msgViewDocuments;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Wallet backup'**
  String get msgWalletBackup;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Wallet changed or locked. Reopen the trip.'**
  String get msgWalletChangedOrLockedReopenTheTrip;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Wallet changed or locked. Reopen this trip.'**
  String get msgWalletChangedOrLockedReopenThisTrip;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Wallet documents'**
  String get msgWalletDocuments;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Wallet locked. Finish releasing the previous session before trying again.'**
  String get msgWalletLockedFinishReleasingThePreviousSessionBeforeTryingAgain;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Your name changes are saving…'**
  String get msgYourNameChangesAreSaving;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Your name saves automatically. Add family after it is saved.'**
  String get msgYourNameSavesAutomaticallyAddFamilyAfterItIsSaved;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Your private wallet'**
  String get msgYourPrivateWallet;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Your wallet is empty. Use Select or Capture to add a file.'**
  String get msgYourWalletIsEmptyUseSelectOrCaptureToAddAFile;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Your wallet, your choice'**
  String get msgYourWalletYourChoice;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'all'**
  String get msgAll;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Created'**
  String get msgCreated;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Updated'**
  String get msgUpdated;

  /// App-owned interface message. User text parameters must remain unchanged.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{0 files} =1{1 file} other{{count} files}}'**
  String documentFileCount(int count);

  /// App-owned interface message. User text parameters must remain unchanged.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{0 encrypted files} =1{1 encrypted file} other{{count} encrypted files}}'**
  String encryptedFileCount(int count);

  /// App-owned interface message. User text parameters must remain unchanged.
  ///
  /// In en, this message translates to:
  /// **'{documents, plural, =0{0 documents} =1{1 document} other{{documents} documents}} · {people, plural, =0{0 members} =1{1 member} other{{people} members}}'**
  String folderContentsSummary(int documents, int people);

  /// App-owned interface message. User text parameters must remain unchanged.
  ///
  /// In en, this message translates to:
  /// **'{documents, plural, =0{0 documents} =1{1 document} other{{documents} documents}} · {people, plural, =0{0 travelers} =1{1 traveler} other{{people} travelers}}'**
  String tripContentsSummary(int documents, int people);

  /// App-owned interface message. User text parameters must remain unchanged.
  ///
  /// In en, this message translates to:
  /// **'Replace the file in “{documentName}” with “{sourceName}”? The previous encrypted version will be retained.'**
  String replaceDocumentConfirmation(String documentName, String sourceName);

  /// App-owned interface message. User text parameters must remain unchanged.
  ///
  /// In en, this message translates to:
  /// **'New type: {name}'**
  String newDocumentType(String name);

  /// Built-in document type. Never translate a saved custom type with the same text.
  ///
  /// In en, this message translates to:
  /// **'Passport'**
  String get msgPassport;

  /// Built-in document type. Never translate a saved custom type with the same text.
  ///
  /// In en, this message translates to:
  /// **'Driving licence'**
  String get msgDrivingLicence;

  /// Built-in document type. Never translate a saved custom type with the same text.
  ///
  /// In en, this message translates to:
  /// **'PAN'**
  String get msgPAN;

  /// Built-in document type. Never translate a saved custom type with the same text.
  ///
  /// In en, this message translates to:
  /// **'Aadhar'**
  String get msgAadhar;

  /// Built-in document type. Never translate a saved custom type with the same text.
  ///
  /// In en, this message translates to:
  /// **'Voter ID'**
  String get msgVoterID;

  /// Built-in document type. Never translate a saved custom type with the same text.
  ///
  /// In en, this message translates to:
  /// **'Work / education ID'**
  String get msgWorkEducationID;

  /// Built-in document type. Never translate a saved custom type with the same text.
  ///
  /// In en, this message translates to:
  /// **'Insurance'**
  String get msgInsurance;

  /// Built-in document type. Never translate a saved custom type with the same text.
  ///
  /// In en, this message translates to:
  /// **'Property'**
  String get msgProperty;

  /// Built-in document type. Never translate a saved custom type with the same text.
  ///
  /// In en, this message translates to:
  /// **'Vehicle RC'**
  String get msgVehicleRC;

  /// Built-in document type. Never translate a saved custom type with the same text.
  ///
  /// In en, this message translates to:
  /// **'VISA'**
  String get msgVISA;

  /// Built-in document type. Never translate a saved custom type with the same text.
  ///
  /// In en, this message translates to:
  /// **'Travel tickets'**
  String get msgTravelTickets;

  /// Built-in document type. Never translate a saved custom type with the same text.
  ///
  /// In en, this message translates to:
  /// **'Custom document'**
  String get msgCustomDocument;

  /// Built-in document type. Never translate a saved custom type with the same text.
  ///
  /// In en, this message translates to:
  /// **'Credit card'**
  String get msgCreditCard;

  /// Built-in document type. Never translate a saved custom type with the same text.
  ///
  /// In en, this message translates to:
  /// **'Debit card'**
  String get msgDebitCard;

  /// Built-in document type. Never translate a saved custom type with the same text.
  ///
  /// In en, this message translates to:
  /// **'Flights'**
  String get msgFlights;

  /// Built-in document type. Never translate a saved custom type with the same text.
  ///
  /// In en, this message translates to:
  /// **'Stays'**
  String get msgStays;

  /// Built-in document type. Never translate a saved custom type with the same text.
  ///
  /// In en, this message translates to:
  /// **'Cabs/Rentals'**
  String get msgCabsRentals;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Check the name and select who this document belongs to.'**
  String get msgCheckTheNameAndSelectWhoThisDocumentBelongsTo;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Choose a document type from the list.'**
  String get msgChooseADocumentTypeFromTheList;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Choose another document type. Profile photos are managed in User.'**
  String get msgChooseAnotherDocumentTypeProfilePhotosAreManagedInUser;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Choose who this document belongs to.'**
  String get msgChooseWhoThisDocumentBelongsTo;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Enter a name, up to 120 characters.'**
  String get msgEnterANameUpTo120Characters;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Private viewing is unavailable. Return and try again.'**
  String get msgPrivateViewingIsUnavailableReturnAndTryAgain;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'This file cannot be viewed privately yet. The original is unchanged.'**
  String get msgThisFileCannotBeViewedPrivatelyYetTheOriginalIsUnchanged;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Use a type name of up to 80 characters.'**
  String get msgUseATypeNameOfUpTo80Characters;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Trip dates'**
  String get msgTripDates;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Clear dates'**
  String get msgClearDates;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Start date'**
  String get msgStartDate;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Return date'**
  String get msgReturnDate;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Start date · optional'**
  String get msgStartDateOptional;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Return date · optional'**
  String get msgReturnDateOptional;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Trip reminder'**
  String get msgTripReminder;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Tasks'**
  String get msgTasks;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Prepare for your trip'**
  String get msgPrepareForYourTrip;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Task options'**
  String get msgTaskOptions;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Delete task?'**
  String get msgDeleteTask;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Task'**
  String get msgTask;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'No tasks yet'**
  String get msgNoTasksYet;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get msgCompleted;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Add task'**
  String get msgAddTask;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Edit task'**
  String get msgEditTask;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Task name'**
  String get msgTaskName;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Enter a task name.'**
  String get msgEnterATaskName;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Choose when you would like to be reminded.'**
  String get msgChooseWhenYouWouldLikeToBeReminded;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Property tax reminder'**
  String get msgPropertyTaxReminder;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Travel reminder'**
  String get msgTravelReminder;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Reminder'**
  String get msgReminder;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Tax due date'**
  String get msgTaxDueDate;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Check-in date'**
  String get msgCheckInDate;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Travel date'**
  String get msgTravelDate;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Reminder date'**
  String get msgReminderDate;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Task reminder'**
  String get msgTaskReminder;

  /// App-owned planning/reminder interface. Never translate saved task titles or trip/member names.
  ///
  /// In en, this message translates to:
  /// **'Changes not saved. Return to the trip to check before retrying.'**
  String get msgChangesNotSavedReturnToTheTripToCheckBeforeRetrying;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Action cancelled.'**
  String get msgActionCancelled;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Backup did not finish. Your wallet has been kept.'**
  String get msgBackupDidNotFinishYourWalletHasBeenKept;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Backup preparation needs review. Your wallet has been kept.'**
  String get msgBackupPreparationNeedsReviewYourWalletHasBeenKept;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Backup restored into a separate wallet.'**
  String get msgBackupRestoredIntoASeparateWallet;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Changes were not confirmed. Reopen the profile before retrying.'**
  String get msgChangesWereNotConfirmedReopenTheProfileBeforeRetrying;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Choose a later date or less advance notice.'**
  String get msgChooseALaterDateOrLessAdvanceNotice;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Cleanup could not finish. Retry before leaving.'**
  String get msgCleanupCouldNotFinishRetryBeforeLeaving;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Cleanup finished. Check your saved key.'**
  String get msgCleanupFinishedCheckYourSavedKey;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Cleanup finished. Keep the selected backup file.'**
  String get msgCleanupFinishedKeepTheSelectedBackupFile;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Cleanup finished. Keep your original files.'**
  String get msgCleanupFinishedKeepYourOriginalFiles;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Cleanup needs another try. Your files have been kept.'**
  String get msgCleanupNeedsAnotherTryYourFilesHaveBeenKept;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Cleanup needs another try. Your wallet has been kept.'**
  String get msgCleanupNeedsAnotherTryYourWalletHasBeenKept;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Could not delete. Return and reopen the trip.'**
  String get msgCouldNotDeleteReturnAndReopenTheTrip;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Could not open it. Your restored wallet has been kept.'**
  String get msgCouldNotOpenItYourRestoredWalletHasBeenKept;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Could not save changes. Your saved trip is unchanged or needs reopening to check.'**
  String
  get msgCouldNotSaveChangesYourSavedTripIsUnchangedOrNeedsReopeningToCheck;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'DocSafe · generated data only'**
  String get msgDocSafeGeneratedDataOnly;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Encrypted backup saved and checked.'**
  String get msgEncryptedBackupSavedAndChecked;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Encrypted backup saved and checked. Backup history could not be updated.'**
  String get msgEncryptedBackupSavedAndCheckedBackupHistoryCouldNotBeUpdated;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Enter your full name, up to 120 characters.'**
  String get msgEnterYourFullNameUpTo120Characters;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Enter your full name.'**
  String get msgEnterYourFullName;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Key setup cancelled.'**
  String get msgKeySetupCancelled;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Key setup did not finish. Your existing wallet has been kept.'**
  String get msgKeySetupDidNotFinishYourExistingWalletHasBeenKept;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Member changes were not confirmed. Reopen the profile to check before retrying.'**
  String
  get msgMemberChangesWereNotConfirmedReopenTheProfileToCheckBeforeRetrying;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Member is saved. The photo was not confirmed; reopen the profile to check it.'**
  String get msgMemberIsSavedThePhotoWasNotConfirmedReopenTheProfileToCheckIt;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Phone notifications are unavailable or blocked. In-app reminders remain available.'**
  String
  get msgPhoneNotificationsAreUnavailableOrBlockedInAppRemindersRemainAvailable;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Private reminders'**
  String get msgPrivateReminders;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Profile changes are not ready. Try again after they finish.'**
  String get msgProfileChangesAreNotReadyTryAgainAfterTheyFinish;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Protect test vault'**
  String get msgProtectTestVault;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Recovery did not finish. Check your saved key.'**
  String get msgRecoveryDidNotFinishCheckYourSavedKey;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Recovery did not finish. Your existing files have been kept.'**
  String get msgRecoveryDidNotFinishYourExistingFilesHaveBeenKept;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Recovery key saved and checked.'**
  String get msgRecoveryKeySavedAndChecked;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Recovery needs a check. Your existing files have been kept.'**
  String get msgRecoveryNeedsACheckYourExistingFilesHaveBeenKept;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Removal was not confirmed. Reopen the profile to check before retrying.'**
  String get msgRemovalWasNotConfirmedReopenTheProfileToCheckBeforeRetrying;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Restore did not finish. Check your key and backup.'**
  String get msgRestoreDidNotFinishCheckYourKeyAndBackup;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Restore did not finish. Your existing files have been kept.'**
  String get msgRestoreDidNotFinishYourExistingFilesHaveBeenKept;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Restore needs a check. Your existing files have been kept.'**
  String get msgRestoreNeedsACheckYourExistingFilesHaveBeenKept;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Returning to your profile…'**
  String get msgReturningToYourProfile;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Saving cancelled. A prepared backup remains on this phone.'**
  String get msgSavingCancelledAPreparedBackupRemainsOnThisPhone;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Saving did not finish. Keep the selected file until it is checked.'**
  String get msgSavingDidNotFinishKeepTheSelectedFileUntilItIsChecked;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Setup may have finished. Check your saved key before creating another.'**
  String get msgSetupMayHaveFinishedCheckYourSavedKeyBeforeCreatingAnother;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'The file was checked. Cleanup needs another try.'**
  String get msgTheFileWasCheckedCleanupNeedsAnotherTry;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'The photo update was not confirmed. Reopen the profile to check it.'**
  String get msgThePhotoUpdateWasNotConfirmedReopenTheProfileToCheckIt;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'This could not finish. Your existing wallet has been kept.'**
  String get msgThisCouldNotFinishYourExistingWalletHasBeenKept;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'This key opens your wallet.'**
  String get msgThisKeyOpensYourWallet;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'This member has linked documents or trips. Reassign them before removing the member.'**
  String
  get msgThisMemberHasLinkedDocumentsOrTripsReassignThemBeforeRemovingTheMember;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'This wallet needs a storage update. Keep your original files and recovery key.'**
  String
  get msgThisWalletNeedsAStorageUpdateKeepYourOriginalFilesAndRecoveryKey;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Unlock test vault'**
  String get msgUnlockTestVault;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Wallet could not be unlocked. Your saved data has been kept.'**
  String get msgWalletCouldNotBeUnlockedYourSavedDataHasBeenKept;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Wallet is still locked.'**
  String get msgWalletIsStillLocked;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Wallet recovered separately. Your existing files were kept.'**
  String get msgWalletRecoveredSeparatelyYourExistingFilesWereKept;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Wallet setup cleanup is still pending. Your files were kept.'**
  String get msgWalletSetupCleanupIsStillPendingYourFilesWereKept;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'You have a private reminder. Open DocSafe to review it.'**
  String get msgYouHaveAPrivateReminderOpenDocSafeToReviewIt;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Your last name change was not saved. Check it and try again.'**
  String get msgYourLastNameChangeWasNotSavedCheckItAndTryAgain;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Documents'**
  String get msgDocuments;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Search documents'**
  String get msgSearchDocuments;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Search members'**
  String get msgSearchMembers;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Search trips'**
  String get msgSearchTrips;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Trips'**
  String get msgTrips;

  /// No description provided for @passwordBackup01.
  ///
  /// In en, this message translates to:
  /// **'Enter your backup password.'**
  String get passwordBackup01;

  /// No description provided for @passwordBackup02.
  ///
  /// In en, this message translates to:
  /// **'Use at least 15 characters. Shorten very long passwords.'**
  String get passwordBackup02;

  /// No description provided for @passwordBackup03.
  ///
  /// In en, this message translates to:
  /// **'Protect your backup'**
  String get passwordBackup03;

  /// No description provided for @passwordBackup04.
  ///
  /// In en, this message translates to:
  /// **'Open your backup'**
  String get passwordBackup04;

  /// No description provided for @passwordBackup05.
  ///
  /// In en, this message translates to:
  /// **'Password hint from this backup'**
  String get passwordBackup05;

  /// No description provided for @passwordBackup06.
  ///
  /// In en, this message translates to:
  /// **'Backup password'**
  String get passwordBackup06;

  /// No description provided for @passwordBackup07.
  ///
  /// In en, this message translates to:
  /// **'Hide password'**
  String get passwordBackup07;

  /// No description provided for @passwordBackup08.
  ///
  /// In en, this message translates to:
  /// **'Show password'**
  String get passwordBackup08;

  /// No description provided for @passwordBackup09.
  ///
  /// In en, this message translates to:
  /// **'Confirm backup password'**
  String get passwordBackup09;

  /// No description provided for @passwordBackup10.
  ///
  /// In en, this message translates to:
  /// **'Password hint (optional)'**
  String get passwordBackup10;

  /// No description provided for @passwordBackup11.
  ///
  /// In en, this message translates to:
  /// **'Shorten your password hint.'**
  String get passwordBackup11;

  /// No description provided for @passwordBackup12.
  ///
  /// In en, this message translates to:
  /// **'The hint must not contain your password.'**
  String get passwordBackup12;

  /// No description provided for @passwordBackup13.
  ///
  /// In en, this message translates to:
  /// **'Anyone with the backup can read its hint. Avoid sensitive information.'**
  String get passwordBackup13;

  /// No description provided for @passwordBackup14.
  ///
  /// In en, this message translates to:
  /// **'Keep your backup password safe. DocSafe cannot reset it.'**
  String get passwordBackup14;

  /// No description provided for @passwordBackup15.
  ///
  /// In en, this message translates to:
  /// **'Passwords do not match.'**
  String get passwordBackup15;

  /// No description provided for @passwordFlow01.
  ///
  /// In en, this message translates to:
  /// **'Password setup may have finished. Check before changing it.'**
  String get passwordFlow01;

  /// No description provided for @passwordFlow02.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get passwordFlow02;

  /// No description provided for @passwordFlow03.
  ///
  /// In en, this message translates to:
  /// **'Set backup password'**
  String get passwordFlow03;

  /// No description provided for @passwordFlow04.
  ///
  /// In en, this message translates to:
  /// **'Backup password saved and checked.'**
  String get passwordFlow04;

  /// No description provided for @passwordFlow05.
  ///
  /// In en, this message translates to:
  /// **'Older backups'**
  String get passwordFlow05;

  /// No description provided for @passwordFlow06.
  ///
  /// In en, this message translates to:
  /// **'Older backups need their original key file. A new password will not open them.'**
  String get passwordFlow06;

  /// No description provided for @passwordFlow07.
  ///
  /// In en, this message translates to:
  /// **'Restore an older backup'**
  String get passwordFlow07;

  /// No description provided for @passwordFlow08.
  ///
  /// In en, this message translates to:
  /// **'Save an encrypted backup with a password. Copy it to another safe location and keep the original.'**
  String get passwordFlow08;

  /// No description provided for @passwordFlow09.
  ///
  /// In en, this message translates to:
  /// **'Password incorrect, or this backup cannot be opened.'**
  String get passwordFlow09;

  /// No description provided for @passwordFlow10.
  ///
  /// In en, this message translates to:
  /// **'Existing backups keep their original password.'**
  String get passwordFlow10;

  /// No description provided for @passwordFlow11.
  ///
  /// In en, this message translates to:
  /// **'Backup location'**
  String get passwordFlow11;

  /// No description provided for @passwordFlow12.
  ///
  /// In en, this message translates to:
  /// **'Selected backup location'**
  String get passwordFlow12;

  /// No description provided for @passwordFlow13.
  ///
  /// In en, this message translates to:
  /// **'About backup location'**
  String get passwordFlow13;

  /// No description provided for @passwordFlow14.
  ///
  /// In en, this message translates to:
  /// **'Android supplies this location. Some providers show a storage identifier instead of a complete folder path.'**
  String get passwordFlow14;

  /// No description provided for @passwordFlow15.
  ///
  /// In en, this message translates to:
  /// **'Copy this encrypted file to another safe location. Keep the original until you verify the copy.'**
  String get passwordFlow15;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get msgClose;

  /// App-owned interface text; never translate saved user content.
  ///
  /// In en, this message translates to:
  /// **'Preparing camera…'**
  String get uiRefinement01;

  /// App-owned interface text; never translate saved user content.
  ///
  /// In en, this message translates to:
  /// **'Allow camera access to take a photo, or return and select a file.'**
  String get uiRefinement02;

  /// App-owned interface text; never translate saved user content.
  ///
  /// In en, this message translates to:
  /// **'Capture a clear, well-lit document'**
  String get uiRefinement03;

  /// App-owned interface text; never translate saved user content.
  ///
  /// In en, this message translates to:
  /// **'Camera unavailable. Return and select a file.'**
  String get uiRefinement04;

  /// App-owned interface text; never translate saved user content.
  ///
  /// In en, this message translates to:
  /// **'Capture cleanup is pending. Return before retrying.'**
  String get uiRefinement05;

  /// App-owned interface text; never translate saved user content.
  ///
  /// In en, this message translates to:
  /// **'Capture could not be prepared. Please try again.'**
  String get uiRefinement06;

  /// App-owned interface text; never translate saved user content.
  ///
  /// In en, this message translates to:
  /// **'Photo was not captured. Please try again.'**
  String get uiRefinement07;

  /// App-owned interface text; never translate saved user content.
  ///
  /// In en, this message translates to:
  /// **'Switch'**
  String get uiRefinement08;

  /// App-owned interface text; never translate saved user content.
  ///
  /// In en, this message translates to:
  /// **'Optional'**
  String get uiRefinement09;

  /// App-owned interface text; never translate saved user content.
  ///
  /// In en, this message translates to:
  /// **'This wallet needs a storage update. Keep your original backup.'**
  String get uiRefinement12;

  /// App-owned interface text. Never apply to saved names, identifiers, custom types or file contents.
  ///
  /// In en, this message translates to:
  /// **'Family member'**
  String get msgFamilyMember;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>[
    'as',
    'bn',
    'en',
    'gu',
    'hi',
    'kn',
    'ml',
    'ta',
    'ur',
  ].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'as':
      return AppLocalizationsAs();
    case 'bn':
      return AppLocalizationsBn();
    case 'en':
      return AppLocalizationsEn();
    case 'gu':
      return AppLocalizationsGu();
    case 'hi':
      return AppLocalizationsHi();
    case 'kn':
      return AppLocalizationsKn();
    case 'ml':
      return AppLocalizationsMl();
    case 'ta':
      return AppLocalizationsTa();
    case 'ur':
      return AppLocalizationsUr();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
