# 交接文档（HANDOFF）

> 给"下一个会话"看的。你可能在 Ubuntu 里打开这个仓库，也可能回到 Windows 的 DSH。
> 先读这一页，再动手；`README.md` 是给学习者的入口，这页是给"要继续建设/排障"的人（或 agent）的。

---

## 1. 30 秒状态

| 项 | 状态 |
|---|---|
| 16 周路线图、能力清单、60 道面试题 | ✅ 写完（`PLAN.md`、`CHECKLIST.md`） |
| 练习库 schema + 造数（12 表 / 约 117 万行） | ✅ 写完，真实 PG 18.7 上跑通 |
| 16 个 lab | ✅ 写完，真实 PG 18.7 上 16/16 零报错 |
| 参考答案 | ✅ 254 条可执行语句验证，4 条预期失败（已注明） |
| `db/00_roles.sql` 权限模型 | ✅ 实测（列级屏蔽、无法 DDL） |
| `scripts/ubuntu-setup.sh`、`smoke-test.sh` | ⚠️ **没在 Ubuntu 上实跑过**（见第 5 节） |
| `pg_dump` / PITR / 主备 | ⚠️ 只有命令序列，没实跑 |
| 用户（你）是否已跑通环境 | ❓ 未知——重启后第一件事就是验证这个 |

---

## 2. 下个会话怎么开场

把这句话（连同报错）发过去，对方就能立刻定位：

> 我在学这个 PostgreSQL 仓库，环境是 Ubuntu 24.04 + PG18。`bash scripts/smoke-test.sh` 输出如下：`<粘贴全文>`。帮我判断是环境问题还是仓库问题。

如果只是想继续学习：

> 我做到 W<编号> 了，这是 `labs/w<编号>.sql` 里我写的 SQL 和它的 `EXPLAIN` 输出：`<粘贴>`。按 code review 的方式指出问题，别直接给我答案。

---

## 3. 已确定的决策（别再翻案，除非有新信息）

| 决策 | 理由 |
|---|---|
| 用**已有 Linux 启动项**，不装 WSL2、不整机重装 | 双系统已存在；生产 PG 在 Linux 上，WSL2 是多余中间层 |
| 主线 **PostgreSQL 18**（PGDG 源装） | Ubuntu 24.04 自带源只有 16；18 是当前稳定线，覆盖 14–17 语法 |
| PG 数据目录必须在 **ext4**，绝不放 `/mnt/d` | NTFS 没有 PG 需要的权限/fsync 语义，`initdb` 会失败或写坏库 |
| 仓库放 **D: 盘**（`/mnt/d/repos/empty`） | Windows 读不了 ext4，这是两个系统唯一能共享的位置 |
| 练习数据**固定规模 + 随机分布** | 固定总数（订单 12 万等）可以写进断言；分布随机是为了让索引/调优练习有意义 |
| 答案放**文件末尾注释区**，不单独给答案文件 | 学生先自己写；要看答案只需删 `-- ` |
| 不引入 Docker、不写完整后端应用 | 8–12h/周预算下，时间要花在数据库本身；W13 只给 psycopg3/pgx 最小示例 |
| W16 答案是**口述要点**而非可执行 SQL | 面试冲刺考的是"讲清楚"，不是"跑一遍" |

---

## 4. 怎么验证（三种手段，按可信度排序）

### 4.1 Ubuntu 上真跑（最可信）

```bash
cd /mnt/d/repos/empty
bash scripts/smoke-test.sh          # 期望最后一行 ALL CHECKS PASSED

# 全量回归：16 个 lab 挨个跑（文件本身只含热身查询，安全）
for f in labs/w*.sql; do
  printf '%-40s' "$f"
  psql -h 127.0.0.1 -U learn -d pglearn -v ON_ERROR_STOP=1 -q -f "$f" >/dev/null && echo OK || echo FAILED
done
```

`w14` 会造 100 万行（约 30 秒），`w10` 会临时开 RLS 再自己关掉，都可重复跑。
如果某一步炸了，先 `bash scripts/smoke-test.sh` 重建，再重试单个文件。

### 4.2 只看 SQL 语法（不需要数据库）

`db/*.sql` 和 `labs/*.sql` 都可以用真实 PG 语法解析器（libpg_query 的 wasm 版）静态校验：

```bash
mkdir -p /tmp/pgparse && cd /tmp/pgparse && npm i pg-query-emscripten
# 去掉 psql 元命令（行首反斜杠）后 parse，取 res.error 判断
```

⚠️ 已知问题：这个解析器在个别中文注释密集的 lab 文件上会抛 wasm 内部错误，**不要用它给 labs 下结论**。labs 的可信验证只有 4.1。

### 4.3 Windows 上没有 PG 时怎么办（我这轮用的办法）

这台机器有 Node 22，没有 PostgreSQL、没有 psql、没有 Docker（`python` 是应用商店占位符，别用）。我下载了嵌入式 PG 二进制，起了一个只能本机连的实例：

```bash
mkdir -p /tmp/pgsrv && cd /tmp/pgsrv && npm i embedded-postgres pg
BIN=/tmp/pgsrv/node_modules/@embedded-postgres/windows-x64/native/bin   # 里面只有 initdb/pg_ctl/postgres，没有 psql
"$BIN/initdb.exe" -D C:/Users/HP/AppData/Local/Temp/pgdata18 -U postgres -A trust --encoding=UTF8 --locale=C
"$BIN/postgres.exe" -D C:/Users/HP/AppData/Local/Temp/pgdata18 -p 55432 -c listen_addresses=127.0.0.1   # 后台跑
# 然后用 node 的 pg 客户端连接：CREATE ROLE learn LOGIN PASSWORD 'learn'; CREATE DATABASE pglearn OWNER learn;
# 执行 SQL 时先去掉 \ 开头的元命令，按 ; 切句（VACUUM 不能在事务块里跑）
```

坑（下次别再踩）：
- `pg_ctl start -w` 在 MSYS 下会挂住不返回，用 `postgres.exe` 直接后台启动。
- 没 psql，只能用 node `pg` 客户端；多语句一次发会在**隐式事务**里执行，`VACUUM` 会报 `25001`，必须逐句执行。
- 答案验证时把答案区解注释、用解析器剔散文行，会误报（比如报告模板里的“一轮只改一个变量”被当成 SQL）。误报要看上下文判断。
- 验证完记得停：`taskkill //F //PID <postmaster.pid 第一行>`。

---

## 5. 没验证的清单（和风险）

详见 [VERIFICATION.md](VERIFICATION.md) 第 7 节。最需要关注的三条：

1. **`scripts/ubuntu-setup.sh` 从未执行**：PGDG 源地址、包名 `postgresql-18`、systemd 启动逻辑都来自官方文档，但没实跑。第一次失败大概率在这一段。
2. **`scripts/smoke-test.sh` 整体没跑过**：它依赖 `psql`/`pg_isready` 命令行；里面的 SQL 和断言逐条实测过（12 表、12 张已 ANALYZE、行数阈值）。
3. **psql 工具体系没跑通**：`pg_dump`/`pg_restore`/`pg_basebackup`/PITR/主备，W11/W12 给的是标准命令序列。

---

## 6. 已知的"报错是正常的"

学生容易以为是自己写错，遇到先对照这张表：

| 位置 | 报错 | 原因 |
|---|---|---|
| `labs/w01` | `42501 permission denied to COPY from a file` | 普通账号不能读服务器文件系统，应改用 `\copy` |
| `labs/w08`、`labs/w12` | `42P01 relation "pg_stat_statements" does not exist` | 扩展没装，先按答案里的三步（改 preload + 重启 + CREATE EXTENSION） |
| `labs/w05` | `42P01 relation "lab_balance" does not exist` | 双终端剧本，TEMP 表在另一个会话里 |
| `labs/w14` | `42P01 relation "（一轮只改一个变量）"` | 只在"解注释跑答案"时出现，是散文被误判，不是 SQL |
| 任意 | `could not change directory to "/mnt/d/..."` | 以 postgres 用户执行时读不了 NTFS，无害 |

---

## 7. 下次建议做的三件事（按优先级）

1. **在 Ubuntu 跑通环境**（阻塞一切）：`ubuntu-setup.sh` → `smoke-test.sh`。失败就把报错贴回来，先修脚本。
2. **做 W0 的 10 题自测**（在 `PLAN.md` W0 节），定起跳周次。
3. **决定要不要 `git init`**：现在 `.gitattributes`/`.gitignore` 已就位但还没初始化仓库。建议初始化并提交首个 commit，理由是双系统来回重启时你能回滚；不提交则无所谓（都是文本文件）。

---

## 8. 待你决定的问题

- [ ] **Capstone 用什么写**：纯 SQL + 脚本，还是一个最小 Go 服务（你有 Go 基础）？影响 `capstone/DESIGN.md` 的验收口径。
- [ ] **W8 之后选方向**：后端 / 数据 / DBA，决定 W17–W20 选修怎么砍。
- [ ] **要不要加 `migrations/` 目录**：目前 W13 的迁移只讲概念，没有示例文件。你要是想在简历上写"会迁移"，值得补 3 个 Flyway 风格示例。
- [ ] **是否需要自动化练习检查**：现在练习靠自觉；可以加一个 `scripts/check-lab.sh` 用固定查询比对结果，但对学习未必是好事（会诱导背答案）。

---

## 9. 求助模板（贴这些，对方能少问三轮）

```
环境：Ubuntu 24.04 / PG 18.x（psql --version 输出）
命令：<原样>
完整报错：<从第一行到退出码，别截断>
上下文：我在 W<n>，刚才改了/跑了什么
已试过：<你试了什么，结果如何>
```

写 SQL 求 review 时，附上：

```
我的写法：<SQL>
EXPLAIN (ANALYZE, BUFFERS) 输出：<完整，尤其看 actual rows 和 Buffers>
我认为慢在哪：<你的判断，便于被纠正>
```

---

## 10. 速查

```bash
# 连接
psql -h 127.0.0.1 -U learn -d pglearn

# 重建结构与数据（练砸了就用它）
psql -h 127.0.0.1 -U learn -d pglearn -f db/01_schema.sql
psql -h 127.0.0.1 -U learn -d pglearn -f db/02_seed.sql

# 体检 / 冒烟
bash scripts/env-check.sh
bash scripts/smoke-test.sh

# 角色脚本（需要超级用户）
sudo -u postgres psql -d pglearn -f db/00_roles.sql
```

数据体量：`orders 120000`、`order_items 360000`、`customers 20000`、`products 2000`、`payments 114858`、`events 500000`、`jobs 50000`、`stock_moves 100000`、`reservations 300`、`tenants 4`、`categories 20`。
