# ydcway 第三方许可证声明（THIRD_PARTY_NOTICES）

**状态：随版本维护。** 每次引入依赖/二进制后 24 小时内补录。
配套机器可读清单：[dependency_inventory.csv](dependency_inventory.csv)

## 1. Flutter SDK

- 组件：Flutter SDK + Dart SDK（版本：3.50.0 stable）
- 许可证：BSD-3-Clause（Dart 与 Flutter 引擎）；部分引擎内嵌组件各有许可证
  （Skia = BSD-3 / 定制许可，ICU = ICU License）
- 来源：https://docs.flutter.dev / https://dart.dev
- 义务：随分发物携带版权声明（本文件即满足）。
- 状态：已记录 ✅

## 2. Mihomo（网络引擎，版本锁定 v1.19.34）

- 组件：mihomo（Meta Kernel，前身 Clash.Meta）
- 版本：**v1.19.34**（2026-11-11 发布，tag commit `0455d0d`）
- 许可证：**GPL-3.0**（已核实 tag `v1.19.34` 的 LICENSE 文件为 GPLv3 全文，35,149 字节；
  README 明示 "This software is released under the GPL-3.0 license."。
  注意：GitHub API 的 license 字段历史返回 MIT，与文件矛盾，以 LICENSE 文件为准。
  2026-11-15 上游 main 分支被改写为 MIT 且仓库描述被改为无关内容，属异常事件，
  见 ADR-003 与风险清单 R-SC1；发版只按 v1.19.34 的哈希校验资产。）
- 附带动机组件：Windows 发布包内嵌未经修改的官方 wintun.dll 0.14.1（SHA-256 `e5da8447…dafce` 与
  wintun.net 官方发行包一致），运行时内存加载，磁盘不落地。
- 分发义务（GPLv3）：随附 GPLv3 全文；向接收者提供对应源码或书面要约（指向上述 tag/commit）；
  若为衍生作品（Android 嵌入情形），衍生作品整体须以 GPLv3 发布。
- 命名限制：非 MetaCubeX 关联的下游项目不得在名称中使用 "mihomo"。
- 状态：**已决（ADR-003 路径 A）：本项目整体按 GPL-3.0 发布，随附本声明与许可全文** ✅

## 3. Wintun（Windows TUN 驱动）

- 组件：官方预签名 wintun64.dll
- 许可证：专有 Prebuilt Binaries License（wintun.net）；微软认证签名驱动
- 分发方式：只捆绑/安装官方预编译二进制，不自行编译、修改、再分发非官方构建
- 义务：安装包中随附许可证文本与来源声明
- 状态：已记录 ✅。条款摘要：仅允许原样再分发官方预签名二进制，不得逆向、拆解或改造；
  随包附 `wintun-LICENCE.txt` 原文（Windows 发布包内），正文不随仓库分发。

## 4. 构建工具链（开发依赖，不随产品分发）

- Go（引擎自行编译调试用）：Go License（BSD 风格）
- Android SDK / Build Tools：AOSP Apache-2.0 条款
- Gradle / Android Gradle Plugin：Apache-2.0
- Kotlin 标准库（随 Flutter Android 模板）：Apache-2.0
- MSVC / Windows SDK：微软许可（仅开发机）
- 状态：已记录 ✅（工具链不进入产品依赖链）

## 5. Android 内嵌引擎（AAR）

- 组件：`ydcway_core.aar`（gomobile bind 产物）
- 内含：mihomo v1.19.34 静态链接（GPL-3.0）+ Go 运行时（BSD-3-Clause）
  + go-yaml v3（MIT）+ gVisor/wireguard-go/quic-go 等 mihomo 传递依赖（均与 GPLv3 兼容）
- 构建方式：`scripts/build_android_core.sh`（源码取 tag v1.19.34，不入库）
- 义务：随 APK 分发时提供 GPLv3 全文 + 对应源码获取方式（本仓库 commit + tag 指向）
- 状态：已记录 ✅（AAR 本身不入库，可按脚本复现）

## 6. Dart 包依赖（pub.dev，随客户端分发）

- `material_ui` 1.11.x：Flutter 官方 Material 库独立包（flutter.dev 发布者，
  flutter/packages monorepo），**BSD-3-Clause**（评估 08 §2.2 缺口，2026-11-19 补录）。
- `cupertino_icons` 1.0.9：**MIT**（本地 pub cache LICENSE 文件核实）。
- `yaml` 3.1.4：**MIT**（Dart project authors + Kirill Simonov，本地 pub cache
  LICENSE 文件核实）；用于 Clash 配置受限子集导入解析（lib/data/import_service.dart）。
  无需额外分发动作：三者义务均由随包携带的本文件与各包内声明满足。

## 7. 界面字体（Noto Serif SC 子集）

- 组件：`apps/client/assets/fonts/NwSerif-Regular.otf`、`NwSerif-SemiBold.otf`
- 来源：notofonts/noto-cjk `Serif/SubsetOTF/SC`（上游 SIL Open Font License 1.1）
- 处理：用 fontTools 子集到 GB2312 常用字 6772 个 + ASCII + 常用标点，各约 2.5 MB
- 许可全文：`apps/client/licenses/OFL-NotoSerifSC.txt`（随界面资源一起打包，设置页可查）
- 义务：保留字体名称与 OFL 声明，不得单独售卖字体本身
- 状态：已记录 ✅

## 8. 被明确排除的许可证

- GPL-3.0-or-later（sing-box）：TAD 第 4.2 节，不作默认分发核心；
  未经 ADR 不得引入。
- AGPL（WinDivert 等）：不引入。
