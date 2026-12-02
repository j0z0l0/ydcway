# ydcway

跨平台网络节点管理与连接客户端，支持 Android 与 Windows。

Flutter 负责界面与跨平台业务逻辑，Android 用 Kotlin 接系统 VPN 服务，Windows 用 C++ 调本地内核并把当前用户的系统代理指向它，网络引擎通过 `EngineAdapter` 与业务层解耦。

**许可证：GPL-3.0**（见 [LICENSE](LICENSE)）。因为 Android 端把 GPL-3.0 的 mihomo 引擎静态链接进了安装包，整个项目按 GPLv3 分发。

> 本项目是独立项目，与 mihomo 的维护方 MetaCubeX 没有隶属或背书关系。

## 项目定位：应急用的临时替代品，不是长期方案

ydcway 对应的是这样一种场景：技术人员平时的访问手段暂时失灵，连不上 GitHub、文档站、软件源，急等着取个东西。这时候打开 ydcway，从公开列表里抓一个能用的节点，先把事办完。

说清楚它的边界：

- **它是临时替代品**。救急、应急、偶尔用一下，这是它的用途。
- **它不是长期方案，也不打算成为**。免费节点来自互联网公开列表，别人维护、未经审核，随时可能失效；资源中心能不能抓到节点，取决于那些列表仓库是否还活着，哪天列表没了，资源中心就空了。
- **别把它当日常固定的上网方式**。速度与稳定性没有保证；流量会经过陌生人运营的服务器，不要登录重要账号、不要传输敏感数据。
- **有长期、稳定、可靠需求的人，请自备正规方案**。这个项目替代不了它。

一句话：应急可以用，常驻别指望它。

## 功能

- **节点管理**：粘贴分享链接（`vless://` `vmess://` `trojan://` `ss://` `hysteria2://` `tuic://`）批量导入，自动识别地区、协议与备注。
- **订阅**：粘贴 Clash YAML 或明文/base64 链接列表，入库后每 6 小时自动刷新，整批节点自动实测。
- **资源中心**：从公开免费列表取一批节点，先实测再交给用户，坏的不会留在列表里。
- **测速与策展**：「节点」页默认只看最快 10 条加各国前 3，正在用的那条永远保留。
- **连接**：Android 走系统 VpnService；Windows 把当前用户的系统代理指向本地内核，不装驱动、不需要管理员权限，断开即还原。
- **记录**：连接历史与用量统计写在本机，没有账号体系，不上传任何数据。

## 界面

| 首页 | 节点 | 记录 | 设置 |
|---|---|---|---|
| ![首页](docs/screenshots/home.png) | ![节点](docs/screenshots/nodes.png) | ![记录](docs/screenshots/records.png) | ![设置](docs/screenshots/settings.png) |

截图由 `flutter test test/golden_shots_test.dart --update-goldens --dart-define=NW_GOLDEN=1` 生成，数据为虚构样本。

## 平台支持

| 平台 | 最低版本 | 产物 |
|---|---|---|
| Android | 7.0（API 24），arm64 | APK |
| Windows | 10 64 位 | 免安装 zip，解压即用 |

macOS、iOS、Linux 尚未实现。

## 下载

普通用户不需要编译，直接下现成的安装包：[Releases](https://github.com/j0z0l0/ydcway/releases)。

| 平台 | 下哪个 | 用法 |
|---|---|---|
| Android 7.0+（arm64） | `.apk` | 直接安装。曾装过旧版（包名 `com.nodeway`）要先卸载 |
| Windows 10 64 位 | `-windows.zip` | 解压到任意目录，双击 `启动ydcway.bat`。`ydcway_runtime` 子目录不要单独挪走 |
| 想看源码 | `ydcway-source-*.zip` | 含 mihomo 完整源码与构建说明 |

每个发布页都附 `SHA256SUMS.txt`，下载后可自行校验。仓库只发正式签名包；若文件名带 `-unsigned`，那是 CI 验证构建，不要拿去日常用。

维护者发版流程见 [docs/RELEASING.md](docs/RELEASING.md)。

## 从源码构建

### 环境要求

| 工具 | 版本 | 用途 |
|---|---|---|
| Flutter | stable 3.50+ | 界面与业务层 |
| JDK | 17 | Android 构建 |
| Android SDK | platform-tools / platforms / build-tools 36 | Android 构建与真机调试 |
| Go | 1.27+ | 编译内嵌引擎（Android）与配置工具（Windows） |
| gomobile | 最新 | 把 Go 引擎打成 Android AAR |
| Android NDK | 27.x | 交叉编译引擎 |
| Visual Studio 2022 Build Tools | C++ 工作负载 | Windows 桌面构建 |
| Python | 3.10+ | 生成图标、打 zip |

### Android

```bash
# 1. 先编引擎 AAR（产物约 25MB，不入库）
bash scripts/build_android_core.sh

# 2. 再打 APK
bash scripts/build_android_apk.sh            # debug
bash scripts/build_android_apk.sh --release  # release，需 android/key.properties
```

`--release` 用 `apps/client/android/key.properties` 指向的证书签名。没有该文件时回退 debug 签名，打出来的包装不上正式版。

### Windows

```bash
cd apps/client
flutter pub get
flutter build windows --release

# 把内核（nwcfg.exe + mihomo.exe + geoip.metadb）放进 exe 旁边的 ydcway_runtime
bash scripts/prepare_desktop_runtime.sh
```

`prepare_desktop_runtime.sh` 需要本机先备好两样东西：`engines/mihomo/win/` 下的 mihomo Windows 官方构建，以及 `geoip.metadb`。两者都不入库（体积与来源原因），按脚本提示放到对应位置。

打完整发布 zip：

```bash
bash scripts/package_desktop.sh
# 产物 dist/desktop/ydcway-<版本>-windows.zip，已含许可证与源码说明
```

### 测试

```bash
cd apps/client && flutter analyze && flutter test
cd packages/domain && dart test
cd packages/engine_contracts && dart test
```

### 换图标

母图放 `apps/client/icon/app_icon_master.png`（方形，建议 1024×1024），然后：

```bash
python scripts/gen_icons.py
```

会生成安卓五档方形图标、自适应图标前景层（`mipmap-anydpi-v26`）与 Windows ico 七档。

## 目录结构

```
apps/client/        Flutter 应用（界面、状态、数据层）
  android/          Android 原生层 + vpn_service 子工程
  windows/          Windows C++ runner
packages/           纯 Dart 包：domain（领域模型）、engine_contracts（引擎契约）
engines/            引擎适配层（mihomo_adapter）与引擎二进制放置位
native/             Windows 侧原生实验代码
licenses/           许可证全文与第三方声明
docs/               产品、架构、决策记录
scripts/            构建、打包、图标脚本
```

## 第三方组件

| 组件 | 许可证 | 说明 |
|---|---|---|
| mihomo v1.19.34 | GPL-3.0 | 网络引擎，Android 端静态链接进 AAR，Windows 端独立进程 |
| Flutter / Dart | BSD-3-Clause | 界面与运行时 |
| wintun | 专有（允许原样再分发） | 由 mihomo 在内存中加载，不单独分发二进制文件 |
| Noto Serif SC 子集 | SIL OFL 1.1 | 界面衬线字体，已改名 `NwSerif` |

完整清单见 [licenses/THIRD_PARTY_NOTICES.md](licenses/THIRD_PARTY_NOTICES.md) 与 [licenses/dependency_inventory.csv](licenses/dependency_inventory.csv)。

## 隐私

没有账号、没有遥测、没有崩溃上报。节点链接、连接记录、用量统计只写本机。详见 [PRIVACY.md](PRIVACY.md)。

## 已知限制

- 资源中心的免费节点来自互联网公开列表，未经审核，可用性、速度与安全性都无法保证，别拿它当唯一依赖。
- 抓取公开列表时会访问第三方站点与镜像，对方能看到你的网络地址。
- 只支持 arm64 Android 设备；32 位设备与模拟器装不了 release 包。
- Windows 版不做开机自启，也没有托盘常驻。

## 参与

见 [CONTRIBUTING.md](CONTRIBUTING.md)。安全问题请按 [SECURITY.md](SECURITY.md) 私下报告，不要开公开 issue。

## 免责声明

本项目仅供学习研究、网络调试与个人网络管理使用。使用者应自行确保其使用方式符合所在地法律法规。作者不对使用后果承担责任，也不对任何节点的安全性、可用性作保证。