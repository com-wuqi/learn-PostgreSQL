# 16 周 PostgreSQL 就业路线

> 周次参考：目标 → 必学 → 动手 → 验收 → 阅读 → 时间。先在 [README](README.md) 看当前进度，再按需要查本计划。
> 配套：环境问题看[环境与操作](docs/operations.md)，打勾清单和面试题看 [CHECKLIST.md](CHECKLIST.md)。

## 0. 这份计划怎么用

**基线版本**：PostgreSQL 18。Ubuntu 24.04 自带源只有 16，用 `scripts/ubuntu-setup.sh` 装 18。
**总时长**：16 周 × 8–12 小时。每周固定结构：

| 时段 | 时长 | 做什么 |
|---|---|---|
| 读 | 2h | 官方文档对应章节（每周给了链接）。**只读这一节，不要从第一页读到最后一页** |
| 敲 | 5–7h | 本周 `labs/wNN_*.sql`，先做题再看答案 |
| 写 | 1–1.5h | `notes/wNN.md`：今天学了什么、卡在哪、为什么错 |
| 复盘 | 1h（周日） | 对照本周验收自评；没过 Gate 不进入下一阶段 |

**三条原则**
1. **答案在文件末尾注释区**，先自己写。写完对比，差异处就是本周真正要学的东西。
2. **每个 Gate 必须留下证据**（SQL 文件、`EXPLAIN` 输出、恢复记录）。就业看的是证据，不是"我学过"。
3. **卡住 40 分钟就跳过**，记进 `notes/` 的"未解决"区，周末统一问。不要在一个点上耗一整晚。

**掉队怎么办**：W9 可降为选读；W14–15 可合并成 1 周小项目；**W5/W7/W8 绝不砍**——这三周是面试分水岭。

---

## W0 · 环境体检与自测（2–3h）

**目标**：让 `bash scripts/smoke-test.sh` 输出 `ALL CHECKS PASSED`，然后知道自己从哪周开始。

**动手**
1. `bash scripts/ubuntu-setup.sh` → `bash scripts/smoke-test.sh`（见[环境与操作](docs/operations.md)）。
2. `bash scripts/env-check.sh`，把输出存到 `notes/w00.md`。
3. 做下面 10 题自测，**不查资料，限时 15 分钟**。

**自测题**（答对 ≥6 题 → 从 W2 开始，W1 当复习；≤5 题 → 老老实实从 W1 开始）

1. `WHERE country = NULL` 能筛出 `country` 为 NULL 的行吗？为什么？
2. `LEFT JOIN` 之后在 `WHERE` 里写 `b.status = 'paid'`，为什么结果变成了内连接？
3. `COUNT(*)` 和 `COUNT(col)` 在列有 NULL 时差多少？
4. 主键和唯一索引的区别？外键能不能指向非唯一列？
5. `numeric(12,2)` 和 `float8` 存金额，哪个会算错？错在哪？
6. 一个查询没走索引，可能是哪三种原因？
7. `BEGIN; UPDATE ...; ` 之后不 COMMIT 直接关窗口，会发生什么？
8. `pg_dump` 备份能不能在没有 WAL 归档的情况下恢复到"1 小时前"？
9. `SELECT * FROM t ORDER BY x LIMIT 10 OFFSET 100000` 为什么慢？
10. 服务器上 `pg_stat_activity` 里出现很多 `idle in transaction`，危害是什么？

**阅读**：[What is PostgreSQL?](https://www.postgresql.org/docs/18/intro-whatis.html)、[SQL 教程（skim）](https://www.postgresql.org/docs/18/tutorial.html)

---

## W1 · 数据与 psql 工具（8h）

**目标**：能设计一张表的类型，能熟练用 psql 探索一个陌生库。

**必学**
- 类型选型：`numeric` vs `float`（金额绝不用 float）、`timestamptz` vs `timestamp`（存瞬时时间用前者）、`char(n)` 的尾空格坑、`text` 没有性能劣势、`uuid` vs `bigint` 主键的取舍。
- `IDENTITY` vs `serial`；`DEFAULT`、`CHECK`、`NOT NULL` 的位置。
- psql 元命令：`\l \dn \dt \d+ \df \du \timing \x \e`，以及 `\pset`。
- `search_path` 是什么，为什么它和安全有关（W10 再深挖）。
- `COPY` vs `INSERT` 批量导入。

**动手**：`labs/w01_psql_basics.sql`（5 题）——精度实测、看表结构、类型陷阱、导入思路。

**验收**
- [ ] 能不看笔记说出"金额/时间/文本/主键"四类各选什么类型，为什么
- [ ] 用一个 `\d+` 就能读出某表的列、约束、索引
- [ ] 能从 `information_schema` / `pg_catalog` 查出"哪张表没有主键"

**阅读**：[Data Types](https://www.postgresql.org/docs/18/datatype.html)、[psql](https://www.postgresql.org/docs/18/app-psql.html)、[COPY](https://www.postgresql.org/docs/18/sql-copy.html)

---

## W2 · 查询核心（10h）

**目标**：写出正确的多表查询，不再被 NULL 坑。

**必学**
- `NULL` 三值逻辑：`= NULL` 永远为 NULL、`NOT IN (含 NULL)` 返回空集、`IS DISTINCT FROM`、`COALESCE`、聚合忽略 NULL。
- 五种 JOIN 的语义与结果行数；`LEFT JOIN + WHERE` 误杀、`FULL JOIN` 找差异集。
- `GROUP BY` / `HAVING` 与 `WHERE` 的执行顺序差异。
- `ORDER BY` 的 NULL 位置（`NULLS FIRST/LAST`）、稳定排序（加唯一列做 tiebreak）。

**动手**：先做 [W02 三道自动验收题](docs/w02-query-core.md)，再用 [原 W02 lab](labs/w02_query_core.sql) 在 `shop` 里练完整分页、支付重试和聚合。

**验收**
- [ ] 能解释"为什么 `LEFT JOIN` 写完变成内连接"，并给出两种修法
- [ ] 能写出"没有支付成功的订单"（考察 `NOT IN` 陷阱 + `NOT EXISTS`）
- [ ] 15 道查询题里 ≥13 道一次写对

**阅读**：[Queries](https://www.postgresql.org/docs/18/queries.html)（整个第 7 章，本周只读 7.1–7.4）、[Join Types](https://www.postgresql.org/docs/18/tutorial-join.html)

---

## W3 · 组合查询与窗口函数（10h）

**目标**：从"会查"到"会分析"——这是数据岗和后端岗的分水岭。

**必学**
- 子查询、`EXISTS` vs `IN` vs `JOIN` 的性能与语义差异。
- CTE（`WITH`）与 `MATERIALIZED` 的影响；递归 CTE 遍历 `categories` 树。
- 窗口函数：`ROW_NUMBER/RANK/DENSE_RANK` 的区别、`PARTITION BY`、`LAG/LEAD`、`SUM() OVER (ORDER BY ...)` 累计、滑动窗口 `ROWS BETWEEN`。
- 窗口函数不能出现在 `WHERE` 里——为什么，怎么用子查询绕。

**动手**：`labs/w03_groupby_window.sql`（5 题）——每组 Top-N、环比、累计 GMV、递归分类树。

**验收**
- [ ] 写出"每个租户销售额 Top 3 的商品"（两种写法：`ROW_NUMBER` 与 `LATERAL`）
- [ ] 写出"每天 GMV 及其环比增长率"
- [ ] 递归 CTE 能列出某个分类的完整子树

**阅读**：[Window Functions](https://www.postgresql.org/docs/18/tutorial-window.html)、[WITH Queries](https://www.postgresql.org/docs/18/queries-with.html)

---

## W4 · 数据建模 · Gate 1（10h）

**目标**：能从需求画出 ER 图并落成 DDL，让约束替你挡错误。

**必学**
- 范式（1NF/2NF/3NF）与实际反范式（冗余 `total` 列什么时候值）。
- 主键选型、自然键 vs 代理键、复合主键。
- 外键动作（`RESTRICT/CASCADE/SET NULL`）各自的业务含义；复合外键防"跨租户挂单"。
- `CHECK`、`UNIQUE`、`EXCLUDE`（range 排他：同一商品预占时间不能重叠）。
- 约束放数据库还是放应用代码：哪个更可靠。

**动手**：`labs/w04_modeling.sql`——在 `lab_w04` schema 里从零设计订单+库存，逐题加压（先是表，再是约束，最后是排他约束）。

**Gate 1 通过标准**（三项都做到才算过）
1. 提交一份 ER 图（手绘拍照或 dbdiagram 都行）存到 `notes/w04.md`
2. DDL 能一次跑通，且至少包含：复合外键、`CHECK`、`UNIQUE`、`EXCLUDE`
3. 能回答："为什么不把 `order.total` 存成列？什么时候应该存？"

**阅读**：[DDL](https://www.postgresql.org/docs/18/ddl.html)、[Constraints](https://www.postgresql.org/docs/18/ddl-constraints.html)

---

## W5 · 事务与 MVCC（10h）

**目标**：能解释"两个会话同时改同一行会发生什么"，并复现三种异常。

**必学**
- `BEGIN/COMMIT/ROLLBACK/SAVEPOINT`；隐式事务与自动提交。
- 四种隔离级别与 PG 的实际行为（PG 的 `READ UNCOMMITTED` 等同 `READ COMMITTED`）。
- MVCC：为什么读不阻塞写；`xmin/xmax`、死元组、`VACUUM` 与表膨胀。
- 不可重复读、幻读、**写偏斜**（PG 的 `SERIALIZABLE` 是 SSI，能防写偏斜）。

**动手**：`labs/w05_transactions.sql`——单会话可做的部分直接跑；双终端复现按注释里的步骤做，把观察写进笔记。

**验收**
- [ ] 开两个终端，复现"不可重复读"，并说明 PG 在哪个隔离级别下不会出现
- [ ] 复现"写偏斜"（医生排班经典例子用你的表改造），并说明为什么 `REPEATABLE READ` 也防不住
- [ ] 大更新后 `n_dead_tup` 飙升，能解释并手动 `VACUUM (VERBOSE)` 观察

**阅读**：[Concurrency Control](https://www.postgresql.org/docs/18/mvcc.html)、[Transaction Isolation](https://www.postgresql.org/docs/18/transaction-iso.html)

---

## W6 · 锁与队列（10h）

**目标**：能诊断"谁把表锁住了"，并能写一个不重复消费的任务队列。

**必学**
- 行级锁：`FOR UPDATE` / `FOR NO KEY UPDATE` / `FOR SHARE` 的区别。
- `SKIP LOCKED`：为什么它是任务队列的标准解法（避免惊群、不阻塞）。
- 表级锁模式与 `ACCESS EXCLUSIVE` 的危害（`ALTER TABLE` 会锁全表）。
- 咨询锁（advisory lock）：跨进程互斥。
- 死锁：PG 怎么检测、怎么读 `pg_locks` + `pg_stat_activity` 找元凶。

**动手**：`labs/w06_locks.sql`——用 `shop.jobs`（5 万个任务）在事务里抢 5 个并更新，`ROLLBACK` 复原；死锁用双终端复现。

**验收**
- [ ] 写出"原子领取 1 个任务"的 SQL（`FOR UPDATE SKIP LOCKED` + `UPDATE ... RETURNING`）
- [ ] 用 `pg_locks` 查出阻塞链，说出"谁在等谁"
- [ ] 能解释为什么 `ALTER TABLE ADD COLUMN DEFAULT` 曾经会锁表（PG11+ 已改进，仍要看场景）

**阅读**：[Explicit Locking](https://www.postgresql.org/docs/18/explicit-locking.html)、[pg_locks](https://www.postgresql.org/docs/18/view-pg-locks.html)

---

## W7 · 索引（12h，最值钱的一周）

**目标**：看到一条慢查询，能判断该建什么索引，以及为什么不该乱建。

**必学**
- B-tree 结构与"最左前缀"；等值 + 范围 + 排序如何共同决定索引顺序。
- 复合索引 `(a, b)` 能服务哪些查询、服务不了哪些。
- 部分索引（`WHERE status='pending'`）、表达式索引（`lower(email)`）、覆盖索引（`INCLUDE`，以及 index-only scan 需要 `VACUUM` 的条件）。
- GIN（jsonb/数组/全文）、GiST（范围/几何）、BRIN（大表按物理顺序的时间列）。
- 索引的代价：写放大、占用空间、优化器可能不用它。

**动手**：`labs/w07_indexes.sql`——给故意缺索引的四列（`orders.status`、`customers.country`、`events.kind`、`events.occurred_at`）各做实验；复合索引顺序实验；`CREATE INDEX CONCURRENTLY` 何时用。

**验收**
- [ ] 同一条查询，给出"无索引 / 单列 / 复合 / 部分"四组 `EXPLAIN (ANALYZE, BUFFERS)` 对比表
- [ ] 能解释 `idx_lab_*` 中哪一个是"看起来有用其实用不上"的
- [ ] 说出 `BRIN` 适合本库哪张表，为什么（提示：`events.occurred_at` 与插入顺序的关系）

**阅读**：[Indexes](https://www.postgresql.org/docs/18/indexes.html)、[Index Types](https://www.postgresql.org/docs/18/indexes-types.html)、[Use The Index, Luke!](https://use-the-index-luke.com/)（免费，读"Anatomy of an Index"和"Where Clause"两章）

---

## W8 · 执行计划与调优 · Gate 2（12h）

**目标**：能读 `EXPLAIN`，能把一条真实慢查询优化 3 倍以上并证明。

**必学**
- `EXPLAIN` vs `EXPLAIN ANALYZE`；`BUFFERS` 的 `shared read/hit`；`cost/rows/width` 怎么估的。
- 扫描方式：Seq Scan / Index Scan / Index Only Scan / Bitmap Heap+Index；什么时候优化器故意选 Seq Scan。
- 估算偏差：`ANALYZE` 没跑、统计目标太低、相关列（用 `CREATE STATISTICS`）。
- 常见反模式：深分页 `OFFSET`、`N+1`（应用层循环查）、`SELECT *`、隐式类型转换让索引失效、`LIKE '%x%'`。
- `pg_stat_statements`：找出真实最耗时的查询。

**动手**：`labs/w08_explain_tuning.sql`——深分页改写、隐式转换实验、`pg_stat_statements` 配置、给一条慢 SQL 做优化。

**Gate 2 通过标准**
1. 在 `notes/w08.md` 写一份优化报告：**假设 → 基线（贴 EXPLAIN） → 改动 → 结果（前后对比） → 结论**
2. 目标查询（`labs/w08` 里指定的那条）耗时降到原来的 1/3 以下
3. 能解释优化后为什么快（不能只说"加了索引"）

**阅读**：[Using EXPLAIN](https://www.postgresql.org/docs/18/using-explain.html)、[Performance Tips](https://www.postgresql.org/docs/18/performance-tips.html)、[pg_stat_statements](https://www.postgresql.org/docs/18/pgstatstatements.html)

---

## W9 · PG 特色类型（8h，可降为选读）

**目标**：用对 PG 相对 MySQL 的优势能力，面试能说出"什么时候用 jsonb，什么时候不该用"。

**必学**
- `jsonb` vs `json`；操作符 `-> ->> @> ?`、`jsonb_path_query`；GIN 索引 `jsonb_path_ops`。
- 数组：`ANY`、`unnest`、`array_agg`；什么时候该拆表。
- 范围类型 `tstzrange` 与 `&&`（配合 W4 的 `EXCLUDE`）。
- 全文检索：`to_tsvector`/`tsquery`/`ts_rank`；中文需要 `zhparser`/`pg_jieba` 扩展——说清楚"内置分词不支持中文"就够专业了。
- 生成列（`GENERATED ALWAYS AS ... STORED`）、`UPSERT`（`ON CONFLICT DO UPDATE`）。
- 分区表：什么时候分区、分区键怎么选、分区裁剪。

**动手**：`labs/w09_types_json.sql`——jsonb 属性检索 + GIN、全文检索、`ON CONFLICT` 幂等写入、range 重叠查询。

**验收**
- [ ] 用 jsonb 查出"color=black 且 weight_g > 3000 的商品"，并让它走索引
- [ ] 写一个可重复执行的 `INSERT ... ON CONFLICT`，跑两遍数据不翻倍
- [ ] 说出本库 `events.payload` 什么查询适合 GIN、什么查询不适合

**阅读**：[JSON Types](https://www.postgresql.org/docs/18/datatype-json.html)、[Full Text Search](https://www.postgresql.org/docs/18/textsearch.html)、[Partitioning](https://www.postgresql.org/docs/18/ddl-partitioning.html)

---

## W10 · 权限与安全（10h）

**目标**：能设计"一个库多个应用共用、互不越权"的权限方案。

**必学**
- 角色 vs 用户 vs 组；`GRANT` 到表/列/序列；`ALTER DEFAULT PRIVILEGES`。
- `search_path` 劫持攻击（为什么应用连接串要固定 `search_path`）。
- **行级安全 RLS**：`ENABLE` vs `FORCE`（owner 默认绕过，这是最常见的翻车点）、policy 的 `USING` 与 `WITH CHECK`。
- `pg_hba.conf` 认证方式（`peer`/`scram-sha-256`/`md5`）；SSL 连接与 `sslmode`。
- 最小权限：应用账号不该是 owner，更不该是 superuser。

**动手**：`labs/w10_security.sql`——可执行部分做权限盘点与 RLS 在自己的表上演示；建角色等特权语句按注释用 `sudo -u postgres psql` 执行；`db/00_roles.sql` 是完整的角色脚本。

**验收**
- [ ] 演示：租户 A 的 session 查不到租户 B 的数据（`SET app.tenant_id`）
- [ ] 故意漏掉 `FORCE ROW LEVEL SECURITY`，演示 owner 绕过——然后修好
- [ ] 写出"只读报表账号"的完整 `GRANT` 序列，并验证 `INSERT` 被拒

**阅读**：[Row Security Policies](https://www.postgresql.org/docs/18/ddl-rowsecurity.html)、[Client Authentication](https://www.postgresql.org/docs/18/client-authentication.html)、[GRANT](https://www.postgresql.org/docs/18/sql-grant.html)

---

## W11 · 备份与 PITR · Gate 3（10h）

**目标**：能回答"数据库被误删，你多久能恢复、丢多少数据"，并真的做一遍。

**必学**
- 逻辑备份：`pg_dump` 三种格式、`-Fc` + `pg_restore -j` 并行、`-t` 单表、`--schema-only`。
- 物理备份：`pg_basebackup`、`wal_level=replica`、`archive_mode` + `archive_command`。
- **PITR**：基础备份 + WAL 归档 + `recovery_target_time`，以及"恢复后要 `SELECT pg_wal_replay_resume()`"这类细节。
- RTO 与 RPO 的定义——面试必问，用你做过的演练给具体数字。
- 备份要校验：`pg_restore -l`、恢复后 row count 对比。

**动手**：`labs/w11_backup_restore.sql`——可执行部分做体积/归档状态检查；主体按注释逐步做：备份 → `DROP TABLE shop.orders` → 三种方式恢复 → 校验。

**Gate 3 通过标准**
1. 用 `pg_dump -Fc` 备份，`DROP TABLE` 后恢复到新库，`orders` 行数与原库一致
2. 开启 WAL 归档，把库 PITR 到"删表前 1 分钟"，并用一条查询证明数据回来了
3. 在 `notes/w11.md` 记录：备份大小、恢复耗时（这就是你的 RTO 实测值）

**阅读**：[Backup and Restore](https://www.postgresql.org/docs/18/backup.html)、[Continuous Archiving](https://www.postgresql.org/docs/18/continuous-archiving.html)、[pg_dump](https://www.postgresql.org/docs/18/app-pgdump.html)

---

## W12 · 复制与监控（10h）

**目标**：能讲清主备原理，能看监控视图定位问题。

**必学**
- 流复制：`pg_basebackup -R`、`primary_conninfo`、`hot_standby`、复制槽（为什么会撑爆磁盘）。
- 同步 vs 异步复制，`synchronous_commit` 与 RPO 的关系。
- 逻辑复制：`publication`/`subscription`，与流复制的区别（按表、可跨版本、可双向）。
- 监控三件套：`pg_stat_activity`（谁在跑/等什么）、`pg_stat_user_tables`（seq_scan 比例找缺索引）、`pg_stat_statements`（最耗时）。
- 关键参数：`shared_buffers`、`work_mem`、`maintenance_work_mem`、`autovacuum_*`、`max_connections` + PgBouncer。

**动手**：`labs/w12_replication_monitoring.sql`——只读监控查询直接跑；主备搭建按注释在第二个实例上做（端口 5433，`initdb` 到 ext4 目录）。

**验收**
- [ ] 搭出主备，备库只读查询正常，`pg_stat_replication` 能看到 `streaming`
- [ ] 用 `pg_stat_user_tables` 找出"全表扫描最多的 3 张表"并解释原因
- [ ] 说出连接池为什么必须（`max_connections` 调大的代价）

**阅读**：[High Availability](https://www.postgresql.org/docs/18/high-availability.html)、[Monitoring](https://www.postgresql.org/docs/18/monitoring.html)、[Logical Replication](https://www.postgresql.org/docs/18/logical-replication.html)

---

## W13 · 应用集成（8h）

**目标**：知道应用怎么把数据库用对、用错。

**必学**
- 参数化查询：`$1` 占位符 vs 字符串拼接（注入演示）；服务端 `PREPARE` 与通用计划。
- 事务边界：一个 HTTP 请求一个事务？长事务为什么危险（`idle in transaction` 卡 vacuum）。
- 连接池：PgBouncer 的 `session`/`transaction`/`statement` 模式，事务模式与 `SET`/`advisory lock` 的冲突。
- 迁移工具：Flyway 命名规范与版本表；Alembic 的 upgrade/downgrade；迁移必须可回滚。
- ORM 的边界：`SQLAlchemy`/`GORM` 生成了什么 SQL，什么时候必须写原生 SQL。

**动手**：`labs/w13_integration.sql`——SQL 部分是注入对比与事务演示；Python（psycopg3）和 Go（pgx）的最小 CRUD 代码在注释里，照抄能跑。

**验收**
- [ ] 用 psycopg3 写一个"下单扣库存"的事务，库存不足时整体回滚
- [ ] 用 pgx 写同样的逻辑（Go 里用 `pgx.Tx`）
- [ ] 说出你选的连接池模式，以及为什么这个应用不能选事务模式

**阅读**：[libpq / 连接参数](https://www.postgresql.org/docs/18/libpq-connect.html)、[PREPARE](https://www.postgresql.org/docs/18/sql-prepare.html)

---

## W14–15 · 结项项目 · Gate 4（20h）

**目标**：做出一个能写进简历的 PostgreSQL 项目，并且有量化数据。

**做什么**：多租户订单库存系统（[capstone/DESIGN.md](capstone/DESIGN.md) 有模板和评分标准）。可以只做 SQL + 一个最小 Go/Python 服务，不需要前端。

**必须包含的 5 样东西**
1. **设计文档**：ER 图、关键决策（为什么这么建表、为什么加这条约束）
2. **迁移脚本**：`migrations/` 下可重复执行的 DDL，带版本号
3. **性能证据**：至少 1 个压测场景 + 优化前后 `EXPLAIN` 对比 + 数据量（`labs/w14_capstone_stress.sql` 给方法）
4. **恢复演练**：备份 + 误删 + 恢复记录，RTO/RPO 有数字（`labs/w15_capstone_recovery.sql` 给清单）
5. **权限设计**：至少 3 个角色（应用读写、只读报表、运维），RLS 隔离租户

**Gate 4 通过标准**：上面 5 样齐全，且你能对着白板讲 3 分钟（结构见 CHECKLIST.md 末尾）。

---

## W16 · 面试冲刺与包装（8h）

**目标**：把 15 周的东西变成面试官听得懂的话。

**动手**
1. `labs/w16_interview_drills.sql` 过一遍（20+ 道只读快问快答）。
2. `CHECKLIST.md` 里 60 题自测，不会的标红，回到对应周补。
3. 写简历 3 条 bullet（模板在 CHECKLIST.md）。
4. 找同学/我模拟面试 30 分钟：自我介绍 1 分钟 + 项目 3 分钟 + 追问。
5. 30 分钟扫一遍 PostgreSQL 19 新特性（只看 release notes 的 "Changes" 标题），知道有这回事就行。

**验收**
- [ ] 60 题里能答对 ≥48 题
- [ ] 3 分钟项目讲解不卡壳，包含数据量、瓶颈、优化前后的数字
- [ ] 能在 30 秒内说清"什么是 MVCC""为什么索引能加速""PITR 靠什么实现"

---

## 4 个 Gate 一览

| Gate | 周 | 通过物 | 不通过的下场 |
|---|---|---|---|
| Gate 1 | W4 | ER 图 + 含复合外键/CHECK/UNIQUE/EXCLUDE 的 DDL | 后面建模题全错，W14 项目返工 |
| Gate 2 | W8 | 慢查询优化报告（≥3x，有 EXPLAIN 前后对比） | 面试"你怎么优化慢查询"直接答不出 |
| Gate 3 | W11 | PITR 恢复记录 + RTO/RPO 数字 | 运维/后端岗硬伤 |
| Gate 4 | W15 | 5 件套齐全 + 3 分钟能讲 | 简历上没东西可写 |

---

## 选修（W17–W20，确定方向后加）

| 方向 | 追加内容 |
|---|---|
| 后端开发 | 连接池实战（PgBouncer 部署）、读写分离、事务边界的工程约束、`EXPLAIN` 与 ORM 生成 SQL 的对照 |
| 数据工程/分析 | 批量 ETL（`COPY` + 临时表）、分区表实战、物化视图与刷新策略、`pg_stat_statements` 做容量规划 |
| DBA/运维 | Patroni + etcd 高可用、pgBackRest 增量备份、`pg_stat_activity` 应急手册、参数调优（先测量再调） |

---

## 复习对抗遗忘

- 每周日把 W1 以来"最容易忘的 3 条"写进 `notes/review.md`，下周一开始先读 5 分钟。
- 每 4 周做一次"闭卷 20 分钟"：不看文档写出 W1–W4 的核心概念 + 3 条 SQL。
- 题库：`CHECKLIST.md` 60 题滚动自测，答错的题标周次，回看对应 lab。

---

## 资源清单

**官方（第一优先，别先看二手博客）**
- [PostgreSQL 18 文档](https://www.postgresql.org/docs/18/)
- [官方 Wiki](https://wiki.postgresql.org/wiki/Main_Page)、[release notes](https://www.postgresql.org/docs/18/release.html)

**书（选 1–2 本，别屯）**
- *PostgreSQL 14 Internals*（Egor Rogov，免费 PDF）——MVCC、vacuum、索引结构讲得最清楚，配 W5/W7 读
- *The Art of PostgreSQL*（付费）——查询思维，配 W2/W3
- [Use The Index, Luke!](https://use-the-index-luke.com/)（免费）——索引，配 W7

**工具**
- [explain.depesz.com](https://explain.depesz.com/) / [pgMustard](https://www.pgmustard.com/)——贴 EXPLAIN 看可视化
- [pgtune](https://pgtune.leopard.in.ua/)——参数起手式（先理解再看）
- [PG Exercises](https://pgexercises.com/)——W2/W3 的额外刷题

**社区**
- PostgreSQL 邮件列表、Postgres Weekly 周报、本地 PG 用户组/PGConf 录像（B 站和 YouTube 都有）

---

## 不要做的事

- ❌ 背语法大全。面试问的是"为什么"，不是"有没有这个函数"。
- ❌ 一开始就学 Citus/PgCat/分布式。校招不考，且会掩盖基础。
- ❌ 只学 ORM 不写 SQL。SQL 是这类岗位的硬门槛。
- ❌ 考 EDB 认证当敲门砖。校招不看，钱和时间不如做项目。
- ❌ 在 Windows 上装 PG 然后跳过 Linux 部分。岗位环境是 Linux，`pg_hba.conf`/日志/备份这些手感只有 Linux 给得了。
