#!/usr/bin/env bash
# =====================================================================
# scripts/env-check.sh · 学习环境体检（只读，不改任何东西）
# ---------------------------------------------------------------------
# 用法：bash scripts/env-check.sh
#
# 回答三个问题：
#   1. 系统/客户端/服务端版本对不对？（Ubuntu 24.04 + PostgreSQL 18）
#   2. 练习库和练习数据还在不在？
#   3. 仓库文件齐不齐、/mnt/d 可不可写？
#
# 任何一项失败都不会中断，最后给汇总。要"硬失败"请跑 scripts/smoke-test.sh。
# =====================================================================
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DB_HOST="${DB_HOST:-127.0.0.1}"
DB_PORT="${DB_PORT:-5432}"
DB_NAME="${DB_NAME:-pglearn}"
DB_ROLE="${DB_ROLE:-learn}"
DB_PASS="${DB_PASS:-learn}"
export PGPASSWORD="${DB_PASS}"

RED=$'\033[31m'; GRN=$'\033[32m'; YEL=$'\033[33m'; DIM=$'\033[2m'; RST=$'\033[0m'
OK_CNT=0; BAD_CNT=0; WARN_CNT=0

good() { OK_CNT=$((OK_CNT + 1));  printf '%s  ok  %s %s\n' "$GRN" "$RST" "$*"; }
bad()  { BAD_CNT=$((BAD_CNT + 1)); printf '%s FAIL %s %s\n' "$RED" "$RST" "$*"; }
warn() { WARN_CNT=$((WARN_CNT + 1)); printf '%s WARN %s %s\n' "$YEL" "$RST" "$*"; }
note() { printf '%s       %s%s\n' "$DIM" "$*" "$RST"; }
section() { printf '\n%s── %s ──%s\n' "$DIM" "$*" "$RST"; }

printf '%s仓库：%s%s\n' "$DIM" "$ROOT" "$RST"

# ---------------------------------------------------------------------
section "1. 系统"
# ---------------------------------------------------------------------
if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    if [ "${ID:-}" = "ubuntu" ] && [ "${VERSION_ID:-}" = "24.04" ]; then
        good "${PRETTY_NAME:-Ubuntu 24.04}"
    elif [ "${ID:-}" = "ubuntu" ]; then
        warn "Ubuntu ${VERSION_ID:-?}（本仓库按 24.04 验证）"
    else
        bad "发行版是 ${PRETTY_NAME:-${ID:-unknown}}，本仓库的命令按 Ubuntu 写"
    fi
else
    bad "读不到 /etc/os-release"
fi

note "内核：$(uname -r)"
if grep -qi microsoft /proc/version 2>/dev/null; then
    warn "在 WSL 里运行：能学，但没有 systemd 原生体验，备份/PITR 部分会受限"
fi

# ---------------------------------------------------------------------
section "2. PostgreSQL 客户端与服务端"
# ---------------------------------------------------------------------
if command -v psql >/dev/null 2>&1; then
    CLIENT_VER="$(psql --version | sed -E 's/^psql \(PostgreSQL\) ([0-9]+).*/\1/')"
    if [ "${CLIENT_VER:-0}" -ge 18 ] 2>/dev/null; then
        good "psql 客户端 $(psql --version | sed -E 's/^psql \(PostgreSQL\) //')"
    else
        bad "psql 客户端版本 ${CLIENT_VER:-?} < 18：Ubuntu 自带源只给 16，需要 PGDG 源"
        note "修：bash scripts/ubuntu-setup.sh"
    fi
else
    bad "找不到 psql"
    note "修：bash scripts/ubuntu-setup.sh"
fi

if command -v pg_isready >/dev/null 2>&1; then
    if pg_isready -h "$DB_HOST" -p "$DB_PORT" >/dev/null 2>&1; then
        good "服务在 ${DB_HOST}:${DB_PORT} 就绪"
    else
        bad "服务未就绪（${DB_HOST}:${DB_PORT}）"
        note "修：sudo systemctl status postgresql ；或 bash scripts/ubuntu-setup.sh"
    fi
fi

PSQL=(psql -X -q -tA -h "$DB_HOST" -p "$DB_PORT" -U "$DB_ROLE" -d "$DB_NAME")
if "${PSQL[@]}" -c 'SELECT 1' >/dev/null 2>&1; then
    good "learn 身份连上 ${DB_NAME}（server $("${PSQL[@]}" -c 'SHOW server_version'))"
else
    bad "连不上 ${DB_NAME}（用户 ${DB_ROLE}）"
    note "修：bash scripts/ubuntu-setup.sh（会幂等建角色和库）"
fi

# ---------------------------------------------------------------------
section "3. 练习数据"
# ---------------------------------------------------------------------
N_TABLES="$("${PSQL[@]}" -c "SELECT count(*) FROM pg_class c JOIN pg_namespace s ON s.oid=c.relnamespace WHERE s.nspname='shop' AND c.relkind='r'" 2>/dev/null)"
if [ "${N_TABLES:-0}" = "12" ]; then
    good "shop 下 12 张表齐全"
else
    bad "shop 下只有 ${N_TABLES:-0} 张表（应为 12）"
    note "修：bash scripts/smoke-test.sh"
fi

rows_of() {
    "${PSQL[@]}" -c "SELECT count(*) FROM shop.$1" 2>/dev/null
}
ORDER_ROWS="$(rows_of orders)"
ITEM_ROWS="$(rows_of order_items)"
EVENT_ROWS="$(rows_of events)"

if [ "${ORDER_ROWS:-0}" = "120000" ]; then
    good "orders = 120000"
else
    warn "orders = ${ORDER_ROWS:-0}（应为 120000，可能数据没灌全）"
fi
if [ "${ITEM_ROWS:-0}" -ge 300000 ] 2>/dev/null; then
    good "order_items = ${ITEM_ROWS}"
else
    warn "order_items = ${ITEM_ROWS:-0}（应 >= 300000）"
fi
if [ "${EVENT_ROWS:-0}" = "500000" ]; then
    good "events = 500000"
else
    warn "events = ${EVENT_ROWS:-0}（应为 500000）"
fi

# ---------------------------------------------------------------------
section "4. 仓库与磁盘"
# ---------------------------------------------------------------------
MISSING=0
for f in README.md PLAN.md CHECKLIST.md db/01_schema.sql db/02_seed.sql scripts/smoke-test.sh; do
    [ -f "$ROOT/$f" ] || { bad "缺少 $f"; MISSING=1; }
done
[ "$MISSING" -eq 0 ] && good "核心文件齐全"
[ -f "$ROOT/db/00_roles.sql" ] || warn "缺少 db/00_roles.sql（W10 会用到）"

LAB_CNT=$(ls "$ROOT"/labs/w*.sql 2>/dev/null | wc -l | tr -d ' ')
if [ "$LAB_CNT" -ge 16 ]; then
    good "lab 文件 $LAB_CNT 个"
else
    warn "lab 文件只有 $LAB_CNT 个（应有 16 个）"
fi

if [ -d /mnt/d ]; then
    if touch /mnt/d/.dsh-write-test 2>/dev/null; then
        rm -f /mnt/d/.dsh-write-test
        good "/mnt/d 可写"
    else
        bad "/mnt/d 只读（Windows 快速启动/NTFS 脏位导致）"
        note "修：Windows 里关掉'快速启动'，或 sudo ntfsfix /dev/nvme0n1pX 后重新挂载"
    fi
fi

FREE_MB=$(df -Pm / | awk 'NR==2 {print $4}')
if [ "${FREE_MB:-0}" -ge 2048 ] 2>/dev/null; then
    good "根分区剩余 ${FREE_MB} MB"
else
    warn "根分区只剩 ${FREE_MB:-?} MB，PG 数据目录和备份演练需要空间"
fi

note "时区：$(timedatectl show -p Timezone --value 2>/dev/null || date +%Z)；双系统时钟若差 8 小时，Windows 里执行：reg add \"HKLM\\SYSTEM\\CurrentControlSet\\Control\\TimeZoneInformation\" /v RealTimeIsUniversal /t REG_DWORD /d 1 /f"

# ---------------------------------------------------------------------
section "汇总"
# ---------------------------------------------------------------------
printf '%s通过 %s 项，警告 %s 项，失败 %s 项%s\n' "$GRN" "$OK_CNT" "$WARN_CNT" "$BAD_CNT" "$RST"
if [ "$BAD_CNT" -eq 0 ]; then
    printf '%s环境可用。%s下一步：bash scripts/smoke-test.sh\n' "$GRN" "$RST"
else
    printf '%s有 %s 项需要处理（见上面的 FAIL 和"修"）。%s\n' "$RED" "$BAD_CNT" "$RST"
fi

exit 0
