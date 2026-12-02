# Architecture Decision Records (ADR)

每条重大架构决策一个文件：`ADR-NNN-short-title.md`，状态：Proposed / Accepted / Superseded。

| ADR | 标题 | 状态 | 日期 |
|---|---|---|---|
| ADR-001 | V1.0 PoC 协议与节点配置格式 | Accepted | 2026-11-16 |
| ADR-002 | 仓库布局修订：Android Kotlin 挂载方式 | Accepted | 2026-11-16 |
| ADR-003 | 引擎许可证决策（GPL-3.0 影响与三条路径） | Accepted（适用范围由 ADR-004 收窄） | 2026-11-16 |
| ADR-004 | 自用私有模式（不对外分发、暂不开源） | Superseded | 2026-11-18 |
| ADR-005 | 电脑版走系统代理，不做全机接管 | Accepted | 2026-11-19 |
| ADR-006 | 领域模型收敛：客户端模型为生产模型，packages/domain 冻结 | Accepted | 2026-11-19 |
| ADR-007 | 引擎适配边界：三个真实门面即 V1 的 EngineAdapter | Accepted | 2026-11-19 |

## 约定

- 影响协议、引擎、数据模型、分发方式、许可证政策的决策必须先写 ADR。
- ADR 必须包含：背景、决策、后果、否决的备选方案。
- 被取代的 ADR 不删除，标记 Superseded by ADR-NNN。
| ADR-008 | 公开发布：GPL-3.0 开源、GitHub Releases 发二进制、定位为应急工具 | Accepted | 2026-11-27 |
