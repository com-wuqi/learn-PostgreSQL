\echo 'W02-03：检查每个客户一行，以及无订单和无已支付订单的客户'
DO $$
BEGIN
    IF EXISTS (
        WITH expected (customer_id, paid_count) AS (
            VALUES (1, 2::bigint), (2, 0), (3, 0), (4, 1), (5, 1), (6, 0)
        ), actual AS (
            SELECT customer_id, paid_count FROM pg_temp.w02_paid_by_customer
        )
        (SELECT * FROM actual EXCEPT ALL SELECT * FROM expected)
        UNION ALL
        (SELECT * FROM expected EXCEPT ALL SELECT * FROM actual)
    ) THEN
        RAISE EXCEPTION 'W02-03 未通过：检查每个客户是否恰好出现一次，且未支付时计为 0。';
    END IF;
END;
$$;
\echo 'PASS W02-03'
