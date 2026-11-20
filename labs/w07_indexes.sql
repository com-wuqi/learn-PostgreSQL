-- =====================================================================
-- W07 · 索引实战：B-tree / 复合 / 部分 / 表达式 / INCLUDE / GIN / BRIN（PG18 / shop）
-- ---------------------------------------------------------------------
-- 学习目标：
--   1. 会用 EXPLAIN 对比"建索引前/后"，并解释"明明有索引却没走"的三个常见原因
--   2. 会设计复合索引（最左前缀）、部分索引、表达式索引、INCLUDE 覆盖索引
--   3. 知道 jsonb 该配 GIN、时序列该不该上 BRIN，能用 pg_relation_size / pg_stats 拿证据
-- 运行：psql -v ON_ERROR_STOP=1 -f labs/w07_indexes.sql
-- 预计：60 分钟（首次建索引约 10-30 秒）
-- 说明：答案是 "-- " 注释，按题号顺序取消行首注释执行（先跑"建索引前"的 EXPLAIN，再建，再跑一次）；
--       本文件建的索引全部以 idx_lab_ 开头，末尾附一条清理用的 DROP INDEX。
-- =====================================================================

\set ON_ERROR_STOP on
\pset pager off

\echo '=== 热身：先看清 events / orders 现有索引和体积（这就是"建索引前"基线） ==='
SELECT c.relname AS index_name, pg_size_pretty(pg_relation_size(c.oid)) AS size
FROM pg_index i
JOIN pg_class c ON c.oid = i.indexrelid
JOIN pg_class t ON t.oid = i.indrelid
WHERE t.relnamespace = 'shop'::regnamespace AND t.relname IN ('events', 'orders')
ORDER BY t.relname, pg_relation_size(c.oid) DESC;

\echo '=== 练习 1：建索引前 / 后 —— events.kind、orders.status、customers.country ==='
-- 需求：这三列各跑一次 EXPLAIN (ANALYZE, BUFFERS)，建索引后再跑一次，解释哪个"建了也没变快"。
-- 提示：索引能不能用，取决于"这次要读的行占全表多大比例"，不是"有没有建索引"。
-- 写：

\echo '=== 练习 2：复合索引的最左前缀 + 部分索引 ==='
-- 需求：建 (tenant_id, kind) 复合索引，用"两列都带 / 只带前导列 / 只带第二列"分别 EXPLAIN。
-- 提示：等值列在前、范围列在后；部分索引要求规划器能从 WHERE 里"证明"那个条件。
-- 写：

\echo '=== 练习 3：表达式索引 lower(email) + INCLUDE 覆盖索引 ==='
-- 需求：建 lower(email) 索引，对比 lower(email)=... 与 email=...；再让 Index Only Scan 出现并解释。
-- 提示：Index Only Scan 要成立，列全在索引里 + 页面 all-visible（也就是 VACUUM 过）。
-- 写：

\echo '=== 练习 4：jsonb 的 GIN 索引 + occurred_at 的 BRIN vs B-tree ==='
-- 需求：给 payload 建 GIN 跑 @> 查询；给 occurred_at 同时建 B-tree 和 BRIN，比大小、比计划。
-- 提示：BRIN 的前提是物理顺序 ≈ 列顺序，先查 pg_stats.correlation 再下结论。
-- 写：

-- ============ 参考答案（先自己写，再看这里） ============
-- 练习 1：
-- ① events.kind（500k 行）：先看没有索引的样子
-- EXPLAIN (ANALYZE, BUFFERS) SELECT count(*) FROM shop.events WHERE kind = 'purchase';
--   -> Seq Scan，Rows Removed by Filter 几十万；建索引后这个数字消失，才是"真起了作用"
-- CREATE INDEX IF NOT EXISTS idx_lab_events_kind ON shop.events (kind);
-- EXPLAIN (ANALYZE, BUFFERS) SELECT count(*) FROM shop.events WHERE kind = 'purchase';
--   -> Bitmap Index Scan + Bitmap Heap Scan（命中率低时也可能 Index Scan）
-- ② orders.status（12 万行只有 6 个值，选择性太低）
-- EXPLAIN (ANALYZE, BUFFERS) SELECT count(*) FROM shop.orders WHERE status = 'paid';
-- CREATE INDEX IF NOT EXISTS idx_lab_orders_status ON shop.orders (status);
-- EXPLAIN (ANALYZE, BUFFERS) SELECT count(*) FROM shop.orders WHERE status = 'paid';
--   很可能仍是 Seq Scan：先读索引页再回表，行一多就比顺序扫全表贵 -> 该换部分索引（练习 2）
-- ③ customers.country（2 万行，8 个值 + 5% NULL，同样低选择性）
-- EXPLAIN (ANALYZE, BUFFERS) SELECT count(*) FROM shop.customers WHERE country = 'JP';
-- CREATE INDEX IF NOT EXISTS idx_lab_customers_country ON shop.customers (country);
-- EXPLAIN (ANALYZE, BUFFERS) SELECT count(*) FROM shop.customers WHERE country = 'JP';
-- 结论：索引对"等值/范围 + 低命中率"最划算；"建了索引却没用上"经常是正确行为。
-- 建完索引不用重跑 ANALYZE（统计信息没变）；但数据变动超过 10% 时要 ANALYZE。

-- 练习 2：
-- CREATE INDEX IF NOT EXISTS idx_lab_events_tenant_kind ON shop.events (tenant_id, kind);
-- EXPLAIN (ANALYZE, BUFFERS) SELECT count(*) FROM shop.events WHERE tenant_id = 1 AND kind = 'purchase';
--   两列都进 Index Cond：索引里的连续区间，最理想
-- EXPLAIN (ANALYZE, BUFFERS) SELECT count(*) FROM shop.events WHERE tenant_id = 1;
--   只用前导列，照样能用（这就是"最左前缀"）
-- EXPLAIN (ANALYZE, BUFFERS) SELECT count(*) FROM shop.events WHERE kind = 'purchase';
--   只有第二列 -> 通常退回 Seq Scan（PG18 的 skip scan 在前导列基数极低时可能救回来，别指望）
-- 口诀：等值在前、范围在后；区分度高的放前面；ORDER BY 的列接在后面才能免 Sort。
-- CREATE INDEX IF NOT EXISTS idx_lab_orders_pending ON shop.orders (ordered_at) WHERE status = 'pending';
-- EXPLAIN (ANALYZE, BUFFERS) SELECT count(*) FROM shop.orders
--  WHERE status = 'pending' AND ordered_at > now() - interval '7 days';
--   规划器必须能从 WHERE 里"证明" status = 'pending'；写成 IN (...) 或 status = $1 就用不上。

-- 练习 3：
-- CREATE INDEX IF NOT EXISTS idx_lab_customers_lower_email ON shop.customers (lower(email));
-- EXPLAIN (ANALYZE, BUFFERS) SELECT customer_id FROM shop.customers WHERE lower(email) = 'user42@acme.example';
--   -> Index Scan using idx_lab_customers_lower_email
-- EXPLAIN (ANALYZE, BUFFERS) SELECT customer_id FROM shop.customers WHERE email = 'user42@acme.example';
--   -> 用不上（表达式不匹配），只剩 (tenant_id, email) 唯一索引且缺前导列；
--   CHECK (email = lower(email)) 也救不了 —— 规划器不会拿 CHECK 去重写 WHERE。
-- CREATE INDEX IF NOT EXISTS idx_lab_events_kind_cover ON shop.events (kind) INCLUDE (customer_id);
-- EXPLAIN (ANALYZE, BUFFERS) SELECT customer_id FROM shop.events WHERE kind = 'purchase';
--   Index Only Scan 可能出现，但先看 Heap Fetches：seed 后没 VACUUM，可见性映射是空的，
--   仍要逐行回表判断可见性，Heap Fetches 接近输出行数。
-- VACUUM (ANALYZE) shop.events;    -- 再跑一次 EXPLAIN，Heap Fetches 才会掉到 0 附近
-- 三条件：列全在索引里（含 INCLUDE）+ 过滤能用索引判断 + 页面 all-visible。

-- 练习 4：
-- CREATE INDEX IF NOT EXISTS idx_lab_events_payload_gin ON shop.events USING gin (payload jsonb_path_ops);
-- EXPLAIN (ANALYZE, BUFFERS) SELECT count(*) FROM shop.events WHERE payload @> '{"utm":"campaign-3"}';
--   -> Bitmap Index Scan + Bitmap Heap Scan。GIN 服务的是 @> 包含 / ? 键存在这类操作符
--   jsonb_path_ops 比默认 jsonb_ops 更小更快，但只保 @>（不支持 ? / ?| / ?&），够用就选它
--   反例：(payload->>'tenant_id')::int = 3 这种"取出来再转换"的写法 GIN 完全用不上
-- CREATE INDEX IF NOT EXISTS idx_lab_events_occurred_btree ON shop.events (occurred_at);
-- CREATE INDEX IF NOT EXISTS idx_lab_events_occurred_brin ON shop.events USING brin (occurred_at)
--     WITH (pages_per_range = 32);
-- SELECT c.relname AS index_name, pg_size_pretty(pg_relation_size(c.oid)) AS size
-- FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid JOIN pg_class t ON t.oid = i.indrelid
-- WHERE t.relnamespace = 'shop'::regnamespace AND t.relname = 'events'
-- ORDER BY pg_relation_size(c.oid) DESC;
--   B-tree 几 MB，BRIN 只有几十 KB —— 差两个数量级（每 32 页只存一对 min/max）
-- SELECT attname, correlation FROM pg_stats
--  WHERE schemaname = 'shop' AND tablename = 'events' AND attname = 'occurred_at';
-- 陷阱（本库正好踩中）：occurred_at 随机生成、按插入顺序落盘，物理顺序 ≠ 时间顺序，
--   correlation 接近 0，每个 BRIN 区间都横跨整个时间域 -> BRIN 退化成全表扫描。
--   这正是 BRIN 只适合 append-only 时序表（按时间顺序写入）的证据。
-- EXPLAIN (ANALYZE, BUFFERS) SELECT count(*) FROM shop.events WHERE occurred_at >= now() - interval '1 day';
-- "最近 N 条"（ORDER BY ... LIMIT）这类查询 B-tree 永远更稳：BRIN 不能免排序。

-- ============ 清理（练完再执行这条，别和上面的 CREATE 一起跑） ============
-- DROP INDEX IF EXISTS shop.idx_lab_events_kind, shop.idx_lab_orders_status,
--        shop.idx_lab_customers_country, shop.idx_lab_events_tenant_kind,
--        shop.idx_lab_orders_pending, shop.idx_lab_customers_lower_email,
--        shop.idx_lab_events_kind_cover, shop.idx_lab_events_payload_gin,
--        shop.idx_lab_events_occurred_btree, shop.idx_lab_events_occurred_brin;
