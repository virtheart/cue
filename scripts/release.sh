#!/usr/bin/env bash
#
# PA联界 移动端：打 release 正式版 APK，连着手机就顺手装上
#
# 用法:
#   ./scripts/release.sh                # 打包 -> 有设备就 adb install -r，没设备就到此为止
#   ./scripts/release.sh --no-install   # 只打包
#   ANDROID_SERIAL=<序列号> ./scripts/release.sh   # 插了不止一台时指定
#
# 正式版吃的是 `Env.apiBaseUrl` 的 release 档（`.env` 里的 `API_BASE_URL_RELEASE`），
# 签名吃 `android/key.properties` 指向的那把 release 钥匙——两样缺一样都会在打包或安装时炸出来。
# 产物固定落在 `build/app/outputs/flutter-apk/app-release.apk`，不另存带时间戳的副本：
# 多一份拷贝就多一个"手机上跑的到底是哪个"的疑问。
#
# 系统 bash 是 3.2（没有 mapfile/关联数组），这里只用 3.2 就有的写法。
# 变量后面紧跟全角标点（`（` `：` 这类）一律写成 `${VAR}（`：3.2 在 UTF-8 locale 下会把
# 那个多字节标点的首字节当成变量名的一部分，`set -u` 下直接 "unbound variable"。
# 在 LC_CTYPE=C 的终端里复现不出来，别指望跑一遍就够。
#
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

APK="build/app/outputs/flutter-apk/app-release.apk"
INSTALL=1
for arg in "$@"; do
  case "$arg" in
    --no-install) INSTALL=0 ;;
    *) echo "未知参数: ${arg}（只认 --no-install）" >&2; exit 2 ;;
  esac
done

command -v fvm >/dev/null 2>&1 || { echo "找不到 fvm，这个工程的 Flutter 命令一律走它" >&2; exit 1; }

echo "==> [1/3] 打 release APK"
fvm flutter build apk --release

[[ -f "$APK" ]] || { echo "构建说成功了，但 $APK 不在" >&2; exit 1; }
echo "    产物: ${APK}（$(du -h "$APK" | cut -f1 | tr -d ' ')）"

if [[ "$INSTALL" -eq 0 ]]; then
  echo "==> [2/3] --no-install，不装"
  exit 0
fi

echo "==> [2/3] 找 adb 与设备"
# adb 常常不在 PATH 上（这台机器的 ANDROID_HOME 就是空的），按几个常见落点找一遍。
ADB="$(command -v adb || true)"
if [[ -z "$ADB" ]]; then
  for candidate in \
    "${ANDROID_HOME:-}/platform-tools/adb" \
    "${ANDROID_SDK_ROOT:-}/platform-tools/adb" \
    "$HOME/Library/Android/sdk/platform-tools/adb" \
    "$HOME/Android/Sdk/platform-tools/adb"; do
    if [[ -x "$candidate" ]]; then ADB="$candidate"; break; fi
  done
fi
if [[ -z "$ADB" ]]; then
  echo "    没找到 adb，跳过安装。APK 已经在 $APK"
  exit 0
fi

# 只把状态为 device 的算可用。unauthorized 是手机上没点"允许 USB 调试"，offline 是链路掉了，
# 这两种都装不进去，所以单独列出来——比一句"没设备"诚实。
READY="$("$ADB" devices | awk 'NR>1 && $2=="device" {print $1}')"
STUCK="$("$ADB" devices | awk 'NR>1 && $2!="device" && $2!="" {print "    不可用: "$1"（"$2"）"}')"
[[ -n "$STUCK" ]] && printf '%s\n' "$STUCK"

if [[ -z "$READY" ]]; then
  echo "    没连设备，到此为止。APK 在 $APK"
  exit 0
fi

COUNT="$(printf '%s\n' "$READY" | wc -l | tr -d ' ')"
if [[ "$COUNT" -gt 1 ]]; then
  if [[ -z "${ANDROID_SERIAL:-}" ]]; then
    echo "    连着 $COUNT 台设备："
    printf '      %s\n' $READY
    echo "    不替你猜：ANDROID_SERIAL=<序列号> 再跑一次，或者只留一台"
    exit 1
  fi
  SERIAL="$ANDROID_SERIAL"
else
  SERIAL="$READY"
fi

echo "==> [3/3] 安装到 $SERIAL"
# -r 是覆盖安装，登录态与本地数据都留着。签名跟已装那份不一致时 Android 会直接拒
# （INSTALL_FAILED_UPDATE_INCOMPATIBLE），那是"手机上装的是别的钥匙签的"，原样报出来就好。
"$ADB" -s "$SERIAL" install -r "$APK"

# 取版本号只用参数展开，不再开管道：`set -o pipefail` 底下，管道里任何一环提前收工
# （head/awk 的 exit 让上游吃 SIGPIPE）都会把"已经装成功"的脚本判成失败。
DUMP="$("$ADB" -s "$SERIAL" shell dumpsys package com.virtheart.palink | tr -d '\r')"
if [[ "$DUMP" == *versionName=* ]]; then
  VERSION="${DUMP#*versionName=}"
  VERSION="${VERSION%%[ ,]*}"
  echo "    完成：$SERIAL 现在是 $VERSION"
else
  echo "    完成：$SERIAL 已装，但 dumpsys 里没读到 versionName"
fi
