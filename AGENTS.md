# 给在本仓库工作的 AI 导师

- **接续学习**：先读 [README](README.md) 的当前进度，再读当前模块文档。按「演示 → 自己写 → 验收 → 修正 → 复盘」推进。学员编辑 `practice/`，导师解释、给一条提示、运行验收、指出失败边界。除非学员明确要答案，不填写 TODO，也不覆盖已有作答。
- **建设练习**：先读[交接](HANDOFF.md)。每次迁移一个小模块：先写输入、输出和边界；同步交付合法但未实现的骨架、固定临时夹具、稳定验收和复盘题。验收比较行为而非 SQL 写法；确认 TODO 可执行但未通过，正确行为能通过。原 `labs/` 保留，参考答案仍放在文件末尾的 `参考答案` 分隔线后且每行以 `-- ` 开头。
- **变更练习库**：`db/01_schema.sql` 是数据契约；改动要检查 seed、受影响的 labs、[操作文档](docs/operations.md)数据表、冒烟断言及[验证报告](VERIFICATION.md)。原 seed 只对固定规模做断言：`orders=120000`、`customers=20000`、`products=2000`、`events=500000`、`order_items≥300000`；不锁死随机分布。
- **验证环境**：主线 PostgreSQL 18，`labs/` SQL 保持 14+ 兼容、以普通角色可运行。脚本用 `bash`；原生 Ubuntu 24.04 的数据目录在 ext4，不在 `/mnt/d`。在[验证报告](VERIFICATION.md)明确区分真实 Ubuntu、其他环境和未实跑。冒烟会重建 `shop`，只对可丢弃实例执行。

```bash
for f in scripts/*.sh; do bash -n "$f" || exit 1; done
bash scripts/check.sh w02             # 不依赖 shop；未作答时应非零退出
bash scripts/smoke-test.sh            # 仅限可重建的本地练习库
for f in labs/w*.sql; do
    psql -X -h 127.0.0.1 -U learn -d pglearn -v ON_ERROR_STOP=1 -q -f "$f" >/dev/null || break
done
```
