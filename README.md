# PostgreSQL 学习路线图

面向校招/初级后端、数据和运维：在 PostgreSQL 18 上把查询、建模、事务、性能和运维练成能演示、能解释的能力。

练习按 [learn_go](https://github.com/com-wuqi/learn_go) 的节奏走：**演示 → 自己写 → 验收 → 修正 → 复盘**。每次先做一小题，过了再开下一题。导师按需解释和提示，练习由你自己实现。

## 当前进度

| 范围 | 状态 |
|---|---|
| W0 / W01 环境与 psql | [W01 lab](labs/w01_psql_basics.sql) 里已有学习记录，原样保留；是否完成自测待确认 |
| **W02 查询核心** | **首个迁移模块，三道 TODO 待做**：[从演示和第 01 题开始](docs/w02-query-core.md) |
| W03–W16 | 原练习可继续使用，尚未迁移成带自动验收的模块 |

知道怎么连本地练习库？直接打开 [W02](docs/w02-query-core.md)，写完第一题后运行：

```bash
bash scripts/check.sh w02 01
```

W02 用固定临时数据，不需要先给 `shop` 灌大样本。其他周次所需的全量练习库、Ubuntu 安装和排错都见[环境与操作](docs/operations.md)。

## 路线图

| 阶段 | 模块 | 阶段产出 |
|---|---|---|
| 1 · SQL 与建模 | [W0 自测](PLAN.md#w0--环境体检与自测23h)、[W01 工具与类型](labs/w01_psql_basics.sql)、[W02 查询核心](docs/w02-query-core.md)、[W03 窗口](labs/w03_groupby_window.sql)、[W04 建模](labs/w04_modeling.sql) | ER 图和能挡住错误数据的约束 |
| 2 · 并发与性能 | [W05 事务](labs/w05_transactions.sql)、[W06 锁](labs/w06_locks.sql)、[W07 索引](labs/w07_indexes.sql)、[W08 调优](labs/w08_explain_tuning.sql) | 可复查的事务实验与执行计划报告 |
| 3 · 数据类型与运维 | [W09 JSON 与高级类型](labs/w09_types_json.sql)、[W10 权限](labs/w10_security.sql)、[W11 备份](labs/w11_backup_restore.sql)、[W12 复制与监控](labs/w12_replication_monitoring.sql) | 权限验证、恢复与监控记录 |
| 4 · 项目与面试 | [W13 应用集成](labs/w13_integration.sql)、[W14 压测](labs/w14_capstone_stress.sql)、[W15 故障恢复](labs/w15_capstone_recovery.sql)、[W16 口述练习](labs/w16_interview_drills.sql) | 结项证据和可以说清楚的设计取舍 |

- [16 周详细计划](PLAN.md) · [能力清单与面试题](CHECKLIST.md) · [结项模板](capstone/DESIGN.md)
- [每周复盘模板](notes/weekly-template.md) · [验证报告](VERIFICATION.md) · [交接](HANDOFF.md)
