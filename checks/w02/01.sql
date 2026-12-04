\echo 'W02-01：检查取前 3 行、同一时间的顺序及 position'
DO $$
BEGIN
    IF EXISTS (
        WITH expected (position, order_id) AS (
            VALUES (1::bigint, 108), (2, 107), (3, 106)
        ), actual AS (
            SELECT position, order_id FROM pg_temp.w02_recent_orders
        )
        (SELECT * FROM actual EXCEPT ALL SELECT * FROM expected)
        UNION ALL
        (SELECT * FROM expected EXCEPT ALL SELECT * FROM actual)
    ) THEN
        RAISE EXCEPTION 'W02-01 未通过：检查行数、从 1 开始的位置，以及同一时间的排序。';
    END IF;
END;
$$;
\echo 'PASS W02-01'
