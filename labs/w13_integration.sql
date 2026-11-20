-- =====================================================================
-- labs/w13_integration.sql · W13 应用集成（PostgreSQL 18）
-- =====================================================================
-- 学习目标：
--   1. 分清"拼接 SQL"与"$1 参数绑定"，写出注入不了的查询
--   2. 看懂通用计划/自定义计划的切换，把事务边界放在服务层
--   3. 抄得动 psycopg3（Python 3）与 pgx（Go）的最小事务化 CRUD
-- 运行：psql -v ON_ERROR_STOP=1 -f labs/w13_integration.sql
-- 预计时长：90 分钟（SQL 部分 30min，应用代码 60min）
-- =====================================================================

\set ON_ERROR_STOP on

\echo '=== 练习 1：拼接字符串 vs $1 参数化 ==='
-- 需求：按邮箱查客户，把 WHERE 的值换成注入串再跑一次；然后改成 $1 重做。
-- 提示：拼接时输入成了 SQL 语法（'1'='1' 恒真）；参数化时它只是一个 text 值。

\echo '=== 练习 2：服务端预编译与计划缓存 ==='
-- 需求：跑下面这段示范，对比通用计划（$1）和自定义计划（字面量）的差别。
-- 提示：plan_cache_mode=auto 时前 5 次偏自定义计划，之后按代价可能切通用计划。
PREPARE ev_by_customer (int, int) AS
    SELECT count(*) FROM shop.events WHERE customer_id = $1 AND tenant_id = $2;
EXECUTE ev_by_customer(1, 1);
SET plan_cache_mode = force_generic_plan;
EXPLAIN (ANALYZE, BUFFERS) EXECUTE ev_by_customer(1, 1);
RESET plan_cache_mode;
DEALLOCATE ALL;

\echo '=== 练习 3：事务边界画在哪一层 ==='
-- 需求：为"扣库存 + 建订单 + 写支付"标出 BEGIN/COMMIT 位置，列出长事务三条危害。
-- 提示：先数事务中间有没有 HTTP/邮件调用——有，边界就画错了。

\echo '=== 练习 4：连接池与迁移工具 ==='
-- 需求：说明为什么必须池化，给出 PgBouncer 三种 pool_mode 的取舍；设计一次加索引迁移。
-- 提示：先问"事务一般多长、有没有 session 级状态"，答案自然浮出来。

-- ============ 参考答案（先自己写，再看这里） ============

-- 练习 1：注入成立的唯一原因是"值被当成了 SQL 文本"
-- ❌ 应用层拼串得到：SELECT ... FROM shop.customers WHERE email = 'x' OR '1'='1'
--    条件恒真 → 全表泄露；换成 UNION SELECT / ; DROP TABLE 更狠。
-- ✅ SQL 文本固定，值只走参数：服务端把值当数据、不当语法；psycopg3 的 %s、pgx 的 $1 都是 bind。
--    PREPARE find_customer (text) AS
--        SELECT customer_id, email FROM shop.customers WHERE email = $1;
--    EXECUTE find_customer('x'' OR ''1''=''1');   -- 0 行：整串就是一个邮箱值
-- ⚠️ 参数化救不了标识符：表名/列名/ORDER BY 方向必须白名单映射（col = {"price": "unit_price"}[key]）。

-- 练习 2：预编译省掉重复 Parse/规划，但计划被缓存就要付"估算错误"的代价
-- 通用计划：规划一次、反复复用，按平均选择率估行数；EXPLAIN 里谓词显示为 $1。
-- 自定义计划：每次带真实参数重新规划；EXPLAIN 里谓词是传进去的字面量。
-- auto（默认）：前 5 次自定义，之后比较"通用代价 vs 平均自定义代价"，通用不差就切。
-- 坑：数据倾斜时（头部租户占大头、冷租户很少）通用计划会选错连接方式，一条查询慢百倍。
-- 对策：热点查询会话级 SET plan_cache_mode = force_custom_plan；或给倾斜参数写专用语句。
-- 驱动侧：psycopg3 ≥3.1 在 execute 同一语句到 prepare_threshold（默认 5）次后自动预编译，也可 prepare=True 立即预编译；
--         pgx 默认 QueryExecModeCacheStatement，同样自动 prepare + 缓存。两者过 PgBouncer transaction 模式都必须关掉自动预编译
--         （psycopg3 prepare_threshold=None、pgx QueryExecModeExec），或升级 PgBouncer ≥1.21 开 max_prepared_statements。
-- 预编译是"每连接一份"：连接池换连接就重新 Parse，别指望跨连接共享。

-- 练习 3：边界在"业务用例"层，不在 DAO/Repository 层
-- 一个用例一个事务：service 层 BEGIN ... COMMIT；repo 只接收 cursor/conn，不自己开事务。
-- 库存扣减、订单插入、支付记录必须在同一事务，否则出现"扣了库存没订单"。
-- 别在事务里等网络：支付网关/发邮件/调第三方放事务外，用 outbox + 幂等键补偿。
-- 别把事务跨请求：先 SELECT 等用户确认、再 UPDATE 是典型错误（锁和快照被拖长）。
-- 长事务三条危害：① 快照的 xmin 卡住 vacuum，dead tuple 收不掉 → 表/索引膨胀；② 持有的行锁/表锁挡住 DDL
--   （DDL 要 AccessExclusiveLock，后面的查询全排在它后面）；③ 占着连接不放，池被吃干 → 新请求排队 → 雪崩。
-- 兜底三个参数全设：statement_timeout / lock_timeout / idle_in_transaction_session_timeout。
-- 重试纪律：40001 序列化失败、40P01 死锁 → 整事务重试；23505 唯一冲突 → 转业务错误，别重试。

-- 练习 4a：连接池不是优化项，是必需品
-- 为什么：PG 一连接一后端进程，每连接常驻几 MB 内存 + 进程调度；应用线程数远大于
--   数据库合理并发（约 CPU 核数 × 2~4），不池化就是连接风暴 → too many clients / OOM。
-- session：客户端生命周期独占一个 server 连接。兼容性最好（prepared statement、SET、
--   LISTEN、会话级 advisory lock 都可用），但复用率最低，闲客户端也能占满连接。
-- transaction：事务结束即归还，Web 短事务首选。代价是 session 状态会串（SET/临时表/
--   WITH HOLD 游标/会话级 advisory lock 都不能依赖）；prepared statement 需 PgBouncer
--   ≥1.21 的 max_prepared_statements，或客户端关自动预编译（psycopg3 prepare_threshold=None）。
-- statement：每条语句归还，事务内多条语句可能落到不同后端 → 事务语义不可靠，只适合单语句只读。
-- 池不治慢查询：再大的池也扛不住长事务；池大小宁小勿大，按 QPS × 平均耗时估并发。

-- 练习 4b：迁移工具（Flyway 命名 / Alembic upgrade-downgrade）
-- Flyway：V<版本>__<描述>.sql，如 V20240501_01__add_orders_status_index.sql；R__ 可重复执行；
--   已执行过的版本文件绝不能再改（checksum 校验失败，生产直接卡住）。
-- Alembic：alembic revision -m "add index" 生成 upgrade()/downgrade()；downgrade 必须真能跑，
--   删列这种丢数据操作要么显式 raise，要么用 expand/contract：加新列 → 回填 → 双写 → 切读 → 删旧列。
-- 大表：CREATE INDEX CONCURRENTLY 不能放事务里（Alembic 需 autocommit_block）；回填分批 + 可重入（WHERE ... LIMIT）；NOT NULL 加常量默认值在 PG11+ 不重写全表。
-- learn 不是 superuser：CREATE EXTENSION / ALTER SYSTEM 要 DBA 做，迁移脚本里先注释掉。

-- 练习 4c：psycopg3 最小可抄（Python 3.11+，无 ORM）
-- # pip install "psycopg[binary]" psycopg_pool
-- import psycopg
-- from psycopg.types.json import Jsonb
-- DSN = "host=127.0.0.1 port=5432 dbname=pglearn user=learn password=learn"
-- ADD = "INSERT INTO shop.jobs (kind, payload) VALUES (%s, %s) RETURNING job_id"
-- def create_job(kind: str, payload: dict) -> int:
--     # 一次 connect = 一个会话；with 正常退出 commit、异常 rollback，不留 idle in transaction
--     with psycopg.connect(DSN) as conn, conn.cursor() as cur:
--         cur.execute("SELECT order_id FROM shop.orders WHERE tenant_id = %s AND status = %s LIMIT %s",
--                     (1, "paid", 5))                  # %s 是绑定参数，绝不用 f-string
--         print(cur.fetchall())
--         cur.execute(ADD, (kind, Jsonb(payload)))     # dict 交给 Jsonb，别自己 json.dumps
--         return cur.fetchone()[0]
-- try:
--     create_job("export", {"tenant_id": 1})
-- except psycopg.errors.UniqueViolation:      # 23505：业务冲突，转 409，不要重试
--     raise RuntimeError("duplicate job") from None
-- except psycopg.OperationalError:            # 连接层失败：幂等前提下可重试
--     raise
-- # 生产用池：pool = psycopg_pool.ConnectionPool(DSN, min_size=2, max_size=10)

-- 练习 4d：pgx 最小可抄（Go 1.21+，github.com/jackc/pgx/v5）
-- // go get github.com/jackc/pgx/v5
-- package main
-- import ("context"; "errors"; "fmt"; "os"; "github.com/jackc/pgx/v5"; "github.com/jackc/pgx/v5/pgxpool")
-- func main() {
-- 	ctx := context.Background()
-- 	// DATABASE_URL=postgres://learn:learn@127.0.0.1:5432/pglearn
-- 	pool, err := pgxpool.New(ctx, os.Getenv("DATABASE_URL"))
-- 	if err != nil { panic(err) }
-- 	defer pool.Close()
-- 	tx, err := pool.Begin(ctx)      // 一个业务用例 = 一个事务
-- 	if err != nil { panic(err) }
-- 	defer tx.Rollback(ctx)          // Commit 成功后再 Rollback 是 no-op
-- 	var status string               // $1 是占位符；禁止 fmt.Sprintf 拼 SQL
-- 	err = tx.QueryRow(ctx, "SELECT status FROM shop.orders WHERE order_id = $1", 1).Scan(&status)
-- 	if errors.Is(err, pgx.ErrNoRows) { fmt.Println("no order"); return } else if err != nil { panic(err) }
-- 	if _, err = tx.Exec(ctx, "UPDATE shop.jobs SET status = 'done' WHERE job_id = $1", 1); err != nil { panic(err) }
-- 	if _, err = tx.Exec(ctx, "DELETE FROM shop.jobs WHERE job_id = $1", 1); err != nil { panic(err) }
-- 	if err = tx.Commit(ctx); err != nil { panic(err) }
-- 	fmt.Println(status)
-- }
