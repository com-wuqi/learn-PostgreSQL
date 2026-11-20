-- =====================================================================
-- labs/w16_interview_drills.sql · W16 面试冲刺：21 道快问快答（全只读）
-- =====================================================================
-- 学习目标：
--   1. 30 秒内讲清窗口函数、索引最左前缀、执行计划三件事
--   2. 把 MVCC/vacuum、锁与 SKIP LOCKED、备份/PITR 讲成"因为…所以…"
--   3. 认得出 RLS/search_path、jsonb/GIN、深分页、N+1 这些高频陷阱
-- 运行：psql -v ON_ERROR_STOP=1 -f labs/w16_interview_drills.sql
-- 预计时长：60 分钟（每题先自答 60 秒，再对末尾答案）
-- 说明：本文件只读；答案里"关键词"一行 = 面试官想听到的术语，背熟它
-- =====================================================================

\echo '=== 练习 1：窗口函数——每个客户最近 3 单 ==='
-- 需求：取 tenant 1 每个客户最近 3 单。｜ 提示：ROW_NUMBER() 不能进 WHERE，套子查询再过滤 rn。

\echo '=== 练习 2：窗口函数——按天累计销售额 ==='
-- 需求：每个租户按天累计销售额。｜ 提示：默认 frame 是 RANGE ... CURRENT ROW，含并列值。

\echo '=== 练习 3：窗口函数——用 LAG 算环比 ==='
-- 需求：每个租户月度销售额的环比。｜ 提示：lag() 首行是 NULL，除法要 NULLIF 防除零。

\echo '=== 练习 4：索引与最左前缀 ==='
-- 需求：已有 (tenant_id, ordered_at DESC)，哪些查询能用、哪些不能。｜ 提示：前缀必须连续。

\echo '=== 练习 5：表达式索引 ==='
-- 需求：WHERE lower(email) = $1 为什么不走普通 email 索引。｜ 提示：索引里存的是原值。

\echo '=== 练习 6：部分索引 ==='
-- 需求：jobs 表只查 pending，怎么让索引只覆盖热行。｜ 提示：seed 里其实已经给了一个。

\echo '=== 练习 7：覆盖索引与 Index Only Scan ==='
-- 需求：让订单查询只读索引不回表。｜ 提示：INCLUDE 列 + visibility map（要 vacuum）。

\echo '=== 练习 8：执行计划——估算与真实差 100 倍 ==='
-- 需求：EXPLAIN ANALYZE 里 rows=1000 / actual rows=100000 说明什么、怎么查。｜ 提示：先看统计信息。

\echo '=== 练习 9：执行计划——Nested Loop 还是 Hash Join ==='
-- 需求：优化器凭什么选连接算法。｜ 提示：外表大小 × 内表索引 × work_mem。

\echo '=== 练习 10：事务与隔离级别 ==='
-- 需求：PG 的 RC / RR / Serializable 各是什么语义。｜ 提示：PG 的 RR 已经不会幻读。

\echo '=== 练习 11：长事务为什么让表膨胀 ==='
-- 需求：解释长事务与膨胀的因果链。｜ 提示：从 xmin 说起，再看谁在持锁占连接。

\echo '=== 练习 12：MVCC 与 vacuum ==='
-- 需求：UPDATE 一行到底发生了什么、autovacuum 何时来。｜ 提示：新版本 + 旧版本 + 阈值公式。

\echo '=== 练习 13：锁——FOR UPDATE 家族 ==='
-- 需求：FOR UPDATE / FOR NO KEY UPDATE / FOR SHARE 的差别。｜ 提示：外键检查是关键线索。

\echo '=== 练习 14：锁——SKIP LOCKED 队列 ==='
-- 需求：多 worker 抢任务不互相阻塞。｜ 提示：jobs 表就是原料，锁会随事务释放。

\echo '=== 练习 15：备份——pg_dump 还是 pg_basebackup ==='
-- 需求：两种备份的适用面与代价。｜ 提示：逻辑 vs 物理，先问"要不要单表恢复"。

\echo '=== 练习 16：备份——PITR 的三个前提 ==='
-- 需求：PITR 需要哪些前置条件与恢复参数。｜ 提示：没有归档的 WAL，时间点恢复是空谈。

\echo '=== 练习 17：复制——物理流复制 vs 逻辑复制 ==='
-- 需求：两种复制的粒度、限制与风险。｜ 提示：复制槽是双刃剑。

\echo '=== 练习 18：安全——RLS 与 search_path ==='
-- 需求：多租户 RLS 怎么写、search_path 攻击怎么防。｜ 提示：表 owner 默认绕过 RLS。

\echo '=== 练习 19：jsonb 与 GIN ==='
-- 需求：attributes 上用 @> 判断 JSON 包含，该建什么索引。｜ 提示：GIN 有两个 opclass。

\echo '=== 练习 20：分页优化 ==='
-- 需求：OFFSET 100000 很慢，改成什么。｜ 提示：keyset/seek 分页，排序键要唯一。

\echo '=== 练习 21：N+1 查询 ==='
-- 需求：怎么发现并消除 ORM 的 N+1。｜ 提示：先量化往返次数，再谈优化。

-- ============ 参考答案（先自己写，再看这里） ============

-- 练习 1：row_number() OVER (PARTITION BY customer_id ORDER BY ordered_at DESC) 放子查询，外层 WHERE rn <= 3。
--   关键词：窗口在 WHERE/GROUP BY 之后执行、不能进 WHERE、PARTITION BY 不减行、索引 (customer_id, ordered_at DESC) 免排序。
-- 练习 2：sum(total) OVER (PARTITION BY tenant_id ORDER BY day ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)。
--   关键词：ROWS 精确到行、RANGE 含 peer 行（同日多行一起累计）、窗口结果不能在同一层 WHERE 过滤。
-- 练习 3：lag(amount) OVER (PARTITION BY tenant_id ORDER BY month)，再用 (amount - prev) / NULLIF(prev, 0)。
--   关键词：lag/lead 不聚合、首行 NULL、整数除法会截断要转 numeric、先 CTE 聚合再开窗。
-- 练习 4：能用：tenant_id 单列 / tenant_id + 时间范围 / tenant_id + 时间等值；不能用：只按 ordered_at。
--   索引序 DESC 要匹配 ORDER BY 才免 Sort；范围列之后的列不再参与索引定位。
--   关键词：最左前缀、等值列在前范围列在后、索引序与 ORDER BY 一致、PG 没有跳跃扫描（skip scan）。
-- 练习 5：CREATE INDEX ON shop.customers (lower(email)); 查询表达式必须与索引表达式逐字一致。
--   关键词：表达式索引、函数必须 immutable、或统一小写存储、WHERE 里别包函数。
-- 练习 6：已有 jobs_pending_idx ON shop.jobs (created_at) WHERE status = 'pending'；查询必须带该谓词。
--   关键词：部分索引体积小写放大低、谓词要被查询蕴含、谓词列频繁变更会失去 HOT 更新。
-- 练习 7：CREATE INDEX ... ON shop.orders (customer_id, ordered_at DESC) INCLUDE (status)。
--   Index Only Scan 要求列都在索引里且页面 all-visible（vacuum 过），否则看 Heap Fetches 回表。
--   关键词：INCLUDE 只存不参与排序、index-only scan 依赖 visibility map、回表代价。
-- 练习 8：常见原因：统计过期/采样不足、列间相关性、函数包裹列没统计、数据倾斜。
--   处理顺序：ANALYZE → 提高 statistics target → CREATE STATISTICS → 表达式索引 → 改写查询。
--   关键词：估算是代价模型的输入、估错就选错连接方式、扩展统计、EXPLAIN (ANALYZE, BUFFERS) 对照。
-- 练习 9：外表小且内表有索引 → Nested Loop；两边都大 → Hash Join；输入有序 → Merge Join。
--   关键词：NL 怕行数估错（循环次数爆炸）、Hash 怕 work_mem（Batches>1 落盘）、Merge 怕排序。
-- 练习 10：PG 无 read uncommitted（映射成 RC）；RC 每条语句新快照；RR 整事务一个快照、无幻读；Serializable=SSI。
--   关键词：快照隔离、SSI、40001 整事务重试、RC 下同一语句两次结果可不同、RR 并发更新也会 40001。
-- 练习 11：长事务持住快照，xmin 之后的 dead tuple 收不掉 → 表/索引膨胀；还持锁挡 DDL、占连接。
--   关键词：xmin horizon、vacuum 只清"比最老快照更老"的死行、锁等待、连接池耗尽、idle in transaction。
-- 练习 12：UPDATE = 插新版本 + 旧版本标 dead；autovacuum 触发 ≈ threshold + scale_factor × reltuples。
--   查 pg_stat_user_tables 的 n_dead_tup/last_autovacuum；VACUUM 不还盘给 OS，要 VACUUM FULL/pg_repack。
--   关键词：MVCC、dead tuple、bloat、visibility map、xid 回卷（wraparound）是老库头号风险。
-- 练习 13：FOR UPDATE 最强（阻塞其他写与 FOR UPDATE）；FOR NO KEY UPDATE 弱一档（不改唯一键、不阻塞外键检查）；
--   FOR SHARE 是共享锁；普通 SELECT 不被阻塞（MVCC 读旧版本）。
--   关键词：行锁不挡读、锁顺序一致防死锁、advisory lock 做应用级互斥、避免表锁升级。
-- 练习 14：SELECT job_id FROM shop.jobs WHERE status='pending' ORDER BY created_at LIMIT 1 FOR UPDATE SKIP LOCKED;
--   再 UPDATE ... SET status='running' RETURNING *。关键词：非阻塞、不保证 FIFO、锁随事务释放、僵死任务要超时回收。
-- 练习 15：pg_dump 逻辑备份（单表/跨版本/跨架构可恢复，慢，不含角色表空间）；pg_basebackup 物理整簇（快，PITR 基础，同版本）。
--   关键词：逻辑 vs 物理、一致性快照、RPO、pg_dumpall 才带角色权限、dump 期间的写入不在包里。
-- 练习 16：前提：wal_level=replica、archive_mode=on 且 archive_command 持续成功、一份 base backup。
--   恢复：restore_command + recovery_target_time(UTC) + recovery_target_action='pause' + recovery.signal（PG12+）。
--   关键词：WAL 归档、recovery_target_time/inclusive、时间线、先 pause 校验再 promote。
-- 练习 17：物理流复制：整簇、只读副本、同版本；同步/异步由 synchronous_commit + synchronous_standby_names 决定。
--   逻辑复制：表级、可跨版本、可双向，但不复制 DDL/序列，需要 replica identity。
--   关键词：物理 vs 逻辑、同步复制推高提交延迟、复制槽防 WAL 被删但会撑爆磁盘、hot_standby_feedback 拖住 vacuum。
-- 练习 18：ENABLE ROW LEVEL SECURITY + CREATE POLICY p ON t USING (tenant_id = current_setting('app.tenant_id')::int)。
--   表 owner 默认绕过 RLS（要 FORCE）；SECURITY DEFINER 函数写死 SET search_path=pg_catalog,public，public 收回 CREATE。
--   关键词：RLS 是最后防线、owner bypass、pg_temp 同名对象攻击、search_path 劫持、最小权限。
-- 练习 19：GIN (jsonb_ops) 支持 @>、?、?|；jsonb_path_ops 只支持 @>/@?/@@ 但更小更快；单键等值用表达式 btree。
--   关键词：@> 走 GIN、jsonb_path_ops、表达式 btree (attributes->>'brand')、jsonb 没有列级统计。
-- 练习 20：WHERE (ordered_at, order_id) < ($1, $2) ORDER BY ordered_at DESC, order_id DESC LIMIT 20（keyset）。
--   排序键必须唯一/加 tiebreaker，否则跳行或重复；排序列有 NULL 要显式 NULLS LAST；不支持跳页。
--   关键词：keyset/seek 分页 O(1) 定位、OFFSET 是线性丢弃、索引顺序与 ORDER BY 完全一致、深分页别用 OFFSET。
-- 练习 21：pg_stat_statements 里同一语句 calls 暴涨即 N+1；用 JOIN/预加载、批量 IN、LATERAL、DataLoader 合并。
--   关键词：N+1、批量查询、JOIN 预加载、往返次数、pg_stat_statements 量化。
