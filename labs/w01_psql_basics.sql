-- =====================================================================
-- W01 · psql 基础与类型选型（PostgreSQL 18 / schema: shop）
-- ---------------------------------------------------------------------
-- 学习目标：
--   1. 用元命令摸清一个陌生库：表、列、索引、schema、角色
--   2. 说清 numeric / float8 / timestamptz / char(n) / uuid 各自的坑
--   3. 知道 COPY 怎么把几十万行灌进去，以及为什么不用 INSERT 循环
--
-- 运行：psql -v ON_ERROR_STOP=1 -f labs/w01_psql_basics.sql
-- 预计：25 分钟（元命令 10 分钟 + 类型实验 15 分钟）
-- 说明：答案全部用 "-- " 包住；删掉行首注释即可逐题执行。
-- =====================================================================

\echo '=== 热身：会话身份、库环境，外加一次精度实测 ==='
\conninfo
SELECT current_user AS who, current_database() AS db,
       current_setting('server_version') AS ver,
       current_setting('search_path') AS search_path,
       0.1::float8 + 0.2::float8 AS float_和, 0.1::numeric + 0.2::numeric AS numeric_和;  -- 0.30000000000000004 / 0.3
\dn
\du
\df now

\echo '=== 练习 1：五条元命令，30 秒看清库的结构 ==='
-- 需求：\dt 列表、\d+ shop.orders 看列/索引/体积、\timing 计时、\x 竖排（\df 热身已跑过）。
-- 提示：\x 和 \timing 都是开关，用完必须关，否则后面全是噪声。
--
-- 写：
\dt shop.*
-- \d+ shop.orders
\timing on -- 计时
-- select shop.orders.ordered_at from shop.orders
SELECT count(*) FROM shop.events;
\timing off
\x on -- 扩展显示
select * from shop.tenants where tenant_id = 1;
\x off

\echo '=== 练习 2：不依赖 \d，直接从目录表查表和索引 ==='
-- 需求：列出 shop 每张表的估算行数与总占用空间（含索引），按空间降序；
--       再单独列出 shop 的全部索引及定义。
-- 提示：reltuples 是 ANALYZE 的估算值，真实行数只能 count(*)；
--       pg_total_relation_size(oid) 含索引与 TOAST，配 pg_size_pretty 好读。
--
-- 写：

SELECT c.relname AS 表, c.reltuples::bigint AS 估算行数,
       pg_size_pretty(pg_total_relation_size(c.oid)) AS 总大小
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace   -- 查 shop：search_path 默认只有 "$user", public
WHERE n.nspname = 'shop' AND c.relkind = 'r'
ORDER BY pg_total_relation_size(c.oid) DESC;

-- 列定义走 information_schema；索引只能走 pg_catalog（它没有索引视图）：
SELECT column_name, data_type, is_nullable FROM information_schema.columns
WHERE table_schema = 'shop' AND table_name = 'orders';

-- SELECT t.relname AS 表, i.relname AS 索引, x.indisunique AS 唯一,
--        x.indpred IS NOT NULL AS 部分索引, pg_get_indexdef(x.indexrelid) AS 定义
-- FROM pg_index x
-- JOIN pg_class i ON i.oid = x.indexrelid
-- JOIN pg_class t ON t.oid = x.indrelid
-- WHERE t.relnamespace = 'shop'::regnamespace   -- 比 join pg_namespace 短
-- ORDER BY 1, 2;

\echo '=== 练习 3：numeric 与 float8，钱到底该用哪个 ==='
-- 需求：算 0.1+0.2 并判断是否等于 0.3；再对比 round(2.675, 2) 在两种类型下的结果。
-- 提示：float8 是二进制浮点，0.1 存不准；numeric 是十进制，但要指定 scale。
--
-- 写：
select 0.1::float8 + 0.2::float8 as float8,
0.1::numeric + 0.2::numeric as numeric8,
(0.1::float8 + 0.2::float8) = 0.3::float8 as check_float,
(0.1::numeric + 0.2::numeric) = 0.3::numeric as checkit
;
SELECT 0.1::float8 * 3 AS float_乘积, 0.1::numeric * 3 AS numeric_乘积;
SELECT sum(amount) FROM shop.payments;

\echo '=== 练习 4：timestamptz vs timestamp，以及 char(n) 的尾部空格 ==='
-- 需求：把同一瞬间写成两个不同时区的字面量并比较；再证明 char(4) 比较忽略尾空格。
-- 提示：timestamp 不带时区、不替你换算；char(n) 定长补空格，等号比较忽略尾空格。
--
-- 写：
SELECT '2026-01-01 00:00:00+00'::timestamptz AS utc写法,
       '2025-12-31 19:00:00-05'::timestamptz AS 纽约写法,
       '2026-01-01 00:00:00+00'::timestamptz = '2025-12-31 19:00:00-05'::timestamptz AS 同一瞬间;  -- true
SELECT now() AS 带时区, now()::timestamp AS 丢时区;   -- 丢时区不报错，只在换机器或跨夏令时错
select 'abc'::char(3) = 'abc  ' as check_char, --
       'abc'::varchar(3) = 'abc   ' as check_varchar;

\echo '=== 练习 5：uuid 主键 vs bigint 主键，以及 COPY 批量导入 ==='
-- 需求：比较两种主键的字节数；再写一条把 CSV 灌进 shop.events 的 COPY（只写不跑）。
-- 提示：gen_random_uuid() 是 PG13+ 内置，不用装 pgcrypto；COPY 是服务端读文件，
--       客户端本地文件要用 psql 的 \copy。
--
-- 写：
\! pwd
-- \copy shop.events (tenant_id, customer_id, kind, payload, occurred_at) FROM 'events.csv' WITH (FORMAT csv, HEADER true)
-- ============ 参考答案（先自己写，再看这里） ============

-- 练习 1：
-- \dt shop.*
-- \d+ shop.orders
-- \timing on
-- SELECT count(*) FROM shop.events;                 -- 50 万行，感受耗时
-- \timing off
-- \x on
-- SELECT * FROM shop.tenants WHERE tenant_id = 1;   -- 宽行竖排更好读
-- \x off

-- 练习 2：
-- SELECT c.relname AS 表, c.reltuples::bigint AS 估算行数,
--        pg_size_pretty(pg_total_relation_size(c.oid)) AS 总大小
-- FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace   -- 查 shop：search_path 默认只有 "$user", public
-- WHERE n.nspname = 'shop' AND c.relkind = 'r'
-- ORDER BY pg_total_relation_size(c.oid) DESC;
--
-- 列定义走 information_schema；索引只能走 pg_catalog（它没有索引视图）：
-- SELECT column_name, data_type, is_nullable FROM information_schema.columns
-- WHERE table_schema = 'shop' AND table_name = 'orders' ORDER BY ordinal_position;
-- SELECT t.relname AS 表, i.relname AS 索引, x.indisunique AS 唯一,
--        x.indpred IS NOT NULL AS 部分索引, pg_get_indexdef(x.indexrelid) AS 定义
-- FROM pg_index x
-- JOIN pg_class i ON i.oid = x.indexrelid JOIN pg_class t ON t.oid = x.indrelid
-- WHERE t.relnamespace = 'shop'::regnamespace   -- 比 join pg_namespace 短
-- ORDER BY 1, 2;

-- 练习 3：
-- SELECT 0.1::float8 + 0.2::float8 AS float_和,          -- 0.30000000000000004
--        0.1::numeric + 0.2::numeric AS numeric_和,      -- 0.3
--        (0.1::float8 + 0.2::float8) = 0.3::float8 AS float_相等,       -- false
--        (0.1::numeric + 0.2::numeric) = 0.3::numeric AS numeric_相等;  -- true
--
-- float8 连 0.1*3 都不精确：末位多出二进制尾数，用 = 比较直接翻车。
-- 钱一律直接存 numeric(12,2)，别存 float 再指望"最后四舍五入补回来"。
-- SELECT 0.1::float8 * 3 AS float_乘积, 0.1::numeric * 3 AS numeric_乘积;  -- 0.30000000000000004 / 0.3
-- SELECT sum(amount) FROM shop.payments;   -- price/amount 是 numeric(12,2)，聚合不会漂

-- 练习 4：
-- 同一瞬间：等号成立，但显示出来的墙上时间差 5 小时
-- SELECT '2026-01-01 00:00:00+00'::timestamptz AS utc写法,
--        '2025-12-31 19:00:00-05'::timestamptz AS 纽约写法,
--        '2026-01-01 00:00:00+00'::timestamptz = '2025-12-31 19:00:00-05'::timestamptz AS 同一瞬间;  -- true
-- SELECT now() AS 带时区, now()::timestamp AS 丢时区;   -- 丢时区不报错，只在换机器或跨夏令时错
--
-- char(4) 的等号忽略尾部空格，varchar 不忽略：
-- SELECT 'AB'::char(4) = 'AB   ' AS 定长相等,      -- true
--        'AB'::varchar(4) = 'AB   ' AS 变长相等;   -- false
-- 这就是 customers.country 用 char(2) 的隐患：'US ' 也匹配得上；以后想存 3 位代码
-- 就得改类型。新表一律 text + CHECK (country ~ '^[A-Z]{2}$')。

-- 练习 5：
-- SELECT pg_column_size(gen_random_uuid()) AS uuid_字节,      -- 16
--        pg_column_size(1::bigint) AS bigint_字节;            -- 8
-- uuid：可客户端生成、全局唯一、不泄露行数；代价是宽一倍、随机值让 B-tree 页分裂变多（uuidv7 才缓解）。
--
-- COPY shop.events (tenant_id, customer_id, kind, payload, occurred_at)   -- 服务端路径，需超级用户或 pg_read_server_files
-- FROM '/var/lib/postgresql/events.csv' WITH (FORMAT csv, HEADER true, NULL '');
-- 注意：learn 身份跑这条会报 42501（permission denied to COPY from a file），这是预期行为——
--       普通账号没资格让服务器去读它的文件系统。所以下面这条 \copy 才是学生日常该用的。
-- 本地文件用 \copy，走客户端、不需要服务器文件权限：
-- \copy shop.events (tenant_id, customer_id, kind, payload, occurred_at) FROM 'events.csv' WITH (FORMAT csv, HEADER true)
-- 要点：event_id 是 identity，不写也会自动生成；几十万行别一条条 INSERT——COPY 是单条语句、批量写 WAL，快一个数量级；灌完立刻 ANALYZE。
