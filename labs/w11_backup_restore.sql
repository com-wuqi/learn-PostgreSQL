-- =====================================================================
-- labs/w11_backup_restore.sql · W11 备份与 PITR（PostgreSQL 18）
-- ---------------------------------------------------------------------
-- 学习目标：
--   1. 会量容量、会看归档状态：pg_database_size / pg_total_relation_size / pg_stat_archiver
--   2. 会用 pg_dump 三种格式 + pg_restore 并行/单表/只导数据，知道"报错却退出 0"的坑
--   3. 能写出并讲清：开 WAL 归档 → pg_basebackup → PITR 到时间点 → 误删表恢复 + 校验
--
-- 运行：psql -v ON_ERROR_STOP=1 -f labs/w11_backup_restore.sql   （以 learn 身份，只读）
-- 预计时长：60–90 分钟（大部分时间在读文档、手敲命令）
-- 说明：可执行部分全是只读查询；要 superuser 或要第二个实例的步骤都在注释里，并标注了执行身份。
--       完整的恢复演练清单（基线/三条恢复路径/演练记录表）见 labs/w15_capstone_recovery.sql。
-- =====================================================================

\set ON_ERROR_STOP on

\echo '=== 现场快照：容量与归档状态（只读） ==='

SELECT current_database() AS db, pg_size_pretty(pg_database_size(current_database())) AS db_size,
       pg_size_pretty(pg_total_relation_size('shop.events'))      AS events_total,
       pg_size_pretty(pg_total_relation_size('shop.order_items')) AS items_total;

SELECT relname, pg_size_pretty(pg_relation_size(c.oid)) AS heap,
       pg_size_pretty(pg_indexes_size(c.oid)) AS indexes,
       pg_size_pretty(pg_total_relation_size(c.oid)) AS total
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'shop' AND c.relkind = 'r'
ORDER BY pg_total_relation_size(c.oid) DESC LIMIT 5;

SHOW wal_level;
SHOW archive_mode;
SELECT name, setting FROM pg_settings
WHERE name IN ('archive_command', 'archive_timeout') ORDER BY name;

SELECT archived_count, last_archived_wal, failed_count, last_failed_wal, stats_reset FROM pg_stat_archiver;

SELECT pg_is_in_recovery() AS in_recovery,
       has_function_privilege(current_user, 'pg_control_checkpoint()', 'EXECUTE') AS can_read_pg_control;

\echo '=== 练习 1：容量盘点与归档自查 ==='
-- 需求：算出全实例各库容量（无 CONNECT 权限的库要跳过而不是报错），并判断这台实例现在有没有 PITR 能力。
-- 提示：archive_mode=off 或 failed_count>0 就等于"没有可用的 PITR"；archive_command 是设置项不是函数。

\echo '=== 练习 2：pg_dump 三种格式与 pg_restore ==='
-- 需求：写出自定义格式全库备份、目录格式并行备份、恢复到新库、只导某张表四条命令，并说明各自的坑。
-- 提示：-j 只有目录格式（-Fd）支持；-Fc 的并行发生在 pg_restore 那一侧。

\echo '=== 练习 3：开启 WAL 归档 ==='
-- 需求：写出要改的参数、重启与 reload 的区别、以及验证归档真的在工作的方法和预期输出。
-- 提示：wal_level / archive_mode 改动必须重启；archive_command 里的 %p 是源文件、%f 是文件名。

\echo '=== 练习 4：PITR 恢复到时间点 + 误删表恢复校验 ==='
-- 需求：从 base backup + WAL 恢复到 DROP TABLE 之前，把表导回来，并用行数和校验和证明数据完整。
-- 提示：recovery.signal + restore_command + recovery_target_time；校验和要先固定 TimeZone 再比。

-- ============ 参考答案（先自己写，再看这里） ============

-- 练习 1：
-- -- 1a 实例级容量：没有 CONNECT 权限的库用 CASE 跳过，避免整条查询报错
-- SELECT datname, CASE WHEN has_database_privilege(datname, 'CONNECT')
--        THEN pg_size_pretty(pg_database_size(datname)) ELSE '(无 CONNECT)' END AS size
-- FROM pg_database WHERE datallowconn ORDER BY datname;
-- -- 1b 归档自检：archive_mode=off 或 failed_count>0 → 没有可用的 PITR（只能回到上次全备）
-- SELECT archived_count, last_archived_wal, last_archived_time,
--        failed_count, last_failed_wal, last_failed_time, stats_reset FROM pg_stat_archiver;
-- -- 1c pg_control 系列函数要 superuser：在 sudo -u postgres psql 里执行
-- -- SELECT * FROM pg_control_checkpoint();   -- 最近 checkpoint 的 LSN/时间，估算恢复起点
-- -- SELECT * FROM pg_control_recovery();     -- 是否在恢复、恢复到哪个点
-- -- SELECT * FROM pg_control_system();       -- system identifier / pg_control 版本

-- 练习 2：
-- -- 2a 自定义格式 -Fc：单文件、压缩、可 pg_restore -l 看目录、可并行恢复
-- -- pg_dump -h 127.0.0.1 -U learn -d pglearn -Fc -f /backup/pglearn_full.dump
-- -- 预期：无输出、退出码 0；ls -lh 看到几十 MB（和上面 db_size 同量级）
-- -- pg_restore -l /backup/pglearn_full.dump | head -20     # 先看清单，别盲恢复
-- -- 2b 目录格式 -Fd + 并行备份：-j 只支持 -Fd（-Fc 不支持 -j）
-- -- pg_dump -h 127.0.0.1 -U learn -d pglearn -Fd -j 4 -f /backup/pglearn_dir
-- -- 预期：目录里是 toc.dat + 每张表一个 .dat.gz，耗时约为串行的 1/N
-- -- 2c 恢复到新库：先建空库，再并行恢复
-- -- sudo -u postgres createdb -O learn -T template0 pglearn_restore   # learn 没有 CREATEDB 权限
-- -- pg_restore -h 127.0.0.1 -U learn -d pglearn_restore -j 4 --no-owner --exit-on-error /backup/pglearn_dir
-- -- 少了 --exit-on-error，pg_restore 遇错继续、最后仍退出 0 —— 恢复事故的经典来源
-- -- psql -h 127.0.0.1 -U learn -d pglearn_restore -c "SELECT count(*) FROM shop.orders;"   -- 120000
-- -- 2d 单表 / 只导数据：-t 不会带上该表依赖的扩展和自定义类型，目标库要先有
-- -- pg_dump -h 127.0.0.1 -U learn -d pglearn -Fc -t shop.events -f /backup/events.dump
-- -- pg_restore -h 127.0.0.1 -U learn -d pglearn_scratch -n shop -t events --no-owner /backup/events.dump
-- -- pg_dump ... --schema-only -t shop.orders    /    pg_dump ... --data-only -t shop.orders

-- 练习 3：
-- -- 3a 四个参数（要 superuser：在 sudo -u postgres psql 里执行，写进 postgresql.auto.conf）
-- -- ALTER SYSTEM SET wal_level = 'replica';          -- 逻辑复制要 'logical'
-- -- ALTER SYSTEM SET archive_mode = 'on';
-- -- ALTER SYSTEM SET archive_command = 'test ! -f /var/lib/postgresql/wal_archive/%f && cp %p /var/lib/postgresql/wal_archive/%f';
-- -- ALTER SYSTEM SET archive_timeout = '60s';        -- 不设它，写少的库可能几小时才有一个 WAL 段 → RPO 巨大
-- -- 3b 生效方式不同：wal_level / archive_mode 必须重启；archive_command 只需 reload
-- -- sudo systemctl restart postgresql@18-main        # PGDG 在 Ubuntu 上的集群单元名
-- -- psql -c "SELECT pg_reload_conf();"
-- -- 3c 验证：切一个 WAL 段，看它真的进了归档目录
-- -- psql -U postgres -c "SELECT pg_switch_wal();"
-- -- ls -l /var/lib/postgresql/wal_archive | tail -3
-- -- psql -U postgres -c "SELECT archived_count, last_archived_wal, failed_count FROM pg_stat_archiver;"
-- -- 预期：archived_count 立刻 +1、failed_count 保持 0；失败就去 pg_log 看 archive_command 的报错

-- 练习 4：
-- -- 4a 基准备份（在要恢复的机器上跑；-R 自动写 standby.signal + primary_conninfo）
-- -- pg_basebackup -h 10.0.0.11 -U repl -D /var/lib/postgresql/18/pitr -Fp -Xs -P -R
-- -- 预期：WAL 流式传输到 100%，"base backup completed"；再用 pg_verifybackup 校验一遍
-- -- 4b PITR 配置（PG12+ 没有 recovery.conf：写配置项 + 放一个 recovery.signal 文件）
-- --   restore_command = 'cp /var/lib/postgresql/wal_archive/%f %p'
-- --   recovery_target_time = '2026-11-20 09:59:30+08'   -- 误删之前
-- --   recovery_target_inclusive = on
-- --   recovery_target_action = 'pause'                  -- 先停住检查，别直接 promote
-- --   hot_standby = on                                  -- 边恢复边只读查询
-- -- touch /var/lib/postgresql/18/pitr/recovery.signal
-- -- 预期日志：starting point-in-time recovery to 2026-11-20 09:59:30+08
-- --           recovery stopping before commit of transaction ..., transaction 4242
-- -- 确认无误再放开：SELECT pg_wal_replay_resume();   然后 pg_is_in_recovery() = false
-- -- 4c 把表捞回来：恢复实例上单表导出 → 导回生产（表已丢就连结构一起恢复）
-- -- pg_dump -h 10.0.0.11 -U learn -d pglearn -Fc -t shop.orders -f /backup/orders_rescue.dump
-- -- pg_restore -h 127.0.0.1 -U learn -d pglearn -t orders --exit-on-error /backup/orders_rescue.dump
-- -- 表已被 DROP 就带上结构一起恢复；表还在、只想补数据时才加 --data-only
-- -- 序列要单独对齐（data-only 不会修正 identity 序列）：
-- -- SELECT setval('shop.orders_order_id_seq', (SELECT max(order_id) FROM shop.orders));
-- -- 4d 校验（先固定时区，否则 timestamptz 的文本形式两边不一致）
-- SET TimeZone = 'UTC';
-- SELECT count(*) AS n, bit_xor(hashtextextended(t::text, 0)) AS checksum FROM shop.orders t;
-- -- n 应为 120000，checksum 两侧必须一致；只看 count 就宣布成功，是恢复演练最常见的假阳性
-- -- RPO = 目标时间 - 最后一个已归档 WAL 的提交时间。没有归档就没有 PITR，只有"上次全备"。
