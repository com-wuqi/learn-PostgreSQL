-- =====================================================================
-- db/02_seed.sql · 造练习数据（PostgreSQL 18）
-- ---------------------------------------------------------------------
-- 规模（固定值，练习可以依赖这些总数）：
--   tenants        4
--   categories    20
--   customers 20,000
--   products   2,000
--   orders   120,000
--   order_items 约 360,000（每单 1-5 行，随机）
--   payments  约 115,000（含 4% 失败后重试成功的第二笔）
--   stock_moves 100,000
--   jobs       50,000
--   events    500,000
--   reservations 300
--
-- 重要：分布是随机的（setseed 只保证同一次运行内可复现），
--      所以练习不要硬编码"status='paid' 有 37,412 行"这种数字，
--      只依赖上面的固定总数和结构性断言。
--
-- 用法：psql -v ON_ERROR_STOP=1 -f db/02_seed.sql
-- =====================================================================

\set ON_ERROR_STOP on

-- 可重复执行：清空后重建（只影响 shop schema）
TRUNCATE shop.reservations,
         shop.events,
         shop.jobs,
         shop.stock_moves,
         shop.payments,
         shop.order_items,
         shop.orders,
         shop.inventory,
         shop.products,
         shop.customers,
         shop.categories,
         shop.tenants
    RESTART IDENTITY CASCADE;

-- 固定随机种子：让同一次安装下的数据形态稳定，方便对比优化效果
SELECT setseed(0.42);

-- ---------------------------------------------------------------------
-- 1. 租户
-- ---------------------------------------------------------------------
INSERT INTO shop.tenants (tenant_id, slug, display_name, plan, created_at)
VALUES (1, 'acme',    'Acme Retail',      'enterprise', now() - interval '900 days'),
       (2, 'globex',  'Globex Supply',    'pro',        now() - interval '640 days'),
       (3, 'initech', 'Initech Goods',    'pro',        now() - interval '410 days'),
       (4, 'umbrella','Umbrella Outdoors', 'free',       now() - interval '120 days');

-- ---------------------------------------------------------------------
-- 2. 分类（5 个根 + 15 个子类，自引用）
-- ---------------------------------------------------------------------
INSERT INTO shop.categories (category_id, parent_id, name) VALUES
    ( 1, NULL, 'Electronics'),
    ( 2, NULL, 'Home'),
    ( 3, NULL, 'Books'),
    ( 4, NULL, 'Sports'),
    ( 5, NULL, 'Beauty'),
    ( 6,  1, 'Phones'),
    ( 7,  1, 'Laptops'),
    ( 8,  1, 'Audio'),
    ( 9,  2, 'Kitchen'),
    (10,  2, 'Furniture'),
    (11,  2, 'Lighting'),
    (12,  3, 'Fiction'),
    (13,  3, 'Tech Books'),
    (14,  3, 'Kids'),
    (15,  4, 'Fitness'),
    (16,  4, 'Outdoor'),
    (17,  4, 'Cycling'),
    (18,  5, 'Skincare'),
    (19,  5, 'Makeup'),
    (20,  5, 'Hair');

-- ---------------------------------------------------------------------
-- 3. 客户 20,000
--    租户分布 60/25/12.5/2.5%；country 5% 为 NULL；full_name 8% 为 NULL。
-- ---------------------------------------------------------------------
INSERT INTO shop.customers (customer_id, tenant_id, email, full_name, country,
                            loyalty_tier, marketing_opt_in, created_at)
SELECT s.n,
       s.tenant_id,
       'user' || s.n || '@' || t.slug || '.example',
       CASE WHEN s.r_name < 0.08 THEN NULL ELSE 'Customer ' || s.n END,
       CASE WHEN s.r_country < 0.05 THEN NULL
            ELSE (ARRAY['US','CN','DE','GB','JP','BR','IN','FR'])[1 + floor(s.r_pick * 8)::int]
       END,
       CASE WHEN s.r_tier < 0.70 THEN 'basic'
            WHEN s.r_tier < 0.90 THEN 'silver'
            WHEN s.r_tier < 0.98 THEN 'gold'
            ELSE 'platinum'
       END,
       s.r_opt < 0.35,
       now() - (s.r_time * interval '900 days')
FROM (
    SELECT n,
           CASE WHEN random() < 0.600 THEN 1
                WHEN random() < 0.850 THEN 2
                WHEN random() < 0.975 THEN 3
                ELSE 4
           END                            AS tenant_id,
           random() AS r_name,
           random() AS r_country,
           random() AS r_pick,
           random() AS r_tier,
           random() AS r_opt,
           random() AS r_time
    FROM generate_series(1, 20000) AS n
) s
JOIN shop.tenants t ON t.tenant_id = s.tenant_id;

-- ---------------------------------------------------------------------
-- 4. 商品 2,000（按租户切分 1200/400/300/100）
--    attributes 只给 70% 的商品填，制造"有/没有 jsonb 键"的练习场景。
-- ---------------------------------------------------------------------
INSERT INTO shop.products (product_id, tenant_id, sku, name, category_id,
                           price, cost, attributes, is_active, created_at)
SELECT s.product_id,
       CASE WHEN s.product_id <= 1200 THEN 1
            WHEN s.product_id <= 1600 THEN 2
            WHEN s.product_id <= 1900 THEN 3
            ELSE 4
       END,
       'SKU-' || lpad(s.product_id::text, 5, '0'),
       'Product ' || lpad(s.product_id::text, 5, '0'),
       1 + floor(s.r_cat * 20)::int,
       round((5 + s.r_price * 495)::numeric, 2),
       0::numeric,   -- cost 依赖 price，下一步 UPDATE 补上
       CASE WHEN s.r_attr < 0.30 THEN '{}'::jsonb
            ELSE jsonb_strip_nulls(jsonb_build_object(
                     'color',   (ARRAY['black','white','red','blue','green'])[1 + floor(s.r_color * 5)::int],
                     'brand',   (ARRAY['acme','northwind','fabrikam','contoso'])[1 + floor(s.r_brand * 4)::int],
                     'size',    CASE WHEN s.r_size < 0.5 THEN 'M' WHEN s.r_size < 0.8 THEN 'L' ELSE 'XL' END,
                     'weight_g', (200 + floor(s.r_weight * 4800))::int,
                     'material', CASE WHEN s.r_mat < 0.4 THEN 'cotton'
                                      WHEN s.r_mat < 0.7 THEN 'steel'
                                      ELSE NULL END
                 ))
       END,
       s.r_active > 0.08,
       now() - (s.r_time * interval '800 days')
FROM (
    SELECT gs AS product_id,
           random() AS r_cat,
           random() AS r_price,
           random() AS r_attr,
           random() AS r_color,
           random() AS r_brand,
           random() AS r_size,
           random() AS r_weight,
           random() AS r_mat,
           random() AS r_active,
           random() AS r_time
    FROM generate_series(1, 2000) AS gs
) s;

-- 成本价定在售价的 40%–75%，毛利分析练习要用
UPDATE shop.products
SET cost = round((price * (0.40 + random() * 0.35))::numeric, 2);

-- ---------------------------------------------------------------------
-- 5. 库存（reserved 永远 <= on_hand）
-- ---------------------------------------------------------------------
INSERT INTO shop.inventory (product_id, on_hand, reserved, updated_at)
SELECT p.product_id,
       x.on_hand,
       floor(x.on_hand * x.r_res)::int,
       now() - (x.r_time * interval '30 days')
FROM shop.products p
CROSS JOIN LATERAL (
    SELECT floor(random() * 500)::int AS on_hand,
           random()                  AS r_res,
           random()                  AS r_time
) x;

-- ---------------------------------------------------------------------
-- 6. 订单 120,000（近两年；老单多为已完结，新单多为待支付/已支付）
-- ---------------------------------------------------------------------
INSERT INTO shop.orders (order_id, tenant_id, customer_id, status,
                         ordered_at, shipped_at, currency, shipping_addr)
SELECT b.order_id,
       c.tenant_id,
       c.customer_id,
       st.status,
       o.ordered_at,
       CASE WHEN st.status IN ('shipped', 'delivered')
            THEN o.ordered_at + (1 + b.r_ship * 4) * interval '1 day'
       END,
       'USD',
       jsonb_build_object(
           'country', COALESCE(c.country, 'US'),
           'city',    'City-' || (b.order_id % 97),
           'zip',     lpad((b.order_id % 99999)::text, 5, '0')
       )
FROM (
    SELECT gs                                  AS order_id,
           1 + floor(random() * 20000)::int    AS customer_id,
           random() * interval '730 days'      AS age,
           random()                            AS r_status,
           random()                            AS r_ship
    FROM generate_series(1, 120000) AS gs
) b
JOIN shop.customers c ON c.customer_id = b.customer_id
CROSS JOIN LATERAL (SELECT now() - b.age AS ordered_at) o
CROSS JOIN LATERAL (
    SELECT CASE
             WHEN b.age > interval '30 days' THEN
                  CASE WHEN b.r_status < 0.75 THEN 'delivered'
                       WHEN b.r_status < 0.90 THEN 'shipped'
                       WHEN b.r_status < 0.97 THEN 'cancelled'
                       ELSE 'refunded'
                  END
             ELSE
                  CASE WHEN b.r_status < 0.30 THEN 'pending'
                       WHEN b.r_status < 0.85 THEN 'paid'
                       ELSE 'shipped'
                  END
           END AS status
) st;

-- ---------------------------------------------------------------------
-- 7. 订单明细（每单 1–5 行，合计约 36 万行）
-- ---------------------------------------------------------------------
INSERT INTO shop.order_items (order_id, line_no, product_id, quantity, unit_price, discount)
SELECT o.order_id,
       li.line_no,
       x.product_id,
       x.quantity,
       p.price,
       CASE WHEN x.r_disc < 0.12 THEN round(p.price * 0.10, 2) ELSE 0 END
FROM shop.orders o
CROSS JOIN LATERAL generate_series(1, 1 + floor(random() * 5)::int) AS li(line_no)
CROSS JOIN LATERAL (
    SELECT 1 + floor(random() * 2000)::int AS product_id,
           1 + floor(random() * 3)::int    AS quantity,
           random()                        AS r_disc
) x
JOIN shop.products p ON p.product_id = x.product_id;

-- ---------------------------------------------------------------------
-- 8. 支付：已付/已发货/已完成/已退款的订单各一笔，4% 失败
--    失败的订单再补一笔成功支付 -> 制造"一个订单多笔支付"（W2 一对多）
-- ---------------------------------------------------------------------
INSERT INTO shop.payments (order_id, provider, amount, status, paid_at, failure_reason)
WITH totals AS (
    SELECT order_id, sum(quantity * unit_price - discount) AS total
    FROM shop.order_items
    GROUP BY order_id
), src AS (
    SELECT o.order_id,
           o.ordered_at,
           tt.total,
           random() AS r_provider,
           random() AS r_fail,
           random() AS r_late
    FROM shop.orders o
    JOIN totals tt USING (order_id)
    WHERE o.status IN ('paid', 'shipped', 'delivered', 'refunded')
)
SELECT order_id,
       (ARRAY['stripe','alipay','wechat','paypal'])[1 + floor(r_provider * 4)::int],
       total,
       CASE WHEN r_fail < 0.04 THEN 'failed' ELSE 'succeeded' END,
       CASE WHEN r_fail < 0.04 THEN NULL
            ELSE ordered_at + (r_late * interval '2 hours')
       END,
       CASE WHEN r_fail < 0.04 THEN 'card_declined' END
FROM src;

INSERT INTO shop.payments (order_id, provider, amount, status, paid_at)
SELECT p.order_id, 'stripe', p.amount, 'succeeded', now() - interval '1 hour' * random()
FROM shop.payments p
WHERE p.status = 'failed';

-- ---------------------------------------------------------------------
-- 9. 库存流水 100,000（练窗口函数、按天聚合）
-- ---------------------------------------------------------------------
INSERT INTO shop.stock_moves (product_id, delta, reason, created_at)
SELECT 1 + floor(s.r_prod * 2000)::int,
       CASE WHEN s.r_dir < 0.5 THEN -(1 + floor(s.r_qty * 5)::int)
            ELSE (10 + floor(s.r_qty * 50)::int)
       END,
       CASE WHEN s.r_dir < 0.5 AND s.r_kind < 0.9 THEN 'sale'
            WHEN s.r_dir < 0.5 THEN 'adjustment'
            WHEN s.r_kind < 0.7 THEN 'restock'
            ELSE 'return'
       END,
       now() - (s.r_time * interval '365 days')
FROM (
    SELECT random() AS r_prod,
           random() AS r_dir,
           random() AS r_qty,
           random() AS r_kind,
           random() AS r_time
    FROM generate_series(1, 100000)
) s;

-- ---------------------------------------------------------------------
-- 10. 后台任务 50,000（W6 用 SKIP LOCKED 抢任务的原料）
-- ---------------------------------------------------------------------
INSERT INTO shop.jobs (kind, payload, status, attempts, created_at, finished_at)
SELECT CASE WHEN s.r_kind < 0.5 THEN 'export'
            WHEN s.r_kind < 0.8 THEN 'email'
            ELSE 'reindex'
       END,
       jsonb_build_object(
           'tenant_id', 1 + floor(s.r_tenant * 4)::int,
           'target',    'target-' || (1 + floor(s.r_target * 5000)::int),
           'retry',     floor(s.r_kind * 3)::int
       ),
       CASE WHEN s.r_status < 0.60 THEN 'done'
            WHEN s.r_status < 0.90 THEN 'pending'
            ELSE 'failed'
       END,
       CASE WHEN s.r_status < 0.60 THEN 1 ELSE 0 END,
       now() - (s.r_time * interval '90 days'),
       CASE WHEN s.r_status < 0.60
            THEN now() - (s.r_time * interval '90 days') + interval '2 minutes'
       END
FROM (
    SELECT random() AS r_kind,
           random() AS r_tenant,
           random() AS r_target,
           random() AS r_status,
           random() AS r_time
    FROM generate_series(1, 50000)
) s;

-- ---------------------------------------------------------------------
-- 11. 埋点事件 500,000（W7/W8 的索引与执行计划主战场）
--     租户分布 70/15/10/5；10% 是匿名（customer_id IS NULL）。
-- ---------------------------------------------------------------------
INSERT INTO shop.events (tenant_id, customer_id, kind, payload, occurred_at)
SELECT CASE WHEN s.r_tenant < 0.70 THEN 1
            WHEN s.r_tenant < 0.85 THEN 2
            WHEN s.r_tenant < 0.95 THEN 3
            ELSE 4
       END,
       CASE WHEN s.r_anon < 0.10 THEN NULL
            ELSE 1 + floor(s.r_customer * 20000)::int
       END,
       CASE WHEN s.r_kind < 0.45 THEN 'page_view'
            WHEN s.r_kind < 0.70 THEN 'add_to_cart'
            WHEN s.r_kind < 0.88 THEN 'checkout'
            WHEN s.r_kind < 0.97 THEN 'search'
            ELSE 'purchase'
       END,
       jsonb_strip_nulls(jsonb_build_object(
           'path',  (ARRAY['/', '/products', '/cart', '/checkout', '/account'])[1 + floor(s.r_path * 5)::int],
           'ms',    (10 + floor(s.r_ms * 1990))::int,
           'utm',   CASE WHEN s.r_utm < 0.35 THEN 'campaign-' || (1 + floor(s.r_path * 9)::int) ELSE NULL END,
           'device', CASE WHEN s.r_ms < 0.5 THEN 'mobile' ELSE 'desktop' END
       )),
       now() - (s.r_time * interval '180 days')
FROM (
    SELECT random() AS r_tenant,
           random() AS r_anon,
           random() AS r_customer,
           random() AS r_kind,
           random() AS r_path,
           random() AS r_ms,
           random() AS r_utm,
           random() AS r_time
    FROM generate_series(1, 500000)
) s;

-- ---------------------------------------------------------------------
-- 12. 预占 300 条（同商品 3 个互不重叠的时间段，满足 EXCLUDE 约束）
-- ---------------------------------------------------------------------
INSERT INTO shop.reservations (product_id, qty, during)
SELECT 1 + (n - 1) / 3,
       1 + floor(random() * 4)::int,
       tstzrange(
           now() + ((n - 1) % 3) * interval '7 days',
           now() + ((n - 1) % 3) * interval '7 days' + interval '3 days'
       )
FROM generate_series(1, 300) AS n;

-- ---------------------------------------------------------------------
-- 统计信息：没有这一步，W7/W8 的执行计划会全是错的
-- ---------------------------------------------------------------------
ANALYZE shop.tenants, shop.categories, shop.customers, shop.products,
        shop.inventory, shop.orders, shop.order_items, shop.payments,
        shop.stock_moves, shop.jobs, shop.events, shop.reservations;

-- ---------------------------------------------------------------------
-- 结构性自检：数据量不足就直接报错，让 smoke-test 明确失败
-- ---------------------------------------------------------------------
DO $$
DECLARE
    n_orders    bigint;
    n_items     bigint;
    n_events    bigint;
    n_customers bigint;
BEGIN
    SELECT count(*) INTO n_orders    FROM shop.orders;
    SELECT count(*) INTO n_items     FROM shop.order_items;
    SELECT count(*) INTO n_events    FROM shop.events;
    SELECT count(*) INTO n_customers FROM shop.customers;

    IF n_orders <> 120000 THEN
        RAISE EXCEPTION 'orders 应为 120000，实际 %', n_orders;
    END IF;
    IF n_items < 300000 THEN
        RAISE EXCEPTION 'order_items 应 >= 300000，实际 %', n_items;
    END IF;
    IF n_events <> 500000 THEN
        RAISE EXCEPTION 'events 应为 500000，实际 %', n_events;
    END IF;
    IF n_customers <> 20000 THEN
        RAISE EXCEPTION 'customers 应为 20000，实际 %', n_customers;
    END IF;

    RAISE NOTICE 'seed 完成：orders=% items=% events=% customers=%',
                 n_orders, n_items, n_events, n_customers;
END
$$;

-- 供人眼确认的一行摘要
SELECT 'orders' AS tbl, count(*) AS rows FROM shop.orders
UNION ALL SELECT 'order_items', count(*) FROM shop.order_items
UNION ALL SELECT 'customers',   count(*) FROM shop.customers
UNION ALL SELECT 'products',    count(*) FROM shop.products
UNION ALL SELECT 'payments',    count(*) FROM shop.payments
UNION ALL SELECT 'events',      count(*) FROM shop.events
UNION ALL SELECT 'jobs',        count(*) FROM shop.jobs
UNION ALL SELECT 'stock_moves', count(*) FROM shop.stock_moves
ORDER BY tbl;
