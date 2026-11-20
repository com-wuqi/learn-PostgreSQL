# 能力清单 · 60 道高频面试题 · 简历模板

对照打勾。**打勾的标准是"能不看资料讲清楚并现场写出 SQL"，不是"读过"**。
每题后面标了周次，答不上来就回那一周补。

---

## 一、能力清单（8 个模块，共 42 项）

### 1. SQL 查询（W1–W3）
- [ ] 能说清 `WHERE` / `GROUP BY` / `HAVING` / `ORDER BY` 的逻辑执行顺序
- [ ] 能正确处理 NULL（`IS NULL`、`NOT IN` 陷阱、`IS DISTINCT FROM`、`COALESCE`）
- [ ] 能写出五种 JOIN，并解释结果行数差异
- [ ] 能用窗口函数做每组 Top-N、环比、累计、去重
- [ ] 能用递归 CTE 遍历树
- [ ] 能读懂并改写 `EXISTS` / `IN` / `JOIN` 三种写法

### 2. 数据建模（W4）
- [ ] 能从一段需求画 ER 图并落成 DDL
- [ ] 能解释 1NF/2NF/3NF，以及什么时候故意反范式
- [ ] 能选主键（代理键 vs 自然键，`bigint` vs `uuid`）
- [ ] 能设计 `CHECK` / `UNIQUE` / 复合外键 / `EXCLUDE`
- [ ] 能说清"约束放库里还是放代码里"

### 3. 事务与并发（W5–W6）
- [ ] 能解释 ACID 在 PG 里各自靠什么实现
- [ ] 能复现不可重复读、幻读、写偏斜，并说明各隔离级别能不能防
- [ ] 能解释 MVCC、死元组、`VACUUM` 与表膨胀的关系
- [ ] 能用 `FOR UPDATE SKIP LOCKED` 写任务队列
- [ ] 能用 `pg_locks` + `pg_stat_activity` 定位阻塞
- [ ] 能说出长事务的三种危害

### 4. 索引（W7）
- [ ] 能解释 B-tree 结构与最左前缀
- [ ] 能给一条查询设计复合索引，并说明列顺序理由
- [ ] 知道部分索引、表达式索引、`INCLUDE` 覆盖索引
- [ ] 知道 GIN/GiST/BRIN 各适合什么数据
- [ ] 能说清"索引不是越多越好"的具体代价

### 5. 执行计划与优化（W8）
- [ ] 能读 `EXPLAIN (ANALYZE, BUFFERS)` 的 cost/rows/actual time/buffers
- [ ] 能判断优化器为什么选 Seq Scan
- [ ] 能改写深分页（keyset pagination）
- [ ] 能识别隐式类型转换导致索引失效
- [ ] 会用 `pg_stat_statements` 找最耗时的查询
- [ ] 能写一份"假设→基线→改动→结果→结论"的优化报告

### 6. PG 特色能力（W9）
- [ ] 能用 jsonb 查询 + GIN 索引
- [ ] 知道什么时候**不该**用 jsonb（该拆表）
- [ ] 能用 `ON CONFLICT` 做幂等写入
- [ ] 知道 range 类型与排他约束
- [ ] 知道内置全文检索不支持中文分词
- [ ] 知道分区表什么时候值得用

### 7. 运维与安全（W10–W12）
- [ ] 能设计"应用读写 + 只读报表 + 运维"三个角色
- [ ] 能用 RLS 做租户隔离，并知道 `FORCE` 的坑
- [ ] 知道 `search_path` 劫持怎么防
- [ ] 会 `pg_dump` / `pg_restore`（含并行、单表）
- [ ] 能搭流复制主备，知道复制槽的风险
- [ ] 会用 `pg_stat_activity` / `pg_stat_user_tables` / `pg_stat_statements` 做日常巡检
- [ ] 能说出 RTO 和 RPO，并用演练数据支撑

### 8. 工程集成（W13）
- [ ] 能解释参数化查询为什么能防注入
- [ ] 知道连接池三种模式的取舍
- [ ] 能设计一个请求的事务边界
- [ ] 知道迁移必须可回滚，并会写 up/down
- [ ] 能看出 ORM 生成的 SQL 哪里有问题

---

## 二、60 道高频题

### A. SQL 基础与 NULL（W1–W2）
1. `WHERE col = NULL` 为什么查不出东西？正确写法？
2. `COUNT(*)`、`COUNT(col)`、`COUNT(DISTINCT col)` 的区别？
3. `NOT IN (1, NULL)` 返回什么？怎么避开？
4. `char(10)` 和 `varchar(10)` 在比较时有什么坑？
5. `numeric` 和 `float8` 存金额，哪个会出问题，为什么？
6. `timestamptz` 和 `timestamp` 的区别？跨时区该用哪个？

### B. JOIN 与子查询（W2–W3）
7. `LEFT JOIN` 后在 `WHERE` 里过滤右表，为什么结果变成内连接？
8. `INNER` / `LEFT` / `FULL` / `CROSS` JOIN 的结果行数怎么估？
9. `EXISTS` 和 `IN` 什么时候不等价？性能差异从哪来？
10. `LATERAL` 和普通子查询的区别？举个必须用 LATERAL 的例子。
11. 自连接能解决什么问题？举个本库的例子。
12. `UNION` 和 `UNION ALL` 的区别？去重的代价是什么？

### C. 聚合与窗口（W3）
13. `WHERE` 和 `HAVING` 的执行顺序，为什么聚合函数不能写在 `WHERE` 里？
14. 窗口函数和 `GROUP BY` 的本质区别？
15. `ROW_NUMBER` / `RANK` / `DENSE_RANK` 在并列时分别怎么表现？
16. 怎么用窗口函数算"每个用户最近一次订单距今天数"？
17. 累计求和 `SUM() OVER (ORDER BY ...)` 的默认窗口范围是什么？不写 `ROWS BETWEEN` 会怎样？
18. 怎么对窗口函数的结果再过滤？

### D. 建模与约束（W4）
19. 主键和唯一索引的区别？主键一定是索引吗？
20. 外键能不能指向非唯一列？为什么？
21. `ON DELETE CASCADE` 用在什么场景会出事？
22. 复合外键 `(customer_id, tenant_id)` 解决什么问题？
23. 为什么不把订单总额 `total` 存成列？什么时候该存？
24. 唯一约束和 `EXCLUDE` 约束的区别？举个只能用后者的场景。

### E. 事务、隔离级别、MVCC（W5）
25. ACID 四条在 PG 里分别靠什么机制实现？
26. PG 的 `READ UNCOMMITTED` 实际是什么行为？
27. 不可重复读和幻读的区别？各自在哪个隔离级别被解决？
28. 什么是写偏斜？为什么 `REPEATABLE READ` 也防不住？PG 怎么解决？
29. `xmin` / `xmax` 是什么？对理解 MVCC 有什么用？
30. 死元组怎么产生？`VACUUM` 为什么必须跑？autovacuum 什么时候会失效？
31. 长事务为什么会让 vacuum 无法回收？`idle in transaction` 为什么危险？
32. `SAVEPOINT` 和嵌套事务的区别（PG 没有真正的嵌套事务）？

### F. 锁与并发（W6）
33. `FOR UPDATE` 和 `FOR NO KEY UPDATE` 的区别？
34. `SKIP LOCKED` 为什么适合做队列？它和被跳过行的最终归属是什么？
35. 什么是惊群？连接池 + `FOR UPDATE` 会不会有类似问题？
36. `ALTER TABLE` 加列/改类型会锁表吗？怎么做才不影响线上？
37. 死锁怎么产生？PG 怎么处理？线上怎么预防？
38. advisory lock 和行锁的本质区别？用在什么场景（如定时任务防重）？

### G. 索引与执行计划（W7–W8）
39. B-tree 索引为什么能加速范围查询？索引里存了什么？
40. 复合索引 `(a, b, c)` 能服务哪些查询？`WHERE b = ?` 能用吗？
41. 为什么索引列上做函数运算（`WHERE lower(email) = ?`）会失效？怎么救？
42. 隐式类型转换怎么会让索引失效？举个例子。
43. `Index Only Scan` 需要什么条件？为什么有时它还是去读堆？
44. `Bitmap Index Scan` 和普通 `Index Scan` 的区别？什么时候更优？
45. `EXPLAIN` 的 `rows` 估算和 `actual rows` 差 100 倍，可能是什么原因？
46. `OFFSET 100000 LIMIT 10` 为什么慢？怎么改？

### H. 备份、复制、监控（W11–W12）
47. 逻辑备份和物理备份的区别？各自适合什么场景？
48. `pg_dump` 备份能恢复到某个时间点吗？为什么？
49. PITR 需要哪三样东西？`archive_command` 失败会怎样？
50. 流复制和逻辑复制的区别？各适合什么？
51. 复制槽为什么会撑爆主库磁盘？
52. 同步复制和异步复制对 RPO 的影响？`synchronous_commit` 怎么调？
53. RTO 和 RPO 的定义？你做过的那次恢复演练，两个值各是多少？
54. 怎么找出"最慢的 10 条 SQL"？`pg_stat_statements` 装在哪一步？

### I. 安全与权限（W10）
55. 为什么应用账号不能是表 owner，更不能是 superuser？
56. `search_path` 劫持是怎么发生的？怎么防？
57. RLS 的 `ENABLE` 和 `FORCE` 差在哪？不写 `FORCE` 会怎样？
58. `pg_hba.conf` 的 `peer` 认证是什么？本地连不上先看哪里？

### J. 工程实践（W13）
59. 参数化查询为什么能防 SQL 注入？预编译还能带来什么？
60. 连接池的 `transaction` 模式和 `session` 模式的取舍？为什么 `SET` 在事务模式下要小心？

---

## 三、简历 bullet 模板

把 `<>` 换成你 capstone 的真实数字。**没有数字的 bullet 直接删掉**。

```
· 基于 PostgreSQL 18 设计多租户订单库存库（12 表、含复合外键/EXCLUDE 排他约束/<N> 万行数据），
  用 RLS 实现租户级数据隔离，应用账号与运维账号权限分离
· 通过复合索引 + 覆盖索引（INCLUDE）将 <核心查询> 的 P95 从 <X> ms 降到 <Y> ms
  （EXPLAIN ANALYZE 显示 Seq Scan -> Index Only Scan），并用 pg_stat_statements 定位全库最耗时 SQL
· 制定备份与恢复方案（pg_dump -Fc + WAL 归档 + PITR），完成误删演练，实测 RTO <N> 分钟、RPO <N> 秒
· 落地 <Flyway/Alembic> 迁移与 psycopg3/pgx 参数化访问，消除拼接 SQL 导致的注入面
```

## 四、3 分钟项目讲解结构

| 时间 | 内容 | 要点 |
|---|---|---|
| 0:00–0:30 | 背景与目标 | 一句话说清"给谁解决什么问题"，不要念需求文档 |
| 0:30–1:30 | 设计 | ER 图里的 2–3 个关键决策，以及**为什么**这么选（约束、索引、租户隔离） |
| 1:30–2:30 | 难点与解决 | 选 1 个真实问题（慢查询/锁冲突/恢复），讲你怎么定位、怎么验证 |
| 2:30–3:00 | 结果与反思 | 量化前后对比 + 一句"如果重做我会改什么" |

**准备追问**（面试官一定会问）：
- 数据量翻 100 倍，哪里先崩？
- 这个索引为什么是这三列，换个顺序会怎样？
- 你的 RTO 数字怎么测的？真出事了能复现吗？
- 如果两个请求同时扣最后一件库存，你的 SQL 会怎样？
