# PostgreSQL 就业向学习仓库

一个在校大学生的 16 周 PostgreSQL 学习计划 + 可直接运行的练习库。
目标不是"会写 SELECT"，是**能过校招/初级后端·数据·运维岗的数据库面试，并且真能上手一个中等规模的库**。

- 路线图：[PLAN.md](PLAN.md)（主文档，从 W0 读到 W16）
- 能力清单与 60 道面试题：[CHECKLIST.md](CHECKLIST.md)
- 每周复盘模板：[notes/weekly-template.md](notes/weekly-template.md)
- 结项项目模板：[capstone/DESIGN.md](capstone/DESIGN.md)
- 验证报告：[VERIFICATION.md](VERIFICATION.md)（哪些真的跑过、哪些没跑，别听我吹）

---

## 一、先读这三条硬约束

1. **PG 的数据目录必须在 Linux 原生文件系统（ext4）上**，默认 `/var/lib/postgresql/18/main`。
   绝对不要把数据目录放到 `/mnt/d`（NTFS 没有 PG 需要的权限和 fsync 语义，`initdb` 会失败或把库写坏）。
2. **仓库留在 D: 盘**，Ubuntu 下路径是 `/mnt/d/repos/empty`。Windows 读不了 ext4，所以两个系统共享的只能是这个 NTFS 分区——代码和笔记放这儿，数据目录不在这儿。
3. **脚本一律用 `bash xxx.sh` 调用**，不要靠 `./xxx.sh`。NTFS 挂载的可执行位不可靠，直接用 `bash` 解释器最稳。

---

## 二、重启到 Ubuntu 24.04 之后：5 步

```bash
# 第 1 步：进仓库（D 盘在 Ubuntu 下挂在 /mnt/d）
cd /mnt/d/repos/empty

# 第 2 步：装 PostgreSQL 18 + 建练习角色和库（幂等，可重复跑）
bash scripts/ubuntu-setup.sh

# 第 3 步：建表 + 灌 110 万行数据 + 跑通第一个练习（约 10-30 秒）
bash scripts/smoke-test.sh

# 第 4 步：连进去，随便敲两下
psql -h 127.0.0.1 -U learn -d pglearn -c '\dt shop.*'

# 第 5 步：打开路线图，从 W0 自测开始
less PLAN.md
```

### 通过标准

第 3 步最后一行必须是：

```
ALL CHECKS PASSED
```

它同时验证了：`psql` ≥ 18、服务在 5432 监听、`learn` 能连 `pglearn`、12 张表、`orders=120000`、`order_items≥300000`、`events=500000`、统计信息已收集、`labs/w01` 零报错。

### 失败怎么办

脚本会打印 `第 N 步「…」失败` 和原始报错。
**不要自己猜着改**：把报错原文 + 你刚敲的命令记到 `notes/` 里，再对照下面第五节。Smoke test 的每一步都是幂等的，修好原因后直接重跑即可（会重建 `shop`，不碰你的笔记）。

随时可以体检（只读，不改东西）：

```bash
bash scripts/env-check.sh
```

---

## 三、仓库结构

```
README.md                 本文件：环境 + 启动 + 排错
PLAN.md                   16 周路线图（主交付物）
CHECKLIST.md              就业能力打勾清单 + 60 道高频面试题
db/00_roles.sql           角色/权限/RLS 示例（W10 用，需按注释以 postgres 身份执行）
db/01_schema.sql          练习库结构（12 张表，多租户电商）
db/02_seed.sql            造数：约 110 万行，固定规模 + 随机分布
labs/w01..w16_*.sql       每周练习（W16 是 21 道快问快答），答案在文件末尾注释区
VERIFICATION.md           验证报告：哪些跑过、哪些没跑、发现过什么 bug
HANDOFF.md                交接文档：换一个会话/换一个 agent 继续时先读它
AGENTS.md                 给 AI agent 的仓库规矩（版本、答案约定、验证命令）
scripts/ubuntu-setup.sh   装 PG18 + 建 learn/pglearn（幂等）
scripts/smoke-test.sh     一键验证环境+数据，末行 ALL CHECKS PASSED
scripts/env-check.sh      只读体检，输出 ok/WARN/FAIL
notes/weekly-template.md  每周复盘模板
capstone/DESIGN.md        结项项目设计模板 + 评审标准
```

数据长这样（练复杂查询够用了）：

| 表 | 行数 | 用来练什么 |
|---|---|---|
| `shop.customers` | 20,000 | NULL 语义、JOIN、分组 |
| `shop.products` | 2,000 | `jsonb` 属性、GIN 索引 |
| `shop.orders` | 120,000 | 多表 JOIN、时间范围、深分页 |
| `shop.order_items` | ~360,000 | 聚合、窗口函数、Top-N |
| `shop.payments` | ~115,000 | 一对多、失败重试 |
| `shop.events` | 500,000 | 索引、执行计划、埋点分析 |
| `shop.jobs` | 50,000 | `SKIP LOCKED` 队列 |
| `shop.reservations` | 300 | range 类型 + `EXCLUDE` 排他约束 |

`orders(status)`、`customers(country)`、`events(kind)`、`events(occurred_at)` **故意没有索引**——那是 W7/W8 要你自己建的。

---

## 四、每天怎么用

```bash
# 1. 进仓库，挑本周的 lab
cd /mnt/d/repos/empty
less labs/w07_indexes.sql        # 先读题目，别往下翻答案

# 2. 连进库，边看表边写
psql -h 127.0.0.1 -U learn -d pglearn
#   \dt shop.*      看表
#   \d+ shop.orders 看列和索引
#   \timing on      打开计时（W7/W8 必备）
#   \x on           宽结果竖排显示
#   \q              退出

# 3. 写不出来就查官方文档（见 PLAN.md 每周的"阅读"）
# 4. 写完了，对照 lab 文件末尾的参考答案，再跑一遍
# 5. 把"卡在哪 + 为什么"写进 notes/wNN.md（模板见 notes/weekly-template.md）
```

一个文件就是一个练习集。**答案全在注释里**，学生删掉 `-- ` 就能跑——所以别一上来就翻。

数据可以随时重置（比如练 UPSERT/删表恢复练砸了）：

```bash
psql -h 127.0.0.1 -U learn -d pglearn -f db/01_schema.sql   # 重建结构
psql -h 127.0.0.1 -U learn -d pglearn -f db/02_seed.sql     # 重新灌数
```

### 答案区怎么用（重要，别整段复制）

大多数答案**删掉行首的 `-- ` 就能跑**。但有四类例外，按剧本手工做：

| 文件 | 为什么不能整段复制 |
|---|---|
| `labs/w05`、`labs/w06` | 双终端复现不可重复读/幻读/死锁，答案标了 `A:` / `B:`，要在两个 psql 窗口分别敲；TEMP 表换窗口就没了 |
| `labs/w11`、`labs/w12` | 备份、PITR、主备搭建是 shell + 第二个实例的活，答案里给的是命令序列 |
| `labs/w15` | **危险区**：真的会删表模拟事故。先备份，练完 `bash scripts/smoke-test.sh` 重建 |
| `labs/w16` | 答案是口述要点（面试用），不是可执行脚本 |

另外两处“报错是正常的”，别以为自己写错了：

- `labs/w01` 里 `COPY ... FROM '服务器路径'` 会报 `42501` —— 普通账号不允许让服务器读它的文件系统，用 `\copy`。
- `labs/w08`、`labs/w12` 查 `pg_stat_statements` 会报 `42P01` —— 扩展没装，先按答案里的三步让 DBA 装上。

---

## 五、故障排查

| 现象 | 原因 | 处理 |
|---|---|---|
| `psql: command not found` | PG 没装，或 PATH 没刷新 | 重开终端；仍不行就跑 `bash scripts/ubuntu-setup.sh` |
| `psql --version` 显示 **16.x** | 装的是 Ubuntu 自带源，不是 PGDG | 跑 `bash scripts/ubuntu-setup.sh` 装 18；`pg_lsclusters` 看两个集群，别删 16 也行，端口不冲突 |
| `FATAL: role "learn" does not exist` | 角色没建 | `bash scripts/ubuntu-setup.sh` |
| `FATAL: password authentication failed` | 密码/认证方式 | 脚本会校正密码；仍失败就看 `/etc/postgresql/18/main/pg_hba.conf` 中 `127.0.0.1/32` 那行是不是 `scram-sha-256` |
| `could not connect to server ... port 5432` | 服务没起 | `sudo systemctl status postgresql`；`sudo pg_ctlcluster 18 main start` |
| `permission denied for schema shop` | 用了 `postgres` 用户跑 lab | 练习一律用 `learn` 身份，`postgres` 只用来做 W10/W11 的特权操作 |
| `/mnt/d` 只读，存不了文件 | Windows **快速启动**留着 NTFS 脏位 | Windows 里关闭"快速启动"（控制面板→电源选项→选择电源按钮的功能→取消勾选），再进 Linux；或 `sudo ntfsfix /dev/nvme0n1pX`（X 用 `lsblk -f` 查） |
| Ubuntu 里根本看不到 D 盘 | BitLocker/设备加密 | Windows 里先暂停 BitLocker 或解密 D:；或退而把仓库 clone 到 `~/repos` 用 ext4（但 Windows 侧就读不到了） |
| `could not change directory to "/mnt/d/..."` | 以 postgres 用户执行时它读不了 NTFS | 无害警告，忽略 |
| `systemctl: command not found` | 在 WSL/容器里 | 用 `sudo pg_ctlcluster 18 main start`；但本仓库设计给双系统原生 Ubuntu |
| 双系统切换后时钟差 8 小时 | Windows 用本地时间、Linux 用 UTC | Linux 里 `sudo timedatectl set-local-rtc 0`，Windows 里写 `RealTimeIsUniversal=1`（命令见 `scripts/env-check.sh` 输出） |
| seed 很慢 / 机器卡 | 500 万行级别的 jsonb 造数吃 CPU | 正常 10–30 秒；超过 2 分钟先看内存 `free -h` |

---

## 六、版本与选型说明

- **主线是 PostgreSQL 18**（当前稳定线 18.6，官方支持到 2030-11）。Ubuntu 24.04 自带源只有 16，所以走 PGDG 源。
- **PostgreSQL 19 已于 2026-11-19 GA**。只在 W16 花 30 分钟看新特性，不作为学习主线——企业里跑 14/15/16/17 的还很多，18 的语法覆盖它们。
- 不引入 Docker、不写完整后端应用。W13 只给 Python（psycopg3）和 Go（pgx）的最小可抄示例，因为你的强项是 Python/Go，弱项是数据库——把时间花在数据库本身。

---

## 七、怎么和我配合

这次会话在 Windows 侧，你重启后它就不在了。所以：

1. 先完全按本文件第二节做，不要先改脚本。
2. 每周围绕 `notes/` 里的复盘来提问：把你写的 SQL、`EXPLAIN (ANALYZE, BUFFERS)` 输出、报错原文贴回来，我会按 code review 的方式指出问题，而不是替你写。
3. 卡超过 40 分钟就先记下来跳过——`notes/` 里留一条"未解决"，周末统一问。
4. 计划里每个 Gate（W4/W8/W12/W16）我会要求你先自评，再一起过。

换会话/换工具继续时，先让对面读 [HANDOFF.md](HANDOFF.md)：里面有当前状态、已验证/未验证清单、求助模板和验证命令。
