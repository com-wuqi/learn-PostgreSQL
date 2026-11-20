-- =====================================================================
-- labs/w10_security.sql · W10 权限与安全：角色 / GRANT / search_path / RLS
-- ---------------------------------------------------------------------
-- 学习目标：
--   1. 读懂角色属性与对象权限：pg_roles、relacl、has_table_privilege / has_column_privilege
--   2. 亲手复现 search_path 劫持，记住"全限定名 + 固定 search_path + 不给 CREATE"三件套
--   3. 用 RLS + current_setting('app.tenant_id', true) 做租户隔离，理解 owner 绕过与 FORCE
--
-- 运行：psql -v ON_ERROR_STOP=1 -f labs/w10_security.sql   （以 learn 身份执行，零报错）
-- 预计时长：45–60 分钟
-- 注意：建角色、看 pg_hba.conf 明细要 superuser，这类语句全在注释里（标注 "在 sudo -u postgres psql 里执行"）；完整角色脚本见 db/00_roles.sql。
-- =====================================================================

\set ON_ERROR_STOP on

\echo '=== 环境快照：身份、search_path、RLS 开关、TLS ==='
SELECT current_user, session_user, current_database(),
       (SELECT rolsuper     FROM pg_roles WHERE rolname = current_user) AS is_super,
       (SELECT rolbypassrls FROM pg_roles WHERE rolname = current_user) AS bypass_rls;
SHOW search_path;
SELECT relname, relrowsecurity, relforcerowsecurity FROM pg_class
WHERE relnamespace = 'shop'::regnamespace AND relname IN ('tenants', 'orders', 'customers') ORDER BY relname;
SHOW ssl;

\echo '=== 现场演示：给 tenants 加租户隔离（演示完立刻恢复，别留到生产） ==='

ALTER TABLE shop.tenants ENABLE ROW LEVEL SECURITY;
ALTER TABLE shop.tenants FORCE ROW LEVEL SECURITY;   -- 不 FORCE，owner(learn) 照样看全表
DROP POLICY IF EXISTS lab_tenant_isolation ON shop.tenants;
CREATE POLICY lab_tenant_isolation ON shop.tenants FOR SELECT
    USING (tenant_id = nullif(current_setting('app.tenant_id', true), '')::int);

SELECT '未设置 app.tenant_id（fail-closed）' AS scenario, count(*) AS visible_rows FROM shop.tenants;
SELECT set_config('app.tenant_id', '2', false);
SELECT '已设置 app.tenant_id = 2' AS scenario, count(*) AS visible_rows FROM shop.tenants;

ALTER TABLE shop.tenants DISABLE ROW LEVEL SECURITY; ALTER TABLE shop.tenants NO FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS lab_tenant_isolation ON shop.tenants; SELECT set_config('app.tenant_id', '', false);

\echo '=== 练习 1：角色体系与表 / 列 / 序列三层授权 ==='
-- 需求：列出非内置角色及属性、找出"能登录 + 能绕过一切"的账号，查出 shop 的授权现状，并自查 learn 的表级/列级/序列级权限。
-- 提示：pg_ 开头是内置角色；relacl 为 NULL 表示只有 owner 默认权限；identity 列的序列叫 <表>_<列>_seq。

\echo '=== 练习 2：search_path 劫持 ==='
-- 需求：造一张临时表 orders 顶掉真表，证明不写 schema 前缀的 SQL 会读错表，再写出四条防护。
-- 提示：pg_temp 永远隐式排在 search_path 最前面（除非你显式列出它）。

\echo '=== 练习 3：RLS 租户隔离（orders 版） ==='
-- 需求：在事务里给 shop.orders 开 RLS + FORCE，写 SELECT / INSERT 两条策略，切 tenant_id 观察行数，最后 ROLLBACK。
-- 提示：只写 USING 不写 WITH CHECK，INSERT 能绕过；owner 不加 FORCE 就完全绕过 RLS。

\echo '=== 练习 4：pg_hba.conf 认证方式 ==='
-- 需求：说清 peer / scram-sha-256 / md5 / trust / cert 的适用场景，以及改完怎么生效、怎么看规则明细。
-- 提示：pg_hba.conf 按顺序匹配、第一条命中生效；看文件内容要 superuser 或 shell 权限。

-- ============ 参考答案（先自己写，再看这里） ============

-- 练习 1：
-- -- 1a 全部非内置角色（pg_ 开头是保留角色：pg_monitor、pg_read_all_data…，别删）
-- SELECT rolname, rolsuper, rolcanlogin, rolcreatedb, rolreplication, rolbypassrls FROM pg_roles WHERE rolname !~ '^pg_' ORDER BY rolsuper DESC;
-- -- 1b 能登录 + 能绕过一切的账号，除 postgres 外应该一个都没有
-- SELECT rolname FROM pg_roles WHERE rolsuper AND rolcanlogin AND rolname <> 'postgres';
-- -- 1c 表 / 序列的 ACL 原文：NULL 表示没有额外授权，只有 owner 的默认权限
-- SELECT c.relkind, c.relname, coalesce(c.relacl::text, '(NULL: 仅 owner)') AS acl
-- FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace WHERE n.nspname = 'shop' AND c.relkind IN ('r','S') ORDER BY 1, 2 LIMIT 12;
-- -- 1d 表级 / 列级：不读 ACL 也能问"我有没有这个权限"（列级 ACL 存在 pg_attribute.attacl）
-- SELECT has_table_privilege('learn', 'shop.customers', 'SELECT') AS sel_table, has_column_privilege('learn', 'shop.customers', 'email', 'SELECT') AS sel_email;
-- -- 1e 序列权限是独立一套：USAGE=nextval、SELECT=currval；缺 USAGE 写入直接失败
-- SELECT s.relname, has_sequence_privilege('learn', s.oid, 'USAGE') AS can_use FROM pg_class s
-- JOIN pg_namespace n ON n.oid = s.relnamespace WHERE n.nspname = 'shop' AND s.relkind = 'S';
-- -- 1f 建角色 / 授权 / 默认权限：在 sudo -u postgres psql 里执行（完整版见 db/00_roles.sql）
-- -- CREATE ROLE shop_ro NOLOGIN;  CREATE ROLE app_ro LOGIN PASSWORD '...' IN ROLE shop_ro;
-- -- GRANT USAGE ON SCHEMA shop TO shop_ro;  GRANT SELECT ON ALL TABLES IN SCHEMA shop TO shop_ro;
-- -- 列级授权别"先给表级再 REVOKE 列"：权限是叠加的，表级一给就全列可见
-- -- GRANT SELECT (customer_id, tenant_id, full_name) ON shop.customers TO shop_ro;
-- -- GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA shop TO app_rw;   -- 漏了 nextval 就 permission denied
-- -- ALTER DEFAULT PRIVILEGES FOR ROLE learn IN SCHEMA shop GRANT SELECT ON TABLES TO shop_ro;

-- 练习 2：
-- -- 2a 当前 search_path：$user 是与用户名同名的 schema；pg_temp 永远隐式排最前
-- SHOW search_path;
-- SELECT current_schemas(true) AS effective_order;
-- -- 2b 劫持：临时表当影子表，不写 schema 前缀的 SQL 会安静地读错表
-- CREATE TEMP TABLE IF NOT EXISTS orders (order_id bigint PRIMARY KEY, note text);
-- INSERT INTO orders VALUES (1, 'shadow') ON CONFLICT (order_id) DO NOTHING;
-- SELECT count(*) AS rows_seen FROM orders;        -- 1 行：影子表
-- SELECT count(*) AS real_rows FROM shop.orders;   -- 120000：全限定名才是真表
-- DROP TABLE IF EXISTS orders;
-- -- 2c 四条防护，缺一条都可能被穿：
-- -- 1) 代码里一律全限定名 shop.orders（ORM 模板里也别偷懒）；2) 给应用角色钉死
-- --    ALTER ROLE app_rw IN DATABASE pglearn SET search_path = shop, pg_catalog;
-- -- 3) REVOKE CREATE ON SCHEMA public FROM PUBLIC; 4) SECURITY DEFINER 函数里 SET search_path

-- 练习 3：
-- -- 3a relrowsecurity=false 是根本没开；开了没 FORCE，owner 仍然全见
-- SELECT relname, relrowsecurity, relforcerowsecurity FROM pg_class WHERE relnamespace = 'shop'::regnamespace AND relname IN ('orders', 'tenants');
-- -- 3b 完整做法（事务里试，ROLLBACK 不留痕；单独重跑前先 DROP POLICY IF EXISTS）
-- BEGIN;
-- ALTER TABLE shop.orders ENABLE ROW LEVEL SECURITY;
-- ALTER TABLE shop.orders FORCE ROW LEVEL SECURITY;
-- CREATE POLICY orders_read ON shop.orders FOR SELECT
--     USING (tenant_id = nullif(current_setting('app.tenant_id', true), '')::int);
-- CREATE POLICY orders_write ON shop.orders FOR INSERT
--     WITH CHECK (tenant_id = nullif(current_setting('app.tenant_id', true), '')::int);
-- SELECT set_config('app.tenant_id', '3', true);        -- true = 只在本事务内有效
-- SELECT count(*) AS tenant3_orders FROM shop.orders;   -- 只剩 tenant 3 的单
-- EXPLAIN (COSTS OFF) SELECT count(*) FROM shop.orders;  -- 计划里能看到 Policy Filter
-- ROLLBACK;
-- -- 3c 三个必须记住的事故点：
-- -- 只 ENABLE 不 FORCE：应用账号恰好是 owner 时测试全绿，上线却全表泄露；
-- -- 只写 USING 不写 WITH CHECK：SELECT 被过滤了，INSERT 却能塞进别的 tenant_id；
-- -- 池子里忘 set_config：策略匹配不到行，全部拒绝（fail-closed，比泄露好）。

-- 练习 4：
-- -- 4a pg_hba.conf 按顺序匹配、第一条命中生效。典型配置：
-- --    local   all   postgres             peer              # 本机维护
-- --    host    all   all    127.0.0.1/32  scram-sha-256
-- --    hostssl all   app_rw 10.0.0.0/8    scram-sha-256     # 这条只收 TLS
-- -- peer = 用 OS 用户名映射，只适合本机维护；trust = 任何人免密（等于把库送人）；
-- -- md5 已被 scram-sha-256 取代（password_encryption 要设 scram-sha-256）；cert = 客户端证书。
-- -- 4b 改完只需 SELECT pg_reload_conf();（不重启）；明细在 pg_hba_file_rules，要 superuser：
-- -- SELECT line_number, type, database, user_name, address, auth_method, error FROM pg_hba_file_rules;
-- -- 4c 普通账号能自查的：快照里的 SHOW ssl，以及下面这条
-- SELECT a.usename, a.application_name, s.ssl, s.version, s.cipher FROM pg_stat_ssl s JOIN pg_stat_activity a USING (pid);
-- -- SSL 只防链路窃听，防不了 SQL 注入和弱口令；要校验证书得 sslmode=verify-full。

-- ============ 收尾：确保 RLS 已关闭（幂等，重复执行无害） ============
ALTER TABLE shop.tenants DISABLE ROW LEVEL SECURITY;
ALTER TABLE shop.tenants NO FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS lab_tenant_isolation ON shop.tenants;
