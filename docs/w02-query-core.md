# W02 · 查询核心

**起点**：能用 `psql` 连接本地练习库。只做本模块无需初始化 `shop`；需要连接方式时看[环境与操作](operations.md)。本模块分三小题，分别练稳定排序、NULL、保留左表。

## 1. 演示：先预测，再执行

在任意练习库的 `psql` 会话运行这两条查询，不需要创建表：

```sql
SELECT 9 = NULL AS unknown, 9 IS DISTINCT FROM NULL AS different;

SELECT n
FROM (VALUES (2), (1), (NULL)) AS demo(n)
ORDER BY n DESC NULLS LAST;
```

先猜：第一条两列分别是什么？第二条为什么需要明确 NULL 的位置？用 `\pset null '[NULL]'` 让 psql 把空值显示出来。

## 2. 练习：逐题改 TODO

只替换各文件中的占位 `SELECT`，保留 `CREATE TEMP VIEW`、列名和类型。验收会在同一个会话先创建[固定临时表](../checks/w02/fixture.sql)，再加载你的代码；不用碰 `db/` 或 `shop`。视图不保证返回顺序，验收按题目声明的列比较结果。

| 题目 | 输入 | 输出契约与边界 |
|---|---|---|
| [01 · 最近三笔订单](../practice/w02/01.sql) | `pg_temp.w02_orders`：`order_id integer`、`ordered_at timestamptz` | 最多三行，`position bigint` 从 1 连续排名，`order_id integer`；越新越靠前，同一时刻按较大的 ID 排在前面。夹具特意让同一时刻的订单跨越前三名边界。 |
| [02 · NULL 计数](../practice/w02/02.sql) | `pg_temp.w02_customers`：`customer_id integer`、`country text`（可为 NULL） | 恰好一行，五列均为 `bigint`：全体行数、国家未知、国家为 `US`、国家已知且非 `US`、非 `US` 或未知。空表时五列均为 0。 |
| [03 · 每客户已支付订单数](../practice/w02/03.sql) | 两张临时表，按 `customer_id integer` 关联；`w02_orders.status text` | `customer_id integer, paid_count bigint`，每个客户恰好一行。只计 `status = 'paid'`；没有订单、只有其他状态的客户也要出现且计为 0。 |

## 3. 检查 → 修正

```bash
bash scripts/check.sh w02 01
bash scripts/check.sh w02 02
bash scripts/check.sh w02 03
bash scripts/check.sh w02
```

默认连 `127.0.0.1:5432` 的 `pglearn`，用户 `learn`。可用 `PGHOST`、`PGPORT`、`PGDATABASE`、`PGUSER` 覆盖；用 `.pgpass` 或按提示输入密码。只在自己的练习库执行。未实现的 TODO 会在验收中失败（psql 文件运行错误退出码 3）；这是起点，不是安装故障。整组遇到第一处失败就停，按题号重跑即可。夹具不用随机种子，未覆盖的边界（如空表）还应自行推演。

## 4. 复盘 → 迁移到真实数据

- 同一时刻有多笔订单时，少了唯一的排序键会怎样？如何从上页最后一行继续查？
- `country <> 'US'` 和“非 US 或未知”有何区别？用你的五个计数写出两条守恒关系。
- 只在 `WHERE` 筛 `paid` 为什么会漏客户？为什么不能拿 `COUNT(*)` 直接数左连接结果？

三题验收通过且能解释这些边界后，在已初始化的 `shop` 用[原 W02 lab](../labs/w02_query_core.sql) 做 keyset 分页、支付重试与多维聚合；原 lab 的末尾是参考答案。把踩坑与改法记在个人复盘（可复制[模板](../notes/weekly-template.md)到 `notes/w02.md`）。
