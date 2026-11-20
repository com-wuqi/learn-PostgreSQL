-- =====================================================================
-- W05 · 事务边界与 MVCC（PostgreSQL 18 / schema: shop）
-- ---------------------------------------------------------------------
-- 学习目标：
--   1. 分清 BEGIN/COMMIT/ROLLBACK 与 SAVEPOINT 的边界，会做"部分回滚"
--   2. 用 xmin/xmax/txid_current() 看到同一行的多个版本，理解"快照可见性"而非"表被锁住"
--   3. 双终端复现不可重复读/幻读/写偏斜，说清各隔离级别挡得住哪类；看懂 n_dead_tup 与 VACUUM
-- 运行：psql -v ON_ERROR_STOP=1 -f labs/w05_transactions.sql
-- 预计：45 分钟（双终端实验约 20 分钟）
-- 说明：答案全部用 "-- " 包住；删掉行首注释即可逐题执行，写操作一律 BEGIN ... ROLLBACK。
-- =====================================================================

\set ON_ERROR_STOP on
\pset pager off

\echo '=== 热身：库、版本、隔离级别、数据量（只读，会真执行） ==='
SELECT current_database() AS db, current_setting('transaction_isolation') AS iso,
       current_setting('server_version') AS ver, (SELECT count(*) FROM shop.orders) AS orders;

\echo '=== 练习 1：事务边界 —— 用 SAVEPOINT 做部分回滚 ==='
-- 需求：一个事务里把 3 个商品价格翻倍，打 SAVEPOINT，回滚到它，再整体 ROLLBACK；
--       用前后 SELECT 证明"只撤销了一半"且最终什么都没变。
-- 提示：ROLLBACK TO SAVEPOINT 之后事务还活着，可继续写；只有 ROLLBACK 才结束事务。
--
-- 写：

\echo '=== 练习 2：隔离级别 —— 看、设、还原 ==='
-- 需求：SHOW 默认级别，事务内 SET TRANSACTION 改成 REPEATABLE READ，再改回会话默认；
--       写下 read committed / repeatable read / serializable 各挡得住哪类异常。
-- 提示：SET TRANSACTION 必须在本事务第一条语句之前，放在 SELECT 之后会直接报错。
--
-- 写：

\echo '=== 练习 3：可见性 —— xmin / xmax / txid_current() ==='
-- 需求：读出 product_id=1 的 ctid/xmin/xmax，事务内 UPDATE 后再看一次，解释字段变化。
-- 提示：UPDATE 不覆盖旧行，而是"新插一个版本 + 给旧版本写 xmax"；你永远看得见自己的新版本。
--
-- 写：

\echo '=== 练习 4：双终端 —— 复现不可重复读 / 幻读 / 写偏斜 ==='
-- 需求：开两个 psql 窗口，按答案剧本各敲一遍，记录"是阻塞还是报错、报什么错"。
-- 提示：PG 的 REPEATABLE READ 用快照而不是范围锁，所以连幻读一起挡了（比 SQL 标准强）。
--
-- 写：

\echo '=== 练习 5：死元组与 VACUUM ==='
-- 需求：从 pg_stat_user_tables 找出 shop 里 n_dead_tup 最多的表，解释死元组是谁造的；
--       再说清 VACUUM 能回收什么、不能回收什么。
-- 提示：回滚的 UPDATE 不留死元组；死元组只在"改/删并提交"之后才存在。
--
-- 写：

-- ============ 参考答案（先自己写，再看这里） ============
-- 【怎么用这一块】练习 1 是单会话事务，可以逐条执行；练习 4 的"双终端剧本"标了 A / B，
-- 要分别在两个 psql 窗口里敲，不能整段复制——lab_balance 是 TEMP 表，换一个会话就看不见了。
-- 判断标准不是"复制粘贴能跑"，而是你能照着剧本自己复现出那个现象。
-- 练习 1：
-- BEGIN; SELECT product_id, price FROM shop.products WHERE product_id IN (1,2,3) ORDER BY 1;
-- UPDATE shop.products SET price = price * 2 WHERE product_id IN (1,2,3);
-- SAVEPOINT sp1;                                     -- 锚点：之后的语句可以单独撤销
-- UPDATE shop.products SET price = price + 100 WHERE product_id = 1;
-- ROLLBACK TO SAVEPOINT sp1;                         -- 只撤销上一条，事务仍然活着
-- SELECT product_id, price FROM shop.products WHERE product_id IN (1,2,3) ORDER BY 1;  -- 仍是 2 倍价
-- ROLLBACK;                                          -- 整体落空（生产上这里才是 COMMIT）
-- SELECT product_id, price FROM shop.products WHERE product_id IN (1,2,3) ORDER BY 1;  -- 回原价

-- 练习 2：
-- SHOW transaction_isolation;                        -- 默认 read committed
-- BEGIN; SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;   -- 只影响本事务，必须是第一条语句
-- SHOW transaction_isolation;                        -- repeatable read
-- SELECT count(*) FROM shop.orders; COMMIT;          -- 事务快照在这一刻定格
-- SET SESSION CHARACTERISTICS AS TRANSACTION ISOLATION LEVEL REPEATABLE READ;
-- RESET default_transaction_isolation;               -- 还原，别忘了
-- 挡得住什么（PG 的 RR 比 SQL 标准强）：
--   read committed  : 不可重复读 不挡 · 幻读 不挡 · 写偏斜 不挡
--   repeatable read : 不可重复读 挡 · 幻读 挡（靠快照，不是范围锁）· 写偏斜 不挡
--   serializable    : 三类全挡（SSI），冲突报 40001，应用必须重试整个事务
-- 陷阱：BEGIN; SELECT ...; SET TRANSACTION ...; 会报 "must be called before any query"。

-- 练习 3：
-- SELECT ctid, xmin, xmax, product_id, price FROM shop.products WHERE product_id = 1;
--   -- xmin = 插入这条版本的事务号；xmax = 0 表示还没有事务删/改过它
-- BEGIN; UPDATE shop.products SET price = price + 1 WHERE product_id = 1;
-- SELECT txid_current();                             -- 与下面新版本的 xmin 相同
-- SELECT ctid, xmin, xmax, product_id, price FROM shop.products WHERE product_id = 1;
--   -- ctid 变了（版本落在新位置）、xmin = 本事务号、xmax = 0；旧版本对本事务已不可见
-- ROLLBACK;   -- xmax 那笔"删除标记"作废，旧版本回来
-- SELECT ctid, xmin, xmax FROM shop.products WHERE product_id = 1;   -- ctid 与最初一致
-- SELECT pg_current_snapshot();                      -- xmin:xmax:活跃事务列表（本事务的快照）

-- 练习 4：双终端剧本，A/B 各一个窗口照着敲（别整段取消注释）
-- ① 不可重复读：read committed 不挡，repeatable read 挡
-- A: BEGIN; A: SELECT count(*) FROM shop.orders WHERE status = 'pending';   -- 记作 n1
-- B: UPDATE shop.orders SET status = 'paid' WHERE order_id = (SELECT min(order_id) FROM shop.orders WHERE status = 'pending'); B: COMMIT;
-- A: SELECT count(*) FROM shop.orders WHERE status = 'pending';    -- 变了（同一事务两个结果）
-- A: ROLLBACK;
--    A 换成 BEGIN ISOLATION LEVEL REPEATABLE READ; 再走一遍：第二次仍是 n1；但 A 若 UPDATE 那行
--    会报 40001（快照里该行已过期）—— 这就是 PG 用快照 + 冲突检测换掉范围锁的代价。
-- ② 幻读：PG 的 repeatable read 也挡得住
-- A: BEGIN ISOLATION LEVEL REPEATABLE READ;
-- A: SELECT count(*) FROM shop.events WHERE kind = 'purchase';     -- m1
-- B: INSERT INTO shop.events (tenant_id, customer_id, kind, occurred_at) VALUES (1, NULL, 'purchase', now()); B: COMMIT;   -- B 不阻塞，A 的快照不含这行
-- A: SELECT count(*) FROM shop.events WHERE kind = 'purchase';     -- 仍是 m1；A: COMMIT;
-- ③ 写偏斜：repeatable read 挡不住，serializable 才挡
-- 任一终端：CREATE TEMP TABLE lab_balance (name text PRIMARY KEY, amount int CHECK (amount >= 0));
-- 任一终端：INSERT INTO lab_balance VALUES ('alice', 60), ('bob', 60);   -- 不变量：合计 >= 100
-- A: BEGIN ISOLATION LEVEL REPEATABLE READ;   B: BEGIN ISOLATION LEVEL REPEATABLE READ;
-- A: SELECT sum(amount) FROM lab_balance;     B: SELECT sum(amount) FROM lab_balance;   -- 都读到 120
-- A: UPDATE lab_balance SET amount = amount - 60 WHERE name = 'alice'; A: COMMIT;
-- B: UPDATE lab_balance SET amount = amount - 60 WHERE name = 'bob';   B: COMMIT;   -- 两边都成功
-- SELECT sum(amount) FROM lab_balance;        -- 0：不变量被破坏，而谁都没看到对方
--   为什么 RR 挡不住：两人写不同的行，没有行锁冲突，快照又说"世界没变"；换 SERIALIZABLE 重跑，
--   后提交者报 40001。跨行不变量 -> SERIALIZABLE + 重试，或显式 SELECT ... FOR UPDATE（见 W06）。

-- 练习 5：
-- SELECT relname, n_live_tup, n_dead_tup, n_tup_upd, last_vacuum FROM pg_stat_user_tables
--  WHERE schemaname = 'shop' ORDER BY n_dead_tup DESC LIMIT 6;
--   -- products 上通常非 0（seed 里全表 UPDATE ... SET cost 的遗产），被 autovacuum 清掉就是 0
-- BEGIN; UPDATE shop.products SET cost = cost WHERE product_id <= 10; COMMIT;  -- 必须提交才留死元组
-- SELECT n_dead_tup FROM pg_stat_user_tables WHERE relname = 'products';       -- 增加约 10
-- VACUUM (VERBOSE, ANALYZE) shop.products;   -- 回收死元组空间；不能写在事务块里
--   -- VACUUM 不缩小文件（要缩小用 VACUUM FULL / pg_repack，代价是 ACCESS EXCLUSIVE 锁）；
--   -- 统计异步汇总，刚提交就查可能没更新：等一秒或 SELECT pg_stat_force_next_flush();
