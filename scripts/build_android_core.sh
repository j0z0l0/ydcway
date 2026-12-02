#!/usr/bin/env bash
# 构建 Android 内嵌引擎 AAR（NW-009，ADR-003 路径 A）
#
# 产物：apps/client/android/vpn_service/libs/ydcway_core.aar（不入库，按需重建）
# 依赖：Go 1.27+、gomobile、Android NDK（27.x）、JDK 17
# 注意：Go 注释必须保持 ASCII（gomobile 会把它复制进 Java 文件，javac 按平台编码编译）
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GOMOD="$ROOT/engines/mihomo_adapter/gomobile"
OUT="$ROOT/apps/client/android/vpn_service/libs/ydcway_core.aar"

export GOPROXY="${GOPROXY:-https://goproxy.cn,direct}"
export ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-C:/Android/Sdk}}"
export ANDROID_NDK_HOME="${ANDROID_NDK_HOME:-$ANDROID_HOME/ndk/27.2.12479018}"
export PATH="$HOME/go/bin:$PATH"

echo "==> gomobile bind (arm64)"
cd "$GOMOD"
mkdir -p "$(dirname "$OUT")"
# gomobile.exe 是原生 Windows 程序，-o 必须是 Windows 路径（MSYS 的 /e/... 它不认）
OUT_NATIVE="$(cygpath -w "$OUT" 2>/dev/null || echo "$OUT")"
# 必须带 cmfa 标签：否则 mihomo 的 android 版会去读 /data/system/packages.xml 建"按应用分流"规则，
# 普通 App 无权限 → "Start TUN listening error: build android rules: read packages list: permission denied"，
# 整个 TUN 监听起不来（fd 模式必踩）。cmfa 标签走 server_notandroid.go，跳过包管理器，与官方 Android 客户端一致。
# with_gvisor：启用 WireGuard 出站（备选协议）所需的用户态协议栈。
# -s -w：去掉符号表与调试信息，libgojni.so 从 70MB 降到约 50MB，JNI 注册不受影响。
# -trimpath：把编译机路径（用户名、工程目录）从二进制里剥掉，公开产物不带本机痕迹
gomobile bind -target=android/arm64 -androidapi 24 -trimpath \
  -tags "cmfa with_gvisor" \
  -o "$OUT_NATIVE" \
  -ldflags "-s -w -X github.com/aiydc/ydcway-core/ydcwaycore.buildVersion=mihomo-v1.19.34" \
  ./ydcwaycore

echo "==> done: $OUT_NATIVE"
sha256sum "$OUT" || true
