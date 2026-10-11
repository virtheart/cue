// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get navChats => '会话';

  @override
  String get navTokens => 'Tokens';

  @override
  String get navProfile => '我的';

  @override
  String get pageTokens => 'Tokens';

  @override
  String get loginTitle => '登录 PA联界';

  @override
  String get loginWelcome => '欢迎回来';

  @override
  String get loginShowPassword => '显示密码';

  @override
  String get loginHidePassword => '隐藏密码';

  @override
  String get loginHeroEyebrow => '智能体工作空间';

  @override
  String get loginHeroSubtitle => '你的 Agent 团队，随时为你接力。';

  @override
  String get loginUsernameHint => '输入用户名';

  @override
  String get loginPasswordHint => '输入密码';

  @override
  String get loginLanguage => '切换语言';

  @override
  String get loginFooter => '登录后继续你的工作';

  @override
  String get loginUsername => '用户名';

  @override
  String get loginPassword => '密码';

  @override
  String get loginSubmit => '登录';

  @override
  String get loginSubmitting => '登录中…';

  @override
  String get loginUsernameRequired => '请输入用户名';

  @override
  String get loginPasswordRequired => '请输入密码';

  @override
  String get profileTitle => '我的';

  @override
  String get profileUsername => '用户名';

  @override
  String get profileEmail => '邮箱';

  @override
  String get profilePhone => '手机号';

  @override
  String get profileLastLogin => '最近登录';

  @override
  String get profileNotLoggedIn => '未登录';

  @override
  String get profileLoadFailed => '资料加载失败，点击重试';

  @override
  String get languageZh => '简体中文';

  @override
  String get languageEn => 'English';

  @override
  String get profileVersion => '版本';

  @override
  String get chatInputHint => '消息';

  @override
  String get chatMore => '更多';

  @override
  String chatMembers(int count) {
    return '$count 位成员';
  }

  @override
  String get menuNewAgent => '新建智能体';

  @override
  String get menuCreateFromScan => '扫码创建';

  @override
  String get menuGroupChat => '群组会话';

  @override
  String get agentSearch => '搜索智能体';

  @override
  String get agentCreate => '新建智能体';

  @override
  String get agentListEmpty => '还没有智能体';

  @override
  String get agentListLoadFailed => '智能体列表加载失败，点击重试';

  @override
  String get retry => '重试';

  @override
  String get timeYesterday => '昨天';

  @override
  String timeDaysAgo(int count) {
    return '$count 天前';
  }

  @override
  String get failureOffline => '设备当前无网络，请检查网络连接';

  @override
  String get failureTimeout => '请求超时，请稍后重试';

  @override
  String get failureCanceled => '请求已取消';

  @override
  String get failureConnection => '网络连接失败，请稍后重试';

  @override
  String get failureServer => '服务器异常，请稍后重试';

  @override
  String get failureBadResponse => '接口返回异常，请稍后重试';

  @override
  String get chatEmpty => '还没有消息';

  @override
  String get chatLoadFailed => '消息加载失败，点击重试';

  @override
  String get chatSendFailed => '发送失败';

  @override
  String msgUnknown(String type) {
    return '不支持的消息类型（$type）';
  }

  @override
  String get msgActionSoon => '这个操作还没接上';

  @override
  String get orderTotal => '合计';

  @override
  String get orderAction => '查看订单';

  @override
  String get chatSend => '发送';

  @override
  String get chatLoadOlder => '加载更早的消息';

  @override
  String get navContacts => '通讯录';

  @override
  String get contactsTabAgents => 'Agent';

  @override
  String get contactsTabFriends => '好友';

  @override
  String get contactsFriendsEmpty => '好友还没做';

  @override
  String get contactsAddFriend => '添加好友';

  @override
  String get conversationListEmpty => '还没有会话';

  @override
  String get conversationListEmptyHint => '去通讯录找一个 Agent 聊聊';

  @override
  String get conversationListLoadFailed => '会话列表加载失败，点击重试';

  @override
  String get digestImage => '[图片]';

  @override
  String get digestFile => '[文件]';

  @override
  String get digestOrder => '[订单]';

  @override
  String get tokensRangeToday => '今日';

  @override
  String get tokensRange7d => '近 7 天';

  @override
  String get tokensRangeAll => '全部';

  @override
  String tokensInputOutput(String input, String output) {
    return '输入 $input · 输出 $output';
  }

  @override
  String get tokensCalls => '调用次数';

  @override
  String get tokensCached => '缓存命中（省下的）';

  @override
  String get tokensEmpty => '还没有消耗记录';

  @override
  String get tokensEmptyHint => '和 Agent 聊几句，这里就会记下每次消耗';

  @override
  String get tokensLoadFailed => '用量加载失败，点击重试';

  @override
  String get profileAvatar => '头像';

  @override
  String get profileAvatarFromGallery => '从相册选择';

  @override
  String get profileAvatarFromCamera => '拍照';

  @override
  String get profileAvatarUploading => '上传中';

  @override
  String get profileAvatarFailed => '头像没换上，点击重试';

  @override
  String get profileAvatarUnsupportedType =>
      'HEIC 这类格式传不了，换一张 jpg/png，或在相机里关掉「高效格式」';

  @override
  String get profileAvatarTooLarge => '图片超过 10MB，换一张小一点的';

  @override
  String get profileSettings => '设置';

  @override
  String get settingsTitle => '设置';

  @override
  String get settingsTheme => '主题';

  @override
  String get settingsLanguage => '语言';

  @override
  String get themeSystem => '跟随系统';

  @override
  String get themeLight => '浅色';

  @override
  String get themeDark => '深色';

  @override
  String get settingsLogout => '退出登录';

  @override
  String get bannerNewMessage => '新消息';

  @override
  String get confirmApprove => '同意';

  @override
  String get confirmDeny => '拒绝';

  @override
  String get confirmApproved => '已同意';

  @override
  String get confirmDenied => '已拒绝';

  @override
  String get confirmExpired => '已过期，未执行';

  @override
  String get confirmDecisionFailed => '决策失败';

  @override
  String get msgAuthorization => '等待你的确认';

  @override
  String get agentDetailTitle => '智能体档案';

  @override
  String get agentDetailGender => '性别';

  @override
  String get agentDetailGenderMale => '男';

  @override
  String get agentDetailGenderFemale => '女';

  @override
  String get agentDetailAge => '年纪';

  @override
  String agentDetailAgeSuffix(int n) {
    return '$n 岁';
  }

  @override
  String get agentDetailLikes => '喜好';

  @override
  String get agentDetailPersona => '人格描述';

  @override
  String get agentDetailNotFound => '没有这个智能体：它可能已被删除，或不在你名下。';

  @override
  String get agentDetailLoadFailed => '档案加载失败，点击重试';

  @override
  String get agentDetailStatusCreated => '已创建';

  @override
  String get agentDetailStatusRunning => '运行中';

  @override
  String get agentDetailStatusSuspended => '已挂起';

  @override
  String get agentDetailStatusBanned => '已封禁';
}
