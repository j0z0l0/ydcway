#!/usr/bin/env bash
# 生成「干净历史」的公开仓库：把当前快照做成一个全新仓库，只留一次初始提交。
#
# 为什么需要：本仓库 54 个提交的历史里留有内部信息（生产服务器名、证书路径、
# 真实节点 IP、早期自用版本的命名）。这些在当前文件里已经清掉，但历史里还在。
# 公开仓库一旦推上去，历史是能被任何人翻的，删不掉。
#
# 用法：bash scripts/make_clean_repo.sh [目标目录]
# 默认目标：../ydcway-public
#
# 这个脚本只在本机生成目录，不做任何远端操作。推送由人决定。
set -euo pipefail
cd "$(dirname "$0")/.."
SRC="$(pwd)"
DST="${1:-$(cd .. && pwd)/ydcway-public}"

if [ -e "$DST" ]; then
  echo "目标已存在：$DST" >&2
  echo "换一个路径，或先自己删掉它。" >&2
  exit 1
fi

echo "==> 从 $SRC 导出当前快照"
mkdir -p "$DST"
cd "$SRC"
# git archive 只导出已提交内容：未提交改动、被忽略的密钥与产物天然不会进去
git archive HEAD | tar -xf - -C "$DST"

echo "==> 初始化新仓库"
cd "$DST"
git init -q -b main
git add -A
git -c user.name="$(cd "$SRC" && git log -1 --format=%an)" \
    -c user.email="$(cd "$SRC" && git log -1 --format=%ae)" \
    commit -q -m "ydcway 1.0.0

跨平台网络节点管理与连接客户端（Android + Windows）。

Flutter 界面与业务逻辑，Android Kotlin 接系统 VPN 服务，Windows C++ 把当前用户系统代理指向本地内核，
网络引擎经 EngineAdapter 解耦。

许可证：GPL-3.0（Android 端静态链接 GPL-3.0 的 mihomo 引擎，故整体 GPLv3）。
本项目为独立项目，与 MetaCubeX 无隶属或背书关系。"

echo "==> 校验"
echo "    提交数：$(git rev-list --count HEAD)"
echo "    文件数：$(git ls-files | wc -l)"
echo "    体积：$(du -sh .git | cut -f1)"
# 自检用的敏感词表放在仓库外，避免脚本自身把敏感词带进公开仓
PATFILE="${YDCWAY_SENSITIVE_PATTERNS:-$(dirname "$SRC")/ydcway-sensitive-patterns.txt}"
if [ -f "$PATFILE" ]; then
  echo "    内部信息残留：$(git grep -icE -f "$PATFILE" -- . 2>/dev/null | wc -l) 个文件"
  echo "    历史里的内部信息：$(git log -p | grep -icE -f "$PATFILE" || true) 处"
else
  echo "    内部信息自检：跳过（未找到 $PATFILE）"
fi
echo
echo "ok: $DST"
echo "下一步（需人确认）：在 GitHub 上建仓库后，加 remote 并推送。"
echo "  cd \"$DST\" && git remote add origin <仓库地址> && git push -u origin main"