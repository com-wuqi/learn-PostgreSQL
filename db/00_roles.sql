-- =====================================================================
-- db/00_roles.sql · 角色、权限、默认权限（W10 配套）
-- ---------------------------------------------------------------------
-- 执行身份：必须用超级用户 postgres 执行（learn 建不了角色）。
--
--   sudo -u postgres psql -d pglearn -f /mnt/d/repos/empty/db/00_roles.sql
--
-- 注意：本文件授权作用于"执行时已存在的表"。
--       每次 smoke-test 重建 shop schema 后，需要重跑一次本文件
--       （ALTER DEFAULT PRIVILEGES 对之后新建的表自动生效，但已有表的 ACL
--         会随 DROP SCHEMA 一起消失）。
--
-- 角色设计（最小权限原则）：
--   shop_rw   应用读写：SELECT/INSERT/UPDATE/DELETE，不能 DDL
--   shop_ro   只读报表：只能 SELECT，且 customers.email 按列屏蔽
--   shop_ops  运维：能看监控视图，不碰业务写
-- =====================================================================

\set ON_ERROR_STOP on

-- ---------------------------------------------------------------------
-- 1. 建角色（NOLOGIN 的是"组角色"，LOGIN 的是给人/应用用的账号）
-- ---------------------------------------------------------------------
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'shop_rw') THEN
        CREATE ROLE shop_rw NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'shop_ro') THEN
        CREATE ROLE shop_ro NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'shop_ops') THEN
        CREATE ROLE shop_ops NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_rw') THEN
        CREATE ROLE app_rw LOGIN PASSWORD 'app_rw';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_ro') THEN
        CREATE ROLE app_ro LOGIN PASSWORD 'app_ro';
    END IF;
END
$$;

GRANT shop_rw TO app_rw;
GRANT shop_ro TO app_ro;

-- ---------------------------------------------------------------------
-- 2. schema 使用权（没有这个，表权限给了也进不去）
-- ---------------------------------------------------------------------
GRANT USAGE ON SCHEMA shop TO shop_rw, shop_ro, shop_ops;

-- ---------------------------------------------------------------------
-- 3. 应用读写角色
-- ---------------------------------------------------------------------
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA shop TO shop_rw;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA shop TO shop_rw;

-- 应用账号不该能建表/建函数
REVOKE CREATE ON SCHEMA shop FROM shop_rw;
REVOKE CREATE ON SCHEMA public FROM PUBLIC;

-- ---------------------------------------------------------------------
-- 4. 只读报表角色
--    关键点：列级权限不能靠"表级 SELECT + REVOKE 列"实现。
--    PG 的权限是叠加的，表级 SELECT 一旦给了，就对所有列生效，
--    REVOKE SELECT (email) 在这种状态下是无效操作。
--    正确做法：不要给表级 SELECT，逐表授权，敏感列改用列级 GRANT。
-- ---------------------------------------------------------------------
DO $$
DECLARE
    t record;
BEGIN
    FOR t IN
        SELECT tablename
        FROM pg_tables
        WHERE schemaname = 'shop' AND tablename <> 'customers'
    LOOP
        EXECUTE format('GRANT SELECT ON shop.%I TO shop_ro', t.tablename);
    END LOOP;
END
$$;

GRANT SELECT (customer_id, tenant_id, full_name, country,
              loyalty_tier, marketing_opt_in, created_at)
    ON shop.customers TO shop_ro;

-- ---------------------------------------------------------------------
-- 5. 运维角色：内置 pg_monitor（pg_stat_activity 等只读视图）+ 业务只读
-- ---------------------------------------------------------------------
GRANT pg_monitor TO shop_ops;
GRANT SELECT ON ALL TABLES IN SCHEMA shop TO shop_ops;

-- ---------------------------------------------------------------------
-- 6. 默认权限：以后 learn 新建的表/序列自动继承同样的授权
-- ---------------------------------------------------------------------
ALTER DEFAULT PRIVILEGES FOR ROLE learn IN SCHEMA shop
    GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO shop_rw;
ALTER DEFAULT PRIVILEGES FOR ROLE learn IN SCHEMA shop
    GRANT SELECT ON TABLES TO shop_ro;
ALTER DEFAULT PRIVILEGES FOR ROLE learn IN SCHEMA shop
    GRANT USAGE, SELECT ON SEQUENCES TO shop_rw;

-- ---------------------------------------------------------------------
-- 7. 自检
-- ---------------------------------------------------------------------
\echo '--- 各角色在 shop 下的权限汇总 ---'
SELECT grantee,
       string_agg(DISTINCT privilege_type, ',' ORDER BY privilege_type) AS privs
FROM information_schema.role_table_grants
WHERE table_schema = 'shop'
  AND grantee IN ('shop_rw', 'shop_ro', 'shop_ops')
GROUP BY grantee
ORDER BY grantee;

\echo '--- 验证只读角色写不进去（下面这步应报 permission denied）---'
-- 在 psql 里手动试：
--   SET ROLE app_ro;
--   INSERT INTO shop.tenants VALUES (99, 'x', 'x', 'free', now());   -- 应失败
--   SELECT email FROM shop.customers LIMIT 1;                        -- 应报列权限不足
--   RESET ROLE;
