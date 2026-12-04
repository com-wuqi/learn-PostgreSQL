# 验证报告（本仓库到底被跑过没有）

> 换会话继续建设或排障，先读 [HANDOFF.md](HANDOFF.md)。下文第 1–7 节是迁移前的历史验证记录；第 8 节记录新一轮独立验证。

## 1. 验证环境

| 项 | 值 |
|---|---|
| 数据库 | PostgreSQL **18.7**（x86_64-windows 嵌入式发行版） |
| 集群 | 独立端口 55432，`initdb -A trust`，仅本机 |
| 角色 | `learn`（库与 shop schema 的 owner，**非 superuser**，与真实学习场景一致） |
| 超级用户操作 | 单独用 `postgres` 连接验证（建角色等） |
| 执行方式 | 逐条语句执行（等价于 `psql -f`），`ON_ERROR_STOP` 语义，20s 语句超时 |

## 2. 结构与数据

| 脚本 | 语句数 | 结果 |
|---|---|---|
| `db/01_schema.sql` | 24 | OK（12 张表、7 个索引、1 个 EXCLUDE 约束） |
| `db/02_seed.sql` | 19 | OK |
| `db/00_roles.sql`（postgres 身份） | 17 | OK |

实测规模：

```
orders=120000  order_items=360000  customers=20000  products=2000
payments=114858  events=500000  jobs=50000  stock_moves=100000  reservations=300
```

冒烟脚本里两条最容易写错的断言也实测过：

- `shop` 下普通表数量 = **12** ✓
- `last_analyze` 非空的表数 = **12** ✓（seed 末尾的 `ANALYZE` 确实生效）

## 3. 16 个 lab 文件（按仓库原样执行）

| 文件 | 实际执行语句数 | 结果 |
|---|---|---|
| `labs/w01_psql_basics.sql` | 2 | OK |
| `labs/w02_query_core.sql` | 1 | OK |
| `labs/w03_groupby_window.sql` | 1 | OK |
| `labs/w04_modeling.sql` | 4 | OK（独立 `lab_w04` schema） |
| `labs/w05_transactions.sql` | 2 | OK |
| `labs/w06_locks.sql` | 3 | OK |
| `labs/w07_indexes.sql` | 2 | OK |
| `labs/w08_explain_tuning.sql` | 2 | OK |
| `labs/w09_types_json.sql` | 6 | OK |
| `labs/w10_security.sql` | 18 | OK（RLS 演示后自动恢复，实测无残留） |
| `labs/w11_backup_restore.sql` | 8 | OK |
| `labs/w12_replication_monitoring.sql` | 5 | OK |
| `labs/w13_integration.sql` | 7 | OK |
| `labs/w14_capstone_stress.sql` | 8 | OK（`lab_w14` 造 100 万行） |
| `labs/w15_capstone_recovery.sql` | 9 | OK |
| `labs/w16_interview_drills.sql` | 1 | OK |

**16/16 全绿**，且在干净 seed 上按顺序连跑无互相污染；`w10` 跑完后复核：开启 RLS 的表 0 张、残留 policy 0 条。

## 4. 参考答案验证

做法：把答案区的注释去掉、用 PG 解析器剔除散文行，然后逐条执行。

| 文件 | 可执行答案语句 | 失败 | 说明 |
|---|---|---|---|
| w01 | 13 | 1 | `COPY ... FROM '服务器路径'` 需超级用户，**42501 属预期**（答案已注明） |
| w02 | 18 | 0 | |
| w03 | 10 | 0 | |
| w04 | 7 | 0 | |
| w05 | 42 | 1 | 双终端剧本里的 TEMP 表，单会话跑不到（答案已注明要用两个窗口） |
| w06 | 36 | 0 | |
| w07 | 29 | 0 | |
| w08 | 18 | 1 | `pg_stat_statements` 未安装 → 42P01，**属预期**（答案已写明装法） |
| w09 | 26 | 0 | |
| w10 | 26 | 0 | |
| w11 | 5 | 0 | 备份/PITR 是 shell 命令，未在 SQL 里执行 |
| w12 | 15 | 1 | 同 w08：扩展未装 → 42P01，属预期 |
| w13 | — | — | 答案是 Python/Go 代码；其中 PREPARE/EXECUTE 注入片段单独验证通过（0 行） |
| w14 | 5 | 0 | 1 条“散文被误判成 SQL”的误报（报告模板文字），非缺陷 |
| w15 | 4 | 0 | 破坏性演练，答案区已加 ⚠️ 警示 |
| w16 | 0 | 0 | 答案是**口述要点**（面试用），本身不可执行，属设计 |

**答案总体：254 条可执行语句，4 条失败全部是“需要超级用户 / 需要第二个会话 / 扩展未安装”的预期情况。**

## 5. 权限模型实测

以应用账号真实连接（`app_ro` / `app_rw`）：

| 操作 | 结果 |
|---|---|
| `app_ro` 读 `shop.customers(customer_id)` | 允许 |
| `app_ro` 读 `shop.customers(email)` | **拒绝**（42501，列级权限生效） |
| `app_ro` 写 `shop.tenants` | **拒绝** |
| `app_rw` 写 `shop.tenants` | 允许 |
| `app_rw` 建表 | **拒绝**（schema 上无 CREATE） |

## 6. 验证中发现并修掉的问题

1. **`pg_` 前缀角色名被 PostgreSQL 保留**：`CREATE ROLE pg_rw` 直接报 `42939 role name "pg_rw" is reserved`。已全库改名为 `shop_rw / shop_ro / shop_ops`（`db/00_roles.sql` 与 `labs/w10_security.sql`）。
2. **`w08` 以普通用户读 `shared_preload_libraries`** 会 42501：已移除该调用，并在原处写成“受限参数普通账号看不到”的知识点。
3. **`w08` 的 keyset 分页答案用了 `\gset` + `:'var'`**（psql 专有，且把一个 W8 不该出现的概念混进来）：改成自包含 CTE，已实测执行通过。
4. **`payments` 行数文档写成 ~140,000**：实测 114,858，README 与 seed 注释已改正。
5. **`w01` COPY / `w05` 双终端 / `w08`+`w12` 扩展缺失** 这几处“预期失败”没写明原因：已在答案里逐条注明，避免学生以为是自己写错了。

## 7. 没有验证的部分（诚实清单）

| 未验证项 | 原因 | 风险 |
|---|---|---|
| `scripts/ubuntu-setup.sh` | 本机是 Windows，没有 apt/PGDG 环境 | 中：包名与 PGDG 源地址来自官方文档，但没实跑 |
| `scripts/smoke-test.sh` 整体 | 同上，依赖 `psql`/`pg_isready` 命令行 | 低：它调用的 SQL 与断言已逐条实测 |
| `scripts/env-check.sh` | 同上 | 低：只读检查 |
| `pg_dump` / `pg_restore` / `pg_basebackup` / PITR | 需要完整 psql 客户端工具链 | 中：W11 给的是标准命令序列，但没在这里跑通 |
| 主备流复制 / 逻辑复制 | 需要两个实例 | 中：W12 步骤未实跑 |
| `psycopg3` / `pgx` 代码 | 本机没有可用的 Python/Go 依赖 | 低：代码为最小示例，语法已人工核对 |

## 8. 新模式迁移验证（2026-12-04）

在 Windows 独立验证目录使用校验过 SHA-256 的便携 PostgreSQL **18.7** 和原生 `psql` **18.7**。实例只监听 `127.0.0.1:55482`，以非超级用户 `learn` 执行，没有安装全局包、改系统 PATH 或注册服务。

| 验证项 | 实测结果 |
|---|---|
| Bash 语法、检查器参数 | 通过；非法参数退出码 2，无客户端退出码 127 |
| W02 无 `shop` 时运行 | 每个 TODO 都能创建视图，然后命中各自验收断言并退出 3 |
| W02 正向与反向验收 | 临时副本填入正确查询，三题同跑通过；错误排序方向、漏计 NULL、误用内连接分别被拒绝。没有改写仓库中的 TODO，运行后无持久化夹具 |
| 旧版 [smoke-test.sh](scripts/smoke-test.sh) | Windows Git Bash 中端到端通过；确认 12 张表及 12 张已分析，订单 120000、明细 360000、事件 500000、客户 20000 |
| 旧版 lab 文件 | 当前 16 个 lab 用 `psql -X -v ON_ERROR_STOP=1` 原样执行，16 个退出 0；W01 的 `\timing on -- …` 和 `\x on -- …` 会警告额外参数，学员记录保持原样 |

**仍未验证**：原生 Ubuntu 的安装、冒烟和体检流程；备份/恢复、PITR、复制等独立命令剧本。lab 能执行不等于其中注释里的操作已演练。
