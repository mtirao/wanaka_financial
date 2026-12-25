#!/usr/bin/env bash
# Start / stop the local Elixir / Phoenix LiveView stack for Wanaka Finance:
#
#   PostgreSQL :5432 ─┬─> personal_financial_phoenix :4000 (API + LiveView Web UI)
#                     └─> equity_dashboard_phoenix   :4001 (Equity & Company Intelligence)
#
# Usage: scripts/dev-stack.sh <command> [phoenix|equities|all] [--no-build] [--force]
#
#   start       compile + build assets + apply Ecto migrations + start service(s)
#   stop        stop what this script started
#   restart     stop + start
#   status      port, pid and health of both Phoenix apps
#   logs        follow server logs (.dev-stack/logs/phoenix.log or equities.log)
#
#   Target filter (optional):
#     phoenix   (default for start/stop/restart/logs) personal_financial_phoenix on :4000
#     equities  equity_dashboard_phoenix on :4001
#     all       both personal_financial_phoenix (:4000) and equity_dashboard_phoenix (:4001)
#
#   --no-build  skip mix compile / assets.build (faster restarts)
#   --force     stop: kill any process listening on port; start: replace it
#
# Environment:
#   PHX_DIR       path to personal_financial_phoenix
#   EQ_DIR        path to equity_dashboard_phoenix
#   PORT          port for personal_financial_phoenix (default: 4000)
#   EQUITIES_PORT port for equity_dashboard_phoenix (default: 4001)
#   WANAKA_DB     shared PostgreSQL database name (default: wanaka_personal_financial)

set -u

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PHX_DIR="${PHX_DIR:-$PROJECT_ROOT/personal_financial_phoenix}"
EQ_DIR="${EQ_DIR:-$PROJECT_ROOT/equity_dashboard_phoenix}"
PORT="${PORT:-4000}"
EQUITIES_PORT="${EQUITIES_PORT:-4001}"
DB_NAME="${WANAKA_DB:-wanaka_personal_financial}"
STATE_DIR="$PROJECT_ROOT/.dev-stack"
LOG_DIR="$STATE_DIR/logs"
PID_DIR="$STATE_DIR/pids"
HEALTH_TIMEOUT=60

if [ -t 1 ]; then
  BOLD=$'\033[1m'; DIM=$'\033[2m'; GREEN=$'\033[32m'; RED=$'\033[31m'; YELLOW=$'\033[33m'; RESET=$'\033[0m'
else
  BOLD=''; DIM=''; GREEN=''; RED=''; YELLOW=''; RESET=''
fi

info() { printf '%s\n' "$*"; }
ok()   { printf '%s✓%s %s\n' "$GREEN" "$RESET" "$*"; }
warn() { printf '%s!%s %s\n' "$YELLOW" "$RESET" "$*"; }
fail() { printf '%s✗%s %s\n' "$RED" "$RESET" "$*" >&2; }

svc_dir()   { [ "$1" = "equities" ] && echo "$EQ_DIR" || echo "$PHX_DIR"; }
svc_name()  { [ "$1" = "equities" ] && echo "equity_dashboard_phoenix" || echo "personal_financial_phoenix"; }
svc_port()  { [ "$1" = "equities" ] && echo "$EQUITIES_PORT" || echo "$PORT"; }
svc_pidf()  { [ "$1" = "equities" ] && echo "$PID_DIR/equities.pid" || echo "$PID_DIR/phoenix.pid"; }
svc_logf()  { [ "$1" = "equities" ] && echo "$LOG_DIR/equities.log" || echo "$LOG_DIR/phoenix.log"; }
svc_blogf() { [ "$1" = "equities" ] && echo "$LOG_DIR/equities.build.log" || echo "$LOG_DIR/phoenix.build.log"; }

managed_pid() {
  local pid_file
  pid_file="$(svc_pidf "$1")"
  [ -f "$pid_file" ] || return 1
  local pid
  pid="$(cat "$pid_file")"
  if kill -0 "$pid" 2>/dev/null; then
    echo "$pid"
    return 0
  fi
  rm -f "$pid_file"
  return 1
}

port_pids() {
  local port="$1"
  lsof -nP -ti "tcp:$port" -sTCP:LISTEN 2>/dev/null | tr '\n' ' ' | sed 's/ *$//'
}

healthy() {
  local port="$1" code
  code="$(curl -s -m 2 -o /dev/null -w '%{http_code}' "http://localhost:${port}/api/health" 2>/dev/null)"
  [ "$code" = "200" ]
}

kill_group() {
  local pgid="$1"
  kill -TERM -- "-$pgid" 2>/dev/null || kill -TERM "$pgid" 2>/dev/null
  local i=0
  while kill -0 "$pgid" 2>/dev/null && [ $i -lt 50 ]; do sleep 0.2; i=$((i + 1)); done
  kill -0 "$pgid" 2>/dev/null && { kill -KILL -- "-$pgid" 2>/dev/null || kill -KILL "$pgid" 2>/dev/null; }
  return 0
}

wait_for_port_free() {
  local port="$1" i=0
  while [ -n "$(port_pids "$port")" ] && [ $i -lt 50 ]; do sleep 0.2; i=$((i + 1)); done
  [ -z "$(port_pids "$port")" ]
}

preflight() {
  local svc="$1" dir
  dir="$(svc_dir "$svc")"
  if ! command -v mix >/dev/null 2>&1; then
    fail "Elixir/Mix not found. Install Elixir 1.18+ (e.g. brew install elixir)."
    return 1
  fi
  if [ ! -d "$dir" ]; then
    fail "Directory not found: $dir"
    return 1
  fi
  if ! command -v pg_isready >/dev/null 2>&1 || ! pg_isready -q -h localhost; then
    warn "PostgreSQL may not be accepting connections on localhost:5432"
  fi
  return 0
}

start_one() {
  local svc="$1" dir name port pid_file log_file build_log pid others env_file
  dir="$(svc_dir "$svc")"
  name="$(svc_name "$svc")"
  port="$(svc_port "$svc")"
  pid_file="$(svc_pidf "$svc")"
  log_file="$(svc_logf "$svc")"
  build_log="$(svc_blogf "$svc")"

  preflight "$svc" || return 1

  if pid="$(managed_pid "$svc")"; then
    ok "$name already running (pid $pid, :$port)"
    return 0
  fi

  others="$(port_pids "$port")"
  if [ -n "$others" ]; then
    if [ "$FORCE" = 1 ]; then
      warn "replacing existing process on :$port (pid $others)"
      for pid in $others; do kill -TERM "$pid" 2>/dev/null; done
      wait_for_port_free "$port" || { for pid in $others; do kill -KILL "$pid" 2>/dev/null; done; }
    else
      fail "port $port is already used by pid $others. Stop it or run: scripts/dev-stack.sh restart $svc --force"
      return 1
    fi
  fi

  if [ "$BUILD" = 1 ]; then
    info "${DIM}compiling $name & building LiveView assets...${RESET}"
    if ! (cd "$dir" && mix compile && mix assets.build >>"$build_log" 2>&1); then
      fail "build failed for $name — see $build_log"
      return 1
    fi
  fi

  env_file="$PROJECT_ROOT/scripts/env.local.sh"
  printf '\n===== %s  start %s =====\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$name" >>"$log_file"

  info "${DIM}running Ecto migrations for $name (mix ecto.migrate)...${RESET}"
  if ! (
    [ -f "$env_file" ] && { set -a; source "$env_file"; set +a; }
    cd "$dir" && WANAKA_DB="$DB_NAME" mix ecto.migrate
  ) >>"$log_file" 2>&1; then
    fail "Ecto migrations failed for $name — last log lines:"
    tail -n 15 "$log_file" | sed 's/^/    /' >&2
    return 1
  fi

  set -m
  (
    [ -f "$env_file" ] && { set -a; source "$env_file"; set +a; }
    cd "$dir" && PORT="$port" WANAKA_DB="$DB_NAME" exec nohup mix phx.server >>"$log_file" 2>&1 </dev/null
  ) &
  pid=$!
  set +m
  disown "$pid" 2>/dev/null
  echo "$pid" >"$pid_file"

  printf '%s' "${DIM}starting $name on :$port${RESET}"
  local waited=0
  while ! healthy "$port"; do
    if ! kill -0 "$pid" 2>/dev/null; then
      printf '\n'
      fail "$name exited during startup — last log lines:"
      tail -n 15 "$log_file" | sed 's/^/    /' >&2
      rm -f "$pid_file"
      return 1
    fi
    if [ $waited -ge $HEALTH_TIMEOUT ]; then
      printf '\n'
      fail "$name did not answer on http://localhost:${port}/api/health within ${HEALTH_TIMEOUT}s (see $log_file)"
      return 1
    fi
    printf '.'; sleep 1; waited=$((waited + 1))
  done
  printf '\r'
  ok "$name up on :$port (pid $pid)                    "
  ok "${BOLD}ready:${RESET} http://localhost:${port}  ${DIM}(logs: scripts/dev-stack.sh logs $svc)${RESET}"
}

stop_one() {
  local svc="$1" name port pid_file pid others
  name="$(svc_name "$svc")"
  port="$(svc_port "$svc")"
  pid_file="$(svc_pidf "$svc")"

  if pid="$(managed_pid "$svc")"; then
    kill_group "$pid"
    rm -f "$pid_file"
    wait_for_port_free "$port" >/dev/null
    ok "stopped $name"
  fi
  others="$(port_pids "$port")"
  if [ -n "$others" ]; then
    if [ "$FORCE" = 1 ]; then
      for pid in $others; do kill -TERM "$pid" 2>/dev/null; done
      wait_for_port_free "$port" || { for pid in $others; do kill -KILL "$pid" 2>/dev/null; done; }
      ok "stopped process on :$port (pid $others)"
    else
      warn ":$port is used by unmanaged pid $others — left running (use --force)"
    fi
  fi
}

status_row() {
  local svc="$1" name port pid managed health
  name="$(svc_name "$svc")"
  port="$(svc_port "$svc")"
  if pid="$(managed_pid "$svc")"; then
    managed="yes"
  else
    pid="$(port_pids "$port")"
    managed="no"
  fi
  [ -z "$pid" ] && pid="-" && managed="-"
  if healthy "$port"; then health="${GREEN}up${RESET}"; else health="${RED}down${RESET}"; fi
  printf '%-28s %-6s %-8s %-10s %s\n' "$name" "$port" "$pid" "$managed" "$health"
}

cmd_status() {
  printf '%s%-28s %-6s %-8s %-10s %s%s\n' "$BOLD" "SERVICE" "PORT" "PID" "MANAGED" "HEALTH" "$RESET"
  status_row phoenix
  [ -d "$EQ_DIR" ] && status_row equities
  printf '\n%slogs: %s/phoenix.log  |  %s/equities.log%s\n' "$DIM" "$LOG_DIR" "$LOG_DIR" "$RESET"
}

cmd_logs() {
  local log_file
  log_file="$(svc_logf "$TARGET")"
  [ -f "$log_file" ] || { warn "no logs yet at $log_file"; return 0; }
  tail -n 50 -F "$log_file"
}

run_for_target() {
  local fn="$1"
  if [ "$TARGET" = "all" ]; then
    "$fn" phoenix
    "$fn" equities
  else
    "$fn" "$TARGET"
  fi
}

usage() { sed -n '2,28p' "$0" | sed 's/^# \{0,1\}//'; }

COMMAND="${1:-}"
[ $# -gt 0 ] && shift
BUILD=1
FORCE=0
TARGET="phoenix"
for arg in "$@"; do
  case "$arg" in
    --no-build) BUILD=0 ;;
    --force) FORCE=1 ;;
    phoenix|backend|web) TARGET="phoenix" ;;
    equities|equity) TARGET="equities" ;;
    all) TARGET="all" ;;
    -h|--help) usage; exit 0 ;;
    *) fail "unknown option: $arg"; exit 2 ;;
  esac
done

mkdir -p "$LOG_DIR" "$PID_DIR"

case "$COMMAND" in
  start)   run_for_target start_one ;;
  stop)    run_for_target stop_one ;;
  restart) run_for_target stop_one; run_for_target start_one ;;
  status)  cmd_status ;;
  logs)    cmd_logs ;;
  ""|help|-h|--help) usage ;;
  *) fail "unknown command: $COMMAND"; usage; exit 2 ;;
esac
