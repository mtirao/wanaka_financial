#!/usr/bin/env bash
# Start / stop the local Elixir / Phoenix LiveView stack for Personal Financial:
#
#   PostgreSQL :5432 ─> personal_financial_phoenix :4000 (API + LiveView Web UI)
#
# Usage: scripts/dev-stack.sh <command> [--no-build] [--force]
#
#   start       compile + build LiveView assets + apply Ecto migrations + start Phoenix on :4000
#   stop        stop what this script started
#   restart     stop + start
#   status      port, pid and health of Phoenix
#   logs        follow server logs in .dev-stack/logs/phoenix.log
#
#   --no-build  skip mix compile / assets.build (faster restarts)
#   --force     stop: kill any process listening on :4000; start: replace it
#
# Environment:
#   PHX_DIR     path to Phoenix app (default: <repo>/personal_financial_phoenix)
#   PORT        local HTTP port (default: 4000)
#   WANAKA_DB   PostgreSQL database name (default: wanaka_personal_financial)

set -u

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PHX_DIR="${PHX_DIR:-$PROJECT_ROOT/personal_financial_phoenix}"
PORT="${PORT:-4000}"
DB_NAME="${WANAKA_DB:-wanaka_personal_financial}"
STATE_DIR="$PROJECT_ROOT/.dev-stack"
LOG_DIR="$STATE_DIR/logs"
PID_DIR="$STATE_DIR/pids"
PID_FILE="$PID_DIR/phoenix.pid"
LOG_FILE="$LOG_DIR/phoenix.log"
BUILD_LOG="$LOG_DIR/phoenix.build.log"
HEALTH_URL="http://localhost:${PORT}/api/health"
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

managed_pid() {
  [ -f "$PID_FILE" ] || return 1
  local pid
  pid="$(cat "$PID_FILE")"
  if kill -0 "$pid" 2>/dev/null; then
    echo "$pid"
    return 0
  fi
  rm -f "$PID_FILE"
  return 1
}

port_pids() { lsof -nP -ti "tcp:$PORT" -sTCP:LISTEN 2>/dev/null | tr '\n' ' ' | sed 's/ *$//'; }

healthy() {
  local code
  code="$(curl -s -m 2 -o /dev/null -w '%{http_code}' "$HEALTH_URL" 2>/dev/null)"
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
  local i=0
  while [ -n "$(port_pids)" ] && [ $i -lt 50 ]; do sleep 0.2; i=$((i + 1)); done
  [ -z "$(port_pids)" ]
}

preflight() {
  if ! command -v mix >/dev/null 2>&1; then
    fail "Elixir/Mix not found. Install Elixir 1.18+ (e.g. brew install elixir)."
    return 1
  fi
  if [ ! -d "$PHX_DIR" ]; then
    fail "Phoenix directory not found: $PHX_DIR"
    return 1
  fi
  if ! command -v pg_isready >/dev/null 2>&1 || ! pg_isready -q -h localhost; then
    warn "PostgreSQL may not be accepting connections on localhost:5432"
  fi
  return 0
}

cmd_start() {
  local pid others env_file
  if pid="$(managed_pid)"; then
    ok "personal_financial_phoenix already running (pid $pid, :$PORT)"
    return 0
  fi

  others="$(port_pids)"
  if [ -n "$others" ]; then
    if [ "$FORCE" = 1 ]; then
      warn "replacing existing process on :$PORT (pid $others)"
      for pid in $others; do kill -TERM "$pid" 2>/dev/null; done
      wait_for_port_free || { for pid in $others; do kill -KILL "$pid" 2>/dev/null; done; }
    else
      fail "port $PORT is already used by pid $others. Stop it or run: scripts/dev-stack.sh restart --force"
      return 1
    fi
  fi

  if [ "$BUILD" = 1 ]; then
    info "${DIM}compiling Phoenix & building LiveView assets...${RESET}"
    if ! (cd "$PHX_DIR" && mix compile && mix assets.build >>"$BUILD_LOG" 2>&1); then
      fail "build failed — see $BUILD_LOG"
      return 1
    fi
  fi

  env_file="$PROJECT_ROOT/scripts/env.local.sh"
  printf '\n===== %s  start personal_financial_phoenix =====\n' "$(date '+%Y-%m-%d %H:%M:%S')" >>"$LOG_FILE"

  info "${DIM}running Ecto migrations (mix ecto.migrate)...${RESET}"
  if ! (
    [ -f "$env_file" ] && { set -a; source "$env_file"; set +a; }
    cd "$PHX_DIR" && WANAKA_DB="$DB_NAME" mix ecto.migrate
  ) >>"$LOG_FILE" 2>&1; then
    fail "Ecto migrations failed — last log lines:"
    tail -n 15 "$LOG_FILE" | sed 's/^/    /' >&2
    return 1
  fi

  set -m
  (
    [ -f "$env_file" ] && { set -a; source "$env_file"; set +a; }
    cd "$PHX_DIR" && PORT="$PORT" WANAKA_DB="$DB_NAME" exec nohup mix phx.server >>"$LOG_FILE" 2>&1 </dev/null
  ) &
  pid=$!
  set +m
  disown "$pid" 2>/dev/null
  echo "$pid" >"$PID_FILE"

  printf '%s' "${DIM}starting personal_financial_phoenix on :$PORT${RESET}"
  local waited=0
  while ! healthy; do
    if ! kill -0 "$pid" 2>/dev/null; then
      printf '\n'
      fail "Phoenix exited during startup — last log lines:"
      tail -n 15 "$LOG_FILE" | sed 's/^/    /' >&2
      rm -f "$PID_FILE"
      return 1
    fi
    if [ $waited -ge $HEALTH_TIMEOUT ]; then
      printf '\n'
      fail "Phoenix did not answer on $HEALTH_URL within ${HEALTH_TIMEOUT}s (see $LOG_FILE)"
      return 1
    fi
    printf '.'; sleep 1; waited=$((waited + 1))
  done
  printf '\r'
  ok "personal_financial_phoenix up on :$PORT (pid $pid)                    "
  printf '\n'
  ok "${BOLD}ready:${RESET} http://localhost:${PORT}  ${DIM}(API: http://localhost:${PORT}/api · logs: scripts/dev-stack.sh logs)${RESET}"
}

cmd_stop() {
  local pid others
  if pid="$(managed_pid)"; then
    kill_group "$pid"
    rm -f "$PID_FILE"
    wait_for_port_free >/dev/null
    ok "stopped personal_financial_phoenix"
  fi
  others="$(port_pids)"
  if [ -n "$others" ]; then
    if [ "$FORCE" = 1 ]; then
      for pid in $others; do kill -TERM "$pid" 2>/dev/null; done
      wait_for_port_free || { for pid in $others; do kill -KILL "$pid" 2>/dev/null; done; }
      ok "stopped process on :$PORT (pid $others)"
    else
      warn ":$PORT is used by unmanaged pid $others — left running (use --force)"
    fi
  fi
}

cmd_status() {
  printf '%s%-28s %-6s %-8s %-10s %s%s\n' "$BOLD" "SERVICE" "PORT" "PID" "MANAGED" "HEALTH" "$RESET"
  local pid managed health
  if pid="$(managed_pid)"; then
    managed="yes"
  else
    pid="$(port_pids)"
    managed="no"
  fi
  [ -z "$pid" ] && pid="-" && managed="-"
  if healthy; then health="${GREEN}up${RESET}"; else health="${RED}down${RESET}"; fi
  printf '%-28s %-6s %-8s %-10s %s\n' "personal_financial_phoenix" "$PORT" "$pid" "$managed" "$health"
  printf '\n%slogs: %s%s\n' "$DIM" "$LOG_FILE" "$RESET"
}

cmd_logs() {
  [ -f "$LOG_FILE" ] || { warn "no logs yet at $LOG_FILE"; return 0; }
  tail -n 50 -F "$LOG_FILE"
}

usage() { sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; }

COMMAND="${1:-}"
[ $# -gt 0 ] && shift
BUILD=1
FORCE=0
for arg in "$@"; do
  case "$arg" in
    --no-build) BUILD=0 ;;
    --force) FORCE=1 ;;
    backend|web|phoenix) ;; # ignore legacy service filter names
    -h|--help) usage; exit 0 ;;
    *) fail "unknown option: $arg"; exit 2 ;;
  esac
done

mkdir -p "$LOG_DIR" "$PID_DIR"

case "$COMMAND" in
  start)   preflight && cmd_start ;;
  stop)    cmd_stop ;;
  restart) cmd_stop; preflight && cmd_start ;;
  status)  cmd_status ;;
  logs)    cmd_logs ;;
  ""|help|-h|--help) usage ;;
  *) fail "unknown command: $COMMAND"; usage; exit 2 ;;
esac
