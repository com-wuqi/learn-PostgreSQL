# PostgreSQL 本机环境与排障

## 先选环境

- **只做 W02**：已有本地 PostgreSQL 练习库就可用；需要 `psql`，不需要系统级安装、Windows 服务或 `shop` 数据。
- **打算做完整路线**：以下是原生 Ubuntu 的安装方式。在 Windows 上只做验证时，用独立目录里的便携客户端和临时数据库，不运行安装脚本，连接参数以验证实例为准。

## 原生 Ubuntu：安装与连接

本仓库的环境脚本面向双系统中的**原生 Ubuntu 24.04**，学习主线是 **PostgreSQL 18**，安装脚本需要时会使用 PGDG APT 源。把 PostgreSQL **数据目录放在 Linux 的 ext4 分区**（18/main 的常见默认路径是 `/var/lib/postgresql/18/main`），不要放在 `/mnt/d` 等 NTFS 挂载点。代码和笔记可以放在 Windows、Ubuntu 共享的 D 盘；路径以实际挂载位置为准。脚本通过 `bash` 调用，不依赖 NTFS 上的可执行位。

```bash
# 本机示例：Windows D:/repos/empty/learn-PostgreSQL，D 盘挂在 /mnt/d
cd /mnt/d/repos/empty/learn-PostgreSQL
bash scripts/ubuntu-setup.sh
psql -h 127.0.0.1 -p 5432 -U learn -d pglearn
```

[安装脚本](../scripts/ubuntu-setup.sh)会安装所需包、启动服务并准备练习角色和数据库。它可重复执行，但**会重新设置练习角色的登录密码和数据库属主**；只在专用本机练习环境里运行。默认连接为 `127.0.0.1:5432`，数据库 `pglearn`、角色 `learn`，初始密码也是 `learn`（仅限本地练习）。日常用 `learn`，只有明确需要管理员的步骤才用 `postgres`。

## 两套练习，按需初始化

- **新练习（`practice/`）**：按 [W02 模块说明](w02-query-core.md) 编辑练习 SQL，从仓库根目录运行 `bash scripts/check.sh w02 01` 检查第一题。这个模块用会话级 `TEMP` 夹具，只需要能连接本地练习库，不依赖 `shop`；不用先跑冒烟脚本。
- **旧版 `labs/`**：依赖持久化的 `shop` 练习库，按下面的步骤初始化。旧版的冒烟检查会执行 W01，不会替代新练习的检查器。[学习路线](../PLAN.md)保留了周次和阅读建议。

## 旧版：初始化、冒烟与重建

**只对可以丢弃的本地练习库运行。** [冒烟脚本](../scripts/smoke-test.sh)会执行 `DROP SCHEMA IF EXISTS shop CASCADE` 后重建 `shop`，原数据、实验索引及其依赖对象可能被删除。重跑不是无损检查；先保留需要的 SQL 和数据，并核对连接目标（尤其是已设置 `DB_HOST`、`DB_PORT`、`DB_NAME`、`DB_ROLE` 时）。只想检查环境，先用[环境体检脚本](../scripts/env-check.sh)：它不改数据库，但会短暂探测 `/mnt/d` 写权限；看 `FAIL` / `WARN` 汇总，不要只看退出码。若还没初始化 `shop`，体检提示缺少练习表属正常。

```bash
bash scripts/env-check.sh
# 确认目标是可重建的本地练习库后，再执行：
bash scripts/smoke-test.sh
```

冒烟成功会打印 `ALL CHECKS PASSED`，后面还有下一步提示。它检查客户端可用、数据库可连接，重建并灌入数据，核对 `shop` 有 12 张普通表、12 张表已 `ANALYZE`，且 `customers = 20,000`、`orders = 120,000`、`order_items ≥ 300,000`、`events = 500,000`，然后以 `learn`（默认角色）执行当前的 [W01 文件](../labs/w01_psql_basics.sql)。它会显示客户端和服务端版本，但不会断言版本必须是 18；若机器有多个集群，要另行确认端口和服务端版本。

只想手动重建时，在同一个可丢弃的练习库上按顺序执行以下命令。第二个脚本也会清空相关表（`TRUNCATE ... CASCADE`）；不要对要保留的数据运行。

```bash
psql -X -h 127.0.0.1 -p 5432 -U learn -d pglearn -v ON_ERROR_STOP=1 -f db/01_schema.sql &&
psql -X -h 127.0.0.1 -p 5432 -U learn -d pglearn -v ON_ERROR_STOP=1 -f db/02_seed.sql
```

### `shop` 表速查

以下是[结构](../db/01_schema.sql)与[造数脚本](../db/02_seed.sql)对应的预期规模，共 12 张表、约 117 万行。近似行数、状态分布和时间窗口中的计数不要写成固定断言。

| 表 | 预期行数 | 练习场景 |
|---|---:|---|
| `shop.tenants` | 4 | 多租户、RLS |
| `shop.categories` | 20 | 自引用、递归 CTE |
| `shop.customers` | 20,000 | `NULL`、JOIN、分组 |
| `shop.products` | 2,000 | `numeric`、`jsonb` 属性、GIN |
| `shop.inventory` | 2,000 | 每个商品一条库存记录 |
| `shop.orders` | 120,000 | 多表 JOIN、时间范围、分页 |
| `shop.order_items` | 约 360,000（冒烟下限 300,000） | 从明细算订单总额、聚合、窗口函数、Top-N |
| `shop.payments` | 约 115,000 | 一对多、失败重试 |
| `shop.stock_moves` | 100,000 | 按时间聚合、滚动库存 |
| `shop.jobs` | 50,000 | `SKIP LOCKED` 队列 |
| `shop.events` | 500,000 | 索引、执行计划、埋点分析 |
| `shop.reservations` | 300 | range 类型与 `EXCLUDE` 排他约束 |

初始结构故意不为 `orders(status)`、`customers(country)`、`events(kind)`、`events(occurred_at)` 建索引，留给 W7/W8 做前后对照。

## `psql` 日常速查

```text
\conninfo         确认当前连接的库、角色、主机与端口
\dt shop.*        列出 shop 表
\d+ shop.orders   查看列、约束和索引
\timing on        显示耗时，做 W7/W8 时有用
\x on             宽结果竖排显示（\x off 恢复）
\q                退出
```

运行自己的 SQL 文件时用 `psql -X -h 127.0.0.1 -p 5432 -U learn -d pglearn -v ON_ERROR_STOP=1 -f <文件>`，避免用户启动配置干扰，遇到错误就停。用 `shop.orders` 这类带 schema 的名字，避免 `search_path` 带来的歧义。卡住时记录 SQL、完整错误和判断；调优题可附 `EXPLAIN (ANALYZE, BUFFERS)`，但 `ANALYZE` 会真实执行语句，别拿它随手分析会写入的数据操作。[复盘模板](../notes/weekly-template.md)可用来记录结果。

## 故障排查

| 现象 | 先检查什么 |
|---|---|
| `psql: command not found` 或客户端不是预期版本 | 看 `command -v psql`、`psql --version`；核对 PATH、APT 安装输出以及是否由 PGDG 安装。客户端版本不等于服务端版本，可连接时用 `SHOW server_version;` 核对。 |
| 5432 无响应，或连到了另一套 PostgreSQL | 用 `pg_lsclusters` 对照版本、集群、端口、状态及数据目录，再用 `pg_isready -h 127.0.0.1 -p 5432` 探测。原生 Ubuntu 可用 `systemctl status postgresql` 查看服务；若确认目标集群停了，再用对应的 `pg_ctlcluster` 启动它。不要为抢端口删除旧集群。 |
| `role "learn" does not exist`、数据库不存在或密码认证失败 | 先确认主机、端口、角色和库，再用上面的交互连接复现并保留原始报错。缺少角色或库时，在专用练习实例上按安装流程重建；密码错误先核对凭据及 `pg_hba.conf` 对应的回环连接规则，不要把认证改成 `trust`。 |
| `permission denied for schema shop` | 在 `psql` 用 `\conninfo` 检查身份，核对 schema / 表属主；应以 `learn` 做普通练习。别用超级用户绕过权限错误。 |
| `/mnt/d` 只读或找不到 | 用 `lsblk -f`、`findmnt /mnt/d` 核对分区和挂载。若是 Windows 快速启动或休眠导致只读，回 Windows 正常完全关机再启动 Ubuntu；若分区加密或挂载受限，可把代码复制到 `~/repos` 的 ext4 分区，不需要关闭加密或强制写入分区。 |
| 以 `postgres` 身份运行时提示无法进入 `/mnt/d/...` | 通常是工作目录的访问限制；若只是警告且命令成功，无须改权限。需要从别处读文件时，先核对文件是否可访问。 |
| 造数缓慢或中途失败 | 看第一条错误，再查数据目录所在分区的可用空间（`df -h`）、内存（`free -h`）及服务日志。修正原因并确认目标可丢弃后，才重跑冒烟。 |

在没有 systemd 的环境里，先用 `pg_lsclusters` 确认实际集群，不要把服务管理命令原样套用到其他系统。若双系统切换后时钟偏差，先用 `timedatectl status` 区分时区设置与硬件时钟约定，核对两边的设置后再调整。

## 旧版参考答案：不要整段取消注释

答案区混有 SQL、`psql` 元命令、shell 命令和讲解。先独立做题，再挑对应的语句逐条看；复制前确认当前数据库和命令的影响。

| 位置 | 注意事项 |
|---|---|
| [W01](../labs/w01_psql_basics.sql) | 普通练习角色直接执行服务端文件 `COPY ... FROM '路径'` 可能得到 `42501`。客户端文件用 `psql` 的 `\copy`，无需给 `learn` 增加服务端文件权限。 |
| [W05](../labs/w05_transactions.sql)、[W06](../labs/w06_locks.sql) | 按 A/B 标记分别在两个窗口执行，保留事务边界。W05 的 `lab_balance` 是 `TEMP` 表，另一窗口找不到会报 `42P01`；用两个同名临时表也不能观察共享数据上的写偏斜。要复现这个现象，两个会话必须访问同一份测试数据，只在独立练习环境中使用专门的共享练习表。`VACUUM` 不在事务块内执行。 |
| [W08](../labs/w08_explain_tuning.sql)、[W12](../labs/w12_replication_monitoring.sql) | `pg_stat_statements` 查不到（`42P01`）先检查扩展是否已在目标库安装。需要启用时，在专用练习集群由管理员配置预加载、重启该集群、在目标库创建扩展，再用 `learn` 查询。 |
| [W11](../labs/w11_backup_restore.sql)、[W12](../labs/w12_replication_monitoring.sql) | 区分 shell 和 `psql` 步骤；恢复、PITR 和复制有独立目标或第二实例，不能整段粘贴进一个 `psql` 会话，更不能在真实库上演练。 |
| [W13](../labs/w13_integration.sql)、[W14](../labs/w14_capstone_stress.sql) | W13 有 Python / Go 片段；W14 的报告模板是散文，不是 SQL，勿取消注释执行。 |
| [W15](../labs/w15_capstone_recovery.sql) | **破坏性演练**：会真的删表或删数据。仅在可丢弃的本地练习环境执行，先做演练所需备份；`smoke-test.sh` 只能重建种子基线，不能恢复你的修改。 |
| [W16](../labs/w16_interview_drills.sql) | 答案是面试口述要点，不是可执行 SQL。 |

## 验证记录与求助

- **本轮实测**：Windows 独立目录的 PostgreSQL 18.7 与 `psql` 跑过新 W02 检查器、旧冒烟脚本及 16 个当前 lab。见[验证报告](../VERIFICATION.md#8-新模式迁移验证2026-12-04)，其中也保留历史 SQL 和权限验证记录。
- **未实跑**：原生 Ubuntu 安装、冒烟和体检流程，以及备份/恢复、PITR、主备复制命令序列。
- **报告问题时**：提供 Ubuntu 版本、`psql --version`、`pg_lsclusters` 或 `SHOW server_version;` 输出、原样命令、完整报错和退出码，以及所处周次和改动。冒烟在部分早期错误上会直接退出，若没有失败总结，以第一条错误为准。分享前删掉密码及其他敏感信息。
