# PA联界（palink）

PA联界 的移动端：Flutter 工程，与 `CueServer/` 后端配套。
分层与目录约定看 `ARCHITECTURE.md`；品牌与色彩契约（应用名、Logo 三色、个推参数）看
工作区根的 `docs/brand-palink.md`，改界面取色前先看那份。

## 常用命令

Flutter 命令一律走 fvm，别用裸 `flutter`：

```bash
fvm flutter analyze          # 0 issue 是基线
fvm flutter test
fvm dart format lib test     # 仓库是格式化过的，手写排版会在复核时被挑出来
fvm flutter gen-l10n         # 改完 lib/l10n/*.arb 之后必须跑
```

## 打正式版并装机

```bash
./scripts/release.sh                 # 打包 -> 连着手机就 adb install -r，没连就只打包
./scripts/release.sh --no-install    # 只打包
ANDROID_SERIAL=<序列号> ./scripts/release.sh   # 插了不止一台时指定
```

产物固定落在 `build/app/outputs/flutter-apk/app-release.apk`，不另存带时间戳的副本。
覆盖安装保留登录态与本地数据；签名与已装那份不一致时 Android 会直接拒装。

正式版吃 `.env` 里的 `API_BASE_URL_RELEASE`（debug/profile 吃 `API_BASE_URL`，选择逻辑只有
`lib/config/env.dart` 一处），签名吃 `android/key.properties` 指向的 release 钥匙。
`.env` 会被打进 APK（pubspec 里声明成 asset），所以里面的键一律按公开值对待。
