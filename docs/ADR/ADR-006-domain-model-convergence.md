# ADR-006: 领域模型收敛口径（客户端模型为生产模型，packages/domain 冻结）

**状态：** Accepted（2026-11-19，升级实施时按 13 号文档 D10 默认授权落盘）
**关联：** ADR-002

## 背景

仓库里并存两套节点模型：

1. `packages/domain`（Node/NodeSource/NodeHealth/NodeRiskAssessment/ConnectionSession/EngineStatus…，
   19 个单测）——TAD §2.2 的目标架构产物；
2. `apps/client/lib/data/models.dart` 的 `NodeEntry/SessionRecord/NwData`——Stage 1 起实际
   驱动生产的模型。

审计（01 号文档 §3）确认 domain 包只被一个冒烟测试引用；生产代码（UI/状态/引擎层）全部
走客户端模型。升级阶段 B/C 需要给节点加来源、实测状态、失效标记等字段，双模型继续并存
意味着每个字段写两遍。

## 决策

1. **客户端模型（`apps/client/lib/data/models.dart`）是唯一生产模型**；本轮订阅/实测/失效
   字段全部加在这里，JSON 向后兼容（version 1 数据可读）。
2. **`packages/domain` 冻结为契约参考实现**：不再演进新字段；保留现有 19 个单测作为
   「领域概念怎么建模」的文档型测试。删除是更大动作，不做（将来统一或清理另起 ADR）。
3. 存储继续单文件 JSON，迁移点收在 `AppState` 读写层（Stage 1 既有口径）；
   万级记录或需要时间区间查询时再迁 SQLite，另立任务。

## 后果

- 正面：字段演进只动一处；TAD 与代码的差异被显式记录而不是默默漂移。
- 负面：TAD §2.2 的描述与现状不符——TAD 修订（见 ROADMAP 对齐提交）注明本 ADR。
- 若未来真要迁移 domain 包（例如服务端同步），以本 ADR 为基线重新评估，迁移点仍是
  AppState 读写层与 models.dart 序列化层。
