-- =====================================================================
-- W06 · 并发控制：行锁、任务队列、表锁、advisory lock（PostgreSQL 18 / shop）
-- ---------------------------------------------------------------------
-- 学习目标：
--   1. 说清 SELECT ... FOR UPDATE 锁住什么、锁到什么时候，分清 FOR NO KEY UPDATE / FOR KEY SHARE
--   2. 会用 FOR UPDATE SKIP LOCKED 写任务队列消费者，并解释它为什么能避免惊群（thundering herd）
--   3. 认识表锁（ACCESS EXCLUSIVE）的危害，会用 pg_locks / pg_stat_activity 排障，会复现死锁
-- 运行：psql -v ON_ERROR_STOP=1 -f labs/w06_locks.sql
-- 预计：50 分钟（双终端实验约 20 分钟）
-- 说明：答案是 "-- " 注释，取消行首注释即可执行。练习 2 的队列消费者是唯一落盘的写操作，跑完自己复位。
-- =====================================================================

\set ON_ERROR_STOP on
\pset pager off

\echo '=== 热身：任务队列现状 + 我这个会话持有的锁（只读） ==='
SELECT status, count(*) AS jobs FROM shop.jobs GROUP BY status ORDER BY status;
SELECT locktype, mode, granted, relation::regclass AS rel
FROM pg_locks WHERE pid = pg_backend_pid() ORDER BY locktype, mode;

\echo '=== 练习 1：行锁 —— SELECT ... FOR UPDATE 到底锁了什么 ==='
-- 需求：终端 A 用 FOR UPDATE 锁住 jobs 的 1 行，终端 B 分别试 SELECT / UPDATE / SELECT FOR UPDATE /
--       DELETE，记下哪个阻塞、哪个不阻塞，以及锁到什么时候才释放。
-- 提示：普通 SELECT 永远不阻塞（MVCC 给旧版本）；锁在事务结束时释放，不是语句结束时。
-- 写：

\echo '=== 练习 2：任务队列 —— FOR UPDATE SKIP LOCKED 取 5 个任务 ==='
-- 需求：一条语句取 5 个 pending 任务并 UPDATE 成 running，然后 COMMIT；跑完按 locked_by 复位。
-- 提示：SKIP LOCKED 把"抢不到"变成"跳到下一行"，而不是排队等锁。
-- 写：

\echo '=== 练习 3：FOR NO KEY UPDATE / FOR KEY SHARE，以及表锁 ==='
-- 需求：分别用这两档锁锁一行，判断 B 会话"改非键列 / 改主键 / 删行"会不会被挡；再在事务里
--       LOCK TABLE shop.orders IN ACCESS EXCLUSIVE MODE，观察 B 连 SELECT 都进不来。
-- 提示：普通 UPDATE 拿的是 FOR NO KEY UPDATE（不是 FOR UPDATE）；表锁只能写在事务块里。
-- 写：

\echo '=== 练习 4：advisory lock —— 应用级互斥 ==='
-- 需求：用 pg_try_advisory_lock 验证"同一把锁在库内全局唯一"，用 pg_advisory_xact_lock 做事务级
--       自动释放；再用 pg_locks + pg_stat_activity 把等待关系查出来。
-- 提示：会话级 advisory lock 不随 COMMIT 释放；事务级（xact）才随事务结束释放。
-- 写：

\echo '=== 练习 5：双终端 —— 复现死锁 ==='
-- 需求：两个事务以相反顺序更新 products 的 1 和 2，记录报错文本与 SQLSTATE，并说明怎么预防。
-- 提示：PG 在 deadlock_timeout（默认 1s）后发现环，杀掉其中一个事务，另一个继续。
-- 写：

-- ============ 参考答案（先自己写，再看这里） ============
-- 练习 1：
-- BEGIN; SELECT job_id, status FROM shop.jobs WHERE job_id = 1 FOR UPDATE;   -- 行级排他锁
-- ROLLBACK;
--   B 在 A 结束前分别执行：SELECT -> 不阻塞（MVCC 旧版本）；UPDATE -> 阻塞；
--   SELECT ... FOR UPDATE -> 阻塞；DELETE -> 阻塞。锁的作用域是事务，A 不结束 B 就一直等，
--   这就是"事务要短"的硬理由。观察等待：
--   SELECT pid, wait_event_type, wait_event, left(query, 50) FROM pg_stat_activity
--    WHERE datname = current_database() AND wait_event_type = 'Lock';

-- 练习 2（唯一落盘的写操作，结尾自己复位）：
-- BEGIN;
-- WITH picked AS (
--     SELECT job_id FROM shop.jobs WHERE status = 'pending'
--     ORDER BY created_at          -- jobs_pending_idx（部分索引）兜住这个排序
--     LIMIT 5
--     FOR UPDATE SKIP LOCKED       -- 关键：已被别人锁住的行直接跳过，不排队
-- )
-- UPDATE shop.jobs j
--    SET status = 'running', locked_by = 'lab-w06', locked_at = now(), attempts = j.attempts + 1
--   FROM picked p WHERE j.job_id = p.job_id
-- RETURNING j.job_id, j.kind, j.attempts;
-- COMMIT;
-- -- 复位（只为让练习能反复跑；真实消费者不会把任务改回 pending）
-- UPDATE shop.jobs SET status = 'pending', attempts = greatest(attempts - 1, 0), locked_by = NULL
--  WHERE locked_by = 'lab-w06' AND status = 'running';
-- SELECT count(*) AS leftover FROM shop.jobs WHERE locked_by = 'lab-w06';   -- 必须是 0
-- 惊群：不用 SKIP LOCKED 时 10 个 worker 排队等同一批行，锁一释放 10 个一起醒来抢、9 个白跑；
--   用了它，抢不到就跳过，每个 worker 立刻拿到自己那 5 行。陷阱：拿到的不是严格最早的 5 条。

-- 练习 3：
-- 四档行锁，强到弱：FOR UPDATE > FOR NO KEY UPDATE > FOR SHARE > FOR KEY SHARE
-- BEGIN; SELECT * FROM shop.customers WHERE customer_id = 1 FOR NO KEY UPDATE; ROLLBACK;
--   B: UPDATE ... SET full_name = 'x' -> 不阻塞（改的不是键）；改 customer_id -> 阻塞（要升级锁）
-- BEGIN; SELECT * FROM shop.customers WHERE customer_id = 1 FOR KEY SHARE; ROLLBACK;
--   B: 改 full_name -> 不阻塞；DELETE / 改主键 -> 阻塞。外键检查拿的就是 FOR KEY SHARE，
--   所以"改客户主键"会被正在下单的事务挡住 —— 这就是别随便改主键的现实原因。
-- BEGIN; LOCK TABLE shop.orders IN ACCESS EXCLUSIVE MODE; ROLLBACK;   -- 只能写在事务块里
--   持锁期间 B 连 SELECT count(*) FROM shop.orders 都进不来（与 ACCESS SHARE 也冲突）。
--   危害：ALTER TABLE / DROP / TRUNCATE / 非 CONCURRENTLY 的 CREATE INDEX 都要它；长事务里的
--   普通 SELECT 让 ALTER 排队，ALTER 后面又排一堆查询 -> 一条 DDL 堵死整张表。
--   生产做法：SET lock_timeout = '3s'，失败就重试，不要无限排队。
-- SELECT pid, locktype, mode, granted, relation::regclass, pg_blocking_pids(pid) AS blockers FROM pg_locks WHERE relation = 'shop.orders'::regclass;

-- 练习 4：
-- SELECT pg_try_advisory_lock(20251120);    -- t：会话级，不随 COMMIT 释放
-- SELECT pg_try_advisory_lock(20251120);    -- t：同会话可重入，计数 +1
-- SELECT pg_advisory_unlock(20251120);      -- t：计数 -1
-- SELECT pg_advisory_unlock(20251120);      -- t：归零才真正释放
--   B: SELECT pg_try_advisory_lock(20251120);   -> f（库级命名空间，与行无关）
-- BEGIN; SELECT pg_try_advisory_xact_lock(20251120);   -- t/f，不阻塞；COMMIT 时自动释放
-- BEGIN; SELECT pg_advisory_xact_lock(20251121);       -- 阻塞版，等不到就挂着；COMMIT 释放
-- SELECT pid, locktype, mode, granted, pg_blocking_pids(pid) AS blockers FROM pg_locks WHERE locktype = 'advisory';
-- SELECT pid, state, wait_event_type, now() - xact_start AS xact_age, pg_blocking_pids(pid) AS blockers,
--        left(query, 60) AS query FROM pg_stat_activity WHERE state <> 'idle' ORDER BY xact_start;
-- 用途：定时任务只跑一份、迁移互斥、按租户串行化。陷阱：ID 不绑表/行，写错就"锁了个寂寞"。

-- 练习 5（双终端剧本，照着敲，别整段取消注释）：
-- A: BEGIN; UPDATE shop.products SET price = price WHERE product_id = 1;
-- B: BEGIN; UPDATE shop.products SET price = price WHERE product_id = 2;
-- A: UPDATE shop.products SET price = price WHERE product_id = 2;    -- 阻塞
-- B: UPDATE shop.products SET price = price WHERE product_id = 1;    -- 也阻塞 -> 成环
--   约 1 秒后其中一个终端收到（另一个正常返回）：
--   ERROR:  deadlock detected
--   DETAIL:  Process 12345 waits for ShareLock on transaction 678; blocked by process 54321.
--   HINT:  See server log for query details.      SQLSTATE: 40P01
--   PG 只杀一个；被杀的整个事务已回滚，必须从 BEGIN 重做。
-- A: ROLLBACK;   B: ROLLBACK;
--   预防：① 事务按同一顺序访问资源（先小 id 后大 id）② 事务里不夹用户交互 / HTTP 调用
--         ③ 应用层捕获 40P01（死锁）/ 40001（序列化失败）并重试
-- SELECT deadlocks, xact_commit, xact_rollback FROM pg_stat_database
-- WHERE datname = current_database();
