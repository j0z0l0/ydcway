#!/usr/bin/env bash
# 打"对应源码"压缩包：给朋友发安装包时一起发，满足 GPL-3.0 的源码提供义务。
#
# 用法：bash scripts/make_source_bundle.sh
# 产物：dist/source/ydcway-source-<版本>.zip（含 ydcway 源码 + mihomo 源码 + 构建说明 + 许可证）
#
# 设计取舍：
#   - 源码取自 git HEAD（已提交内容），未提交的改动与本地密钥天然不会进来；
#   - mihomo 源码取自 Go 模块缓存里的 v1.19.34，与构建 AAR 时用的是同一份；
#   - 只打包，不签名、不上传，发不发、发给谁由人决定。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

MIHOMO_VER="v1.19.34"
VERSION="$(grep -m1 '^version:' apps/client/pubspec.yaml | awk '{print $2}')"
[ -n "$VERSION" ] || { echo "读不到版本号" >&2; exit 1; }
COMMIT="$(git rev-parse --short HEAD)"
STAMP="$(date '+%Y-%m-%d %H:%M:%S')"
NAME="ydcway-source-${VERSION}"
OUTDIR="$ROOT/dist/source"
WORK="$OUTDIR/$NAME"

GOMOD="$(cd engines/mihomo_adapter/gomobile && go env GOMODCACHE)"
MIHOMO_SRC="$GOMOD/github.com/metacubex/mihomo@${MIHOMO_VER}"
[ -d "$MIHOMO_SRC" ] || { echo "找不到 mihomo 源码：$MIHOMO_SRC" >&2; exit 1; }

rm -rf "$WORK"
mkdir -p "$WORK"

echo "==> 1/4 导出 ydcway 源码（commit $COMMIT）"
git archive --format=tar HEAD | tar -x -C "$WORK"
mkdir -p "$WORK/ydcway" && ( cd "$WORK" && for f in *; do [ "$f" = "ydcway" ] || mv "$f" ydcway/; done )

echo "==> 2/4 复制 mihomo $MIHOMO_VER 源码"
mkdir -p "$WORK/mihomo"
( cd "$MIHOMO_SRC" && tar -cf - --exclude=.git . ) | tar -xf - -C "$WORK/mihomo"

echo "==> 3/4 写入许可证与构建说明"
cp licenses/GPL-3.0.txt "$WORK/LICENSE-GPL-3.0.txt"
cp licenses/THIRD_PARTY_NOTICES.md "$WORK/ydcway/licenses/THIRD_PARTY_NOTICES.md"

cat > "$WORK/BUILD-NOTES.md" <<EOF
# ydcway 源码包说明

- 版本：$VERSION
- 提交：$COMMIT
- 打包时间：$STAMP
- 许可证：GNU GPL v3.0（全文见 LICENSE-GPL-3.0.txt）

## 目录

| 路径 | 内容 |
|---|---|
| ydcway/ | ydcway 客户端全部源码（Flutter、Kotlin、C++、领域包、构建脚本） |
| mihomo/ | mihomo $MIHOMO_VER 完整源码，与构建时使用的完全一致 |
| LICENSE-GPL-3.0.txt | 许可证全文 |
| THIRD_PARTY_NOTICES.md | 第三方组件与许可 |

## 源码来源

mihomo 目录取自构建时实际使用的 Go 模块缓存（go env GOMODCACHE 下的
metacubex/mihomo@v1.19.34），
与编译进 APK 的代码逐字节一致；对应上游 tag v1.19.34（commit 0455d0d）。
ydcway 目录取自 git archive HEAD，构建产物与本地密钥不在其中。

## 对上游的修改

**未修改 mihomo 源码。** 只调整了构建参数：

    gomobile bind -target=android/arm64 -androidapi 24 -tags "cmfa with_gvisor" ...

- cmfa：让 Android 构建跳过读取系统包列表（普通应用无此权限），与官方 Android 客户端一致；
- with_gvisor：编入 gVisor 网络栈，供 TUN 与 WireGuard 出站使用。

ydcway 自身的改动都在 ydcway/ 内，不属于对上游的修改。

## 怎么重新编译（干净机器）

环境：Flutter 3.50.x、Dart 3.14.x、JDK 17、Android SDK 35/36、NDK 27.2.12479018、Go 1.27.x、gomobile。

    cd ydcway
    bash scripts/build_android_core.sh    # 生成 ydcway_core.aar（会自己拉 mihomo 依赖）
    bash scripts/build_android_apk.sh     # 产出 app-release.apk（未配证书时为 debug 签名）

Windows 端：native/windows/service 用 CMake 构建，引擎二进制从 mihomo 官方 release 取
$MIHOMO_VER 的 windows-amd64 包，SHA-256 见 ydcway/licenses/dependency_inventory.csv。
EOF

echo "==> 4/4 压缩"
( cd "$OUTDIR" && python -m zipfile -c "$NAME.zip" "$NAME" )
SHA="$(sha256sum "$OUTDIR/$NAME.zip" | cut -d' ' -f1)"
SIZE="$(stat -c %s "$OUTDIR/$NAME.zip" 2>/dev/null || wc -c < "$OUTDIR/$NAME.zip")"
rm -rf "$WORK"

echo
echo "源码包：$(cygpath -w "$OUTDIR/$NAME.zip" 2>/dev/null || echo "$OUTDIR/$NAME.zip")"
echo "大小  ：$((SIZE / 1024 / 1024)) MB"
echo "SHA256：$SHA"
echo
echo "下一步：把安装包与源码包一起发给对方。GPLv3 要求接收者能拿到对应源码，两者配套分发。"
