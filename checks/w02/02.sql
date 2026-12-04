\echo 'W02-02：检查总数及 NULL 参与的四类计数'
DO $$
BEGIN
    IF EXISTS (
        WITH expected (total, unknown_count, us_count, non_us_known, non_us_including_unknown) AS (
            VALUES (6::bigint, 1::bigint, 2::bigint, 3::bigint, 4::bigint)
        ), actual AS (
            SELECT total, unknown_count, us_count, non_us_known, non_us_including_unknown
            FROM pg_temp.w02_country_counts
        )
        (SELECT * FROM actual EXCEPT ALL SELECT * FROM expected)
        UNION ALL
        (SELECT * FROM expected EXCEPT ALL SELECT * FROM actual)
    ) THEN
        RAISE EXCEPTION 'W02-02 未通过：结果应为一行；检查“非 US”是否应包含 NULL。';
    END IF;
END;
$$;
\echo 'PASS W02-02'
