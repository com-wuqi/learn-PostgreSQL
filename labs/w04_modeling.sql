-- =====================================================================
-- W04 · 建模：电商订单 + 库存，让约束替你挡住脏数据
-- ---------------------------------------------------------------------
-- 学习目标：
--   1. 选主键：代理键 vs 自然键、identity vs uuid、复合主键的适用场景
--   2. 用外键级联策略 + CHECK + 复合唯一键 + 复合外键挡住跨租户/负库存/重复 SKU
--   3. 用 tstzrange + EXCLUDE 让"同一商品时段不重叠"由索引保证
--
-- 运行：psql -v ON_ERROR_STOP=1 -f labs/w04_modeling.sql
-- 预计：45 分钟（写完用 \d 逐张验收）
-- 说明：全部 DDL 落在独立 schema lab_w04，可反复执行，不碰 shop。
-- =====================================================================

DROP SCHEMA IF EXISTS lab_w04 CASCADE;
CREATE SCHEMA lab_w04;

-- EXCLUDE 要在一个索引里混用 = 和 &&，必须装 btree_gist（01_schema 已装，这里兜一次）
CREATE EXTENSION IF NOT EXISTS btree_gist;

\echo '=== 练习 1：租户 + 商品，先想清楚主键选什么 ==='
-- 需求：建 lab_w04.tenants 和 products；products 用 bigint identity 做主键，并保证同一租户下 SKU 唯一。
-- 提示：UNIQUE (tenant_id, sku) 才是业务唯一键；再补 UNIQUE (product_id, tenant_id) 给下游做复合外键。
-- 写：

\echo '=== 练习 2：客户 + 订单，用复合外键锁死跨租户 ==='
-- 需求：建 customers 和 orders；订单的 (customer_id, tenant_id) 必须整体指向同一租户的同一客户；status 只能取 6 个值；发货时间不早于下单时间。
-- 提示：复合外键要求被引用侧有对应 UNIQUE；单列 FK 挡不住"订单 A 租户、客户 B 租户"。
-- 写：

\echo '=== 练习 3：订单明细，复合主键 + 级联删除 ==='
-- 需求：建 order_items，主键 (order_id, line_no)；删订单时明细跟着删；商品被引用后不许随便删；折后金额不能为负。
-- 提示：CASCADE 只用在"订单→明细"这类真正的从属关系；CHECK (discount <= unit_price * quantity) 才挡得住负金额。
-- 写：

\echo '=== 练习 4：库存，1:1 关系与跨列 CHECK ==='
-- 需求：建 inventory，一个商品最多一行库存；on_hand、reserved 非负，且已预占不能超过在手量。
-- 提示：把 product_id 同时当主键和外键就是 1:1；跨列比较写成表级 CHECK 最清楚。
-- 写：

\echo '=== 练习 5：库存预占，tstzrange + EXCLUDE 防时段重叠 ==='
-- 需求：建 reservations，同一商品的预占时间段不许重叠；区间不能为空、不能无界。
-- 提示：EXCLUDE USING gist (product_id WITH =, during WITH &&) 需要 btree_gist；无界上界等于永久占用，先用 CHECK 挡掉。
-- 写：

-- ============ 参考答案（先自己写，再看这里） ============

-- 练习 1：代理键用 identity（顺序插入对 B-tree 友好）；SKU 是业务键、会变，不做主键
-- CREATE TABLE lab_w04.tenants (      -- Name: tenants; Type: TABLE; Schema: lab_w04; Owner: -
--     tenant_id int PRIMARY KEY,
--     slug      text NOT NULL UNIQUE,
--     plan      text NOT NULL DEFAULT 'free' CHECK (plan IN ('free','pro','enterprise'))
-- );
-- CREATE TABLE lab_w04.products (     -- Name: products; Type: TABLE; Schema: lab_w04; Owner: -
--     product_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
--     tenant_id  int NOT NULL REFERENCES lab_w04.tenants (tenant_id) ON DELETE RESTRICT,
--     sku        text NOT NULL,  price numeric(12,2) NOT NULL CHECK (price >= 0),
--     active     boolean NOT NULL DEFAULT true,
--     CONSTRAINT products_tenant_sku_key UNIQUE (tenant_id, sku),        -- 防同租户重复 SKU
--     CONSTRAINT products_id_tenant_key  UNIQUE (product_id, tenant_id)  -- 给下游复合 FK
-- );
-- GENERATED ALWAYS 下 INSERT 不能自带 id，除非写 OVERRIDING SYSTEM VALUE。
-- 练习 2：
-- CREATE TABLE lab_w04.customers (    -- Name: customers; Type: TABLE; Schema: lab_w04; Owner: -
--     customer_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
--     tenant_id   int NOT NULL REFERENCES lab_w04.tenants (tenant_id) ON DELETE RESTRICT,
--     email       text NOT NULL CHECK (email = lower(email) AND position('@' IN email) > 1),
--     country     text CHECK (country ~ '^[A-Z]{2}$'),      -- text+CHECK 比 char(2) 干净
--     CONSTRAINT customers_tenant_email_key UNIQUE (tenant_id, email),
--     CONSTRAINT customers_id_tenant_key    UNIQUE (customer_id, tenant_id)
-- );
-- CREATE TABLE lab_w04.orders (       -- Name: orders; Type: TABLE; Schema: lab_w04; Owner: -
--     order_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
--     tenant_id int NOT NULL, customer_id bigint NOT NULL,
--     status text NOT NULL CHECK (status IN
--         ('pending','paid','shipped','delivered','cancelled','refunded')),
--     ordered_at timestamptz NOT NULL DEFAULT now(),  shipped_at timestamptz,
--     total numeric(12,2) NOT NULL DEFAULT 0 CHECK (total >= 0),
--     CONSTRAINT orders_ship_after_order CHECK (shipped_at IS NULL OR shipped_at >= ordered_at),
--     CONSTRAINT orders_customer_tenant_fk FOREIGN KEY (customer_id, tenant_id)
--         REFERENCES lab_w04.customers (customer_id, tenant_id) ON DELETE RESTRICT
-- );
-- 复合外键一次挡两类错：客户不存在，以及订单挂到别租户的客户上。

-- 练习 3：
-- CREATE TABLE lab_w04.order_items (  -- Name: order_items; Type: TABLE; Schema: lab_w04; Owner: -
--     order_id bigint NOT NULL,  line_no smallint NOT NULL CHECK (line_no > 0),
--     product_id bigint NOT NULL REFERENCES lab_w04.products (product_id) ON DELETE RESTRICT,
--     quantity int NOT NULL CHECK (quantity > 0),
--     unit_price numeric(12,2) NOT NULL CHECK (unit_price >= 0),
--     discount   numeric(12,2) NOT NULL DEFAULT 0 CHECK (discount >= 0),
--     PRIMARY KEY (order_id, line_no),        -- 天然防同一订单重复行号
--     FOREIGN KEY (order_id) REFERENCES lab_w04.orders (order_id) ON DELETE CASCADE,
--     CONSTRAINT order_items_discount_ok CHECK (discount <= unit_price * quantity)
-- );
-- 级联策略：明细是订单的从属数据 -> CASCADE；商品被流水引用 -> RESTRICT（删商品先看流水）。
-- 练习 4：
-- CREATE TABLE lab_w04.inventory (    -- Name: inventory; Type: TABLE; Schema: lab_w04; Owner: -
--     product_id bigint PRIMARY KEY REFERENCES lab_w04.products (product_id) ON DELETE CASCADE,
--     on_hand int NOT NULL DEFAULT 0,  reserved int NOT NULL DEFAULT 0,
--     CONSTRAINT inventory_nonneg CHECK (on_hand >= 0 AND reserved >= 0),
--     CONSTRAINT inventory_reserved_le_on_hand CHECK (reserved <= on_hand)
-- );
-- 最后一条比"代码里判断"可靠：两个事务各预占一半，只有数据库能兜住。

-- 练习 5：
-- CREATE TABLE lab_w04.reservations ( -- Name: reservations; Type: TABLE; Schema: lab_w04; Owner: -
--     reservation_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
--     product_id bigint NOT NULL,  tenant_id int NOT NULL,  qty int NOT NULL CHECK (qty > 0),
--     during tstzrange NOT NULL,
--     CONSTRAINT reservations_bounded CHECK (NOT isempty(during)
--         AND lower(during) IS NOT NULL AND upper(during) IS NOT NULL),
--     CONSTRAINT reservations_product_fk FOREIGN KEY (product_id, tenant_id)
--         REFERENCES lab_w04.products (product_id, tenant_id) ON DELETE CASCADE,
--     CONSTRAINT reservations_no_overlap
--         EXCLUDE USING gist (product_id WITH =, during WITH &&)
-- );
-- tstzrange 默认 [) 半开：相邻的 [1日,3日) 与 [3日,5日) 不算重叠；
-- 插入重叠区间会报 SQLSTATE 23P01 exclusion_violation，而不是悄悄覆盖。

\echo '--- 写完用 \d lab_w04.orders 看约束、\d lab_w04.reservations 看 EXCLUDE ---'
