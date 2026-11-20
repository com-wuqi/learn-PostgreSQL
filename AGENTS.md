# AGENTS.md · 给在本仓库工作的 AI agent

先读 [HANDOFF.md](HANDOFF.md)（状态、决策、验证方法、未验证清单），再读 [README.md](README.md)（学习者入口）。

## 这是什么

一个大学生的 16 周 PostgreSQL 学习仓库：路线图（`PLAN.md`）+ 可运行的练习库（`db/`）+ 16 个每周练习（`labs/`）+ 三个环境脚本（`scripts/`）。目标岗位是校招/初级后端、数据、运维。

## 铁律（改之前先确认）

1. **目标版本是 PostgreSQL 18**，但 `labs/` 里的 SQL 要能在 14+ 上跑（不要用 19 的新语法）。
2. **答案只能放在"参考答案"分隔线之后，且每行以 `-- ` 开头**。`labs/*.sql` 按原样执行必须**以非超级用户身份零报错**（练习题本身只留 `\echo`、只读热身、幂等 DDL）。
3. **`db/01_schema.sql` 是数据契约**：改它必须同步 `db/02_seed.sql`、受影响的 `labs/`、`README.md` 的数据表、`scripts/smoke-test.sh` 的断言、`VERIFICATION.md`。
4. **数据规模是硬约定**：`orders=120000`、`customers=20000`、`products=2000`、`events=500000`、`order_items≥300000`。分布是随机的，**练习里禁止断言具体分布行数**（如"paid 有 37412 行"）。
5. **环境是 Ubuntu 24.04 + bash**；PG 数据目录必须在 ext4（`/var/lib/postgresql/...`），绝不放 `/mnt/d`。脚本一律 `bash scripts/xxx.sh` 调用。
6. **`scripts/ubuntu-setup.sh`、`scripts/smoke-test.sh` 必须在 Ubuntu 上验证过才算数**；本机如果没有 psql，就别声称"跑通了"。
7. 教学风格：中文注释、直接、点出陷阱；不要写"显而易见"这类废话。

## 改完必须做的验证

```bash
bash -n scripts/*.sh                                   # 脚本语法
bash scripts/smoke-test.sh                             # 环境+数据+第一个 lab
for f in labs/w*.sql; do psql -h 127.0.0.1 -U learn -d pglearn -v ON_ERROR_STOP=1 -q -f "$f" >/dev/null || echo "FAILED $f"; done
```

没有数据库时的离线校验手段（语法解析器 / 嵌入式 PG）见 `HANDOFF.md` 第 4 节；注意解析器对中文密集文件会崩，不可作为 labs 的结论依据。

## 文档分工

| 文件 | 面向谁 | 别往里塞什么 |
|---|---|---|
| `README.md` | 学习者 | 设计理由、agent 约定 |
| `PLAN.md` | 学习者 | 环境排错细节 |
| `CHECKLIST.md` | 学习者 | 答案全文 |
| `VERIFICATION.md` | 双方 | 学习计划内容 |
| `HANDOFF.md` | 下一个会话（人/agent） | 重复的学习内容 |
| `AGENTS.md` | agent | 太长的背景 |

## 当前未完成（2026-11 交接时）

- `ubuntu-setup.sh` 与 `smoke-test.sh` 未在真实 Ubuntu 上执行过（这是第一优先）。
- `pg_dump`/PITR/主备只有命令序列，未实跑。
- 仓库尚未 `git init`。
- Capstone 形态（纯 SQL vs 最小 Go 服务）待用户决定。
