-- =====================================================================
-- W08 · 执行计划与调优（PostgreSQL 18 / schema: shop）
-- ---------------------------------------------------------------------
-- 学习目标：
--   1. 会逐行读 EXPLAIN (ANALYZE, BUFFERS)：估算 vs 实测、loops、Rows Removed、Heap Fetches、Sort
--   2. 能说出 Seq / Index / Bitmap 各自被选中的条件，并用 keyset 分页替掉深 OFFSET
--   3. 能识别索引失效（列上 cast / 类型不匹配）、N+1 的 SQL 形态，会用 pg_stat_statements 找慢查询
-- 运行：psql -v ON_ERROR_STOP=1 -f labs/w08_explain_tuning.sql
-- 预计：60 分钟
-- 说明：答案是 "-- " 注释，取消行首注释执行；全文只读，唯一 DDL 是练习 2 的索引（末尾 DROP）。
-- =====================================================================

\set ON_ERROR_STOP on
\pset pager off

\echo '=== 热身：读计划前先确认这几个前提（只读） ==='
SELECT current_setting('server_version') AS ver, current_setting('work_mem') AS work_mem,
       current_setting('random_page_cost') AS rpc;

\echo '=== 练习 1：逐行读计划 + 三种扫描的触发条件 ==='
-- 需求：对"单行主键查询 / 全表聚合 / 中低选择性范围"各跑一次 EXPLAIN (ANALYZE, BUFFERS)，逐项解释。
-- 提示：从最内层缩进往外读；带 loops=N 的行，总行数要乘 N。

\echo '=== 练习 2：深分页 —— OFFSET 119980 vs keyset ==='
-- 需求：每页 20 条的第 6000 页，分别用 OFFSET 和 keyset（元组比较）写出来，比时间与 Buffers。
-- 提示：(ordered_at, order_id) 必须和 ORDER BY 同序，索引列顺序也要一致。

\echo '=== 练习 3：索引失效的三种写法（列上 cast / 类型不匹配 / 前缀通配） ==='
-- 需求：让 order_id 的 pkey 用不上，再写出 text 列与 int 比较时的正确处理方式。
-- 提示：等式/范围比较的左边必须是"裸列"。

\echo '=== 练习 4：N+1 的 SQL 等价形态 —— 逐行子查询 vs JOIN LATERAL ==='
-- 需求：先写"外层 20 行、每行再跑一次子查询"的版本，在计划里找 loops=20；再用 JOIN 改写。
-- 提示：计划里的 SubPlan + loops=N 就是 N+1；LATERAL 也是 N 次，但每次只取索引上的几行。

\echo '=== 练习 5：慢查询改写 —— 每租户近 30 天单量与 GMV ==='
-- 需求：下面这个"两个相关子查询"的慢 SQL 有 3 个病因，找出来并改写成一趟扫描。
-- 提示：date_trunc('day', col) 把列包起来了 -> 不可 sarg；同一份数据被扫了两遍。

-- ============ 参考答案（先自己写，再看这里） ============
-- 练习 1：
-- 读计划八条：① 从最内层缩进往外读 ② cost/rows/width 是估算，actual/loops 是实测
-- ③ loops=N 的行总行数 = rows × N ④ 估算与实测 rows 差 10 倍 -> 先 ANALYZE ⑤ hit=缓存块 / read=磁盘块
-- ⑥ Rows Removed by Filter 大 = 该建索引 ⑦ external merge Disk -> 排序溢写，调 work_mem
-- ⑧ Heap Fetches 大 = Index Only Scan 其实回表了（可见性映射没准备好）
-- EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM shop.products WHERE product_id = 42;
--   Index Scan using products_pkey，Buffers 只有两三个块：等值命中单行，最理想
-- EXPLAIN (ANALYZE, BUFFERS) SELECT count(*) FROM shop.events;
--   Aggregate + Seq Scan：读全部 500k 行；顺序 I/O 便宜，索引在这里反而更贵
-- EXPLAIN (ANALYZE, BUFFERS) SELECT count(*) FROM shop.events WHERE customer_id BETWEEN 1000 AND 3000;
--   Bitmap Index Scan（events_customer_idx 是部分索引，谓词隐含 NOT NULL 才可用）+ Bitmap Heap Scan
-- 触发条件：Seq=命中率高/表小/无索引；Index=命中少且要顺序；Bitmap=中低命中但回表多（按页攒位图再批量回表，随机 I/O 变顺序 I/O）；命中率再高（约 >10%）就退化成 Seq Scan。

-- 练习 2：
-- CREATE INDEX IF NOT EXISTS idx_lab_orders_ordered_at_id ON shop.orders (ordered_at DESC, order_id DESC);
-- EXPLAIN (ANALYZE, BUFFERS) SELECT order_id, ordered_at FROM shop.orders
-- ORDER BY ordered_at DESC, order_id DESC LIMIT 20 OFFSET 119980;
-- 深 OFFSET 的真相：executor 逐行生成并丢弃前 119980 行（每行都要走索引项 + 回表取列），工作量
-- 一点没省 —— 慢不是"排序慢"，而是"被丢弃的行也要真读"；offset 再大，规划器还可能干脆改成
-- Seq Scan + Sort 再砍前 N 行，那时连索引都白建。
-- keyset：把"上一页最后一行"的 (ordered_at, order_id) 当成参数传回来，不再数偏移量。
-- 这里用 CTE 把那个边界行取出来，方便单跑；真实后端是前端/服务端传参，SQL 里是 $1、$2。
-- EXPLAIN (ANALYZE, BUFFERS)
-- WITH cursor_row AS (
--     SELECT ordered_at, order_id FROM shop.orders
--     ORDER BY ordered_at DESC, order_id DESC
--     LIMIT 1 OFFSET 119980
-- )
-- SELECT o.order_id, o.ordered_at
-- FROM shop.orders o CROSS JOIN cursor_row c
-- WHERE (o.ordered_at, o.order_id) < (c.ordered_at, c.order_id)
-- ORDER BY o.ordered_at DESC, o.order_id DESC
-- LIMIT 20;
--   Index Scan，Buffers 个位数，耗时与页码无关（O(1) 而不是 O(offset)）
-- 三个要点：① 必须元组比较，只写 ordered_at < x 会漏掉同一时间戳的其它行 ② 索引列顺序必须与 ORDER BY 一致，否则仍要 Sort ③ keyset 只能上/下一页，跳页做不到
-- DROP INDEX IF EXISTS shop.idx_lab_orders_ordered_at_id;   -- 练完删掉，保持库干净

-- 练习 3：
-- EXPLAIN (ANALYZE, BUFFERS) SELECT order_id, status FROM shop.orders WHERE order_id::text = '119999';
--   Seq Scan + Rows Removed by Filter: 119999 —— cast 加在列上，pkey 彻底作废
-- EXPLAIN (ANALYZE, BUFFERS) SELECT order_id, status FROM shop.orders WHERE order_id = 119999;
--   Index Scan using orders_pkey
-- 反例（别执行，必报错）：WHERE sku = 12345（text 列 vs int）-> 42883；attributes->>'weight_g' = 500 同理
-- EXPLAIN (ANALYZE, BUFFERS) SELECT product_id FROM shop.products WHERE (attributes->>'weight_g')::int = 500;
--   能跑，但那是表达式不是裸列，没建表达式索引 -> 用不上索引
-- EXPLAIN (ANALYZE, BUFFERS) SELECT customer_id FROM shop.customers WHERE email LIKE '%@acme.example';
--   Seq Scan。'abc%' 理论可用，'%abc%' 一定不行；默认 collation 下"前缀%"也未必生效，要用 text_pattern_ops 或 COLLATE "C" 的索引 —— 比较左边必须是裸列。

-- 练习 4：
-- EXPLAIN (ANALYZE, BUFFERS) SELECT c.customer_id, c.email,
--        (SELECT count(*) FROM shop.orders o WHERE o.customer_id = c.customer_id) AS order_cnt
-- FROM shop.customers c ORDER BY c.customer_id LIMIT 20;   -- SubPlan + loops=20 = N+1 的指纹
-- EXPLAIN (ANALYZE, BUFFERS) SELECT c.customer_id, c.email, count(o.order_id) AS order_cnt
-- FROM shop.customers c LEFT JOIN shop.orders o ON o.customer_id = c.customer_id
-- WHERE c.customer_id <= 20 GROUP BY c.customer_id, c.email;   -- Hash Left Join + HashAggregate
-- EXPLAIN (ANALYZE, BUFFERS) SELECT c.customer_id, x.order_id, x.ordered_at FROM shop.customers c
-- CROSS JOIN LATERAL (SELECT o.order_id, o.ordered_at FROM shop.orders o
--                     WHERE o.customer_id = c.customer_id
--                     ORDER BY o.ordered_at DESC LIMIT 3) x
-- WHERE c.customer_id <= 20 ORDER BY c.customer_id, x.ordered_at DESC;
--   Nested Loop + 内层 Index Scan（orders_customer_ordered_idx，loops=20）
-- N+1 不是原罪，"每次都是全表扫描"才是：LATERAL 的 N 次 = 索引上 3 行，子查询的 N 次 = 全表聚合。
-- pg_stat_statements 的正确顺序（顺序错了就白折腾）：
--   1) DBA 改 postgresql.conf：shared_preload_libraries = 'pg_stat_statements'，重启集群
--   2) DBA 执行：sudo -u postgres psql -d pglearn -c "CREATE EXTENSION IF NOT EXISTS pg_stat_statements"
--   3) learn 身份再跑下面这条查询。扩展没装好时会报 42P01（relation does not exist），属预期，
--      不是你 SQL 写错了 —— 先回去把 1)、2) 做完。
-- SELECT calls, round(total_exec_time::numeric,1) AS total_ms, round(mean_exec_time::numeric,2) AS mean_ms,
--        rows, left(query, 60) AS q FROM pg_stat_statements ORDER BY total_exec_time DESC LIMIT 10;
--   calls 高 + mean_ms 低 -> 高频小查询（N+1 的味道）；total_ms 高 -> 优先优化它。

-- 练习 5：
-- 慢 SQL：每个租户近 30 天的单量与 GMV（两个相关子查询）
-- EXPLAIN (ANALYZE, BUFFERS) SELECT t.slug,
--        (SELECT count(*) FROM shop.orders o WHERE o.tenant_id = t.tenant_id
--          AND date_trunc('day', o.ordered_at) >= current_date - 30) AS orders_30d,
--        (SELECT sum(oi.quantity * oi.unit_price - oi.discount) FROM shop.order_items oi
--          JOIN shop.orders o2 ON o2.order_id = oi.order_id
--         WHERE o2.tenant_id = t.tenant_id AND o2.ordered_at >= now() - interval '30 days') AS gmv_30d
-- FROM shop.tenants t ORDER BY 1;
-- 三个病因：① date_trunc('day', col) 包住列 -> 不可 sarg ② orders 被扫两次（count、sum 各一遍）
--   ③ orders 上没有 (tenant_id, ordered_at) 索引，只能全表 + 过滤
-- EXPLAIN (ANALYZE, BUFFERS) SELECT t.slug, count(DISTINCT o.order_id) AS orders_30d,
--        sum(oi.quantity * oi.unit_price - oi.discount) AS gmv_30d
-- FROM shop.tenants t
-- JOIN shop.orders o ON o.tenant_id = t.tenant_id AND o.ordered_at >= now() - interval '30 days'
-- LEFT JOIN shop.order_items oi ON oi.order_id = o.order_id
-- GROUP BY t.slug;   -- 一趟扫描两个指标；再配 CREATE INDEX CONCURRENTLY ... (tenant_id, ordered_at)
-- 更深一层：先按 order_id 聚合明细再 JOIN orders，避免 orders × items 中间行膨胀；
--   验收只看 actual time 与 Buffers 的变化，别用"感觉快了"。
