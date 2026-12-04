-- 02：NULL 三值逻辑。契约与边界见 docs/w02-query-core.md。
-- TODO：把 SELECT 占位查询换成你的查询；保留视图名、列名和类型。
CREATE TEMP VIEW w02_country_counts (total, unknown_count, us_count, non_us_known, non_us_including_unknown) AS
SELECT NULL::bigint, NULL::bigint, NULL::bigint, NULL::bigint, NULL::bigint WHERE false;
