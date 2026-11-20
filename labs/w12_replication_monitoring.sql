-- =====================================================================
-- labs/w12_replication_monitoring.sql · W12 复制与监控（PostgreSQL 18）
-- ---------------------------------------------------------------------
-- 学习目标：
--   1. 会用 pg_stat_activity / pg_locks 定位"谁在等、等了多久、被谁挡住"
--   2. 会用 pg_stat_user_tables、pg_stat_statements、pg_stat_database 找缺索引与慢 SQL
--   3. 能讲清主备流复制与逻辑复制的搭建参数，并知道怎么监控延迟和复制槽堆积
--
-- 运行：psql -v ON_ERROR_STOP=1 -f labs/w12_replication_monitoring.sql   （以 learn 身份，只读）
-- 预计时长：60–90 分钟
-- 说明：可执行部分全是只读查询；pg_stat_statements 没装也不会报错（用 to_regclass 判断）。
--       搭主备/逻辑复制要两个实例，步骤全在注释里（备库用 5433，initdb 到 ext4 目录）。
-- =====================================================================

\set ON_ERROR_STOP on

\echo '=== 现场快照：连接、锁、复制与扩展（只读） ==='

SELECT count(*) AS total, count(*) FILTER (WHERE state = 'active') AS active,
       count(*) FILTER (WHERE state LIKE 'idle in transaction%') AS idle_in_xact,
       (SELECT setting::int FROM pg_settings WHERE name = 'max_connections') AS max_conn
FROM pg_stat_activity;
SELECT coalesce(state, '(null)') AS state, count(*) FROM pg_stat_activity GROUP BY 1 ORDER BY 2 DESC;
SELECT (SELECT count(*) FROM pg_locks WHERE NOT granted) AS waiting_locks, (SELECT count(*) FROM pg_stat_replication) AS replicas;
SELECT to_regclass('public.pg_stat_statements') IS NOT NULL AS pgss_installed,
       (SELECT installed_version FROM pg_available_extensions WHERE name = 'pg_stat_statements') AS pgss_ver;

\echo '=== 练习 1：谁在跑、在等什么 ==='
-- 需求：按 state / wait_event / application_name 分组看连接，再揪出超过 5 分钟的事务和 idle in transaction。
-- 提示：非 superuser 看不到别人的 query 文本（要 pg_read_all_stats），但 state 和耗时看得到。

\echo '=== 练习 2：靠 seq_scan / idx_scan 找缺索引的表 ==='
-- 需求：算出 shop 每张表的顺序扫描占比并按占比排序，再单独看 events 的 seq_scan / seq_tup_read，解释它为什么高。
-- 提示：pg_stat_user_tables 的数字是自上次 reset 累计的，先看 pg_stat_database.stats_reset 再下结论。

\echo '=== 练习 3：pg_stat_statements 与库级指标 ==='
-- 需求：列出总耗时 top 5 的语句（扩展没装时写出启用步骤），并算出当前库的缓存命中率。
-- 提示：启用 = shared_preload_libraries + 重启 + CREATE EXTENSION，缺一步就查不到。

\echo '=== 练习 4：锁等待链 ==='
-- 需求：列出正在等锁的会话、等的是什么锁、被哪个 pid 挡住，并说明怎么安全地解掉。
-- 提示：pg_blocking_pids(pid) 直接给出阻塞者；先 pg_cancel_backend，别一上来就 terminate。

\echo '=== 练习 5：关键参数、连接数与复制监控 ==='
-- 需求：看一组关键参数、算连接数使用率，并写出主备流复制 / 逻辑复制的搭建步骤与延迟监控查询。
-- 提示：pg_stat_replication 是主库视角、pg_stat_wal_receiver 是备库视角；inactive 复制槽会一直占盘。

-- ============ 参考答案（先自己写，再看这里） ============

-- 练习 1：
-- -- 1a 分组：active 很多且都卡在同一个 wait_event，基本就是锁或 IO 问题
-- SELECT state, wait_event_type, wait_event, count(*) FROM pg_stat_activity
-- WHERE backend_type = 'client backend' GROUP BY 1, 2, 3 ORDER BY 4 DESC;
-- -- 1b application_name 不配，出事时监控里只能看到一堆空字符串
-- SELECT coalesce(nullif(application_name, ''), '(未设置)') AS app, state, count(*)
-- FROM pg_stat_activity GROUP BY 1, 2 ORDER BY 3 DESC;
-- -- 1c 长事务（>5 分钟）：持有旧快照，vacuum 收不掉死元组，表只涨不缩
-- SELECT pid, usename, state, now() - xact_start AS xact_age, left(query, 60) AS q FROM pg_stat_activity
-- WHERE xact_start IS NOT NULL AND now() - xact_start > interval '5 minutes' ORDER BY xact_age DESC;
-- -- 1d idle in transaction：忘了 commit/rollback，锁和快照一直挂着；用 idle_in_transaction_session_timeout 兜底
-- SELECT pid, usename, now() - state_change AS idle_for, left(query, 60) AS q FROM pg_stat_activity
-- WHERE state IN ('idle in transaction', 'idle in transaction (aborted)') ORDER BY idle_for DESC;

-- 练习 2：
-- -- 2a 顺序扫描占比：大表 + 高 seq_scan + 低 idx_scan = 缺索引，或谓词写不上索引
-- SELECT relname, seq_scan, idx_scan, n_live_tup,
--        round(100.0 * seq_scan / nullif(seq_scan + idx_scan, 0), 1) AS seq_pct,
--        pg_size_pretty(pg_total_relation_size(relid)) AS total
-- FROM pg_stat_user_tables WHERE schemaname = 'shop' AND seq_scan + idx_scan > 0
-- ORDER BY seq_pct DESC NULLS LAST LIMIT 10;
-- -- 2b events 是典型：kind / occurred_at 故意没建索引（schema 里留的坑），所以只能全表扫
-- SELECT relname, seq_scan, seq_tup_read, idx_scan, n_live_tup FROM pg_stat_user_tables
-- WHERE schemaname = 'shop' AND relname = 'events';
-- -- 2c 数字对不上时先看统计从哪一刻开始算：SELECT stats_reset FROM pg_stat_database WHERE datname = current_database();
-- -- pg_stat_reset_single_table_counters('shop.events'::regclass) 要 superuser，本文件不执行

-- 练习 3：
-- -- 3a 扩展装没装：没装就别直接查 pg_stat_statements，会报 relation does not exist
-- SELECT name, default_version, installed_version FROM pg_available_extensions
-- WHERE name IN ('pg_stat_statements', 'pgstattuple', 'pg_trgm');
-- -- 3b 启用三步，缺一步都不生效（要 superuser：在 sudo -u postgres psql 里执行）
-- -- ALTER SYSTEM SET shared_preload_libraries = 'pg_stat_statements';   -- 必须重启
-- -- CREATE EXTENSION pg_stat_statements;                                -- 重启之后再建
-- -- ALTER SYSTEM SET pg_stat_statements.track = 'all';                 -- 连嵌套语句一起统计
-- -- 3c 总耗时 top5（PG13+ 列名是 total_exec_time / mean_exec_time）
-- -- 前提：扩展已按 3a/3b 装好；没装就执行下面这条会报 42P01，属预期。
-- SELECT round(total_exec_time::numeric, 1) AS total_ms, calls, round(mean_exec_time::numeric, 2) AS mean_ms,
--        rows, left(query, 60) AS q FROM pg_stat_statements ORDER BY total_exec_time DESC LIMIT 5;
-- -- 3d 库级指标：缓存命中率长期 < 99% 通常说明 shared_buffers 不够，或有大量顺序扫描
-- SELECT datname, numbackends, xact_commit, xact_rollback, deadlocks,
--        round(100.0 * blks_hit / nullif(blks_hit + blks_read, 0), 2) AS cache_hit_pct
-- FROM pg_stat_database WHERE datname = current_database();

-- 练习 4：
-- -- 4a 直接问"我被谁挡着"：pg_blocking_pids 已经算好阻塞者，不用自己 join pg_locks
-- SELECT pid, pg_blocking_pids(pid) AS blockers, wait_event_type, wait_event,
--        now() - query_start AS waited, left(query, 60) AS q
-- FROM pg_stat_activity WHERE cardinality(pg_blocking_pids(pid)) > 0 ORDER BY waited DESC;
-- -- 4b 锁明细：看 mode，AccessExclusiveLock 连 SELECT 都挡（DDL 卡住整库的元凶）
-- SELECT a.pid, a.state, l.locktype, l.relation::regclass AS rel, l.mode, l.granted
-- FROM pg_locks l JOIN pg_stat_activity a USING (pid) WHERE NOT l.granted ORDER BY a.pid;
-- -- 4c 解除顺序：先 pg_cancel_backend（只回滚当前语句），必要时 pg_terminate_backend（回滚整个事务）
-- -- SELECT pg_cancel_backend(12345);   -- SELECT pg_terminate_backend(12345);
-- -- 死锁不用你动手：deadlock_timeout（默认 1s）到了服务端自己挑一个牺牲，日志里有 deadlock detected

-- 练习 5：
-- -- 5a 关键参数（pg_settings 带 unit，别自己猜单位）
-- SELECT name, setting, unit FROM pg_settings WHERE name IN ('shared_buffers', 'work_mem',
--        'maintenance_work_mem', 'effective_cache_size', 'max_connections', 'autovacuum',
--        'autovacuum_max_workers', 'autovacuum_naptime', 'idle_in_transaction_session_timeout') ORDER BY name;
-- -- 5b 连接数使用率：调大 max_connections 是坑（每连接一个进程 + 独立内存），要靠 PgBouncer
-- SELECT count(*) AS used, (SELECT setting::int FROM pg_settings WHERE name = 'max_connections') AS max_conn
-- FROM pg_stat_activity;
-- -- 5c 主备流复制（两个实例：主 5432、备 5433，都 initdb 在 ext4 上）
-- -- 主库：wal_level=replica、max_wal_senders=10、max_replication_slots=10；
-- --       pg_hba 加一行 host replication repl 10.0.0.12/32 scram-sha-256；
-- --       CREATE ROLE repl WITH REPLICATION LOGIN PASSWORD '...';
-- --       SELECT pg_create_physical_replication_slot('standby1');
-- -- 备库：pg_basebackup -h 10.0.0.11 -p 5432 -U repl -D /var/lib/postgresql/18/standby -Fp -Xs -P -R
-- --       -R 自动生成 standby.signal 和 primary_conninfo（PG12+ 没有 recovery.conf）；
-- --       再配 hot_standby = on、primary_slot_name = 'standby1'（槽防止主库提前删 WAL）
-- -- 监控：主库 SELECT client_addr, state, sent_lsn, replay_lsn, replay_lag FROM pg_stat_replication;
-- --       备库 SELECT status, written_lsn, flushed_lsn FROM pg_stat_wal_receiver;
-- -- 5d 逻辑复制：发布端 wal_level=logical，CREATE PUBLICATION pub_orders FOR TABLE shop.orders, shop.order_items;
-- --   订阅端 CREATE SUBSCRIPTION sub_orders CONNECTION 'host=10.0.0.11 dbname=pglearn' PUBLICATION pub_orders;
-- --   注意 DDL 和序列不会复制；订阅端要 superuser 或 pg_create_subscription 权限
-- -- 5e 复制槽堆积：inactive 的槽会一直占 WAL，直到磁盘写满（高频生产事故）
-- SELECT slot_name, slot_type, active,
--        pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), restart_lsn)) AS retained
-- FROM pg_replication_slots ORDER BY pg_wal_lsn_diff(pg_current_wal_lsn(), restart_lsn) DESC NULLS LAST;
-- -- 在备库上把 pg_current_wal_lsn() 换成 pg_last_wal_replay_lsn()
