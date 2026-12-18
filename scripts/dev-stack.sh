#!/usr/bin/env bash
# Start / stop the whole local stack for Personal Financial:
#
#   PostgreSQL :5432 ─> personal_financial_backend :4000 ─> React app (Vite) :5173
#
# Usage: scripts/dev-stack.sh <command> [service...] [--no-build] [--force]
#
#   start [svc...]    build (stack build; a no-op when current), start
#                     in dependency order, wait until each one answers
#   stop [svc...]     stop what this script started (reverse order)
#   restart [svc...]  stop + start
#   status            port, pid and health of every service
#   logs [svc]        follow one log, or all of them
#
#   services: backend web      (default: both)
#   --no-build        skip the build step (faster restarts)
#   --force           stop: also kill processes on the ports that this script didn't
#                     start (e.g. servers launched by hand); start: replace them
#
# Environment:
#   BACKEND_DIR   path to the backend subproject (default: <repo>/personal_financial_backend)
#   WEB_DIR       path to the React subproject (default: <repo>/personal_financial_react)
#   WANAKA_DB     the backend's database, for the preflight check (default: wanaka_personal_financial)
#
# The old microservice stack (wanaka_authentication, wanaka_profiles, wanaka_financial,
# wanaka_bff) is retired: if an earlier version of this script left any of them running,
# start / restart / stop shut them down.
#
# Logs and pids live in .dev-stack/ at the project root (git-ignored).
# Written for macOS's bash 3.2 (no associative arrays).

set -u

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BACKEND_DIR="${BACKEND_DIR:-$PROJECT_ROOT/personal_financial_backend}"
WEB_DIR="${WEB_DIR:-$PROJECT_ROOT/personal_financial_react}"
STATE_DIR="$PROJECT_ROOT/.dev-stack"
LOG_DIR="$STATE_DIR/logs"
PID_DIR="$STATE_DIR/pids"
ALL_SERVICES="backend web"
RETIRED_SERVICES="auth profiles financial bff"   # pid files from the old stack
HEALTH_TIMEOUT=90
DB_NAME="${WANAKA_DB:-wanaka_personal_financial}"   # must match the backend's application.conf

if [ -t 1 ]; then
  BOLD=$'\033[1m'; DIM=$'\033[2m'; GREEN=$'\033[32m'; RED=$'\033[31m'; YELLOW=$'\033[33m'; RESET=$'\033[0m'
else
  BOLD=''; DIM=''; GREEN=''; RED=''; YELLOW=''; RESET=''
fi

info() { printf '%s\n' "$*"; }
ok()   { printf '%s✓%s %s\n' "$GREEN" "$RESET" "$*"; }
warn() { printf '%s!%s %s\n' "$YELLOW" "$RESET" "$*"; }
fail() { printf '%s✗%s %s\n' "$RED" "$RESET" "$*" >&2; }

# ------------------------------------------------------------------ services

# svc <name> <field>: dir | port | build | run | health | label
svc() {
  case "$1:$2" in
    backend:label)    echo "personal_financial_backend" ;;
    backend:dir)      echo "$BACKEND_DIR" ;;
    backend:port)     echo 4000 ;;
    backend:build)    echo "stack build" ;;
    backend:run)      echo "stack exec wanaka-personal-financial-backend" ;;
    backend:health)   echo "http://localhost:4000/api/health" ;;

    web:label)        echo "React app (Vite)" ;;
    web:dir)          echo "$WEB_DIR" ;;
    web:port)         echo 5173 ;;
    web:build)        echo "" ;;
    web:run)          echo "npm run dev -- --port 5173 --strictPort" ;;
    web:health)       echo "http://localhost:5173/" ;;

    *) fail "unknown service or field: $1 $2"; exit 2 ;;
  esac
}

is_service() { case " $ALL_SERVICES " in *" $1 "*) return 0 ;; *) return 1 ;; esac; }

reverse() { local out=""; for s in "$@"; do out="$s $out"; done; echo $out; }

# --------------------------------------------------------------- processes

pid_file() { echo "$PID_DIR/$1.pid"; }

# pid recorded for a service, if that process is still alive
managed_pid() {
  local f; f="$(pid_file "$1")"
  [ -f "$f" ] || return 1
  local pid; pid="$(cat "$f")"
  if kill -0 "$pid" 2>/dev/null; then echo "$pid"; return 0; fi
  rm -f "$f"; return 1
}

port_pids() { lsof -nP -ti "tcp:$1" -sTCP:LISTEN 2>/dev/null | tr '\n' ' ' | sed 's/ *$//'; }

healthy() {
  local code
  code="$(curl -s -m 2 -o /dev/null -w '%{http_code}' "$(svc "$1" health)" 2>/dev/null)"
  [ -n "$code" ] && [ "$code" != "000" ]
}

# Kill a process group (each service runs in its own: see start_one).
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

# --------------------------------------------------------------- preflight

preflight() {
  local problems=0 s
  if ! command -v pg_isready >/dev/null 2>&1 || ! pg_isready -q -h localhost; then
    fail "PostgreSQL is not accepting connections on localhost:5432 (start Postgres.app)"
   # problems=$((problems + 1))
  fi
  for s in "$@"; do
    local dir; dir="$(svc "$s" dir)"
    if [ ! -d "$dir" ]; then
      fail "$(svc "$s" label): directory not found: $dir"
      problems=$((problems + 1)); continue
    fi
    case "$s" in
      backend)
        if [ ! -f "$dir/application.conf" ]; then
          fail "$(svc "$s" label): $dir/application.conf is missing (cp application.conf.example application.conf)"
          problems=$((problems + 1))
        fi ;;
      web)
        [ -f "$dir/.env.local" ] || warn "React app: no .env.local — login and data use the in-browser mock"
        if [ ! -d "$dir/node_modules" ]; then
          info "React app: installing dependencies (npm install)…"
          (cd "$dir" && npm install --silent) || { fail "npm install failed"; problems=$((problems + 1)); }
        fi ;;
    esac
  done
  if [ "$(echo " $* " | grep -c ' backend ')" -gt 0 ] && pg_isready -q -h localhost 2>/dev/null; then
    if ! psql -h localhost -d postgres -Atc "select 1 from pg_database where datname = '$DB_NAME'" 2>/dev/null | grep -q 1; then
      fail "database $DB_NAME does not exist. Create it with:"
      fail "  createdb $DB_NAME && psql -d $DB_NAME -f $(svc backend dir)/db/schema.sql"
      fail "  then optionally import the old services' data: $PROJECT_ROOT/scripts/migrate_from_microservices.sh"
      problems=$((problems + 1))
    elif [ "$(psql -h localhost -d "$DB_NAME" -Atc 'select count(*) from users' 2>/dev/null)" = "0" ]; then
      warn "no users in $DB_NAME yet — create one: (cd $(svc backend dir) && stack exec wanaka-personal-financial-backend -- user add <username>)"
    fi
  fi
  return $problems
}

# ---------------------------------------------------------------- commands

build_one() {
  local s="$1" cmd; cmd="$(svc "$s" build)"
  [ -z "$cmd" ] && return 0
  info "${DIM}building $(svc "$s" label) ($cmd)…${RESET}"
  if ! (cd "$(svc "$s" dir)" && $cmd >>"$LOG_DIR/$s.build.log" 2>&1); then
    fail "$(svc "$s" label): build failed — see $LOG_DIR/$s.build.log"
    return 1
  fi
}

start_one() {
  local s="$1" label port pid others
  label="$(svc "$s" label)"; port="$(svc "$s" port)"

  if pid="$(managed_pid "$s")"; then
    ok "$label already running (pid $pid, :$port)"; return 0
  fi
  others="$(port_pids "$port")"
  if [ -n "$others" ]; then
    if [ "$FORCE" = 1 ]; then
      warn "$label: replacing the process already on :$port (pid $others)"
      for pid in $others; do kill -TERM "$pid" 2>/dev/null; done
      wait_for_port_free "$port" || { for pid in $others; do kill -KILL "$pid" 2>/dev/null; done; }
    else
      fail "$label: port $port is already used by pid $others (not started by this script)."
      fail "  Stop it, or run: scripts/dev-stack.sh restart $s --force"
      return 1
    fi
  fi

  [ "$BUILD" = 1 ] && { build_one "$s" || return 1; }

  local log="$LOG_DIR/$s.log"
  printf '\n===== %s  start %s =====\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$label" >>"$log"
  # Load local secret/email env vars for backend when scripts/env.local.sh exists (git-ignored).
  local env_file="$PROJECT_ROOT/scripts/env.local.sh"
  if [ "$s" = "backend" ]; then
    info "${DIM}applying database migrations (migrate up)…${RESET}"
    if ! (
      if [ -f "$env_file" ]; then
        # shellcheck disable=SC1090
        . "$env_file"
      fi
      cd "$(svc "$s" dir)" && stack exec wanaka-personal-financial-backend -- migrate up
    ) >>"$log" 2>&1; then
      fail "$label: database migrations failed — last log lines:"
      tail -n 15 "$log" | sed 's/^/    /' >&2
      return 1
    fi
  fi
  # Job control (set -m) gives the background job its own process group, so stop can
  # take down the whole tree (npm → vite, stack → binary, mix → beam).
  set -m
  (
    if [ "$s" = "backend" ] && [ -f "$env_file" ]; then
      # shellcheck disable=SC1090
      . "$env_file"
    fi
    cd "$(svc "$s" dir)" && exec nohup $(svc "$s" run) >>"$log" 2>&1 </dev/null
  ) &
  pid=$!
  set +m
  disown "$pid" 2>/dev/null
  echo "$pid" >"$(pid_file "$s")"

  printf '%s' "${DIM}starting $label on :$port${RESET}"
  local waited=0
  while ! healthy "$s"; do
    if ! kill -0 "$pid" 2>/dev/null; then
      printf '\n'; fail "$label exited during startup — last log lines:"
      tail -n 15 "$log" | sed 's/^/    /' >&2
      rm -f "$(pid_file "$s")"
      return 1
    fi
    if [ $waited -ge $HEALTH_TIMEOUT ]; then
      printf '\n'; fail "$label did not answer on $(svc "$s" health) within ${HEALTH_TIMEOUT}s (still running, pid $pid; see $log)"
      return 1
    fi
    printf '.'; sleep 1; waited=$((waited + 1))
  done
  printf '\r'; ok "$label up on :$port (pid $pid)                      "
}

stop_one() {
  local s="$1" label port pid others
  label="$(svc "$s" label)"; port="$(svc "$s" port)"
  if pid="$(managed_pid "$s")"; then
    kill_group "$pid"
    rm -f "$(pid_file "$s")"
    wait_for_port_free "$port" >/dev/null
    ok "stopped $label"
  fi
  others="$(port_pids "$port")"
  if [ -n "$others" ]; then
    if [ "$FORCE" = 1 ]; then
      for pid in $others; do kill -TERM "$pid" 2>/dev/null; done
      wait_for_port_free "$port" || { for pid in $others; do kill -KILL "$pid" 2>/dev/null; done; }
      ok "stopped $label (pid $others, not started by this script)"
    else
      warn "$label: :$port is used by pid $others, not started by this script — left running (use --force)"
    fi
  fi
}

# Stop services of the old stack that an earlier version of this script started.
stop_retired() {
  local s pid
  for s in $RETIRED_SERVICES; do
    if pid="$(managed_pid "$s")"; then
      kill_group "$pid"
      ok "stopped $s from the retired microservice stack (pid $pid)"
    fi
    rm -f "$(pid_file "$s")"
  done
}

status_all() {
  printf '%s%-28s %-6s %-8s %-10s %s%s\n' "$BOLD" "SERVICE" "PORT" "PID" "MANAGED" "HEALTH" "$RESET"
  local s pid managed health
  for s in $ALL_SERVICES; do
    if pid="$(managed_pid "$s")"; then managed="yes"; else pid="$(port_pids "$(svc "$s" port)")"; managed="no"; fi
    [ -z "$pid" ] && pid="-" && managed="-"
    if healthy "$s"; then health="${GREEN}up${RESET}"; else health="${RED}down${RESET}"; fi
    printf '%-28s %-6s %-8s %-10s %s\n' "$(svc "$s" label)" "$(svc "$s" port)" "$pid" "$managed" "$health"
  done
  printf '\n%slogs: %s%s\n' "$DIM" "$LOG_DIR" "$RESET"
}

logs() {
  if [ $# -eq 0 ]; then
    ls "$LOG_DIR"/*.log >/dev/null 2>&1 || { warn "no logs yet in $LOG_DIR"; return 0; }
    tail -n 20 -F "$LOG_DIR"/*.log
  else
    tail -n 50 -F "$LOG_DIR/$1.log"
  fi
}

usage() { sed -n '2,29p' "$0" | sed 's/^# \{0,1\}//'; }

# -------------------------------------------------------------------- main

COMMAND="${1:-}"; [ $# -gt 0 ] && shift
BUILD=1; FORCE=0; SERVICES=""
for arg in "$@"; do
  case "$arg" in
    --no-build) BUILD=0 ;;
    --force) FORCE=1 ;;
    -h|--help) usage; exit 0 ;;
    *) if is_service "$arg"; then SERVICES="$SERVICES $arg"; else fail "unknown service: $arg (one of: $ALL_SERVICES)"; exit 2; fi ;;
  esac
done
# keep dependency order whatever order the services were given in
selected() { local s out=""; for s in $ALL_SERVICES; do case " ${SERVICES:-$ALL_SERVICES} " in *" $s "*) out="$out $s" ;; esac; done; echo $out; }

done_message() {
  printf '\n'
  case " $(selected) " in
    *" web "*) ok "${BOLD}ready:${RESET} http://localhost:5173  ${DIM}(status: scripts/dev-stack.sh status · logs: scripts/dev-stack.sh logs)${RESET}" ;;
    *) ok "${BOLD}started:${RESET} $(selected)" ;;
  esac
}

mkdir -p "$LOG_DIR" "$PID_DIR"

case "$COMMAND" in
  start)
    stop_retired
    preflight $(selected) || { fail "fix the problems above and try again"; exit 1; }
    for s in $(selected); do start_one "$s" || exit 1; done
    done_message
    ;;
  stop)
    for s in $(reverse $(selected)); do stop_one "$s"; done
    stop_retired
    ;;
  restart)
    for s in $(reverse $(selected)); do stop_one "$s"; done
    stop_retired
    preflight $(selected) || { fail "fix the problems above and try again"; exit 1; }
    for s in $(selected); do start_one "$s" || exit 1; done
    done_message
    ;;
  status) status_all ;;
  logs) logs $SERVICES ;;
  ""|help|-h|--help) usage ;;
  *) fail "unknown command: $COMMAND"; usage; exit 2 ;;
esac
