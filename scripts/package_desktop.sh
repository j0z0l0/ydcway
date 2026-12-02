#!/usr/bin/env bash
# 打一个「解压就能用」的电脑版：
#   1) 编译 Windows 版
#   2) 把内核（nwcfg + mihomo + geoip）放到 exe 旁边的 ydcway_runtime
#   3) 连同启动脚本、说明、许可证一起收进 zip，放到 dist/desktop
#
# 用法：bash scripts/package_desktop.sh [版本号]
# 可选环境变量：YDCWAY_DIST（输出目录，默认 dist/desktop）
set -euo pipefail
cd "$(dirname "$0")/.."

VER="${1:-$(sed -n 's/^version: \([0-9.]*\).*/\1/p' apps/client/pubspec.yaml | head -1)}"
NW_BUILD="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)-$(date +%Y%m%d)"
REL="apps/client/build/windows/x64/runner/Release"
DIST="${YDCWAY_DIST:-dist/desktop}"
OUT="$DIST/ydcway-$VER"
ZIP="$DIST/ydcway-$VER-windows.zip"

echo "==> build $VER · $NW_BUILD"
(cd apps/client && flutter build windows --release \
  --dart-define=NW_VERSION="$VER" --dart-define=NW_BUILD="$NW_BUILD")

echo "==> runtime"
bash scripts/prepare_desktop_runtime.sh

echo "==> collect"
rm -rf "$OUT"
mkdir -p "$OUT"
cp -r "$REL"/. "$OUT"/

cat > "$OUT/启动ydcway.bat" <<'BAT'
@echo off
cd /d "%~dp0"
start "" ydcway.exe
BAT

# 许可证与第三方声明：GPLv3 分发义务，必须随二进制一起给
cp "licenses/GPL-3.0.txt" "$OUT/LICENSE-GPL-3.0.txt"
cp "licenses/THIRD_PARTY_NOTICES.md" "$OUT/THIRD_PARTY_NOTICES.md"
[ -f "licenses/wintun-LICENCE.txt" ] && cp "licenses/wintun-LICENCE.txt" "$OUT/wintun-LICENCE.txt"

cat > "$OUT/SOURCE_OFFER.txt" <<'TXT'
ydcway 源码提供说明

本程序按 GNU 通用公共许可证第 3 版（GPL-3.0）发布。
对应源码见 https://github.com/j0z0l0/ydcway ，版本号以程序「关于」页为准。
许可证全文见同目录 LICENSE-GPL-3.0.txt。
第三方组件及其许可见同目录 THIRD_PARTY_NOTICES.md。

连接引擎为 mihomo v1.19.34 的官方构建（GPL-3.0），本项目未修改其源码。
随包附带的 wintun 为 WireGuard LLC 官方预签名二进制，按其 Prebuilt Binaries
License 原样再分发，许可原文见 wintun-LICENCE.txt。
本项目与 mihomo 的维护方 MetaCubeX 无隶属或背书关系。
TXT

cat > "$OUT/说明.txt" <<'TXT'
ydcway 电脑版

怎么用
  1. 双击「启动ydcway.bat」（或直接双击 ydcway.exe）
  2. 在界面里点「连接」
  3. 浏览器和常用软件会自动走节点，不用装驱动、不需要管理员权限
  4. 用完点「断开连接」，或者直接关掉窗口——原来的网络设置会自己还原

放哪
  整个文件夹可以放在任何位置（桌面、U盘都行），但 ydcway_runtime
  这个子文件夹要和 ydcway.exe 待在一起，别单独挪走。

关于
  本程序是开源软件，按 GPL-3.0 发布，源码地址见 SOURCE_OFFER.txt。
  资源中心里的免费节点来自互联网公开列表，未经审核，请自行判断后使用。
TXT

echo "==> zip"
rm -f "$ZIP"
python scripts/zip_dir.py "$OUT" "$ZIP"

echo "==> done"
echo "ok: $ZIP"
ls -lh "$ZIP" | awk '{print "    " $5, $9}'
echo "对外分发把这个 zip 整个发过去即可，许可证与源码说明都在里面。"