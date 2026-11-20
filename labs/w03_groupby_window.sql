-- =====================================================================
-- W03 · GROUP BY 进阶与窗口函数（PostgreSQL 18 / schema: shop）
-- ---------------------------------------------------------------------
-- 学习目标：
--   1. 用 FILTER / ROLLUP / GROUPING 一次算出分组小计、占比与总计
--   2. 用递归 CTE 把 categories 的自引用树展开成带层级的路径
--   3. 用窗口函数做排名、Top-N、环比、累计和、滑动平均、按组去重
--
-- 运行：psql -v ON_ERROR_STOP=1 -f labs/w03_groupby_window.sql
-- 预计：45 分钟
-- 数据：categories 20（5 根 + 15 子类）、orders 120000、order_items 约 36 万、events 50 万（10% 匿名）
-- 说明：答案全部用 "-- " 包住；删掉行首注释即可逐题执行。
-- =====================================================================

\echo '=== 练习 1：GROUP BY + FILTER + ROLLUP ==='
-- 需求：按租户统计订单数、已送达数、已取消数、取消率；再用 ROLLUP 得到租户×状态的小计与总计，用 GROUPING() 标出汇总行。
-- 提示：FILTER (WHERE ...) 只对满足条件的行聚合，比 SUM(CASE WHEN ...) 直观；ROLLUP 的汇总行里被汇总列是 NULL，别当"真值 NULL"。
-- 写：

\echo '=== 练习 2：递归 CTE 展开 categories 树 ==='
-- 需求：从 parent_id IS NULL 的根开始，输出带缩进的分类树、层级 depth 和完整路径。
-- 提示：WITH RECURSIVE = 锚点 + UNION ALL + 自引用；列类型必须对齐（depth 用 int，path 用 text[] 拼接）。
-- 写：

\echo '=== 练习 3：排序窗口三兄弟与每组 Top-N ==='
-- 需求：每个分类内按价格降序给出 row_number/rank/dense_rank；再取每个分类销售额前 3 的商品。
-- 提示：并列时 rank 跳号、dense_rank 不跳、row_number 永远唯一；窗口函数不能写进 WHERE，Top-N 要套子查询再筛 rn。
-- 写：

\echo '=== 练习 4：LAG / LEAD、累计和与滑动窗口 ==='
-- 需求：按月汇总销售额，算出环比、下月值、近三个月移动平均、累计销售额。
-- 提示：ROWS BETWEEN 2 PRECEDING AND CURRENT ROW 是"当前行 + 前两行"共 3 行；不写 frame 时默认 RANGE UNBOUNDED PRECEDING 到当前行（值相同的行会被一起算）。
-- 写：

\echo '=== 练习 5：窗口去重，以及聚合与窗口的区别 ==='
-- 需求：取每个客户最近 30 天内的最后一次事件；再用两种写法对比"每个客户的事件数"。
-- 提示：去重套路是 row_number() 取 1；聚合把多行压成一行，窗口保留每一行再加一列。
-- 写：

-- ============ 参考答案（先自己写，再看这里） ============

-- 练习 1：
-- SELECT tenant_id, count(*) AS 订单数,
--        count(*) FILTER (WHERE status = 'delivered') AS 已送达,
--        count(*) FILTER (WHERE status = 'cancelled') AS 已取消,
--        round(100.0 * count(*) FILTER (WHERE status = 'cancelled') / count(*), 2) AS 取消率
-- FROM shop.orders GROUP BY tenant_id ORDER BY tenant_id;
--
-- GROUPING() 返回位掩码：0=明细行，1=status 被汇总的小计（按租户合计），3=总计
-- SELECT tenant_id, status, count(*) AS n, GROUPING(tenant_id, status) AS g
-- FROM shop.orders GROUP BY ROLLUP (tenant_id, status)
-- ORDER BY tenant_id NULLS LAST, status NULLS LAST;
-- 只要部分组合时用 GROUPING SETS ((tenant_id), (status), ())。

-- 练习 2：
-- WITH RECURSIVE tree AS (
--     SELECT category_id, parent_id, name, 0 AS depth, ARRAY[name] AS path
--     FROM shop.categories WHERE parent_id IS NULL
--     UNION ALL
--     SELECT c.category_id, c.parent_id, c.name, t.depth + 1, t.path || c.name
--     FROM shop.categories c JOIN tree t ON c.parent_id = t.category_id
-- )
-- SELECT category_id, repeat('  ', depth) || name AS 分类树, depth, path
-- FROM tree ORDER BY path;    -- 共 20 行（5 根 + 15 子类）
-- 只按缩进文本排序会把子节点排到根前面（空格比字母小）；数据有环时 UNION ALL 会无限递归，用 path 做环检测或换 UNION。

-- 练习 3：
-- SELECT category_id, product_id, price,
--        row_number() OVER w AS 行号, rank() OVER w AS 并列跳号,
--        dense_rank() OVER w AS 并列不跳号
-- FROM shop.products
-- WINDOW w AS (PARTITION BY category_id ORDER BY price DESC)
-- ORDER BY category_id, price DESC LIMIT 12;
--
-- 每组 Top-N：窗口函数在 WHERE 之后才算，必须套子查询
-- WITH ranked AS (
--     SELECT p.category_id, p.product_id,
--            sum(oi.quantity * oi.unit_price - oi.discount) AS 销售额,
--            row_number() OVER (PARTITION BY p.category_id ORDER BY
--                sum(oi.quantity * oi.unit_price - oi.discount) DESC) AS rn
--     FROM shop.order_items oi JOIN shop.products p ON p.product_id = oi.product_id
--     GROUP BY p.category_id, p.product_id
-- )
-- SELECT * FROM ranked WHERE rn <= 3 ORDER BY category_id, rn;
-- 注意窗口和 GROUP BY 能共存：窗口在聚合之后执行，所以能直接 OVER (sum(...))。

-- 练习 4：
-- WITH m AS (
--     SELECT date_trunc('month', o.ordered_at)::date AS 月份,
--            sum(oi.quantity * oi.unit_price - oi.discount) AS 销售额
--     FROM shop.orders o JOIN shop.order_items oi ON oi.order_id = o.order_id
--     GROUP BY 1
-- )
-- SELECT 月份, 销售额,
--        销售额 - lag(销售额) OVER (ORDER BY 月份) AS 环比,
--        lead(销售额) OVER (ORDER BY 月份) AS 下月,
--        round(avg(销售额) OVER (ORDER BY 月份
--              ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 2) AS 近三月均,
--        sum(销售额) OVER (ORDER BY 月份 ROWS UNBOUNDED PRECEDING) AS 累计
-- FROM m ORDER BY 月份;
-- 第一行 lag 返回 NULL，环比也是 NULL——别用 COALESCE 抹成 0，那是在编数据。

-- 练习 5：
-- WITH ranked AS (
--     SELECT event_id, customer_id, kind, occurred_at,
--            row_number() OVER (PARTITION BY customer_id
--                               ORDER BY occurred_at DESC, event_id DESC) AS rn
--     FROM shop.events
--     WHERE customer_id IS NOT NULL AND occurred_at >= now() - interval '30 days'
-- )
-- SELECT customer_id, kind, occurred_at FROM ranked WHERE rn = 1
-- ORDER BY customer_id LIMIT 10;
--
-- 聚合 vs 窗口：同样的数字，形状完全不同
-- SELECT customer_id, count(*) AS 事件数 FROM shop.events
-- WHERE customer_id = 42 GROUP BY customer_id;                          -- 1 行
-- SELECT event_id, kind, count(*) OVER (PARTITION BY customer_id) AS 该客户事件数
-- FROM shop.events WHERE customer_id = 42 ORDER BY event_id LIMIT 5;    -- 每行都带总数
-- 执行顺序：FROM → WHERE → GROUP BY → HAVING → 窗口 → SELECT → DISTINCT → ORDER BY → LIMIT
-- 所以 WHERE 里写 row_number() 必然报错，PG 也没有 QUALIFY 可以偷懒。
