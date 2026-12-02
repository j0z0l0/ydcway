#!/usr/bin/env bash
# 构建 Android 安装包
#
# 用法：
#   scripts/build_android_apk.sh              # debug 包，Stage 0/1 真机调试用
#   scripts/build_android_apk.sh --release     # release 包，用 android/key.properties 配置的证书签名
#
# 前提：先跑 scripts/build_android_core.sh 生成 ydcway_core.aar
# 产物：apps/client/build/app/outputs/flutter-apk/
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CLIENT="$ROOT/apps/client"
MODE="--debug"
for a in "$@"; do
  case "$a" in
    --release) MODE="--release" ;;
    --debug)   MODE="--debug" ;;
  esac
done

# 构建环境：优先用环境里已有的 JDK 17 与 Android SDK；没有就退回本机默认位置。
# 兜底目录按 C:\jdk\jdk17、C:\Android\Sdk 这类通用位置找，找不到就要求环境变量
if [ -z "${JAVA_HOME:-}" ] && [ -d "/c/jdk/jdk17.0.21_0" ]; then
  export JAVA_HOME='C:\jdk\jdk17.0.21_0'
  export PATH="/c/jdk/jdk17.0.21_0/bin:$PATH"
fi
export ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-C:/Android/Sdk}}"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export PATH="$HOME/flutter/bin:$PATH"

cd "$CLIENT"

# release 必须自带签名配置，否则打出来的包只能在装过 debug 包的机器上升级
if [ "$MODE" = "--release" ] && [ ! -f android/key.properties ]; then
  echo "缺少 android/key.properties：release 包将回退 debug 签名" >&2
  echo "未找到 key.properties，回退 debug 签名；发布构建请先配置发布证书。" >&2
fi

# release 只打 arm64：引擎 AAR 本来就只编了 arm64，带上 32 位/x86 只会让安装包多 29MB，
# 还会让 32 位手机装上之后引擎加载失败（能装不能用，比装不上更难查）。
# 版本与构建标识随包注入，设置页可见（见 lib/engine/build_info.dart）——
# 没有它，手机上的包没法对应到是哪次提交出的。
NW_VERSION="$(sed -n 's/^version: \([0-9.]*\).*/\1/p' pubspec.yaml | head -1)"
NW_BUILD="$(cd "$ROOT" && git rev-parse --short HEAD 2>/dev/null || echo unknown)-$(date +%Y%m%d)"
DEFINES=(--dart-define=NW_VERSION="$NW_VERSION" --dart-define=NW_BUILD="$NW_BUILD")
echo "==> $NW_VERSION · $NW_BUILD"
if [ "$MODE" = "--release" ]; then
  flutter build apk --release --target-platform android-arm64 "${DEFINES[@]}"
else
  flutter build apk --debug "${DEFINES[@]}"
fi

if [ "$MODE" = "--release" ]; then APK="$CLIENT/build/app/outputs/flutter-apk/app-release.apk"
else APK="$CLIENT/build/app/outputs/flutter-apk/app-debug.apk"; fi
ls -l --time-style=+%H:%M:%S "$APK"
echo "APK: $(cygpath -w "$APK" 2>/dev/null || echo "$APK")"

# release 包顺手校验签名指纹，防止悄悄回退成 debug 签名
# 注意：apksigner.bat 在 bash 里经 cmd 转发会丢参数（只起一个 cmd 就退出），
# 所以直接用 java -jar 调 apksigner.jar，路径写 Windows 形式。
if [ "$MODE" = "--release" ]; then
  ASJAR="$ANDROID_HOME/build-tools/36.0.0/lib/apksigner.jar"
  [ -f "$ASJAR" ] || ASJAR="$ANDROID_HOME/build-tools/35.0.0/lib/apksigner.jar"
  if [ -f "$ASJAR" ]; then
    echo "=== 签名证书指纹 ==="
    # apksigner 是 Java 程序，不认 MSYS 的 /e/... 路径，必须转成 Windows 形式。
    OUT="$("$JAVA_HOME/bin/java" -jar "$ASJAR" verify --print-certs "$(cygpath -w "$APK")" 2>&1)"
    echo "$OUT" | grep -Ei 'certificate DN|certificate SHA-256|Verified using' | head -6
    if echo "$OUT" | grep -qi 'certificate SHA-256 digest'; then
      echo "已签名，指纹见上"
    else
      echo "警告：apksigner 读不出证书，包可能未签名" >&2
    fi
  else
    echo "未找到 apksigner.jar，跳过签名校验" >&2
  fi
fi
