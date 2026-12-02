# ydcway 数据库与 API 设计
**版本：V1.0 Baseline · 修订版**

## 1. 数据存储原则

采用本地优先、服务端辅助的模式。

V1.0 的节点管理、连接和配置应能在没有 ydcway 账号、没有后端服务的情况下正常运行。

### 本地 SQLite

保存：

- 节点资料。
- 节点来源。
- 节点配置。
- 收藏和分组。
- 连接记录。
- 节点检测记录。
- IP / ASN 变化历史。
- 风险评估结果。
- 用户设置。
- 配置版本。

### 服务端 PostgreSQL

未来保存：

- 用户和设备。
- 邀请关系。
- 资源来源元数据。
- 公共目录元数据。
- 节点健康报告。
- IP 情报快照。
- 目录版本。
- 发布记录。
- 审计事件。

不在服务端存储用户的明文订阅密码、私钥和个人节点凭据。

---

## 2. 核心数据模型

### 2.1 nodes

| 字段 | 类型 | 说明 |
|---|---|---|
| id | UUID | 节点唯一 ID |
| name | TEXT | 节点名称 |
| source_id | UUID | 来源 ID |
| source_tier | INTEGER | T0/T1/T2/T3 |
| protocol | TEXT | 协议 |
| country_code | TEXT | 地区代码 |
| region | TEXT | 地区名称 |
| server_host | TEXT | 服务端地址 |
| server_port | INTEGER | 服务端端口 |
| config_ref | TEXT | 本地配置引用 |
| current_exit_ip | TEXT | 最近检测的出口 IP |
| current_asn | BIGINT | ASN |
| provider_name | TEXT | 网络运营商 |
| ip_type | TEXT | 数据中心/住宅/移动/未知 |
| enabled | BOOLEAN | 是否启用 |
| created_at | DATETIME | 创建时间 |
| updated_at | DATETIME | 更新时间 |

注意：敏感连接凭据不直接放在普通节点表中。

### 2.2 node_sources

| 字段 | 类型 | 说明 |
|---|---|---|
| id | UUID | 来源 ID |
| name | TEXT | 来源名称 |
| source_type | TEXT | 自有/授权订阅/公开 |
| source_uri | TEXT | 来源地址或本地标识 |
| authorization_status | TEXT | 授权状态 |
| trust_tier | INTEGER | 来源等级 |
| last_sync_at | DATETIME | 最近同步时间 |
| status | TEXT | 正常/暂停/失效 |
| created_at | DATETIME | 创建时间 |

订阅凭据应存入安全凭据存储，不得以明文保存于 source_uri。

### 2.3 node_ip_history

| 字段 | 类型 | 说明 |
|---|---|---|
| id | UUID | 记录 ID |
| node_id | UUID | 节点 ID |
| exit_ip | TEXT | 出口 IP |
| asn | BIGINT | ASN |
| provider_name | TEXT | 运营商 |
| country_code | TEXT | 地区 |
| ip_type | TEXT | IP 类型 |
| observed_at | DATETIME | 检测时间 |
| change_reason | TEXT | 变化原因或未知 |

### 2.4 node_health_reports

| 字段 | 类型 | 说明 |
|---|---|---|
| id | UUID | 报告 ID |
| node_id | UUID | 节点 ID |
| latency_ms | INTEGER | 延迟 |
| packet_loss | REAL | 丢包率 |
| reachable | BOOLEAN | 是否可达 |
| test_region | TEXT | 检测位置 |
| tested_at | DATETIME | 检测时间 |
| error_code | TEXT | 错误代码 |

### 2.5 node_risk_assessments

| 字段 | 类型 | 说明 |
|---|---|---|
| id | UUID | 记录 ID |
| node_id | UUID | 节点 ID |
| risk_level | TEXT | normal/observe/high/unknown |
| source_score | REAL | 来源透明度评分 |
| intelligence_hits | INTEGER | 情报命中数量 |
| ip_change_flag | BOOLEAN | IP 是否异常变化 |
| config_valid | BOOLEAN | 配置是否有效 |
| reasons_json | TEXT | 风险原因 |
| assessed_at | DATETIME | 评估时间 |

不把单一的风险分数作为安全保证。

### 2.6 connection_sessions

记录：

- session_id。
- node_id。
- started_at。
- ended_at。
- exit_ip_snapshot。
- connection_status。
- duration_seconds。
- failure_code。

默认本地存储。

### 2.7 catalog_versions

记录：

- version。
- schema_version。
- generated_at。
- signature。
- checksum。
- source_revision。
- published_at。

目录文件必须支持版本回滚和签名验证。

---

## 3. 服务端表结构

后续 PostgreSQL 表：

- users
- devices
- invitations
- node_sources
- source_sync_runs
- node_catalog
- node_ip_history
- node_health_reports
- node_risk_assessments
- catalog_versions
- audit_events
- release_metadata

用户私密节点配置默认不进入公共目录。

---

## 4. API 规划

统一前缀：`/api/v1`

### 系统

- GET `/health`
- GET `/version`

### 目录

- GET `/catalog`
- GET `/catalog/versions`
- GET `/catalog/{version}`
- GET `/countries`

### 资源来源

- GET `/sources`
- POST `/sources`
- PATCH `/sources/{id}`
- DELETE `/sources/{id}`
- POST `/sources/{id}/sync`

### 节点健康数据

- GET `/nodes/{id}/health`
- POST `/nodes/{id}/health-reports`

### IP 情报

- GET `/ip-intelligence/{ip}`

### 用户与设备（V1.2）

- GET `/users/me`
- GET `/users/me/devices`
- POST `/users/me/devices`
- DELETE `/users/me/devices/{id}`

### 邀请（V1.2）

- POST `/invitations`
- GET `/invitations`
- DELETE `/invitations/{id}`

---

## 5. API 安全要求

- HTTPS。
- 短期访问令牌。
- 刷新令牌轮换。
- 设备撤销机制。
- 请求速率限制。
- 来源 URL SSRF 防护。
- IP 地址和端口输入校验。
- 签名目录。
- 更新文件校验。
- 审计关键操作。
- 凭据脱敏。
- 访问控制最小化。

## 6. 数据保留

建议默认策略：

- 连接记录：本地保存，可由用户清理。
- 节点健康记录：本地滚动保留，默认保留最近 30 天。
- IP 变化历史：本地保留最近 90 天。
- 诊断日志：默认保留最近 7 天。
- 用户主动导出的备份：由用户自行管理。
- 服务端审计记录：按实际运营和合规需求确定保留期限。

具体期限应允许后续通过设置调整。

## 7. 迁移原则

- 数据库必须有 schema_version。
- 每次升级执行可回滚迁移。
- 不得在升级时覆盖用户私密配置。
- 迁移失败保留旧数据库。
- 重要迁移前自动备份。
