# PA联界 移动端（Flutter）代码结构

> 分层式目录：页面、组件、接口、模型、工具各一个目录，靠文件名找代码，不靠层级深度。
> 依据：`docs/prd-palink-v1-mvp.md` §7（移动端约束）、§10（接口）；后端 `Result{code,msg,data}` 信封、`Authorization` 头无 Bearer、路径无 `/api` 前缀。

## 0. 我要写 X，放哪

| 要做的事 | 落点 |
| --- | --- |
| 写一个页面 | `lib/pages/<模块>/xxx_page.dart`（一屏一文件） |
| 抽一个组件 | 本页专用 → 写在页面文件底部的私有类；被第二个页面用到 → 才建 `lib/widgets/` |
| 改 dio / 网络封装 | `lib/network/http.dart`（全工程只有这一个文件碰 dio） |
| 改后端地址 | 项目根 `.env` 的 `API_BASE_URL`（不在命令行传），改完重新 run |
| 加一个后端接口 | `lib/api/<模块>_api.dart` 加一个方法，响应结构在 `lib/models/<实体>.dart` |
| 加全局状态 | `lib/providers/<模块>_providers.dart` |
| 加一句界面文案 | `lib/l10n/app_zh.arb` + `app_en.arb` 各加一个 key，再 `fvm flutter gen-l10n` |
| 加工具函数 | `lib/utils/`（时间显示在 `format.dart`，失败文案映射在 `labels.dart`） |
| 处理一次请求失败的文案 | 句子加进 arb，网络层只报 `FailureKind`；界面调 `describeFailure(e, l10n)` |
| 加路由 | `lib/routes.dart`（path 常量 + `createAppRouter`） |

## 1. 目录树（只列已存在的文件）

```
.env                             # 项目根：API_BASE_URL=http://localhost:9999（模拟器要填 http://10.0.2.2:9999，真机填局域网 IP）
                                 #   值编译进包里，改完要重新 run/build 才生效
lib/
├── main.dart                      # 入口：绑定初始化 → 玻璃着色器预热 → 一次读盘取回 token 与偏好 → ProviderScope(overrides) + wrap + runApp
│                                  #   首屏由 token 决定：有 token 进 /agents，没有进 /login；画哪一档主题由偏好决定
├── app.dart                       # PalinkApp：MaterialApp.router（theme/darkTheme/themeMode、router、locale、localizationsDelegates）
│                                  #   还挂那条 `ref.listen(sessionProvider)`：会话一失效就回 /login
├── config/
│   ├── env.dart                   # 读项目根 `.env`（打进包内资源）：API_BASE_URL、5s 超时（PRD §7.6）、个推三个客户端标识
│   │                              #   main.dart 里 runApp 前 await Env.load()；缺 key 直接抛错，不静默用默认值
│   └── theme.dart                 # PA联界 色彩 token（亮/暗两档）→ ThemeData；契约见 `docs/brand-palink.md`
│                                  #   Markdown 的标题字号阶梯也在这（extensions 挂 `GptMarkdownThemeData`）：渲染器吃主题的
│                                  #   headline*（32/28/24）那是网页尺度，气泡里收到 20/18/17/16，h4 以下只靠字重分层
├── routes.dart                    # RoutePath 常量表 + createAppRouter(initialLocation)
├── network/
│   └── http.dart                  # dio 的唯一落点：Dio 单例（baseUrl、超时）、拦截器注入 Authorization（无 Bearer）、
│                                  #   解 Result{code,msg,data}、非 2xx 与 DioException 统一转 Failure、401 回调清会话
│                                  #   发请求前用 connectivity_plus 判一次：设备无连接直接失败，不等 5s 超时。
│                                  #   全工程只有这里引用 Connectivity()，页面不查网络状态
│                                  #   对外只有 get<T>/post<T>/put<T>/postFile<T> + decode（multipart 只走 postFile，
│                                  #   上传超时单列一份：`Http.uploadTimeout`）。Failure 两种来源：
│                                  #     Failure.backend(code, msg) —— 后端的 msg（中文，由后端负责）
│                                  #     Failure.local(kind) —— 无网络/超时/已取消/连不上/服务器异常/返回结构不对，
│                                  #       这一层不写任何界面文字，句子在 arb，由 utils/labels.dart 渲染
├── realtime/                      # 在线 WS 通道：事件只叫醒，数据永远走 REST 的 seq 游标
│   ├── realtime_event.dart        #   事件信封与 message.created 的解析、ws 地址派生（http→ws / https→wss，尾部拼 /ws）
│   └── realtime_service.dart      #   连接/退避重连、30 秒 ping、握手 401 出口；对上层只暴露 events/connects/unauthorized
├── storage/                       # 设备上的两份状态各一个文件，这两处之外不碰存储
│   ├── token_storage.dart         #   账号态：会话 token 读写（当前介质 shared_preferences）
│   └── settings_storage.dart      #   设备偏好：主题档 + 界面语言，各一个键；读不出来的值回产品默认（深色/zh）
├── api/                           # 后端接口面：一个模块一个文件，打开就能看全该模块的端点
│   ├── auth_api.dart              #   POST /auth/login
│   ├── user_api.dart              #   GET  /user/profile（当前登录用户，身份取自会话，不传 id）
│   │                              #   PUT  /user/profile：自助改头像，body 只带存下来的 key
│   ├── file_api.dart              #   POST /file/upload（multipart）→ FileVO；上传只拿 key，业务字段存 key 不存 URL
│   ├── conversation_api.dart      #   GET /conversation/page、POST /conversation（幂等开单聊）、
│   │                              #   GET/POST /conversation/{id}/messages、PUT /conversation/{id}/read
│   ├── agent_api.dart             #   GET  /agent/page：一页取满 100（= 后端 PageLimit.MAX_SIZE），按 total 续翻，
│   │                              #     对上层只暴露"本人整份列表"。翻页是接口形状，不是让界面去处理的交互
│   └── confirm_api.dart           #   POST /agent/confirm `{toolCallId, confirmed}`：授权卡上那两个按钮的落点。
│                                  #     语义是决策不是发消息，所以不复用 conversation_api 的 send；同一张卡重复提交后端按幂等处理
├── models/                        # 响应模型，字段名与后端 VO/实体一致；请求体不建 DTO 文件，由 api 方法参数直接拼 body
│   ├── user.dart                  #   只建模界面要显示的字段（id/username/nickname/avatar+avatarKey/email/phone/lastLoginTime）
│   ├── login_vo.dart              #   LoginVO{token, user}
│   ├── file_vo.dart               #   FileVO{key,size,width,height,contentType}：没有 url——桶私有，上传只回 key
│   ├── conversation.dart          #   会话行：id/agentId/lastSeq/unread/agentName/agentAvatar+agentAvatarKey/lastDigest/lastType/lastMessageAt
│   ├── message.dart               #   消息：按 type 分 TEXT/IMAGE/FILE/ORDER/AUTHORIZATION，渲染由类型驱动
│   │                              #   AUTHORIZATION（授权卡）解成 {toolCallId, toolName, title, status, fields}：
│   │                              #     status 只有 PENDING/ALLOWED/DENIED/EXPIRED，认不出的按已作废渲染（宁可少一对按钮，
│   │                              #     也不让用户去点一次已经作废的确认）；定局只由 replaceAuthContent 用整份新 content 重建那一条
│   └── agent.dart                 #   GET /agent/page 的 records：id/name/avatar+avatarKey→avatars/avatarKeys/systemPrompt/status/create+updateTime，
│                                  #     isGroup = 头像多于一个，lastActiveAt 给列表右侧的相对时间
├── providers/
│   ├── app_providers.dart         #   httpProvider、authApiProvider、userApiProvider、agentApiProvider、
│   │                              #   conversationApiProvider、confirmApiProvider、fileApiProvider、avatarSourceProvider（取图的 image_picker 缝）、
│   │                              #   messageSoundProvider（新消息提示音的缝）、
│   │                              #   storedTokenProvider、appVersionProvider
│   │                              #   SessionNotifier + sessionProvider：token 与当前用户的全局状态，登录/拉资料/清会话都在这
│   │                              #   appVersionProvider 用 package_info_plus 取"版本+构建号"
│   ├── agent_providers.dart       #   agentListProvider：本人智能体列表。更新走下拉刷新重取整份；
│   │                              #     有新消息要实时到达是"推送通道"那一层的事，与这里分页取全无关
│   │                              #   agentDetailProvider(agentId)：详情页那一份档案（GET /agent/{id}），autoDispose。
│   │                              #     它单独关掉了 riverpod 的默认重试（`retry: (_, _) => null`）：对自有资源的 404 是终态，
│   │                              #     而默认那套（`ProviderContainer.defaultRetry`：200ms 起翻倍、最多 10 次，每次重试还
│   │                              #     `invalidateSelf` 把状态退回"带着错误的 loading"）会把一次 404 打成 11 次请求——用例量过：
│   │                              #     撤掉这行 calls=11、装上 calls=1，屏幕上就是"没有这个智能体"那句和转圈交替闪。其余 provider 仍吃
│   │                              #     默认那套——列表与聊天的失败多半是暂时的。**下一个加页面的人先问一句：我这里的失败是不是终态**；
│   │                              #     关掉的是"失败了自己再试"；非 404 那一支那个手动重试按钮照旧走 `ref.invalidate`（404 不给重试）
│   ├── chat_providers.dart        #   conversationListProvider（首页那一格）、conversationOfAgentProvider、
│   │                              #     chatMessagesProvider（会话页那一页消息）
│   └── settings_providers.dart    #   设备偏好：themeModeProvider + localeProvider。
│                                  #     启动时由 main.dart 把读回来的那份注进 storedSettingsProvider，两个 Notifier 从它取值；
│                                  #     切档/切语言都立刻写盘，默认深色 + zh（缺省值定在存储层，不在这里）
├── l10n/                          # app_zh.arb（模板）+ app_en.arb；app_localizations*.dart 是 gen-l10n 生成物，不手改
├── pages/
│   ├── shell/home_page.dart       # GlassScaffold + GlassTabBar.bottom：四个 tab（会话 / 通讯录 / Tokens / 我的），
│   │                              #   只显示图标（不传 label，但传 semanticLabel，读屏仍会念出这一格是什么）
│   │                              #   tab 顺序必须与 routes.dart 的 branch 顺序一致：goBranch(index) 按这一列下标跳
│   │                              #   tab 体外包了一层 Material(transparency)：GlassScaffold 不给 Material 祖先，
│   │                              #   DropdownButton / InkWell 不包就直接断言失败（真机踩过，测试有回归用例）
│   │                              #   barHeight / verticalPadding 传的是 config/metrics.dart 的 AppMetrics 常量：
│   │                              #   GlassScaffold.extendBody 默认 true，body 从玻璃栏底下穿过，所以每个可滚动的
│   │                              #   tab 页都要自己垫 EdgeInsets.only(bottom: … + AppMetrics.bottomInset(context))
│   │                              #   （= 栏占位 104 + 底部安全区）——不垫最后一行永远滚到栏下面、点不到
│   ├── auth/login_page.dart       # /login：用户名 + 密码 + 校验 + 失败原因，成功后 go(/agents)
│   ├── conversation/conversation_list_page.dart # tab1 首页：会话列表（标题 navChats）
│   │                              #   一行 = 头像 / 名称 / 摘要 / 相对时间 / 未读角标（超过 99 收成 99+）
│   │                              #   摘要与非文本类型词都查 arb（digestImage/File/Order），不裸出 JSON 或空串
│   │                              #   点一行 → context.push('/chat', extra: conversation.agentId)
│   │                              #   空态：一句 conversationListEmpty + 一个去 /contacts 的 FilledButton.tonal
│   ├── contacts/contacts_page.dart # tab2 通讯录：标题下面一行三件——搜索在左、Agent / 好友双 tab 居中（GlassTabBar.inline
│   │                              #   被 Expanded 夹住，只占两个按钮剩下的那段宽，不拉满整行）、加号在右
│   │                              #   Agent = 本人全部智能体（数据源 agentListProvider）；好友本轮只有空态
│   │                              #   搜索 GlassIconButton（暂不响应）；加号 GlassMenu 的内容按 tab 分：
│   │                              #   Agent 侧三选一（新建智能体 / 扫码创建 / 群组会话，文案在 arb），选定后才弹抽屉，抽屉标题就是所选入口名；
│   │                              #   好友侧只有「添加好友」(contactsAddFriend)，入口先占位不响应——把创建智能体摆在好友 tab 的加号里是错入口
│   │                              #   列表行 = 左头像 / 中(名称、systemPrompt 当摘要) / 右相对时间；
│   │                              #     下方分割线让开头像、一直画到屏幕右缘（跨过时间列）
│   │                              #   入场动画用 flutter_animate：每行 `.animate(delay: 70ms*index).fadeIn().slideX(begin: .25)`
│   │                              #   点一行 → context.push('/chat', extra: agent.id)
│   │                              #   加载中转圈、失败显示原因 + "重试"（可点）、空态一句文案，
│   │                              #     整页可下拉刷新（ListView 加 AlwaysScrollable，空态也拉得动）
│   │                              #   抽屉用普通 showModalBottomSheet：高 = 屏高 75%、宽必须显式 double.infinity
│   │                              #     （SizedBox 只给 height 时宽度塌成 0，表现就是"抽屉没弹出来"）、只顶部左右圆角 24、
│   │                              #     useRootNavigator: true（浮层挂 tab 分支会被 bottomBar 盖住）
│   │                              #   不用 GlassModalSheet——整屏实时模糊他实测太卡；不放 showDragHandle——它自带 48pt 会吃掉比例
│   │                              #   整页包 SafeArea(top)——GlassScaffold 只在传了 appBar 时才加顶部内边距
│   ├── chat/chat_page.dart        # /chat：整屏页（在 ShellRoute 之外，不带底部导航），由列表 push 进来、extra 带 agentId
│   │                              #   顶部左返回 / 右三个点，中间单个头像 + 会话名（名称与头像都取 open 回来的会话字段）
│   │                              #   已读上报成功后 invalidate conversationListProvider——它不是 autoDispose，不这么做回首页角标还是旧的
│   │                              #   底部输入条 = GlassTextField(placeholder 走 arb, prefixIcon 加号, suffixIcon 语音,
│   │                              #     shape: LiquidRoundedRectangle(28), minHeight 56)；发送走 ConversationApi.send，
│   │                              #     成功后 invalidate chatMessagesProvider 并重取（不自己往列表里插），再等 Agent 的回话
│   │                              #   中间对话区就是 chatMessagesProvider 那一页消息：ListView.builder(reverse) 配
│   │                              #     MessageBubble 按类型渲染；两侧各取一份头像与名称（对方取 open 回来的会话字段，
│   │                              #     自己取会话里那份资料），空态一句 chatEmpty，顶部"加载更早的消息"向后翻页
│   ├── agent/agent_detail_page.dart # /agent-detail：只读展示性别 / 年纪 / 喜好 / 人格描述（在 ShellRoute 之外 push，同设置页）
│   │                              #   这四个值唯一的改法是那张授权卡，这一页给一个编辑入口就是给它开旁路——所以页面上找不到表单；
│   │                              #     三个标量行恒在、"没有"的值出 `—`（年纪 null 不是 0，0 是个真值），人格描述空白/缺失时整块不出现；
│   │                              #     404（不存在 / 已删 / 不在你名下，后端一律收成 404）只出 agentDetailNotFound 那句"没有这个智能体：
│   │                              #     它可能已被删除，或不在你名下。"，不再给重试——终态没什么可再取的；其余失败走 describeFailure，
│   │                              #     那一支带一个手动重试（`ref.invalidate`）。这一族失败不自己重试，一次只发一个请求（见 agentDetailProvider 那条）
│   │                              #   进入口没接（③ 的"点头像进详情"负责）：今天从 app 里点不到，只有路由直推能进这一页
│   ├── tokens/tokens_stats_page.dart  # tab3 Tokens 统计：GET /usage/tokens?range=today|7d|all 取聚合，
│   │                              #   范围胶囊切换 + 总量卡（输入/输出比例条）+ 调用/缓存小卡 + 按 Agent 拆分行
│   │                              #   （点一行进该 Agent 的会话，extra 带 agentId）；数字口径只有 formatTokens 一份
│   ├── profile/profile_page.dart  # tab4 我的：进页面拉 /user/profile 显示当前用户 + 头像卡（点开换头像）+ 设置入口 + 版本号。
│   │                              #   语言和主题都不在这一页——它们都在设置页，这里只留一行入口（重复入口已删）
│   └── profile/settings_page.dart # /settings：普通 push 路由（不在 tab 的 branch 里），带返回。语言与主题都在这一页改。三行：
│                                  #   主题 SegmentedButton<ThemeMode> 三段、语言 SegmentedButton<Locale> 两段、退出登录描边红字。
│                                  #   前两行改的是设备偏好（选了立刻写盘，重启读回，默认深色）；
│                                  #   退出只清会话，跳转不在这里做——`app.dart` 那条 sessionProvider 监听把人带回 /login
├── widgets/                       # 跨页面复用件：取图一件 + 两个头像件（单个、多头像叠放）+ 消息气泡 + 全局横幅
│   ├── app_image.dart             #   AppImage(url, cacheKey, width, height, fit, errorBuilder)：全站唯一的"按地址取图"。
│                                  #     http 开头走 CachedNetworkImage（磁盘缓存 + 按显示边长解码），其余按包内资源读；
│                                  #     取不到一律交回 errorBuilder——占位长什么样不归它管
│                                  #   height 可空：Markdown 正文里嵌的图只有宽是确定的，高按原图比例走
│                                  #   memCacheWidth 只在宽是有限数时给：宽="占满父级"（infinity）时硬转 int 会当场崩
│   ├── app_avatar.dart            #   AppAvatar(url, cacheKey, size, square)：全站唯一的取图入口（取图本身在 app_image.dart）。
│                                  #     url 为空 = "没头像" → 直接给主题色块，不发那一次必败的请求；
│                                  #     http 开头走 CachedNetworkImage（磁盘缓存 + memCacheWidth 按显示边长解码，取不到回落色块），
│                                  #     否则 Image.asset（包内 key 取不到也回落同一块色块，不在解码处抛异常）
│                                  #   cacheKey = 后端成对给的对象 key：直链每次响应都带新签名，缓存键丢了它整盘缓存就静默失效
│                                  #   square:true 圆角 12（列表行），否则圆形
│   ├── agent_avatars.dart         #   AgentAvatars(avatars, avatarKeys, size, square)：1 个平铺（就是一个 AppAvatar）；
│   │                              #     多个叠放，最多露 3 个。取图与占位都在 AppAvatar，这里只管排布
│   │                              #   两种模式盒子宽度都 = 真实簇宽，否则父级居中后视觉上会偏右
│   │                              #   群组接口还没落地：单个头像一律直接用 AppAvatar，不必经这个件
│   ├── message_bubble.dart        #   MessageBubble(message, avatar, avatarKey, senderName)：会话页那条消息，按 `MessagePayload`
│                                  #     的具体类型 switch 分派渲染（TEXT/IMAGE/FILE/ORDER/AUTHORIZATION）；哪一侧对齐看 `message.fromMe`
│                                  #   版式：一行占整宽，左右各剪掉一个头像列（28+8，两侧对称——对面不画头像也留位），中间内容列
│                                  #     默认撑满；头像与名称同一行（顶对齐），内容列排在它们下面
│                                  #   文本正文按发送方分流：非 USER 侧（Agent/系统）是 Markdown 文档，走 `gpt_markdown` 排（含 STREAMING
│                                  #     的半截文档），用户手打的那侧仍是纯 Text——`style` 必须显式传 bodyLarge，不传会落回包自己的字号
│                                  #   正文里嵌的图交回 AppImage（宽=内容列净宽、高按原图比例），不用渲染器自己的取图
│   └── new_message_banner.dart    #   全局新消息横幅：叠在 MaterialApp.router.builder 里，点进对应 chat、4 秒自动收、上滑可消
└── utils/
    ├── avatar_source.dart         # image_picker 的那道缝：`AvatarSource`（fromCamera / fromGallery）+ 默认实现，
    │                              #   界面只认 `PickedImage{bytes,filename}`；测试注一个假的就能不碰相册
    ├── format.dart                # 时间显示（后端 LocalDateTime → "年-月-日 时:分"）
    └── labels.dart                # describeFailure(Failure, l10n)：把 FailureKind 翻成当前语言的句子；displayName(User)：显示名（昵称空回用户名），我的页与消息气泡共用这一句
test/app_test.dart                 # 冒烟：无 token 落登录页 / 首页会话列表（摘要·角标·图片占位）/ 两个列表页的失败·空·转圈三态 /
│                                  #   通讯录双 tab 与好友空态 / 四个 tab 点哪格进哪页 / 加号→菜单→75% 抽屉 /
│                                  #   进会话页与返回 / 读完回首页角标掉下去 / 我的页在玻璃 tab 里渲染可点件（Material 祖先回归）/
│                                  #   换头像那条三步链（取图→上传→写回）与它的失败·取消·重入各支 /
│                                  #   偏好落盘与读回（主题三档 + 语言，全新安装默认深色）/ 设置页两档主题两种语言 /
│                                  #   登录页两档主题两种语言（取色全部来自主题）/
│                                  #   AppAvatar 与 AgentAvatars 的取图与排布
│                                  #   消息气泡的文本分流：Agent 侧进 gpt_markdown（长文档不溢出、半截代码块不漏反引号、标题字号不许回跑
│                                  #   网页尺度、光标跟着正文走），用户侧纯文本
│                                  #   消息气泡的版式：一行剪掉两侧头像列、内容列撑满、气泡上方带发送者名称、正文里嵌的图走 AppImage 限宽
test/utils/labels_test.dart        # 失败文案在 zh/en 下各取哪句
```

## 2. 实时通道与上线拉取

"有消息就更新"由三层各司其职，别把职责搅在一起：

1. **在线 WS（事件只叫醒）**：登录后连后端 `/ws`，地址从 `Env.apiBaseUrl` 派生（`http→ws`、`https→wss`，尾部规范化后拼 `/ws`），不落第二份地址配置；头 `Authorization` 是 token 原值（**没有 Bearer**，与 `network/http.dart` 同口径）。断线 1s/2s/4s/8s/16s/30s… 退避重连；连上后每 30 秒发字面量 `{"v":1,"type":"ping"}`，`pong` 只当活标记、不进事件流；握手 401（按完整文本 `HTTP status code: 401` 判定）不重连，停服务并走既有登出（`sessionProvider.clear()` → 回 `/login`）。事件信封是后端冻结契约，客户端不许猜：`{"v":1,"type":…,"data":{…}}`；`message.created` 的 `data` 七字段 `conversationId/seq/agentId(可为显式 null)/senderType/type/digest/lastMessageAt(epoch 毫秒)`；`message.updated` 的 `data` 是 `conversationId/messageId/seq/type/content/updatedAt(epoch 毫秒)`——它改的是**一条已存在的消息**（授权卡定局），带**整份**新 content，端上按 `messageId` 用 `Message.replaceAuthContent` 整体替换那一条、不做字段合并（content 解不开就抛，由 bridge 接住退回"去取增量"，不悄悄落回 unknown；`seq` 是契约镜像、端上暂未消费，重取判据仍看页面本地最大 seq）。这条事件一行都不碰会话行，所以列表的排序与摘要都不动。解析层不筛 type，**未知 type 一律忽略**（后端加新事件时老客户端不炸）。
2. **离线厂商推送唤醒（⑤，未做）**：App 不在线时由推送把人叫醒，醒来做的事与第 3 层相同。接上它之前，离线期间的消息靠下一次上线补。
3. **上线拉取**：连接成功（`connects` 增长，首连由列表首拉天然覆盖）、断线重连成功、回前台（`resumed`）各对齐一次——列表整拉 + 正在看的会话按本地最大 seq `appendSince`。

铁律一条：**事件只叫醒，数据永远走 REST 的 seq 游标**——事件里的 seq/digest 只是路标，列表就地 patch、未读、横幅都从这里出发，最终真相以 REST 重取为准（`/ws` 与 REST 在"谁是数据源"上没有第二套房）。

落点：`lib/realtime/realtime_event.dart`（事件模型 + 地址派生）、`lib/realtime/realtime_service.dart`（连接/退避/心跳/401 出口）、`lib/providers/realtime_providers.dart`（服务实例、`activeConversationIdProvider`、`bannerProvider` 与把事件接给列表/chat/横幅的 `RealtimeBridge`）、`lib/widgets/new_message_banner.dart`（全局横幅：叠在 `MaterialApp.router.builder` 里，点进对应 chat、4 秒自动收、上滑可消）、`lib/sound/message_sound.dart`（提示音：桥判定"看得见但不在这个会话"才响一声，走 audioplayers 的 SoundPool 低延迟通道、不抢音频焦点、1 秒内连发只响一遍。响与弹共用 `applyCreated` 的返回值这把幂等尺子——重复/更旧的 seq 不再弹横幅也不再响；提示音排在横幅之前，因为新会话的头一条正解析不出横幅内容，不能跟着一起哑。App 不在前台时的叫醒仍归⑤）。**删掉的 2 秒轮询**：chat 页与列表页都不再有 2 秒周期请求——`Timer.periodic` 在 `lib/` 只剩两处：WS 的 30 秒 ping、chat 等待回复的 15 秒兜底（兜底只在 WS 断线时止损、90 秒封顶，不是主路径）。与已移除的云电脑桌面通道（WSS）无关：那条是操控桌面、整类移出范围；这条只送会话事件。

## 3. 规则（5 条）

1. **单向依赖**：`pages → providers → api → network`。`models`、`config`、`utils`、`l10n` 谁都能引；`api/`、`providers/`、`network/` 不 import `pages/`。
2. **组件归属只有一条判据**：只在本页用 → 页面文件底部的私有类；被第二个页面用到 → 才移到 `widgets/`（现在的住户：`app_avatar.dart` 取图与占位，会话行、通讯录行、消息气泡和会话页顶部那一行（chat_page.dart:93）都在用；`agent_avatars.dart` 只管多头像排布，服务的是还没落地的群组会话，**今天没有任何页面在消费它**，只剩组件测试守着——别把它当成活界面表面，也别据此再往里加通用件；`message_bubble.dart` 是这条判据上先住进来的一位，今天只有 chat_page 在用，等第二个消费者出现才算真站住）。
3. **一个端点只出现一次**：接口定义只在 `api/<模块>_api.dart`；页面不直接调 `http`。文案只写在 arb 里，页面不写死中文或英文字面量。
4. **不预置抽象**：不建 repository / domain / 抽象接口（单数据源下它是第二份事实，`api/` 文件即数据层）、不建 DTO 文件、不建 barrel 导出、不给未实现的接口留空目录或空文件。
5. **界面不裸出细节**：时间只走 `utils/format.dart`，颜色间距字号只取 `config/theme.dart`（色值契约在 `docs/brand-palink.md`），触控目标不小于 44×44（PRD §7.6）。

## 4. 范围与未决

1. **`/user/profile` 是这轮为移动端补的自助接口**（后端 `ProfileController`，`@SaCheckLogin`）。`/user/**` 的其余端点整类要 admin 角色，App 不用；身份一律取自会话，不接受 id 入参。
2. **token 明文落盘是你拍的**：`shared_preferences`，重启自动带 token 进首页。换加密存储只改账号态这一处（`storage/token_storage.dart`）；设备偏好在 `storage/settings_storage.dart`，主题与语言两个键，不加密、也不随退出登录清掉。
3. **401 会清会话并被请回登录页**：`http.dart` 的 `onUnauthorized` 清 token 与用户，`app.dart` 那条 `ref.listen(sessionProvider)` 看到"从已登录变成没登录"就 `router.go(/login)`——手动退出走的是同一条。这一条以前写的是"只清会话、没有全局 redirect"，那条已经不作数了。
4. **Tokens 统计接口已落地**：后端 `GET /usage/tokens?range=today|7d|all`（`UsageController`，门控测试钉了范围边界/空列口径/隔离），端上 `lib/api/usage_api.dart` 已接；计费仍列二期（PRD §1.3），这轮只出"用量"一种口径。
5. **CloudPC 只列实例**：手机不做桌面操控（旁观、接管、noVNC/RFB、WSS 全部移出范围，不建 `ws` 一类目录）。
6. **`/library`、`/event`、`/task` 这组接口后端还没有**：对应的 `api/` 与 `models/` 文件等接口落地再建，`/role`、`/init` 是后台能力不进 App。
7. **一行备注**：PRD §1.3/§7.1 仍写"MVP 只做响应式 H5+PWA、Web Push"，工程是 Flutter；桌面旁观/接管也已缩范围。这几处要不要我改 PRD，你说一声。

## 5. 本机命令

`flutter` 与 `dart` 不在 PATH，SDK 由 fvm 管理（`/opt/homebrew/bin/fvm`，默认 3.47.5 / Dart 3.13.4）：

```bash
cd cue
fvm flutter pub get · analyze · test · gen-l10n · run
fvm flutter build bundle   # 只想确认资源（.env）有没有进包时用这个，不走 Android 工具链
```

iOS 构建走不了：本机无 Xcode。
