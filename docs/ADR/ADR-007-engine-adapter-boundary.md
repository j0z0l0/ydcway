# ADR-007: 引擎适配边界（VpnBridge / DesktopEngine / ydcwaycore 即 V1 的 EngineAdapter）

**状态：** Accepted（2026-11-19，升级实施时按 13 号文档 D10 默认授权落盘）
**关联：** ADR-003、ADR-005

## 背景

TAD §3 与 AGENTS.md 要求网络引擎经 EngineAdapter 统一接口访问。Stage 0 建了
`packages/engine_contracts`（EngineAdapter 抽象 + Mock，12 个单测），但生产代码从未
使用：桌面走 `DesktopEngine` 单例（进程 + 系统代理 + 注册表），安卓走 `VpnBridge`
平台通道 + `YdcwayVpnService` + gomobile `ydcwaycore`。硬把三个形态各异的实现
塞进一个抽象只会加胶水层。

## 决策

1. **V1 的引擎适配边界 = 三个真实门面**：
   - `apps/client/lib/engine/desktop_engine.dart`（Windows：进程生命周期 + 系统代理）
   - `apps/client/lib/engine/vpn_bridge.dart` + `apps/client/android/vpn_service/`（Android：平台通道 + VpnService + fd 交付）
   - `engines/mihomo_adapter/gomobile/ydcwaycore/`（Go 内嵌封装，BuildConfig/BuildProbeConfig/Start/Stop）
2. **`packages/engine_contracts` 冻结为设计参考**（同 ADR-006 对 domain 包的处理）：
   保留 12 个单测作为「适配器应该长什么样」的活文档，不再要求生产代码实现它。
3. **跨端一致性的落点从「抽象层」移到「共享 Go 内部包」**：`internal/engcore` 统一
   链接解析、`nw-host-port` 命名、select 组名 `PROXY`、控制口密钥生成——两端
   行为一致靠共享实现保证，而不是靠接口约定（nw-行号错位与 secret 回归都是
   两端各写一份的教训）。
4. 跨端 UI 合同：配置里必须有名为 `PROXY` 的 select 组且第一个成员为默认选中；
   控制口 127.0.0.1:39090 带 secret；混合口 17890。Dart 侧 `EngineProbe` 依赖这三条。

## 后果

- 正面：不再背着「架构要求 vs 实际代码」的隐形债；换引擎时（ADR-003 路径 C 触发）
  需要重写的是这三个门面，工作量与原 EngineAdapter 方案相当。
- 负面：`AGENTS.md`「Network engines must be accessed through EngineAdapter」的
  「EngineAdapter」一词自此指上述三个门面（本文即定义），TAD §3 需按此注解。
- UI 仍不得直接触碰引擎：该原则继续成立且被 `AppState` 单点门面维持。
