#!/usr/bin/env bash
# 把电脑版需要的连接组件放进构建产物旁边。
#
#   bash scripts/prepare_desktop_runtime.sh [Release 目录]
#
# 组件：nwcfg.exe（把分享链接换成引擎配置）、mihomo.exe（连接引擎本体）、
# data/geoip.metadb（国内 IP 库，放本地就不用连网下载，断网也能启动）。
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TARGET="${1:-$ROOT/apps/client/build/windows/x64/runner/Release}"
RUNTIME="$TARGET/ydcway_runtime"
DIST="$ROOT/dist/desktop"

mkdir -p "$RUNTIME/data" "$DIST"

echo "==> nwcfg (windows/amd64)"
( cd "$ROOT/engines/mihomo_adapter/gomobile" &&
  GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" \
    -o "$DIST/nwcfg.exe" ./tools/nwcfg )

echo "==> mihomo"
cp "$ROOT/engines/mihomo/win/mihomo-windows-amd64-compatible.exe" "$DIST/mihomo.exe"

echo "==> geoip"
GEO="$ROOT/engines/mihomo/win/local/geoip.metadb"
if [ ! -f "$GEO" ]; then
  GEO="$DIST/geoip.metadb"
fi
if [ ! -f "$GEO" ]; then
  echo "缺少 geoip.metadb：先在能连网的时候跑一次 mihomo -t，或把 country/geoip 库放到 engines/mihomo/win/local/" >&2
  exit 1
fi

cp "$DIST/nwcfg.exe" "$RUNTIME/nwcfg.exe"
cp "$DIST/mihomo.exe" "$RUNTIME/mihomo.exe"
cp "$GEO" "$RUNTIME/data/geoip.metadb"
cp "$GEO" "$DIST/geoip.metadb"

# 开发模式运行时（DesktopEngine 的兜底探测路径之一）也刷一遍，
# 不然 dart run 工具脚本和本机调试会拾到旧内核。
DEV_RUNTIME="$DIST/runtime"
mkdir -p "$DEV_RUNTIME/data"
cp "$DIST/nwcfg.exe" "$DEV_RUNTIME/nwcfg.exe"
cp "$DIST/mihomo.exe" "$DEV_RUNTIME/mihomo.exe"
cp "$GEO" "$DEV_RUNTIME/data/geoip.metadb"

du -sh "$RUNTIME" | sed 's/^/    /'
echo "==> done: $RUNTIME (+ $DEV_RUNTIME)"
