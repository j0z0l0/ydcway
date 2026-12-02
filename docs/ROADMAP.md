# ydcway 代码仓库与开发实施计划
**版本：V1.0 Baseline · 修订版**

## 1. 仓库策略

使用私有 GitHub Monorepo。

仓库名称：`ydcway`

推荐结构：

```text
ydcway/
├── apps/
│   └── client/
│       ├── lib/
│       │   ├── app/
│       │   ├── core/
│       │   └── features/
│       │       ├── home/
│       │       ├── nodes/
│       │       ├── resources/
│       │       ├── connections/
│       │       └── settings/
│       ├── android/
│       └── windows/
│
├── native/
│   ├── android/
│   │   ├── vpn_service/
│   │   └── engine_bridge/
│   └── windows/
│       ├── service/
│       ├── tun_adapter/
│       └── engine_bridge/
│
├── packages/
│   ├── domain/
│   ├── data_models/
│   ├── data_access/
│   ├── api_client/
│   ├── configuration/
│   ├── engine_contracts/
│   ├── diagnostics/
│   └── design_system/
│
├── engines/
│   ├── mihomo_adapter/
│   └── engine_test_harness/
│
├── services/
│   ├── catalog_api/
│   ├── source_collector/
│   └── catalog_publisher/
│
├── schemas/
│   ├── node.schema.json
│   ├── catalog.schema.json
│   └── risk_report.schema.json
│
├── infrastructure/
│   ├── development/
│   ├── staging/
│   └── production/
│
├── tests/
│   ├── integration/
│   ├── fixtures/
│   └── security/
│
├── licenses/
│   ├── THIRD_PARTY_NOTICES.md
│   └── dependency_inventory.csv
│
├── docs/
│   ├── PRD.md
│   ├── TAD.md
│   ├── DATABASE.md
│   ├── ROADMAP.md
│   ├── SECURITY.md
│   └── ADR/
│
├── scripts/
├── .github/
│   └── workflows/
└── README.md
```

> 修订注记（ADR-002）：Android Kotlin 代码（vpn_service / engine_bridge）实际挂载为
> `apps/client/android/` 下的 Gradle 子工程；`native/android/` 仅保留文档与非 Gradle 资产。
> Windows C++ 服务保持 `native/windows/` 独立 CMake 工程。

## 2. 代码组织规则

- Flutter 页面采用 Feature-first 组织。
- UI 不直接调用网络引擎。
- Domain 层不依赖具体平台。
- Android 原生代码只负责 Android 系统集成。
- Windows 原生代码只负责 Windows 系统集成。
- 引擎通过统一接口接入。
- 节点模型使用统一 schema。
- 配置解析器与引擎适配器分离。
- 所有关键错误使用统一错误码。
- 重要架构变化必须写 ADR。

## 3. Git 分支和发布

分支：

- main：稳定版本。
- develop：集成开发。
- feature/*：功能开发。
- fix/*：问题修复。
- release/*：发布准备。

每个 Pull Request 必须：

- 通过格式检查。
- 通过静态分析。
- 通过相关单元测试。
- 检查依赖许可证。
- 不包含生产凭据。
- 不引入未经审查的二进制文件。

每个正式版本保存：

- 版本号。
- 构建 SHA256。
- 依赖许可证清单。
- 更新说明。
- 支持平台和系统版本。
- 已知问题。

---

# 4. 分阶段开发路线

## Stage 0：技术验证与项目基础

**状态：已完成（2026-11-18），结论 Go。**

建议周期：1–2 周。实际用时：3 天。

目标：先验证最难的系统网络能力，不急着做完整 UI。

任务：

1. 建立仓库（公开发布阶段改为公开仓库）。
2. 初始化 Flutter Android + Windows 项目。
3. 建立统一 Node 数据模型。
4. 定义 EngineAdapter。
5. 完成 Mihomo 技术验证。
6. Android VpnService 最小测试。
7. Windows TUN 最小测试。
8. 验证进程启动、停止和资源释放。
9. 完成许可证依赖清单。
10. 形成技术验证报告。

验收：

- Android 能否建立和释放 VPN 接口。
- Windows 能否建立和释放 TUN。
- 引擎能否独立启动和退出。
- 两个平台能否读取同一套节点数据模型。
- 核心依赖许可证是否符合预期。
- 不涉及生产服务器变更。

Stage 0 结束时必须作出 Go / No-Go 决策。如果某个引擎在某个平台无法稳定集成，应先调整方案，而不是强行进入 UI 开发。

## Stage 1：基础客户端 UI

**状态：界面部分已完成（2026-11-18），Android 真机联调待手机恢复后进行。**

建议周期：约 2 周。

任务：

- 建立设计系统。
- 完成首页。
- 完成节点列表。
- 完成节点详情。
- 完成资源中心基础页面。
- 完成连接状态组件。
- 完成设置页面。
- 建立本地 SQLite。

验收：

- Android 和 Windows 页面结构一致。
- 主要交互流程可运行。
- 节点数据能够本地持久化。
- 不依赖服务端也能管理节点。

存储口径：本轮用单文件 JSON（`filesDir/ydcway.json`）落地，原计划的 SQLite 推迟到记录量级需要索引时再迁移，迁移点收在 `AppState` 读写层。

## Stage 2：网络连接核心

建议周期：2–3 周，实际以验证结果为准。

任务：

- Android VpnService 集成。
- Windows Service 和 TUN 集成。
- EngineAdapter 完整实现。
- 连接、断开、切换。
- 状态同步。
- 网络变化处理。
- 错误码与日志。
- DNS 和路由恢复测试。

验收：

- 两个平台完成基本连接闭环。
- 异常退出后能够恢复或明确提示。
- 系统网络设置不会被永久破坏。
- 连接状态准确。
- 连接凭据不会进入普通日志。

## Stage 3：资源中心与节点治理

建议周期：约 2 周。

**实施状态（2026-11-19，升级实施轮）：** 订阅 URL/Base64/Clash 受限子集/vmess 导入、
订阅管理（手动+前台定时刷新+失败保护+消失标记）、来源筛选、延迟+带宽实测、
四态展示、失效隐藏、select 组引擎内换节点已落地；IP 历史、ASN 识别、风险情报
按 PRD 排 V1.1。

任务：

- 手动添加节点。
- 导入授权订阅。
- 配置解析和校验。
- 节点去重。
- 节点来源分级。
- 延迟检测。
- 出口 IP 检测。
- ASN 和运营商识别。
- IP 历史记录。
- 基础风险提示。

验收：

- 不同来源节点能统一管理。
- 来源信息不会丢失。
- 节点 IP 变化能够追踪。
- 可用性和风险评估独立展示。
- 不明配置不会绕过校验直接启用。

## Stage 4：稳定性、安全和许可证

建议周期：1–2 周。

任务：

- 弱网测试。
- 长时间运行测试。
- 休眠和唤醒测试。
- 系统网络切换测试。
- 断网恢复测试。
- 崩溃恢复测试。
- 凭据安全测试。
- 日志脱敏测试。
- 许可证审查。
- 安装和卸载测试。

验收：

- 无严重数据丢失。
- 无明显系统网络残留。
- 无未解决的高危依赖问题。
- 所有第三方依赖均有许可证记录。
- 关键问题有修复或明确限制。

## Stage 5：V1.0 打包与自备份（原「发布」，按 ADR-004 收缩）

使用定位为私有自用、不对外分发，因此本阶段不含商店上架与公开分发材料。

任务：

- 正式版本号。
- Android release 安装包（用离线保管的发布证书签名，可覆盖升级）。
- Windows 安装包。
- SHA256 校验。
- 第三方许可证声明（仍维护，作为将来分发时的现成材料）。
- 自用使用说明。
- 已知问题清单。
- 证书与配置备份、换机恢复说明。

交付前必须跑通安全检查和依赖许可证清单核对。
**任何对外分发（含给朋友、发群、上网盘、上商店）前，必须按 ADR-003 履行 GPL-3.0 源码义务，见 ADR-004 D4。**

## Stage 6：V1.1 / V1.2

V1.1：

- 节点历史稳定性。
- IP / ASN 变化提醒。
- 风险情报。
- 来源信誉管理。
- 节点分组和高级筛选。
- 资源目录签名与更新。

V1.2：

- 用户系统。
- 设备管理。
- 邀请码。
- 加密同步。
- 受控节点分享。
- 审计记录。

---

## 5. 开发优先级

| 优先级 | 内容 |
|---|---|
| P0 | Android / Windows 网络核心验证 |
| P0 | EngineAdapter |
| P0 | 节点标准模型 |
| P0 | 许可证审查 |
| P0 | 生产环境隔离 |
| P1 | UI、资源中心、SQLite |
| P1 | 节点来源分级 |
| P1 | IP / ASN 基础识别 |
| P1 | IP 变化历史 |
| P2 | 高级风险情报 |
| P2 | 账号、邀请和加密同步 |
| P2 | 高级路由和多引擎 |

---

## 6. AI 编程协作规范

AI 编程助手每次开始任务前必须读取：

- PRD.md
- TAD.md
- DATABASE.md
- ROADMAP.md
- 相关 ADR

禁止：

- 擅自更改整体架构。
- 未经审查引入 GPL 依赖。
- 把生产服务器当作测试环境。
- 在 GitHub 上跑 CI/Actions（GitHub 只做版本管理备份；一切 workflow 保持手动触发，构建、测试、打包全在本机）。
- 把真实订阅凭据提交到 Git。
- 将来源不明的二进制文件加入安装包。
- 未经测试修改系统路由和 DNS。
- 为了快速实现而绕过 EngineAdapter。

每项任务应提供：

1. 修改文件清单。
2. 设计说明。
3. 代码变更。
4. 测试结果。
5. 许可证变化。
6. 已知限制。

---

## 7. Stage 0 的正式交付物

Stage 0 结束必须形成：

- Android + Windows 项目骨架。
- 统一节点数据模型。
- EngineAdapter 接口。
- Android VpnService 验证程序。
- Windows TUN 验证程序。
- Mihomo 集成验证结果。
- 许可证清单。
- 技术风险清单。
- 下一阶段 Go / No-Go 结论。

**开发纪律：先验证最难的技术问题，再投入大量 UI 和业务开发。**
