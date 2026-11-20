-- =====================================================================
-- labs/w15_capstone_recovery.sql · W15 恢复演练清单（PostgreSQL 18）
-- =====================================================================
-- 学习目标：
--   1. 会做"恢复前基线"：12 张表 count + 行级校验和 + 库/表体积
--   2. 能照清单走完 pg_dump -Fc → 误删 → 整库/单表/PITR 三条恢复路径
--   3. 会用一致性证明清单与演练记录表，写出真实的 RTO/RPO
-- 运行：psql -v ON_ERROR_STOP=1 -f labs/w15_capstone_recovery.sql
-- 预计时长：45 分钟（本文件只跑校验；真演练另需 2–3 小时，务必在演练库）
-- 注意：本文件对 shop 只读；备份/PITR 命令要 superuser 或 CREATEDB，只写在注释里
-- =====================================================================

\set ON_ERROR_STOP on
SET TimeZone = 'UTC';   -- 校验和必须固定时区，否则 timestamptz 的文本形式会漂

\echo '=== 练习 1：恢复前基线——count / 校验和 / 体积 ==='
-- 需求：把下面输出重定向存档（psql ... > baseline.txt），恢复后逐字 diff。
-- 提示：count 相同不代表数据相同，必须有行级校验和；校验和只配同版本同库对比。

SELECT 'tenants' AS tbl, count(*) AS rows FROM shop.tenants
UNION ALL SELECT 'categories', count(*) FROM shop.categories UNION ALL SELECT 'customers', count(*) FROM shop.customers
UNION ALL SELECT 'products', count(*) FROM shop.products UNION ALL SELECT 'inventory', count(*) FROM shop.inventory
UNION ALL SELECT 'orders', count(*) FROM shop.orders UNION ALL SELECT 'order_items', count(*) FROM shop.order_items
UNION ALL SELECT 'payments', count(*) FROM shop.payments UNION ALL SELECT 'stock_moves', count(*) FROM shop.stock_moves
UNION ALL SELECT 'jobs', count(*) FROM shop.jobs UNION ALL SELECT 'events', count(*) FROM shop.events
UNION ALL SELECT 'reservations', count(*) FROM shop.reservations
ORDER BY tbl;

-- 校验和 A：小表用 md5(string_agg(... ORDER BY 主键))，对顺序敏感、可逐字节对比
SELECT count(*) AS rows,
       md5(string_agg(order_id::text || '|' || status || '|' ||
                      (extract(epoch FROM ordered_at))::bigint::text, ',' ORDER BY order_id)) AS checksum
FROM shop.orders;

-- 校验和 B：大表用 sum(hashtext(...))，顺序无关、省内存（50 万行的 events 也不怕）
SELECT count(*) AS rows, sum(hashtext(row_to_json(e)::text)) AS checksum FROM shop.events e;

SELECT current_database() AS db,
       pg_size_pretty(pg_database_size(current_database())) AS db_size;

SELECT c.relname, pg_size_pretty(pg_total_relation_size(c.oid)) AS total_size
FROM pg_class c JOIN pg_namespace s ON s.oid = c.relnamespace
WHERE s.nspname = 'shop' AND c.relkind = 'r'
ORDER BY pg_total_relation_size(c.oid) DESC LIMIT 6;

\echo '=== 练习 2：完整性断言——恢复后必须全为 0 ==='
-- 需求：跑三条断言（孤儿明细/孤儿支付/无明细订单），再核对序列是否追平 max(id)。
-- 提示：单表恢复最容易漏 setval，序列落后 = 下一次 INSERT 直接主键冲突。

SELECT (SELECT count(*) FROM shop.order_items i LEFT JOIN shop.orders o USING (order_id)
        WHERE o.order_id IS NULL) AS orphan_items,
       (SELECT count(*) FROM shop.payments p LEFT JOIN shop.orders o USING (order_id)
        WHERE o.order_id IS NULL) AS orphan_payments,
       (SELECT count(*) FROM shop.orders o
        WHERE NOT EXISTS (SELECT 1 FROM shop.order_items i WHERE i.order_id = o.order_id)) AS orders_without_items;

SELECT sequencename, last_value
FROM pg_sequences WHERE schemaname = 'shop' ORDER BY sequencename;

\echo '=== 练习 3：演练记录表与报告 ==='
-- 需求：用下面的模板记录一次演练：场景、步骤、耗时、RTO/RPO 实际值、是否验证通过。
-- 提示：RTO = 从故障到恢复服务的墙钟时间；RPO = 丢了多少业务时间窗的数据。

-- ============ 参考答案（先自己写，再看这里） ============

-- ⚠️ 危险区：本区练习会真的删表/删数据来模拟事故。练之前先确认两件事：
--   1) 你已经做过一次备份（练习 2 的 pg_dump -Fc），并且备份文件大小不是 0；
--   2) 练完用 `bash scripts/smoke-test.sh` 重建练习库（会重建 shop 并重新灌数）。
--   在只有一份数据的库上直接跑这里，等于亲手制造事故。

-- 练习 1：为什么要"三件套"而不是只存 count
-- count 一样但数据被覆盖/错位，count 完全看不出来；md5 是顺序敏感的强校验，
--   hashtext 是顺序无关的弱校验（可能碰撞，但能抓住 99.9% 的漂移）。
-- 存基线用机器友好格式：psql -A -F'|' -f labs/w15_capstone_recovery.sql > baseline.txt
-- 注意：hashtext/md5 的结果跨大版本不保证一致，且 timestamptz 文本依赖 TimeZone，
--   所以基线文件里要同时写 PG 版本、TimeZone 和采集时间。

-- 练习 2：断言与序列
-- 三个断言分别抓：明细指向不存在的订单、支付指向不存在的订单、订单没有明细。
--   恢复不完整时它们会立刻变成非 0——比 count 对比更早暴露"部分恢复"。
-- 序列：identity 列的序列是独立对象。单表 pg_restore -t 只带回表数据，
--   序列可能停在旧值 → 下一次 INSERT 撞 23505。核对：last_value >= 该表 max(主键)。
-- 恢复后必须 ANALYZE，否则统计信息是空的，执行计划会离谱。

-- 练习 3：演练记录表模板（可直接在演练库执行）
-- CREATE SCHEMA IF NOT EXISTS ops;
-- CREATE TABLE ops.restore_drill (
--     drill_id    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
--     drill_at    timestamptz NOT NULL DEFAULT now(),
--     scenario    text NOT NULL,        -- 整库丢失 / 误删表 / 误删行 / 存储损坏
--     method      text NOT NULL,        -- pg_restore 整库 / 单表 / PITR
--     started_at  timestamptz NOT NULL,
--     finished_at timestamptz NOT NULL,
--     rto_actual  interval NOT NULL,    -- 从开始恢复到验证通过的墙钟时间
--     rpo_actual  interval NOT NULL,    -- 丢失的业务时间窗
--     verified    boolean NOT NULL,     -- baseline diff + 断言全过才为 true
--     notes       text                  -- 踩到的坑：权限、序列、扩展、owner…
-- );
-- INSERT INTO ops.restore_drill (scenario, method, started_at, finished_at, rto_actual, rpo_actual, verified, notes)
-- VALUES ('误删 shop.payments', '单表 pg_restore', now() - interval '35 min', now(),
--         interval '35 min', interval '4 min', true, '序列未追平，手工 setval 后复验');

-- 演练脚本（全部注释；在演练库执行，别动练习库）
-- 0) 备份：pg_dump -Fc -d pglearn -f /backup/pglearn_before.drill.dump
--    -Fc = 自定义格式：可 pg_restore 选择性恢复、可 -j 并行、自带压缩。
--    learn 非 superuser 只能备份自己 owner 的库；全库/角色/表空间要 pg_dumpall + superuser。
--    一致性：pg_dump 在单个快照里读，dump 内部自洽；但 dump 期间的新写入不在包里 →
--    RPO 实际值 ≈ dump 结束时刻 - 最后一条被包含事务的时刻。大库先记 pg_current_wal_lsn()。
--    坑：dump 跑几十分钟等于一个长事务，会拖住 vacuum；别在业务高峰跑全库 dump。
-- 1) 模拟误删（只在演练库！）：记下时间点 SELECT now(), pg_current_wal_lsn();
--    DROP TABLE shop.payments;  /  DELETE FROM shop.orders WHERE status='cancelled';
-- 2) 路径 A 整库恢复（最稳）：createdb -O learn pglearn_restore
--    pg_restore -d pglearn_restore -j 4 --no-owner /backup/pglearn_before.drill.dump
--    坑：btree_gist 扩展的 CREATE EXTENSION 要 superuser；--no-owner 避免角色不存在报错。
-- 3) 路径 B 单表恢复（最快，坑最多）：pg_restore -t shop.payments -d pglearn_restore 包
--    或恢复到临时 schema 再 INSERT ... SELECT（可控、可只补一部分）。
--    坑一：-t 带回该表数据和索引，但不保证序列 setval → 必须手工对齐。
--    坑二：payments 有外键指向 orders，单表恢复前先确认 orders 完整。
-- 4) 路径 C PITR（RPO 最小，代价最大，要 superuser + 重启）：
--    前置：wal_level=replica、archive_mode=on、archive_command 正常、有 base backup。
--    pg_basebackup -D /var/lib/postgresql/18/restore -Ft -z → 配 restore_command='cp /archive/%f %p'
--    → recovery_target_time = '误删前的时刻'(UTC) + recovery_target_action='pause'
--    → touch .../restore/recovery.signal → 启动 → 停在目标点 → 校验 → pg_wal_replay_resume()
--    坑：目标时间必须早于误删事务 commit；recovery_target_inclusive 决定边界是否包含。
-- 5) 恢复后怎么"证明"一致：baseline diff（count+校验和+体积）→ 三条断言 → 序列追平
--    → ANALYZE → 应用冒烟（下单/支付/退款各一单）→ 记录 RTO/RPO 进演练表。
--    只看 count 就宣布成功，是恢复演练里最常见的假阳性。
