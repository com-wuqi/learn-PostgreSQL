-- 固定的教学数据；与 shop 的随机造数无关。所有对象随会话结束消失。
SET LOCAL statement_timeout = '10s';

CREATE TEMP TABLE w02_customers (
    customer_id integer PRIMARY KEY,
    country text
);
INSERT INTO w02_customers VALUES (1, 'US'), (2, 'CN'), (3, NULL), (4, 'US'), (5, 'JP'), (6, 'CN');

CREATE TEMP TABLE w02_orders (
    order_id integer PRIMARY KEY,
    customer_id integer NOT NULL REFERENCES w02_customers,
    status text NOT NULL,
    ordered_at timestamptz NOT NULL
);
INSERT INTO w02_orders VALUES
    (103, 1, 'pending',   '2026-01-01 12:00:00+00'),
    (105, 5, 'paid',      '2026-01-02 12:00:00+00'),
    (108, 1, 'paid',      '2026-01-03 12:00:00+00'),
    (106, 2, 'cancelled', '2026-01-02 12:00:00+00'),
    (102, 4, 'paid',      '2026-01-01 11:00:00+00'),
    (107, 1, 'paid',      '2026-01-02 12:00:00+00'),
    (109, 2, 'pending',   '2026-01-01 12:00:00+00');
