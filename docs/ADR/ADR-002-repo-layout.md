# ADR-002: 仓库布局修订（Android Kotlin 挂载方式）

**状态：** Accepted（2026-11-16，环境检查报告 001 第 3.3 节）

## 背景

ROADMAP 原始结构将 `native/android/`（vpn_service、engine_bridge）与
`apps/client/`（Flutter 工程）并列。但 Flutter 工程的 Android 侧是 Gradle
构建体系，Kotlin 源码必须作为 Gradle 子工程挂在 `apps/client/android/` 下
才能参与编译、被 Platform Channel 调用；并列目录会形成两套无法协同的构建。

## 决策

1. Android Kotlin 代码（VpnService、前台服务、引擎桥接）放在
   `apps/client/android/vpn_service/`（Gradle 子工程，settings.gradle 中 include）。
   `native/android/` 目录不放置 Gradle 代码，仅保留设计文档。
2. Windows C++ 服务（引擎进程管理 + IPC + 生命周期）保持独立 CMake 工程，
   位于 `native/windows/service/`；构建产物由 Flutter `windows/` runner 的
   CMakeLists 链接或独立安装器携带。
3. 引擎二进制（mihomo）不入 Git：由 `scripts/` 下载脚本按
   `licenses/dependency_inventory.csv` 中登记的 SHA256 拉取官方发布物，
   CI 与本地构建共用同一脚本。

## 后果

- ROADMAP 第 1 节目录树以本文修订注记为准。
- CI：Android 构建路径为 `apps/client/`（flutter build apk + gradle 子工程）；
  Windows 构建需先 CMake 构建 `native/windows/` 再 `flutter build windows`。

## 否决的备选

- 保持 native/android 并列：Gradle 无法引用外部目录的 Android 库模块（需
  发布到 Maven 仓库，增加发布负担且版本耦合）。
- 用 Pigeon 全量替代 Platform Channel：Stage 0 不做此决策，NW-005/006
  验证时按接口复杂度再评（届时另写 ADR）。
