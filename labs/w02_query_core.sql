-- =====================================================================
-- W02 · 查询核心：WHERE / JOIN / NULL / 聚合（PostgreSQL 18 / schema: shop）
-- ---------------------------------------------------------------------
-- 学习目标：
--   1. 写出能走索引的 WHERE，并用 ORDER BY + LIMIT 做稳定分页
--   2. 讲清 NULL 三值逻辑：= NULL 永不成立，COUNT(*) 与 COUNT(col) 不同
--   3. 五种 JOIN 各写一遍（识别 LEFT JOIN 被 WHERE 打成 INNER），并用 GROUP BY + HAVING 分组
--
-- 运行：psql -v ON_ERROR_STOP=1 -f labs/w02_query_core.sql
-- 预计：35 分钟
-- 数据：customers 20000（country 约 5% 为 NULL）、orders 120000、
--       payments 约 14 万（一单可能多笔：首笔失败后会补一笔成功）
-- 说明：答案全部用 "-- " 包住；删掉行首注释即可逐题执行。
-- =====================================================================

\echo '=== 练习 1：WHERE + ORDER BY + LIMIT，以及稳定分页 ==='
-- 需求：取最近 10 笔订单；再用 keyset（游标）方式取"排在某个位置之后"的 10 笔。
-- 提示：只按 ordered_at 排序时同秒行顺序不定，分页会重复或漏行——加唯一列当
--       tie-breaker；OFFSET 100000 要先扫过 10 万行，keyset 用行值比较定位。
--
-- 写：

\echo '=== 练习 2：NULL 的三值逻辑 ==='
-- 需求：统计总数、无 country 的行、country='US'、country<>'US'、
--       IS DISTINCT FROM 'US'，并指出哪两个数相加等于总数。
-- 提示：NULL 参与比较的结果是 UNKNOWN，WHERE 只放行 TRUE；IS DISTINCT FROM
--       把 NULL 当成一个普通值比（NULL 与 'US' 不同，结果为 true）。
--
-- 写：

\echo '=== 练习 3：五种 JOIN 与 LEFT JOIN 的 WHERE 陷阱 ==='
-- 需求：INNER 数有订单的客户；LEFT 找没下过单的客户；对比 WHERE o.status 和
--       ON o.status 两种写法；再写 RIGHT、FULL、CROSS JOIN LATERAL。
-- 提示：LEFT JOIN 后 WHERE 里引用右表列（o.status='delivered'）会把右表为 NULL
--       的行筛掉，等价于 INNER JOIN；要么把条件挪进 ON，要么加 OR o.id IS NULL。
--
-- 写：

\echo '=== 练习 4：聚合 + HAVING，一对多不能重复计数 ==='
-- 需求：找出有多笔支付的订单；按状态统计订单数、明细行数、商品金额，只保留
--       订单数超过 1000 的状态；再列出订单数 >= 5 的客户。
-- 提示：订单同时 JOIN 明细和支付会让行数相乘、SUM 翻倍；要么先聚合进子查询，
--       要么用 count(DISTINCT ...)。
--
-- 写：

\echo '=== 练习 5：GROUP BY 多维与按时间分组 ==='
-- 需求：按 tenant_id + status 统计订单数；再按月统计订单数。
-- 提示：SELECT 里非聚合列必须全部出现在 GROUP BY；GROUP BY 1 是位置引用，
--       改了 SELECT 顺序就会指错列，正式代码里更推荐写列名。
--
-- 写：

-- ============ 参考答案（先自己写，再看这里） ============

-- 练习 1：
-- 不稳定（同秒行顺序随机，翻页会重复或漏行）：
-- SELECT order_id, ordered_at, status FROM shop.orders ORDER BY ordered_at DESC LIMIT 10;
-- 稳定（加唯一列当 tie-breaker，行顺序可复现）：
-- SELECT order_id, ordered_at, status FROM shop.orders ORDER BY ordered_at DESC, order_id DESC LIMIT 10;
-- SELECT order_id, ordered_at FROM shop.orders   -- keyset：从上一页最后一行之后继续翻
-- WHERE (ordered_at, order_id) < (timestamptz '2025-06-01 00:00:00+00', 100000)
-- ORDER BY ordered_at DESC, order_id DESC LIMIT 10;
-- 行值比较的方向必须和 ORDER BY 一致；想走索引得建 (ordered_at DESC, order_id DESC)。

-- 练习 2：
-- SELECT count(*) AS 总数,
--        count(*) FILTER (WHERE country IS NULL) AS 无国家,
--        count(*) FILTER (WHERE country = 'US')  AS 美国,
--        count(*) FILTER (WHERE country <> 'US') AS 非美国,
--        count(*) FILTER (WHERE country IS DISTINCT FROM 'US') AS 非美国含NULL,
--        count(country) AS count跳过NULL
-- FROM shop.customers;                    -- 20000 = 无国家 + 美国 + 非美国
-- <> 少算了 NULL 行；IS DISTINCT FROM 才是真补集（NULL 与 'US' 不同）。
-- COALESCE 填默认值（full_name 约 8% 为 NULL）：
-- SELECT customer_id, COALESCE(country::text, '??') AS 国家,
--        COALESCE(full_name, email) AS 展示名
-- FROM shop.customers WHERE country IS NULL ORDER BY customer_id LIMIT 5;

-- 练习 3：
-- SELECT count(DISTINCT c.customer_id) AS 有订单客户 FROM shop.customers c
--   JOIN shop.orders o ON o.customer_id = c.customer_id;
-- SELECT c.customer_id, c.email FROM shop.customers c LEFT JOIN shop.orders o
--   ON o.customer_id = c.customer_id WHERE o.order_id IS NULL LIMIT 10;  -- 没下过单
--
-- 陷阱：WHERE 里引用右表列，LEFT JOIN 被打回 INNER（右表为 NULL 的行被筛掉）
-- SELECT count(DISTINCT c.customer_id) FROM shop.customers c LEFT JOIN shop.orders o
--   ON o.customer_id = c.customer_id WHERE o.status = 'delivered';
-- 正解：条件写进 ON，不匹配的客户仍保留（订单列为 NULL）
-- SELECT count(DISTINCT c.customer_id) FROM shop.customers c LEFT JOIN shop.orders o
--   ON o.customer_id = c.customer_id AND o.status = 'delivered';
--
-- RIGHT 只是左右对调着写，结果等于 orders LEFT JOIN payments
-- SELECT count(*) FILTER (WHERE p.payment_id IS NULL) AS 无支付订单
-- FROM shop.payments p RIGHT JOIN shop.orders o ON o.order_id = p.order_id;
-- FULL JOIN 两个方向同时找缺口：孤儿支付恒为 0（有外键），无支付 = pending/cancelled
-- SELECT count(*) FILTER (WHERE p.payment_id IS NULL) AS 无支付订单,
--        count(*) FILTER (WHERE o.order_id IS NULL)  AS 孤儿支付
-- FROM shop.orders o FULL JOIN shop.payments p ON p.order_id = o.order_id;
-- CROSS JOIN LATERAL：子查询能引用左边的 t，等价于逐行调用
-- SELECT t.slug, x.n AS 订单数 FROM shop.tenants t CROSS JOIN LATERAL
--   (SELECT count(*) AS n FROM shop.orders o WHERE o.tenant_id = t.tenant_id) x;

-- 练习 4：
-- SELECT order_id, count(*) AS 笔数, sum(amount) AS 合计 FROM shop.payments
-- GROUP BY order_id HAVING count(*) > 1 ORDER BY 笔数 DESC, order_id LIMIT 10;  -- 重试的订单 2 笔
-- SELECT o.status, count(DISTINCT o.order_id) AS 订单数, count(*) AS 明细行数,
--        round(sum(oi.quantity * oi.unit_price - oi.discount), 2) AS 商品金额
-- FROM shop.orders o JOIN shop.order_items oi ON oi.order_id = o.order_id
-- GROUP BY o.status HAVING count(DISTINCT o.order_id) > 1000    -- 过滤分组，不是过滤行
-- ORDER BY 商品金额 DESC;
-- SELECT customer_id, count(*) AS 订单数 FROM shop.orders
-- GROUP BY customer_id HAVING count(*) >= 5 ORDER BY 订单数 DESC LIMIT 10;

-- 练习 5：
-- SELECT tenant_id, status, count(*) AS 订单数 FROM shop.orders
-- GROUP BY tenant_id, status ORDER BY tenant_id, 订单数 DESC;   -- 两列都参与分组
-- SELECT date_trunc('month', ordered_at)::date AS 月份, count(*) AS 订单数
-- FROM shop.orders GROUP BY 1 ORDER BY 1;     -- 约 25 个月（orders 跨 730 天）
