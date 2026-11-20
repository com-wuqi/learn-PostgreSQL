#!/usr/bin/env bash
# =====================================================================
# scripts/ubuntu-setup.sh · 在 Ubuntu 24.04 上安装 PostgreSQL 18 并建练习库
# ---------------------------------------------------------------------
# 用法：bash scripts/ubuntu-setup.sh
#
# 这个脚本做四件事，且可重复执行（幂等）：
#   1. 检查系统是 Ubuntu（24.04）并装上 PGDG 官方源需要的依赖
#   2. 通过 PGDG 源安装 PostgreSQL 18（Ubuntu 自带源只有 16，不够用）
#   3. 启动服务、设为开机自启
#   4. 建练习角色 learn / 练习库 pglearn（已存在则跳过，只校正密码和属主）
#
# 它不会：删任何已有数据、改 pg_hba.conf、改 postgresql.conf、占用 5432 以外端口。
# =====================================================================
set -euo pipefail

DB_NAME="${DB_NAME:-pglearn}"
DB_ROLE="${DB_ROLE:-learn}"
DB_PASS="${DB_PASS:-learn}"      # 仅本地开发用；生产绝不要这样
PG_MAJOR="${PG_MAJOR:-18}"

RED=$'\033[31m'; GRN=$'\033[32m'; YEL=$'\033[33m'; DIM=$'\033[2m'; RST=$'\033[0m'
info() { printf '%s[info]%s %s\n' "$DIM" "$RST" "$*"; }
ok()   { printf '%s[ ok ]%s %s\n' "$GRN" "$RST" "$*"; }
warn() { printf '%s[warn]%s %s\n' "$YEL" "$RST" "$*"; }
die()  { printf '%s[fail]%s %s\n' "$RED" "$RST" "$*" >&2; exit 1; }

SUDO=""
if [ "$(id -u)" -ne 0 ]; then
    command -v sudo >/dev/null 2>&1 || die "需要 sudo，但系统里没有 sudo。请用 root 或有 sudo 权限的账号运行。"
    SUDO="sudo"
fi

as_postgres() {
    if [ "$(id -u)" -eq 0 ]; then
        ( cd /tmp && runuser -u postgres -- "$@" )
    else
        ( cd /tmp && sudo -u postgres "$@" )
    fi
}

psql_major() {
    psql --version 2>/dev/null | sed -E 's/^psql \(PostgreSQL\) ([0-9]+).*/\1/' | head -n1
}

# ---------------------------------------------------------------------
# 1. 系统检查
# ---------------------------------------------------------------------
info "检查系统版本"
[ -r /etc/os-release ] || die "读不到 /etc/os-release，这不是常规的 Ubuntu 系统。"
# shellcheck disable=SC1091
. /etc/os-release

if [ "${ID:-}" != "ubuntu" ]; then
    die "当前系统 ID='${ID:-unknown}'，本脚本只针对 Ubuntu。若是 Debian/Fedora/Arch，请按 README 的说明手动装 PostgreSQL ${PG_MAJOR}。"
fi

if [ "${VERSION_ID:-}" != "24.04" ]; then
    warn "当前是 Ubuntu ${VERSION_ID:-unknown}，本脚本按 24.04 验证过；继续执行，但若 apt 报错请照 README 排查。"
fi

if grep -qi microsoft /proc/version 2>/dev/null; then
    warn "检测到 WSL —— 本仓库设计给双系统的原生 Ubuntu。WSL 里可能没有 systemd，脚本会在启动服务处降级处理。"
fi

info "系统：${PRETTY_NAME:-Ubuntu}"

# ---------------------------------------------------------------------
# 2. 安装依赖 + PGDG 源
# ---------------------------------------------------------------------
if command -v psql >/dev/null 2>&1 && [ "$(psql_major)" -ge "$PG_MAJOR" ] 2>/dev/null; then
    ok "已安装 PostgreSQL $(psql_major)，跳过安装"
else
    info "安装基础依赖（curl / gpg / ca-certificates）"
    $SUDO apt-get update -qq
    DEBIAN_FRONTEND=noninteractive $SUDO apt-get install -y -qq curl ca-certificates gnupg lsb-release

    CODENAME="${VERSION_CODENAME:-}"
    [ -n "$CODENAME" ] || die "无法从 /etc/os-release 读出 VERSION_CODENAME。"

    info "添加 PostgreSQL 官方源 (apt.postgresql.org, ${CODENAME}-pgdg)"
    curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc \
        | $SUDO gpg --dearmor --yes -o /usr/share/keyrings/postgresql-keyring.gpg \
        || die "下载/导入 PGDG 公钥失败：检查网络或代理（curl -fsSL 手动访问 https://www.postgresql.org/media/keys/ACCC4CF8.asc）。"

    echo "deb [signed-by=/usr/share/keyrings/postgresql-keyring.gpg] https://apt.postgresql.org/pub/repos/apt ${CODENAME}-pgdg main" \
        | $SUDO tee /etc/apt/sources.list.d/pgdg.list >/dev/null

    info "安装 PostgreSQL ${PG_MAJOR}（约 100 MB，首次会慢）"
    $SUDO apt-get update -qq || die "apt update 失败：可能是网络/代理问题，先修好 apt 再重跑本脚本。"
    DEBIAN_FRONTEND=noninteractive $SUDO apt-get install -y -qq \
        "postgresql-${PG_MAJOR}" "postgresql-client-${PG_MAJOR}" "postgresql-contrib-${PG_MAJOR}" \
        || die "安装 PostgreSQL ${PG_MAJOR} 失败，见上面 apt 的报错。"

    command -v psql >/dev/null 2>&1 || die "装完了但找不到 psql，检查 PATH 或 dpkg -l | grep postgresql。"
    ok "PostgreSQL $(psql_major) 安装完成"
fi

# ---------------------------------------------------------------------
# 3. 启动服务
# ---------------------------------------------------------------------
info "启动 PostgreSQL 服务"
if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
    $SUDO systemctl enable --now postgresql >/dev/null 2>&1 || true
else
    warn "没有 systemd（可能在容器/WSL 里），改用 pg_ctlcluster 启动"
    $SUDO pg_ctlcluster "$PG_MAJOR" main start 2>/dev/null || true
fi

if command -v pg_isready >/dev/null 2>&1; then
    for _ in $(seq 1 20); do
        pg_isready -h 127.0.0.1 -p 5432 >/dev/null 2>&1 && break
        sleep 0.5
    done
    pg_isready -h 127.0.0.1 -p 5432 \
        || die "PostgreSQL 没有在 127.0.0.1:5432 就绪。看下面的集群列表，常见原因是 5432 被别的版本占用：\n$(pg_lsclusters 2>/dev/null || true)"
    ok "服务已在 127.0.0.1:5432 监听"
else
    warn "找不到 pg_isready，跳过端口探测"
fi

# ---------------------------------------------------------------------
# 4. 建角色与练习库（幂等）
# ---------------------------------------------------------------------
info "准备角色 ${DB_ROLE} 与练习库 ${DB_NAME}"

if [ "$(as_postgres psql -tAc "SELECT 1 FROM pg_roles WHERE rolname = '${DB_ROLE}'")" = "1" ]; then
    ok "角色 ${DB_ROLE} 已存在"
else
    as_postgres psql -v ON_ERROR_STOP=1 -c \
        "CREATE ROLE ${DB_ROLE} LOGIN PASSWORD '${DB_PASS}'" >/dev/null
    ok "已创建角色 ${DB_ROLE}"
fi

# 密码每次校正，避免改了密码后连不上
as_postgres psql -v ON_ERROR_STOP=1 -c \
    "ALTER ROLE ${DB_ROLE} WITH LOGIN PASSWORD '${DB_PASS}'" >/dev/null

if [ "$(as_postgres psql -tAc "SELECT 1 FROM pg_database WHERE datname = '${DB_NAME}'")" = "1" ]; then
    ok "练习库 ${DB_NAME} 已存在"
else
    as_postgres createdb -O "${DB_ROLE}" "${DB_NAME}"
    ok "已创建练习库 ${DB_NAME}（属主 ${DB_ROLE}）"
fi

# 属主可能被历史操作改过，校正一次
as_postgres psql -v ON_ERROR_STOP=1 -c \
    "ALTER DATABASE ${DB_NAME} OWNER TO ${DB_ROLE}" >/dev/null

# 能连上才算真的成功
if PGPASSWORD="${DB_PASS}" psql -h 127.0.0.1 -p 5432 -U "${DB_ROLE}" -d "${DB_NAME}" -tAc 'SELECT 1' >/dev/null 2>&1; then
    ok "以 ${DB_ROLE} 身份连接 ${DB_NAME} 成功"
else
    die "装好了但连不上。手动诊断：psql -h 127.0.0.1 -U ${DB_ROLE} -d ${DB_NAME}；并检查 <PGDATA>/pg_hba.conf 里 127.0.0.1 那行是否为 scram-sha-256。"
fi

cat <<EOF

${GRN}安装完成。${RST}

  连接串：postgresql://${DB_ROLE}:${DB_PASS}@127.0.0.1:5432/${DB_NAME}
  交互连接：psql -h 127.0.0.1 -U ${DB_ROLE} -d ${DB_NAME}

下一步：

  bash scripts/smoke-test.sh     # 建表 + 造数 + 跑通第一个练习，约 30 秒

注意：角色密码 '${DB_PASS}' 只是本地练习用，别拿去任何真实环境。

EOF
