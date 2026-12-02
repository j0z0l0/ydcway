# ADR-001: V1.0 PoC 协议与节点配置格式

**状态：** Accepted（2026-11-16，项目负责人授权工程侧拍板）

## 背景

PRD 验收标准第 4 条要求「支持至少一种经过验证的节点配置格式」，但 PRD/TAD 未写明
具体协议与配置形态。NW-002（数据模型）与 NW-004（引擎调研）都需要明确边界。

## 决策

1. Stage 0 组合验证（NW-009）使用两种协议：
   - **主验证协议：VLESS + Reality**（当前订阅服务市场主流，抗封锁能力强，mihomo 原生支持）。
   - **备选协议：WireGuard**（自有节点常用，mihomo 支持 wireguard outbound）。
2. 节点配置格式：
   - 机器可读格式：mihomo（Clash Meta）YAML 配置的受限子集（proxies/outbounds 白名单字段）。
   - 人类导入格式：通用 share 链接（`vless://`、`wg://`、订阅 URL）。
3. 不锁定：引擎本身支持 Trojan / Shadowsocks / Hysteria 等全协议族；
   本决策只决定「Stage 0 用哪两种协议做验证标尺」。自有节点若使用其他协议，
   在 V1.1 配置格式扩展时通过新 ADR 增补，不影响本决策。
4. 测试用节点：仅使用自建的测试节点（独立测试环境，**非**生产服务器）；
   真实订阅凭据永不进入仓库与日志（AGENTS 第 4 条）。

## 后果

- NW-002 的 Node 模型需要覆盖 vless/reality 与 wireguard 两个协议族的字段超集
  （protocol 枚举 + 协议专属字段以 JSON 扩展槽承载）。
- NW-004 调研与 NW-009 PoC 以这两个协议为准；fixtures（tests/fixtures/）
  生成这两类示例配置（凭据为假数据）。

## 否决的备选

- 只用 WireGuard：覆盖不了第三方订阅的主流格式，资源中心场景弱。
- 只用 VLESS：自有节点常用 WireGuard，验证不完整。
- 等 Stage 1 再定：数据模型无边界，违反「先定契约再实现」。
