#!/usr/bin/env bash
# =====================================================================
# scripts/smoke-test.sh · 一条命令验证"环境 + 数据 + 第一个练习"全部就绪
# ---------------------------------------------------------------------
# 用法：bash scripts/smoke-test.sh
#
# 它做的事（顺序执行，任何一步失败立刻中止并打印原因）：
#   1. 预检：psql 在不在、服务起没起、learn 能不能连上 pglearn
#   2. 重建 shop schema（db/01_schema.sql）
#   3. 灌数据（db/02_seed.sql，约 30 万+ 行，10-30 秒）
#   4. 校验规模：12 张表 / orders=120000 / order_items>=300000 / events=500000
#   5. 跑 labs/w01_psql_basics.sql（必须零报错）
#
# 成功时最后一行是：ALL CHECKS PASSED
# 失败时最后一行是：SMOKE TEST FAILED，并指出是哪一步。
# =====================================================================
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DB_HOST="${DB_HOST:-127.0.0.1}"
DB_PORT="${DB_PORT:-5432}"
DB_NAME="${DB_NAME:-pglearn}"
DB_ROLE="${DB_ROLE:-learn}"
DB_PASS="${DB_PASS:-learn}"
export PGPASSWORD="${DB_PASS}"

RED=$'\033[31m'; GRN=$'\033[32m'; YEL=$'\033[33m'; DIM=$'\033[2m'; RST=$'\033[0m'
CUR_STEP="启动"
STEP_NO=0
PASS_CNT=0

on_err() {
    local code=$?
    printf '\n%s[fail]%s 第 %s 步「%s」失败（退出码 %s）\n' "$RED" "$RST" "$STEP_NO" "$CUR_STEP" "$code" >&2
    printf '%s      请把上面的报错原文贴进 notes/ 或直接问我，不要自己猜着改。%s\n' "$DIM" "$RST" >&2
    printf '\n%sSMOKE TEST FAILED%s\n' "$RED" "$RST" >&2
    exit "$code"
}
trap on_err ERR

step() {
    STEP_NO=$((STEP_NO + 1))
    CUR_STEP="$1"
    printf '\n%s[%s/5]%s %s\n' "$DIM" "$STEP_NO" "$RST" "$1"
}

pass() { PASS_CNT=$((PASS_CNT + 1)); printf '  %s[ ok ]%s %s\n' "$GRN" "$RST" "$*"; }
note() { printf '  %s%s%s\n' "$DIM" "$*" "$RST"; }

PSQL=(psql -X -q -v ON_ERROR_STOP=1 -h "$DB_HOST" -p "$DB_PORT" -U "$DB_ROLE" -d "$DB_NAME")

# ---------------------------------------------------------------------
step "预检：客户端、服务、连接"
# ---------------------------------------------------------------------
command -v psql >/dev/null 2>&1 || {
    printf '%s没有 psql。%s\n先执行：bash scripts/ubuntu-setup.sh\n' "$RED" "$RST" >&2
    exit 1
}
note "客户端：$(psql --version)"
pass "psql 可用"

if command -v pg_isready >/dev/null 2>&1; then
    pg_isready -h "$DB_HOST" -p "$DB_PORT" >/dev/null 2>&1 || {
        printf '%s服务没起来：%s %s:%s 无响应。\n先执行：bash scripts/ubuntu-setup.sh\n' \
            "$RED" "$RST" "$DB_HOST" "$DB_PORT" >&2
        exit 1
    }
    pass "服务在 ${DB_HOST}:${DB_PORT} 监听"
fi

"${PSQL[@]}" -tAc 'SELECT 1' >/dev/null 2>&1 || {
    printf '%s连不上数据库 %s（用户 %s）。%s\n' "$RED" "$DB_NAME" "$DB_ROLE" "$RST" >&2
    printf '先执行：bash scripts/ubuntu-setup.sh\n' >&2
    exit 1
}
pass "以 ${DB_ROLE} 身份连上 ${DB_NAME}（$( "${PSQL[@]}" -tAc 'SHOW server_version' )）"

# ---------------------------------------------------------------------
step "重建 shop schema（db/01_schema.sql）"
# ---------------------------------------------------------------------
[ -f "$ROOT/db/01_schema.sql" ] || { printf '缺少 %s\n' "$ROOT/db/01_schema.sql" >&2; exit 1; }
T0=$(date +%s)
"${PSQL[@]}" -f "$ROOT/db/01_schema.sql" >/dev/null
pass "12 张表建好（$(($(date +%s) - T0))s）"

# ---------------------------------------------------------------------
step "灌练习数据（db/02_seed.sql）"
# ---------------------------------------------------------------------
[ -f "$ROOT/db/02_seed.sql" ] || { printf '缺少 %s\n' "$ROOT/db/02_seed.sql" >&2; exit 1; }
T0=$(date +%s)
"${PSQL[@]}" -f "$ROOT/db/02_seed.sql" >/dev/null
pass "数据就绪（约 1.1M 行，$(($(date +%s) - T0))s）"

# ---------------------------------------------------------------------
step "校验规模"
# ---------------------------------------------------------------------
check_eq() {
    local label="$1" got="$2" want="$3"
    if [ "$got" = "$want" ]; then
        pass "$label = $got"
    else
        printf '  %s[ bad ]%s %s 期望 %s，实际 %s\n' "$RED" "$RST" "$label" "$want" "$got" >&2
        return 1
    fi
}
check_ge() {
    local label="$1" got="$2" floor="$3"
    if [ "$got" -ge "$floor" ]; then
        pass "$label = $got (>= $floor)"
    else
        printf '  %s[ bad ]%s %s 期望 >= %s，实际 %s\n' "$RED" "$RST" "$label" "$floor" "$got" >&2
        return 1
    fi
}

check_eq "shop 下普通表数量" "$("${PSQL[@]}" -tAc "SELECT count(*) FROM pg_class c JOIN pg_namespace s ON s.oid=c.relnamespace WHERE s.nspname='shop' AND c.relkind='r'")" "12"
check_eq "customers" "$("${PSQL[@]}" -tAc 'SELECT count(*) FROM shop.customers')" "20000"
check_eq "orders"    "$("${PSQL[@]}" -tAc 'SELECT count(*) FROM shop.orders')" "120000"
check_ge "order_items" "$("${PSQL[@]}" -tAc 'SELECT count(*) FROM shop.order_items')" "300000"
check_eq "events"    "$("${PSQL[@]}" -tAc 'SELECT count(*) FROM shop.events')" "500000"

# 统计信息必须存在，否则 W7/W8 的执行计划全是错的
check_eq "已 ANALYZE 的表数" "$("${PSQL[@]}" -tAc "SELECT count(*) FROM pg_stat_user_tables WHERE schemaname='shop' AND last_analyze IS NOT NULL")" "12"

# ---------------------------------------------------------------------
step "跑第一个练习（labs/w01_psql_basics.sql）"
# ---------------------------------------------------------------------
LAB="$ROOT/labs/w01_psql_basics.sql"
if [ ! -f "$LAB" ]; then
    printf '缺少 %s（lab 文件没生成，仓库不完整）\n' "$LAB" >&2
    exit 1
fi
"${PSQL[@]}" -f "$LAB" >/dev/null
pass "w01 零报错执行"

# ---------------------------------------------------------------------
printf '\n%s----------------------------------------%s\n' "$DIM" "$RST"
printf '%s通过检查：%s 项\n' "$GRN" "$PASS_CNT"
cat <<EOF

${GRN}ALL CHECKS PASSED${RST}

接下来：

  psql -h 127.0.0.1 -U ${DB_ROLE} -d ${DB_NAME}   # 连进去随便敲
  less PLAN.md                                     # 从 W0 开始
  bash scripts/env-check.sh                        # 随时做体检

EOF
