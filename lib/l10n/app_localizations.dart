import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_zh.dart';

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

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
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
    Locale('en'),
    Locale('zh'),
  ];

  /// No description provided for @navChats.
  ///
  /// In zh, this message translates to:
  /// **'会话'**
  String get navChats;

  /// No description provided for @navTokens.
  ///
  /// In zh, this message translates to:
  /// **'Tokens'**
  String get navTokens;

  /// No description provided for @navProfile.
  ///
  /// In zh, this message translates to:
  /// **'我的'**
  String get navProfile;

  /// No description provided for @pageTokens.
  ///
  /// In zh, this message translates to:
  /// **'Tokens'**
  String get pageTokens;

  /// No description provided for @loginTitle.
  ///
  /// In zh, this message translates to:
  /// **'登录 PA联界'**
  String get loginTitle;

  /// No description provided for @loginWelcome.
  ///
  /// In zh, this message translates to:
  /// **'欢迎回来'**
  String get loginWelcome;

  /// No description provided for @loginShowPassword.
  ///
  /// In zh, this message translates to:
  /// **'显示密码'**
  String get loginShowPassword;

  /// No description provided for @loginHidePassword.
  ///
  /// In zh, this message translates to:
  /// **'隐藏密码'**
  String get loginHidePassword;

  /// No description provided for @loginHeroEyebrow.
  ///
  /// In zh, this message translates to:
  /// **'智能体工作空间'**
  String get loginHeroEyebrow;

  /// No description provided for @loginHeroSubtitle.
  ///
  /// In zh, this message translates to:
  /// **'你的 Agent 团队，随时为你接力。'**
  String get loginHeroSubtitle;

  /// No description provided for @loginUsernameHint.
  ///
  /// In zh, this message translates to:
  /// **'输入用户名'**
  String get loginUsernameHint;

  /// No description provided for @loginPasswordHint.
  ///
  /// In zh, this message translates to:
  /// **'输入密码'**
  String get loginPasswordHint;

  /// No description provided for @loginLanguage.
  ///
  /// In zh, this message translates to:
  /// **'切换语言'**
  String get loginLanguage;

  /// No description provided for @loginFooter.
  ///
  /// In zh, this message translates to:
  /// **'登录后继续你的工作'**
  String get loginFooter;

  /// No description provided for @loginUsername.
  ///
  /// In zh, this message translates to:
  /// **'用户名'**
  String get loginUsername;

  /// No description provided for @loginPassword.
  ///
  /// In zh, this message translates to:
  /// **'密码'**
  String get loginPassword;

  /// No description provided for @loginSubmit.
  ///
  /// In zh, this message translates to:
  /// **'登录'**
  String get loginSubmit;

  /// No description provided for @loginSubmitting.
  ///
  /// In zh, this message translates to:
  /// **'登录中…'**
  String get loginSubmitting;

  /// No description provided for @loginUsernameRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入用户名'**
  String get loginUsernameRequired;

  /// No description provided for @loginPasswordRequired.
  ///
  /// In zh, this message translates to:
  /// **'请输入密码'**
  String get loginPasswordRequired;

  /// No description provided for @profileTitle.
  ///
  /// In zh, this message translates to:
  /// **'我的'**
  String get profileTitle;

  /// No description provided for @profileUsername.
  ///
  /// In zh, this message translates to:
  /// **'用户名'**
  String get profileUsername;

  /// No description provided for @profileEmail.
  ///
  /// In zh, this message translates to:
  /// **'邮箱'**
  String get profileEmail;

  /// No description provided for @profilePhone.
  ///
  /// In zh, this message translates to:
  /// **'手机号'**
  String get profilePhone;

  /// No description provided for @profileLastLogin.
  ///
  /// In zh, this message translates to:
  /// **'最近登录'**
  String get profileLastLogin;

  /// No description provided for @profileNotLoggedIn.
  ///
  /// In zh, this message translates to:
  /// **'未登录'**
  String get profileNotLoggedIn;

  /// No description provided for @profileLoadFailed.
  ///
  /// In zh, this message translates to:
  /// **'资料加载失败，点击重试'**
  String get profileLoadFailed;

  /// No description provided for @languageZh.
  ///
  /// In zh, this message translates to:
  /// **'简体中文'**
  String get languageZh;

  /// No description provided for @languageEn.
  ///
  /// In zh, this message translates to:
  /// **'English'**
  String get languageEn;

  /// No description provided for @profileVersion.
  ///
  /// In zh, this message translates to:
  /// **'版本'**
  String get profileVersion;

  /// No description provided for @chatInputHint.
  ///
  /// In zh, this message translates to:
  /// **'消息'**
  String get chatInputHint;

  /// No description provided for @chatMore.
  ///
  /// In zh, this message translates to:
  /// **'更多'**
  String get chatMore;

  /// No description provided for @chatMembers.
  ///
  /// In zh, this message translates to:
  /// **'{count} 位成员'**
  String chatMembers(int count);

  /// No description provided for @menuNewAgent.
  ///
  /// In zh, this message translates to:
  /// **'新建智能体'**
  String get menuNewAgent;

  /// No description provided for @menuCreateFromScan.
  ///
  /// In zh, this message translates to:
  /// **'扫码创建'**
  String get menuCreateFromScan;

  /// No description provided for @menuGroupChat.
  ///
  /// In zh, this message translates to:
  /// **'群组会话'**
  String get menuGroupChat;

  /// No description provided for @agentSearch.
  ///
  /// In zh, this message translates to:
  /// **'搜索智能体'**
  String get agentSearch;

  /// No description provided for @agentCreate.
  ///
  /// In zh, this message translates to:
  /// **'新建智能体'**
  String get agentCreate;

  /// No description provided for @agentListEmpty.
  ///
  /// In zh, this message translates to:
  /// **'还没有智能体'**
  String get agentListEmpty;

  /// No description provided for @agentListLoadFailed.
  ///
  /// In zh, this message translates to:
  /// **'智能体列表加载失败，点击重试'**
  String get agentListLoadFailed;

  /// No description provided for @retry.
  ///
  /// In zh, this message translates to:
  /// **'重试'**
  String get retry;

  /// No description provided for @timeYesterday.
  ///
  /// In zh, this message translates to:
  /// **'昨天'**
  String get timeYesterday;

  /// No description provided for @timeDaysAgo.
  ///
  /// In zh, this message translates to:
  /// **'{count} 天前'**
  String timeDaysAgo(int count);

  /// No description provided for @failureOffline.
  ///
  /// In zh, this message translates to:
  /// **'设备当前无网络，请检查网络连接'**
  String get failureOffline;

  /// No description provided for @failureTimeout.
  ///
  /// In zh, this message translates to:
  /// **'请求超时，请稍后重试'**
  String get failureTimeout;

  /// No description provided for @failureCanceled.
  ///
  /// In zh, this message translates to:
  /// **'请求已取消'**
  String get failureCanceled;

  /// No description provided for @failureConnection.
  ///
  /// In zh, this message translates to:
  /// **'网络连接失败，请稍后重试'**
  String get failureConnection;

  /// No description provided for @failureServer.
  ///
  /// In zh, this message translates to:
  /// **'服务器异常，请稍后重试'**
  String get failureServer;

  /// No description provided for @failureBadResponse.
  ///
  /// In zh, this message translates to:
  /// **'接口返回异常，请稍后重试'**
  String get failureBadResponse;

  /// No description provided for @chatEmpty.
  ///
  /// In zh, this message translates to:
  /// **'还没有消息'**
  String get chatEmpty;

  /// No description provided for @chatLoadFailed.
  ///
  /// In zh, this message translates to:
  /// **'消息加载失败，点击重试'**
  String get chatLoadFailed;

  /// No description provided for @chatSendFailed.
  ///
  /// In zh, this message translates to:
  /// **'发送失败'**
  String get chatSendFailed;

  /// No description provided for @msgUnknown.
  ///
  /// In zh, this message translates to:
  /// **'不支持的消息类型（{type}）'**
  String msgUnknown(String type);

  /// No description provided for @msgActionSoon.
  ///
  /// In zh, this message translates to:
  /// **'这个操作还没接上'**
  String get msgActionSoon;

  /// No description provided for @orderTotal.
  ///
  /// In zh, this message translates to:
  /// **'合计'**
  String get orderTotal;

  /// No description provided for @orderAction.
  ///
  /// In zh, this message translates to:
  /// **'查看订单'**
  String get orderAction;

  /// No description provided for @chatSend.
  ///
  /// In zh, this message translates to:
  /// **'发送'**
  String get chatSend;

  /// No description provided for @chatLoadOlder.
  ///
  /// In zh, this message translates to:
  /// **'加载更早的消息'**
  String get chatLoadOlder;

  /// No description provided for @navContacts.
  ///
  /// In zh, this message translates to:
  /// **'通讯录'**
  String get navContacts;

  /// No description provided for @contactsTabAgents.
  ///
  /// In zh, this message translates to:
  /// **'Agent'**
  String get contactsTabAgents;

  /// No description provided for @contactsTabFriends.
  ///
  /// In zh, this message translates to:
  /// **'好友'**
  String get contactsTabFriends;

  /// No description provided for @contactsFriendsEmpty.
  ///
  /// In zh, this message translates to:
  /// **'好友还没做'**
  String get contactsFriendsEmpty;

  /// No description provided for @contactsAddFriend.
  ///
  /// In zh, this message translates to:
  /// **'添加好友'**
  String get contactsAddFriend;

  /// No description provided for @conversationListEmpty.
  ///
  /// In zh, this message translates to:
  /// **'还没有会话'**
  String get conversationListEmpty;

  /// No description provided for @conversationListEmptyHint.
  ///
  /// In zh, this message translates to:
  /// **'去通讯录找一个 Agent 聊聊'**
  String get conversationListEmptyHint;

  /// No description provided for @conversationListLoadFailed.
  ///
  /// In zh, this message translates to:
  /// **'会话列表加载失败，点击重试'**
  String get conversationListLoadFailed;

  /// No description provided for @digestImage.
  ///
  /// In zh, this message translates to:
  /// **'[图片]'**
  String get digestImage;

  /// No description provided for @digestFile.
  ///
  /// In zh, this message translates to:
  /// **'[文件]'**
  String get digestFile;

  /// No description provided for @digestOrder.
  ///
  /// In zh, this message translates to:
  /// **'[订单]'**
  String get digestOrder;

  /// No description provided for @tokensRangeToday.
  ///
  /// In zh, this message translates to:
  /// **'今日'**
  String get tokensRangeToday;

  /// No description provided for @tokensRange7d.
  ///
  /// In zh, this message translates to:
  /// **'近 7 天'**
  String get tokensRange7d;

  /// No description provided for @tokensRangeAll.
  ///
  /// In zh, this message translates to:
  /// **'全部'**
  String get tokensRangeAll;

  /// No description provided for @tokensInputOutput.
  ///
  /// In zh, this message translates to:
  /// **'输入 {input} · 输出 {output}'**
  String tokensInputOutput(String input, String output);

  /// No description provided for @tokensCalls.
  ///
  /// In zh, this message translates to:
  /// **'调用次数'**
  String get tokensCalls;

  /// No description provided for @tokensCached.
  ///
  /// In zh, this message translates to:
  /// **'缓存命中（省下的）'**
  String get tokensCached;

  /// No description provided for @tokensEmpty.
  ///
  /// In zh, this message translates to:
  /// **'还没有消耗记录'**
  String get tokensEmpty;

  /// No description provided for @tokensEmptyHint.
  ///
  /// In zh, this message translates to:
  /// **'和 Agent 聊几句，这里就会记下每次消耗'**
  String get tokensEmptyHint;

  /// No description provided for @tokensLoadFailed.
  ///
  /// In zh, this message translates to:
  /// **'用量加载失败，点击重试'**
  String get tokensLoadFailed;

  /// No description provided for @profileAvatar.
  ///
  /// In zh, this message translates to:
  /// **'头像'**
  String get profileAvatar;

  /// No description provided for @profileAvatarFromGallery.
  ///
  /// In zh, this message translates to:
  /// **'从相册选择'**
  String get profileAvatarFromGallery;

  /// No description provided for @profileAvatarFromCamera.
  ///
  /// In zh, this message translates to:
  /// **'拍照'**
  String get profileAvatarFromCamera;

  /// No description provided for @profileAvatarUploading.
  ///
  /// In zh, this message translates to:
  /// **'上传中'**
  String get profileAvatarUploading;

  /// No description provided for @profileAvatarFailed.
  ///
  /// In zh, this message translates to:
  /// **'头像没换上，点击重试'**
  String get profileAvatarFailed;

  /// No description provided for @profileAvatarUnsupportedType.
  ///
  /// In zh, this message translates to:
  /// **'HEIC 这类格式传不了，换一张 jpg/png，或在相机里关掉「高效格式」'**
  String get profileAvatarUnsupportedType;

  /// No description provided for @profileAvatarTooLarge.
  ///
  /// In zh, this message translates to:
  /// **'图片超过 10MB，换一张小一点的'**
  String get profileAvatarTooLarge;

  /// No description provided for @profileSettings.
  ///
  /// In zh, this message translates to:
  /// **'设置'**
  String get profileSettings;

  /// No description provided for @settingsTitle.
  ///
  /// In zh, this message translates to:
  /// **'设置'**
  String get settingsTitle;

  /// No description provided for @settingsTheme.
  ///
  /// In zh, this message translates to:
  /// **'主题'**
  String get settingsTheme;

  /// No description provided for @settingsLanguage.
  ///
  /// In zh, this message translates to:
  /// **'语言'**
  String get settingsLanguage;

  /// No description provided for @themeSystem.
  ///
  /// In zh, this message translates to:
  /// **'跟随系统'**
  String get themeSystem;

  /// No description provided for @themeLight.
  ///
  /// In zh, this message translates to:
  /// **'浅色'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In zh, this message translates to:
  /// **'深色'**
  String get themeDark;

  /// No description provided for @settingsLogout.
  ///
  /// In zh, this message translates to:
  /// **'退出登录'**
  String get settingsLogout;

  /// No description provided for @bannerNewMessage.
  ///
  /// In zh, this message translates to:
  /// **'新消息'**
  String get bannerNewMessage;

  /// No description provided for @confirmApprove.
  ///
  /// In zh, this message translates to:
  /// **'同意'**
  String get confirmApprove;

  /// No description provided for @confirmDeny.
  ///
  /// In zh, this message translates to:
  /// **'拒绝'**
  String get confirmDeny;

  /// No description provided for @confirmApproved.
  ///
  /// In zh, this message translates to:
  /// **'已同意'**
  String get confirmApproved;

  /// No description provided for @confirmDenied.
  ///
  /// In zh, this message translates to:
  /// **'已拒绝'**
  String get confirmDenied;

  /// No description provided for @confirmExpired.
  ///
  /// In zh, this message translates to:
  /// **'已过期，未执行'**
  String get confirmExpired;

  /// No description provided for @confirmDecisionFailed.
  ///
  /// In zh, this message translates to:
  /// **'决策失败'**
  String get confirmDecisionFailed;

  /// No description provided for @msgAuthorization.
  ///
  /// In zh, this message translates to:
  /// **'等待你的确认'**
  String get msgAuthorization;

  /// No description provided for @agentDetailTitle.
  ///
  /// In zh, this message translates to:
  /// **'智能体档案'**
  String get agentDetailTitle;

  /// No description provided for @agentDetailGender.
  ///
  /// In zh, this message translates to:
  /// **'性别'**
  String get agentDetailGender;

  /// No description provided for @agentDetailGenderMale.
  ///
  /// In zh, this message translates to:
  /// **'男'**
  String get agentDetailGenderMale;

  /// No description provided for @agentDetailGenderFemale.
  ///
  /// In zh, this message translates to:
  /// **'女'**
  String get agentDetailGenderFemale;

  /// No description provided for @agentDetailAge.
  ///
  /// In zh, this message translates to:
  /// **'年纪'**
  String get agentDetailAge;

  /// No description provided for @agentDetailAgeSuffix.
  ///
  /// In zh, this message translates to:
  /// **'{n} 岁'**
  String agentDetailAgeSuffix(int n);

  /// No description provided for @agentDetailLikes.
  ///
  /// In zh, this message translates to:
  /// **'喜好'**
  String get agentDetailLikes;

  /// No description provided for @agentDetailPersona.
  ///
  /// In zh, this message translates to:
  /// **'人格描述'**
  String get agentDetailPersona;

  /// No description provided for @agentDetailNotFound.
  ///
  /// In zh, this message translates to:
  /// **'没有这个智能体：它可能已被删除，或不在你名下。'**
  String get agentDetailNotFound;

  /// No description provided for @agentDetailLoadFailed.
  ///
  /// In zh, this message translates to:
  /// **'档案加载失败，点击重试'**
  String get agentDetailLoadFailed;

  /// No description provided for @agentDetailStatusCreated.
  ///
  /// In zh, this message translates to:
  /// **'已创建'**
  String get agentDetailStatusCreated;

  /// No description provided for @agentDetailStatusRunning.
  ///
  /// In zh, this message translates to:
  /// **'运行中'**
  String get agentDetailStatusRunning;

  /// No description provided for @agentDetailStatusSuspended.
  ///
  /// In zh, this message translates to:
  /// **'已挂起'**
  String get agentDetailStatusSuspended;

  /// No description provided for @agentDetailStatusBanned.
  ///
  /// In zh, this message translates to:
  /// **'已封禁'**
  String get agentDetailStatusBanned;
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
      <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
