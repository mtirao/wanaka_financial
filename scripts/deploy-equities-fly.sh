#!/usr/bin/env bash
# Deploy Wanaka Equity Intelligence (Elixir / Phoenix LiveView) to Fly.io
# (`wanaka-equity-dashboard-phx` in `fra`), sharing the Supabase PostgreSQL
# database with `wanaka-personal-financial-phx` via isolated migrations
# (`equity_dashboard_schema_migrations`).
#
# Usage:
#   scripts/deploy-equities-fly.sh setup                       # create Fly app, ensure SECRET_KEY_BASE & check DATABASE_URL
#   scripts/deploy-equities-fly.sh [deploy]                    # sync config/secrets + fly deploy (runs /app/bin/migrate)
#   scripts/deploy-equities-fly.sh deploy --ha                 # allow Fly's default 2-machine HA instead of 1 machine
#   scripts/deploy-equities-fly.sh status                      # show Fly app status & test /api/health
#   scripts/deploy-equities-fly.sh logs                        # stream Fly app logs
#   scripts/deploy-equities-fly.sh cli <Release.fn args...>    # evaluate EquityDashboard.Release.<expr> inside production machine
#
# Environment overrides:
#   FLY_APP         Fly.io app name (defaults to `app` in equity_dashboard_phoenix/fly.toml)
#   FLY_ORG         Fly.io organization slug for `setup` (default: personal)
#   FLY_REGION      Optional region filter override for `deploy` (default: primary_region in fly.toml)
#   EQ_DIR          Path to Equity Dashboard directory (default: <repo>/equity_dashboard_phoenix)
#   ENV_LOCAL_FILE  Optional local env file to source (default: <repo>/scripts/env.local.sh)

set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
EQ_DIR="${EQ_DIR:-$PROJECT_ROOT/equity_dashboard_phoenix}"
FLY_TOML="${FLY_TOML:-$EQ_DIR/fly.toml}"
ENV_LOCAL_FILE="${ENV_LOCAL_FILE:-$PROJECT_ROOT/scripts/env.local.sh}"
FLY_ORG="${FLY_ORG:-personal}"

read_toml_key() {
  local key="$1"
  if [ -f "$FLY_TOML" ]; then
    sed -nE "s/^[[:space:]]*${key}[[:space:]]*=[[:space:]]*\"([^\"]+)\".*/\1/p" "$FLY_TOML" | head -n 1
  fi
}

FLY_APP="${FLY_APP:-$(read_toml_key app)}"
FLY_APP="${FLY_APP:-wanaka-equity-dashboard-phx}"
FLY_REGION_OVERRIDE="${FLY_REGION:-}"
FLY_REGION="${FLY_REGION:-$(read_toml_key primary_region)}"
FLY_REGION="${FLY_REGION:-fra}"

if [ -t 1 ]; then
  BOLD=$'\033[1m'; DIM=$'\033[2m'; GREEN=$'\033[32m'; RED=$'\033[31m'; YELLOW=$'\033[33m'; RESET=$'\033[0m'
else
  BOLD=''; DIM=''; GREEN=''; RED=''; YELLOW=''; RESET=''
fi

info() { printf '%s\n' "$*"; }
ok()   { printf '%s✓%s %s\n' "$GREEN" "$RESET" "$*"; }
warn() { printf '%s!%s %s\n' "$YELLOW" "$RESET" "$*"; }
fail() { printf '%s✗%s %s\n' "$RED" "$RESET" "$*" >&2; }

require_fly() {
  if ! command -v fly >/dev/null 2>&1; then
    if [ -x "${HOME}/.fly/bin/fly" ]; then
      export PATH="${HOME}/.fly/bin:${PATH}"
    else
      fail "fly CLI not found. Install it with: brew install flyctl"
      exit 1
    fi
  fi
  if ! fly auth whoami >/dev/null 2>&1; then
    fail "Not logged in to Fly.io. Run: fly auth login"
    exit 1
  fi
}

has_fly_secret() {
  local secret_name="$1"
  fly secrets list --app "$FLY_APP" --json 2>/dev/null \
    | python3 -c "import json,sys; data=json.load(sys.stdin) or []; sys.exit(0 if any((x.get('Name') or x.get('name')) == sys.argv[1] for x in data) else 1)" "$secret_name"
}

ensure_secret_key_base() {
  if ! has_fly_secret "SECRET_KEY_BASE"; then
    info "${DIM}Generating and staging SECRET_KEY_BASE on ${FLY_APP}...${RESET}"
    local skb
    skb="$(python3 -c 'import secrets; print(secrets.token_urlsafe(64))')"
    printf 'SECRET_KEY_BASE=%s\n' "$skb" | fly secrets import --app "$FLY_APP" --stage
    ok "SECRET_KEY_BASE staged"
  fi
}

ENV_ARGS_FILE=""
SECRETS_INPUT_FILE=""

prepare_runtime_config() {
  if [ -f "$ENV_LOCAL_FILE" ]; then
    info "${DIM}Loading overrides from ${ENV_LOCAL_FILE}...${RESET}"
    set -a
    # shellcheck disable=SC1090
    source "$ENV_LOCAL_FILE"
    set +a
  fi

  ENV_ARGS_FILE="$(mktemp /tmp/wanaka-eq-fly-env.XXXXXX)"
  SECRETS_INPUT_FILE="$(mktemp /tmp/wanaka-eq-fly-secrets.XXXXXX)"
  chmod 600 "$ENV_ARGS_FILE" "$SECRETS_INPUT_FILE"

  python3 - "$ENV_ARGS_FILE" "$SECRETS_INPUT_FILE" "$FLY_APP" <<'PY'
import os, sys

env_args_path, secrets_path, fly_app = sys.argv[1:4]

def env_pick(key, default=None):
    v = os.environ.get(key, "").strip()
    return v if v else default

phx_host = env_pick("EQUITIES_PHX_HOST") or env_pick("PHX_HOST") or "equities.wanaka.com.ar"

env_vars = {
    "PORT": "8080",
    "PHX_SERVER": "true",
    "PHX_HOST": phx_host,
    "PERSONAL_FINANCIAL_URL": env_pick("PERSONAL_FINANCIAL_URL", "https://finance.wanaka.com.ar"),
    "SESSION_SECURE_COOKIE": "true",
    "DB_POOL_SIZE": env_pick("DB_POOL_SIZE", "5"),
    "PGSSLMODE": "require",
    "SESSION_TTL_MINUTES": env_pick("SESSION_TTL_MINUTES", "60"),
    "SESSION_REMEMBER_DAYS": env_pick("SESSION_REMEMBER_DAYS", "30"),
    "EQUITY_AI_PROVIDER": env_pick("EQUITY_AI_PROVIDER", "anthropic"),
    "EQUITY_AI_MODEL": env_pick("EQUITY_AI_MODEL", "claude-sonnet-4-6"),
    "GEMINI_AI_MODEL": env_pick("GEMINI_AI_MODEL", "gemini-2.5-pro"),
}

optional_keys = [
    "SESSION_COOKIE_DOMAIN",
    "SESSION_SLIDING_EXPIRY",
    "EQUITY_ANTIGRAVITY_AGENT",
    "EQUITY_ANTIGRAVITY_MODEL",
    "SEC_EDGAR_USER_AGENT",
]
for k in optional_keys:
    v = env_pick(k)
    if v is not None:
        env_vars[k] = v

with open(env_args_path, "w", encoding="utf-8") as f:
    for k in sorted(env_vars):
        f.write(f"{k}={env_vars[k]}\n")

secrets = {}
for k, v in [
    ("DATABASE_URL", env_pick("DATABASE_URL", "")),
    ("FX_PROVIDER_URL", env_pick("FX_PROVIDER_URL", "")),
    ("ANTHROPIC_API_KEY", env_pick("ANTHROPIC_API_KEY", "")),
    ("GEMINI_API_KEY", env_pick("GEMINI_API_KEY", "")),
]:
    if v:
        secrets[k] = v

with open(secrets_path, "w", encoding="utf-8") as f:
    for k in sorted(secrets):
        clean = secrets[k].replace("\r", "").replace("\n", "")
        f.write(f"{k}={clean}\n")
PY

  info "${DIM}Configured Fly non-secret env vars:${RESET}"
  sed 's/^/  /' "$ENV_ARGS_FILE"

  if [ -s "$SECRETS_INPUT_FILE" ]; then
    local secret_names
    secret_names="$(cut -d= -f1 "$SECRETS_INPUT_FILE" | tr '\n' ' ')"
    info "${DIM}Staging Fly secrets (${secret_names% })...${RESET}"
    fly secrets import --app "$FLY_APP" --stage < "$SECRETS_INPUT_FILE"
    ok "Fly secrets staged"
  fi
}

cmd_setup() {
  require_fly
  info "${BOLD}Setting up Fly.io Equity Intelligence app ${FLY_APP} (org: ${FLY_ORG}, region: ${FLY_REGION})${RESET}"

  if fly status --app "$FLY_APP" >/dev/null 2>&1; then
    ok "Fly app ${FLY_APP} already exists"
  else
    info "${DIM}Creating Fly app ${FLY_APP}...${RESET}"
    fly apps create "$FLY_APP" --org "$FLY_ORG"
    ok "Fly app ${FLY_APP} created"
  fi

  ensure_secret_key_base

  if [ -n "${DATABASE_URL:-}" ]; then
    info "${DIM}Staging DATABASE_URL from current shell environment...${RESET}"
    printf 'DATABASE_URL=%s\n' "$DATABASE_URL" | fly secrets import --app "$FLY_APP" --stage
    ok "DATABASE_URL secret staged on ${FLY_APP}"
  elif has_fly_secret "DATABASE_URL"; then
    ok "DATABASE_URL secret is already configured on ${FLY_APP}"
  else
    warn "DATABASE_URL secret is not set yet on ${FLY_APP}."
    info "Set it with the same Supabase Session Pooler URL used by wanaka-personal-financial-phx:"
    info "  fly secrets set --app ${FLY_APP} --stage 'DATABASE_URL=postgresql://<USER>:<PASSWORD>@<HOST>:5432/postgres?sslmode=require'"
    info "Then run: scripts/deploy-equities-fly.sh deploy"
  fi
}

cmd_deploy() {
  local ha_mode=0
  for arg in "$@"; do
    case "$arg" in
      --ha) ha_mode=1 ;;
      *) fail "Unknown option: $arg"; exit 2 ;;
    esac
  done

  require_fly

  if ! fly status --app "$FLY_APP" >/dev/null 2>&1; then
    fail "Fly app '${FLY_APP}' does not exist yet. Run 'scripts/deploy-equities-fly.sh setup' first."
    exit 1
  fi

  cleanup_deploy() {
    [ -n "${ENV_ARGS_FILE:-}" ] && [ -f "$ENV_ARGS_FILE" ] && rm -f "$ENV_ARGS_FILE"
    [ -n "${SECRETS_INPUT_FILE:-}" ] && [ -f "$SECRETS_INPUT_FILE" ] && rm -f "$SECRETS_INPUT_FILE"
  }
  trap cleanup_deploy EXIT

  info "${BOLD}1/2 Preparing runtime config & staging secrets...${RESET}"
  ensure_secret_key_base
  prepare_runtime_config

  if ! has_fly_secret "DATABASE_URL"; then
    fail "DATABASE_URL secret is not set on '${FLY_APP}'."
    info "Set it with: fly secrets set --app ${FLY_APP} --stage 'DATABASE_URL=postgresql://...'"
    exit 1
  fi

  local -a deploy_args
  deploy_args=(
    --app "$FLY_APP"
    --config "$FLY_TOML"
    --remote-only
  )
  [ -n "$FLY_REGION_OVERRIDE" ] && deploy_args+=(--regions "$FLY_REGION_OVERRIDE")
  [ "$ha_mode" = 0 ] && deploy_args+=(--ha=false)

  while IFS= read -r line; do
    [ -n "$line" ] && deploy_args+=(--env "$line")
  done < "$ENV_ARGS_FILE"

  info "${BOLD}2/2 Building Elixir release, running /app/bin/migrate, and deploying to Fly.io (${FLY_APP})...${RESET}"
  (
    cd "$EQ_DIR"
    fly deploy "${deploy_args[@]}"
  )

  local service_url="https://${FLY_APP}.fly.dev"
  printf '\n'
  ok "${BOLD}Deployed Equity Intelligence app to Fly.io!${RESET}"
  info "  Custom domain: https://equities.wanaka.com.ar (configure DNS CNAME -> ${FLY_APP}.fly.dev)"
  info "  Fly URL:       ${service_url}"

  if curl -fsS -m 20 "${service_url}/api/health" >/dev/null 2>&1; then
    ok "Health check passed (${service_url}/api/health)"
  else
    warn "Health check did not answer yet — check logs with: scripts/deploy-equities-fly.sh logs"
  fi
}

cmd_status() {
  require_fly
  fly status --app "$FLY_APP"
  local service_url="https://${FLY_APP}.fly.dev"
  info ""
  if curl -fsS -m 20 "${service_url}/api/health" >/dev/null 2>&1; then
    ok "Health check passed (${service_url}/api/health)"
  else
    warn "Health check failed or timed out (${service_url}/api/health)"
  fi
}

cmd_logs() {
  require_fly
  exec fly logs --app "$FLY_APP" "$@"
}

cmd_cli() {
  require_fly
  if [ $# -eq 0 ]; then
    fail "Usage: scripts/deploy-equities-fly.sh cli '<Elixir expression>'"
    info "Example:"
    info "  scripts/deploy-equities-fly.sh cli 'EquityDashboard.Release.migrate()'"
    exit 2
  fi
  curl -fsS -m 20 "https://${FLY_APP}.fly.dev/api/health" >/dev/null 2>&1 || true
  fly ssh console --app "$FLY_APP" --pty -C "/app/bin/equity_dashboard eval \"$*\""
}

COMMAND="${1:-deploy}"
[ $# -gt 0 ] && shift

case "$COMMAND" in
  setup) cmd_setup "$@" ;;
  deploy) cmd_deploy "$@" ;;
  status) cmd_status "$@" ;;
  logs) cmd_logs "$@" ;;
  cli) cmd_cli "$@" ;;
  -h|--help|help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) fail "Unknown command: $COMMAND (expected: setup | deploy | status | logs | cli)"; exit 2 ;;
esac
