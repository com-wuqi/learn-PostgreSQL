-- =====================================================================
-- labs/w09_types_json.sql · W9 特色类型：jsonb / 数组 / range / 全文检索
-- ---------------------------------------------------------------------
-- 学习目标：
--   1. 用 jsonb 操作符（-> ->> @> ?）和 jsonb_path_query 把 JSON 里的字段查出来
--   2. 给 jsonb 建 GIN 索引，用 jsonb_agg / jsonb_array_elements 做"聚合 → 展开"
--   3. 会用数组（ANY / unnest / array_agg）、range 重叠（&&）、全文检索、生成列、UPSERT
--
-- 运行：psql -v ON_ERROR_STOP=1 -f labs/w09_types_json.sql
-- 预计时长：50–70 分钟（首次会构建一个 GIN 索引）
-- 说明：准备段给 shop.products 加一个生成列 attr_color 和几个 idx_lab_* 索引，
--       全是 IF NOT EXISTS，可反复执行；参考答案是行注释，删掉行首 "-- " 即可执行。
-- =====================================================================

\set ON_ERROR_STOP on

-- ---------- 准备：索引 / 生成列 / UPSERT 沙盘（幂等，可重复执行） ----------
CREATE INDEX IF NOT EXISTS idx_lab_products_attrs_gin ON shop.products USING gin (attributes);
CREATE INDEX IF NOT EXISTS idx_lab_reservations_during_gist ON shop.reservations USING gist (during);
ALTER TABLE shop.products ADD COLUMN IF NOT EXISTS attr_color text
    GENERATED ALWAYS AS (attributes ->> 'color') STORED;
CREATE INDEX IF NOT EXISTS idx_lab_products_attr_color
    ON shop.products (attr_color) WHERE attr_color IS NOT NULL;
CREATE TEMP TABLE IF NOT EXISTS lab_daily_stock (
    product_id int PRIMARY KEY, on_hand int NOT NULL,
    checked_at timestamptz NOT NULL DEFAULT now());
-- 生产提示：大表建索引要用 CREATE INDEX CONCURRENTLY，否则 ACCESS EXCLUSIVE 会卡死写入。

\echo '=== 练习 1：jsonb 取值与路径查询 ==='
-- 需求：取 attributes 里有 color 的前 5 个商品，同一列分别输出 jsonb 和 text 两种形态；再用 jsonb_path_query 按 weight_g 过滤。
-- 提示：-> 保留 jsonb（可继续嵌套取值），->> 转成 text（能比较、能 GROUP BY）。

\echo '=== 练习 2：jsonb 包含 / 键存在 + GIN 索引 ==='
-- 需求：统计"color=black 且 brand=acme"和"有 material 键"的商品数，并让 EXPLAIN 显示出 GIN 索引被用上。
-- 提示：@> 是走索引的主力；2000 行的表 planner 会优先 Seq Scan，可临时关掉它再看。

\echo '=== 练习 3：jsonb_agg 聚合与 jsonb_array_elements 展开 ==='
-- 需求：把 order_id 为 1..3 的明细聚成 jsonb 数组，再把数组拆回一行一条明细。
-- 提示：聚合一侧用 ORDER BY 固定顺序；展开一侧写 LATERAL jsonb_array_elements(x.items) AS li(item)。

\echo '=== 练习 4：数组与 range 重叠 ==='
-- 需求：用 ANY 筛多个分类、array_agg 汇总每租户分类；查未来 7 天有预占的商品，并证明 EXCLUDE 拦得住重复预占。
-- 提示：ANY 是语法不是函数（= ANY(数组) 等价于 IN）；&& 是区间重叠，预占表上的 gist 索引就是给它用的。

\echo '=== 练习 5：全文检索 + 生成列 + UPSERT ==='
-- 需求：用 english 配置验证词干还原并检索排序；读生成列 attr_color；对 lab_daily_stock 跑两次幂等 upsert。
-- 提示：中文别用内置分词（要 zhparser / pg_jieba）；生成列不能写入，UPSERT 里用 EXCLUDED 引用新值。

-- ============ 参考答案（先自己写，再看这里） ============

-- 练习 1：
-- -- 1a -> 保留 jsonb，->> 出 text；? 判断顶层键是否存在
-- SELECT product_id, attributes -> 'color' AS color_jsonb, attributes ->> 'color' AS color_text
-- FROM shop.products WHERE attributes ? 'color' ORDER BY product_id LIMIT 5;
-- -- 1b jsonb_path_query 把成员展开成行，过滤表达式写进 jsonpath 更直观
-- SELECT product_id, jsonb_path_query(attributes, '$.weight_g') AS weight_g
-- FROM shop.products
-- WHERE jsonb_path_exists(attributes, '$ ? (@.weight_g > 4000)')
-- ORDER BY product_id LIMIT 5;

-- 练习 2：
-- -- 2a @> 判断"左边是否包含右边这个结构"，是 jsonb 上最该走索引的写法
-- SELECT count(*) AS black_acme FROM shop.products WHERE attributes @> '{"color":"black","brand":"acme"}';
-- -- 2b ? 只判断键存在；默认 jsonb_ops 索引支持 ?，更小的 jsonb_path_ops 只支持 @>
-- SELECT count(*) AS has_material FROM shop.products WHERE attributes ? 'material';
-- -- 2c 让计划器用上 GIN：关掉 seqscan 只是为了让 2000 行的小表演示出来
-- BEGIN;
-- SET LOCAL enable_seqscan = off;
-- EXPLAIN (COSTS OFF) SELECT product_id FROM shop.products WHERE attributes @> '{"color":"black","brand":"acme"}';
-- ROLLBACK;

-- 练习 3：
-- -- 3a 聚合：把每单明细压成一个 jsonb 数组（API 返回订单详情就是这么做）
-- SELECT oi.order_id, jsonb_agg(jsonb_build_object('pid', oi.product_id, 'qty', oi.quantity)
--                  ORDER BY oi.line_no) AS items
-- FROM shop.order_items oi WHERE oi.order_id BETWEEN 1 AND 3
-- GROUP BY oi.order_id ORDER BY oi.order_id;
-- -- 3b 展开：jsonb 数组 → 行；给 LATERAL 的输出起列名 li(item)，避免 ->> 歧义
-- SELECT x.order_id, li.item ->> 'pid' AS pid, (li.item ->> 'qty')::int AS qty
-- FROM (SELECT order_id, jsonb_agg(jsonb_build_object('pid', product_id, 'qty', quantity)
--                                  ORDER BY line_no) AS items
--       FROM shop.order_items WHERE order_id BETWEEN 1 AND 3 GROUP BY order_id) x
-- CROSS JOIN LATERAL jsonb_array_elements(x.items) AS li(item) ORDER BY 1, 2;

-- 练习 4：
-- -- 4a = ANY(数组) 等价于 IN，但可以直接接驱动传进来的参数数组；unnest 把数组摊成行
-- SELECT count(*) FROM shop.products WHERE category_id = ANY (ARRAY[6,7,8]);
-- SELECT unnest(ARRAY['red','green','blue']) AS tag;
-- -- 4b array_agg：每个租户覆盖了哪些分类（DISTINCT 和 ORDER BY 一起写在聚合里）
-- SELECT tenant_id, array_agg(DISTINCT category_id ORDER BY category_id) AS cats, count(*) AS n
-- FROM shop.products GROUP BY tenant_id ORDER BY tenant_id;
-- -- 4c range 重叠：&& 就是"两个区间有交集"，EXCLUDE 用的是同一个操作符
-- SELECT count(*) FROM shop.reservations
-- WHERE during && tstzrange(now(), now() + interval '7 days');
-- -- 4d 证明约束真的拦得住重复预占：错误被就地捕获，脚本不会中断（SQLSTATE 23P01）
-- DO $$ BEGIN
--     INSERT INTO shop.reservations (product_id, qty, during)
--     VALUES (1, 1, tstzrange(now(), now() + interval '1 day'));
--     RAISE EXCEPTION 'EXCLUDE 失效：重叠预占被写进去了';
-- EXCEPTION WHEN exclusion_violation THEN
--     RAISE NOTICE '符合预期：EXCLUDE 拒绝了重叠预占';
-- END $$;

-- 练习 5：
-- -- 5a 英文分词会做词干还原（foxes→fox、running→run），the/are 是停用词
-- SELECT to_tsvector('english', 'The quick brown foxes are running') AS vec,
--        to_tsvector('english', 'The quick brown foxes are running') @@ to_tsquery('english', 'fox & run') AS hit;
-- -- 5b 真实数据上检索 + ts_rank 排序。中文必须装 zhparser / pg_jieba：
-- --    内置 english/simple 按标点切，"智能手机保护壳"整串是一个 token，搜"手机"匹配不到。
-- WITH q AS (SELECT websearch_to_tsquery('english', 'steel OR cotton') AS tsq)
-- SELECT p.product_id, p.attributes ->> 'material' AS material,
--        ts_rank(to_tsvector('english', coalesce(p.attributes ->> 'material', '')), q.tsq) AS rank
-- FROM shop.products p, q
-- WHERE to_tsvector('english', coalesce(p.attributes ->> 'material', '')) @@ q.tsq
-- ORDER BY rank DESC, p.product_id LIMIT 5;
-- -- 5c 生成列：把 jsonb 热字段固化成列，写入时自动算；INSERT 时不能给它赋值，否则报
-- --    "cannot insert a non-DEFAULT value into column attr_color"
-- SELECT product_id, attributes ->> 'color' AS from_jsonb, attr_color AS from_column
-- FROM shop.products WHERE product_id <= 5 ORDER BY product_id;
-- -- 5d UPSERT：整段跑两遍 —— 第一遍插入、第二遍走 DO UPDATE，行数永远是 2（幂等）。
-- --    沙盘表 lab_daily_stock 由顶部准备段创建；真实表把表名换成 shop.inventory 即可（本文件不执行，避免改库存数据）。
-- INSERT INTO lab_daily_stock (product_id, on_hand) VALUES (1, 120), (2, 60)
-- ON CONFLICT (product_id) DO UPDATE SET on_hand = EXCLUDED.on_hand, checked_at = now();
-- SELECT count(*) AS rows_in_lab FROM lab_daily_stock;
-- -- INSERT INTO shop.inventory (product_id, on_hand) VALUES (1, 120)
-- -- ON CONFLICT (product_id) DO UPDATE SET on_hand = EXCLUDED.on_hand, updated_at = now();

-- -- 清理（可选，练完想回到基线再执行）：
-- -- DROP INDEX IF EXISTS shop.idx_lab_products_attrs_gin, shop.idx_lab_products_attr_color, shop.idx_lab_reservations_during_gist;
-- -- ALTER TABLE shop.products DROP COLUMN IF EXISTS attr_color;
