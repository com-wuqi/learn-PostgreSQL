-- 03：保留左表并统计已支付订单。契约与边界见 docs/w02-query-core.md。
-- TODO：把 SELECT 占位查询换成你的查询；保留视图名、列名和类型。
CREATE TEMP VIEW w02_paid_by_customer (customer_id, paid_count) AS
SELECT NULL::integer, NULL::bigint WHERE false;
