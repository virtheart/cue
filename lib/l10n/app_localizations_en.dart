// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get navChats => 'Chats';

  @override
  String get navTokens => 'Tokens';

  @override
  String get navProfile => 'Profile';

  @override
  String get pageTokens => 'Tokens';

  @override
  String get loginTitle => 'Sign in to PA联界';

  @override
  String get loginWelcome => 'Welcome back';

  @override
  String get loginShowPassword => 'Show password';

  @override
  String get loginHidePassword => 'Hide password';

  @override
  String get loginHeroEyebrow => 'AGENT WORKSPACE';

  @override
  String get loginHeroSubtitle => 'Your agents are ready when you are.';

  @override
  String get loginUsernameHint => 'Enter your username';

  @override
  String get loginPasswordHint => 'Enter your password';

  @override
  String get loginLanguage => 'Change language';

  @override
  String get loginFooter => 'Sign in to continue your work';

  @override
  String get loginUsername => 'Username';

  @override
  String get loginPassword => 'Password';

  @override
  String get loginSubmit => 'Sign in';

  @override
  String get loginSubmitting => 'Signing in…';

  @override
  String get loginUsernameRequired => 'Username is required';

  @override
  String get loginPasswordRequired => 'Password is required';

  @override
  String get profileTitle => 'Profile';

  @override
  String get profileUsername => 'Username';

  @override
  String get profileEmail => 'Email';

  @override
  String get profilePhone => 'Phone';

  @override
  String get profileLastLogin => 'Last sign-in';

  @override
  String get profileNotLoggedIn => 'Not signed in';

  @override
  String get profileLoadFailed => 'Failed to load profile, tap to retry';

  @override
  String get languageZh => '简体中文';

  @override
  String get languageEn => 'English';

  @override
  String get profileVersion => 'Version';

  @override
  String get chatInputHint => 'Message';

  @override
  String get chatMore => 'More';

  @override
  String chatMembers(int count) {
    return '$count members';
  }

  @override
  String get menuNewAgent => 'New agent';

  @override
  String get menuCreateFromScan => 'Create from scan';

  @override
  String get menuGroupChat => 'Group chat';

  @override
  String get agentSearch => 'Search agents';

  @override
  String get agentCreate => 'Create agent';

  @override
  String get agentListEmpty => 'No agents yet';

  @override
  String get agentListLoadFailed => 'Couldn\'t load your agents. Tap to retry.';

  @override
  String get retry => 'Retry';

  @override
  String get timeYesterday => 'Yesterday';

  @override
  String timeDaysAgo(int count) {
    return '$count days ago';
  }

  @override
  String get failureOffline =>
      'No network connection. Check your network and try again.';

  @override
  String get failureTimeout => 'The request timed out. Please try again.';

  @override
  String get failureCanceled => 'Request canceled.';

  @override
  String get failureConnection =>
      'Couldn\'t reach the server. Please try again.';

  @override
  String get failureServer => 'Server error. Please try again later.';

  @override
  String get failureBadResponse => 'Unexpected response from the server.';

  @override
  String get chatEmpty => 'No messages yet';

  @override
  String get chatLoadFailed => 'Couldn\'t load messages. Tap to retry.';

  @override
  String get chatSendFailed => 'Send failed';

  @override
  String msgUnknown(String type) {
    return 'Unsupported message type ($type)';
  }

  @override
  String get msgActionSoon => 'This action isn\'t wired up yet';

  @override
  String get orderTotal => 'Total';

  @override
  String get orderAction => 'View order';

  @override
  String get chatSend => 'Send';

  @override
  String get chatLoadOlder => 'Load earlier messages';

  @override
  String get navContacts => 'Contacts';

  @override
  String get contactsTabAgents => 'Agent';

  @override
  String get contactsTabFriends => 'Friends';

  @override
  String get contactsFriendsEmpty => 'Friends aren\'t supported yet';

  @override
  String get contactsAddFriend => 'Add friend';

  @override
  String get conversationListEmpty => 'No conversations yet';

  @override
  String get conversationListEmptyHint => 'Pick an Agent in Contacts to start';

  @override
  String get conversationListLoadFailed =>
      'Couldn\'t load your conversations. Tap to retry.';

  @override
  String get digestImage => '[Image]';

  @override
  String get digestFile => '[File]';

  @override
  String get digestOrder => '[Order]';

  @override
  String get tokensRangeToday => 'Today';

  @override
  String get tokensRange7d => 'Last 7 days';

  @override
  String get tokensRangeAll => 'All';

  @override
  String tokensInputOutput(String input, String output) {
    return 'Input $input · Output $output';
  }

  @override
  String get tokensCalls => 'Calls';

  @override
  String get tokensCached => 'Cache hits (saved)';

  @override
  String get tokensEmpty => 'No usage records yet';

  @override
  String get tokensEmptyHint =>
      'Chat with an Agent and every request will be recorded here';

  @override
  String get tokensLoadFailed => 'Couldn\'t load usage. Tap to retry.';

  @override
  String get profileAvatar => 'Avatar';

  @override
  String get profileAvatarFromGallery => 'Choose from gallery';

  @override
  String get profileAvatarFromCamera => 'Take a photo';

  @override
  String get profileAvatarUploading => 'Uploading';

  @override
  String get profileAvatarFailed => 'Avatar not updated. Tap to retry.';

  @override
  String get profileAvatarUnsupportedType =>
      'That format can\'t be uploaded (HEIC from some cameras). Pick a JPG/PNG, or turn off High Efficiency.';

  @override
  String get profileAvatarTooLarge =>
      'That image is over 10MB. Pick a smaller one.';

  @override
  String get profileSettings => 'Settings';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsTheme => 'Theme';

  @override
  String get settingsLanguage => 'Language';

  @override
  String get themeSystem => 'System';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get settingsLogout => 'Sign out';

  @override
  String get bannerNewMessage => 'New message';

  @override
  String get confirmApprove => 'Approve';

  @override
  String get confirmDeny => 'Deny';

  @override
  String get confirmApproved => 'Approved';

  @override
  String get confirmDenied => 'Denied';

  @override
  String get confirmExpired => 'Expired, not applied';

  @override
  String get confirmDecisionFailed => 'Decision failed';

  @override
  String get msgAuthorization => 'Waiting for your confirmation';

  @override
  String get agentDetailTitle => 'Agent profile';

  @override
  String get agentDetailGender => 'Gender';

  @override
  String get agentDetailGenderMale => 'Male';

  @override
  String get agentDetailGenderFemale => 'Female';

  @override
  String get agentDetailAge => 'Age';

  @override
  String agentDetailAgeSuffix(int n) {
    return '$n years old';
  }

  @override
  String get agentDetailLikes => 'Likes';

  @override
  String get agentDetailPersona => 'Persona';

  @override
  String get agentDetailNotFound =>
      'No such agent — it may have been deleted, or it isn\'t yours.';

  @override
  String get agentDetailLoadFailed => 'Couldn\'t load profile. Tap to retry.';

  @override
  String get agentDetailStatusCreated => 'Created';

  @override
  String get agentDetailStatusRunning => 'Running';

  @override
  String get agentDetailStatusSuspended => 'Suspended';

  @override
  String get agentDetailStatusBanned => 'Banned';
}
