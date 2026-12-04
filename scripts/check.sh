#!/usr/bin/env bash
# 运行指定模块的固定数据验收，不重建 shop，也不要求先导入大样本。
set -euo pipefail

usage() {
    printf '用法：bash scripts/check.sh w02 [01|02|03]\n连接：PGHOST / PGPORT / PGDATABASE / PGUSER；用 .pgpass 或由 psql 提示输入密码。\n'
}

case "${1:-}" in
    -h|--help) usage; exit 0 ;;
    w02) ;;
    *) usage >&2; exit 2 ;;
esac

if (( $# > 2 )); then
    usage >&2
    exit 2
fi

case "${2-}" in
    '') exercises=(01 02 03) ;;
    01|02|03) exercises=("$2") ;;
    *) usage >&2; exit 2 ;;
esac

if ! command -v psql >/dev/null 2>&1; then
    printf '找不到 psql。先安装客户端并连接到本地练习库，见 docs/operations.md。\n' >&2
    exit 127
fi

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
files=(-f "$root/checks/w02/fixture.sql")
for exercise in "${exercises[@]}"; do
    files+=(-f "$root/practice/w02/$exercise.sql" -f "$root/checks/w02/$exercise.sql")
done

# 夹具和练习共享一个会话；验收成功也回滚，失败则断开并回滚未提交事务。
PGCLIENTENCODING=UTF8 psql -X --set=ON_ERROR_STOP=1 \
    --host="${PGHOST:-127.0.0.1}" --port="${PGPORT:-5432}" \
    --dbname="${PGDATABASE:-pglearn}" --username="${PGUSER:-learn}" \
    -c BEGIN "${files[@]}" -c ROLLBACK
printf 'PASS w02：所选验收全部通过\n'
