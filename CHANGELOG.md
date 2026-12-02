# 变更日志

本项目的所有重要变更都记在这里。格式参考 [Keep a Changelog](https://keepachangelog.com/zh-CN/1.1.0/)，版本号遵循 [语义化版本](https://semver.org/lang/zh-CN/)。

## [1.0.0] — 2026-11-27

首次公开发布。

### 功能

- Android（API 24+，arm64）与 Windows 10 64 位客户端。
- 节点管理：批量粘贴 `vless` / `vmess` / `trojan` / `ss` / `hysteria2` / `tuic` 分享链接，自动识别地区、协议与备注。
- 订阅：支持 Clash YAML 与明文、base64 链接列表两种正文，入库后每 6 小时自动刷新，整批节点自动实测。
- 资源中心：从公开免费节点列表拉取一批节点，先测速再入库，不可用的直接丢弃。
- 测速与策展：「节点」页默认展示最快 10 条与各国前 3，正在使用的节点始终保留。
- 连接：Android 通过系统 VpnService；Windows 把当前用户的系统代理指向本地内核，不装驱动、不需要管理员权限；断开或退出即还原。
- 记录：连接历史与用量统计，只存本机。

### 许可与合规

- 项目按 GPL-3.0 发布。Android 端将 mihomo v1.19.34 静态链接进安装包，因此整体按 GPLv3 分发。
- 应用内新增「开源许可」页，可查看 GPL-3.0 全文、第三方组件声明与字体许可。
- Windows 发布包内附 `LICENSE-GPL-3.0.txt`、`THIRD_PARTY_NOTICES.md`、`SOURCE_OFFER.txt` 与 wintun 许可原文。

### 隐私

- 无账号体系、无遥测、无崩溃上报、无任何统计 SDK。详见 [PRIVACY.md](PRIVACY.md)。

### 已知问题

- 仅支持 arm64 Android 设备；32 位设备与模拟器无法安装 release 包。
- Windows 版无开机自启与托盘常驻。
- 资源中心的免费节点来自公开列表，未经审核，可用性不作保证。

### 说明

- 本项目前身为内部自用版本 `nodeway`，公开发布前整体更名为 `ydcway`，应用包名 `com.aiydc.ydcway`。包名变更后与旧版不互通，需卸载旧版再装。