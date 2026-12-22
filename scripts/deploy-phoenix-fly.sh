#!/usr/bin/env bash
# Deploy Wanaka Personal Financial (Elixir / Phoenix LiveView) to Fly.io
# (`wanaka-personal-financial-phx` in `fra`), backed by Supabase PostgreSQL.
#
# Usage:
#   scripts/deploy-phoenix-fly.sh setup                       # create Fly app, ensure SECRET_KEY_BASE & check DATABASE_URL
#   scripts/deploy-phoenix-fly.sh [deploy]                    # sync config/secrets + fly deploy (runs /app/bin/migrate)
#   scripts/deploy-phoenix-fly.sh deploy --ha                 # allow Fly's default 2-machine HA instead of 1 machine
#   scripts/deploy-phoenix-fly.sh status                      # show Fly app status & test /api/health
#   scripts/deploy-phoenix-fly.sh logs                        # stream Fly app logs
#   scripts/deploy-phoenix-fly.sh cli <Release.fn args...>    # evaluate PersonalFinancial.Release.<expr> inside production machine
#
# Environment overrides:
#   FLY_APP         Fly.io app name (defaults to `app` in personal_financial_phoenix/fly.toml)
#   FLY_ORG         Fly.io organization slug for `setup` (default: personal)
#   FLY_REGION      Optional region filter override for `deploy` (default: primary_region in fly.toml)
#   PHX_DIR         Path to Phoenix app directory (default: <repo>/personal_financial_phoenix)
#   ENV_LOCAL_FILE  Optional local env file to source (default: <repo>/scripts/env.local.sh)

set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PHX_DIR="${PHX_DIR:-$PROJECT_ROOT/personal_financial_phoenix}"
FLY_TOML="${FLY_TOML:-$PHX_DIR/fly.toml}"
ENV_LOCAL_FILE="${ENV_LOCAL_FILE:-$PROJECT_ROOT/scripts/env.local.sh}"
FLY_ORG="${FLY_ORG:-personal}"

read_toml_key() {
  local key="$1"
  if [ -f "$FLY_TOML" ]; then
    sed -nE "s/^[[:space:]]*${key}[[:space:]]*=[[:space:]]*\"([^\"]+)\".*/\1/p" "$FLY_TOML" | head -n 1
  fi
}

FLY_APP="${FLY_APP:-$(read_toml_key app)}"
FLY_APP="${FLY_APP:-wanaka-personal-financial-phx}"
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

  ENV_ARGS_FILE="$(mktemp /tmp/wanaka-phx-fly-env.XXXXXX)"
  SECRETS_INPUT_FILE="$(mktemp /tmp/wanaka-phx-fly-secrets.XXXXXX)"
  chmod 600 "$ENV_ARGS_FILE" "$SECRETS_INPUT_FILE"

  python3 - "$ENV_ARGS_FILE" "$SECRETS_INPUT_FILE" "$FLY_APP" <<'PY'
import os, sys
from urllib.parse import urlparse

env_args_path, secrets_path, fly_app = sys.argv[1:4]

def env_pick(key, default=None):
    v = os.environ.get(key, "").strip()
    return v if v else default

app_base = env_pick("APP_BASE_URL", "https://finance.wanaka.com.ar")
if not app_base.startswith("https://"):
    app_base = f"https://{fly_app}.fly.dev"
phx_host = env_pick("PHX_HOST") or urlparse(app_base).hostname or f"{fly_app}.fly.dev"

env_vars = {
    "PORT": "8080",
    "PHX_SERVER": "true",
    "PHX_HOST": phx_host,
    "APP_BASE_URL": app_base,
    "SESSION_SECURE_COOKIE": "true",
    "DB_POOL_SIZE": env_pick("DB_POOL_SIZE", "5"),
    "PGSSLMODE": "require",
    "AUTH_REGISTRATION_MODE": env_pick("AUTH_REGISTRATION_MODE", "invite"),
    "AUTH_REQUIRE_EMAIL_VERIFICATION": env_pick("AUTH_REQUIRE_EMAIL_VERIFICATION", "true"),
    "EMAIL_PROVIDER": env_pick("EMAIL_PROVIDER", "resend"),
    "EMAIL_FROM": env_pick("EMAIL_FROM", "Wanaka Personal Financial <no-reply@wanaka.com.ar>"),
    "SESSION_TTL_MINUTES": env_pick("SESSION_TTL_MINUTES", "60"),
    "SESSION_REMEMBER_DAYS": env_pick("SESSION_REMEMBER_DAYS", "30"),
    "FX_CACHE_TTL_SECONDS": env_pick("FX_CACHE_TTL_SECONDS", "3600"),
    "FX_RETRY_BACKOFF_SECONDS": env_pick("FX_RETRY_BACKOFF_SECONDS", "60"),
    "FX_TIMEOUT_SECONDS": env_pick("FX_TIMEOUT_SECONDS", "8"),
    "EQUITY_FETCH_PERIOD": env_pick("EQUITY_FETCH_PERIOD", "6mo"),
    "EQUITY_FETCH_INTERVAL": env_pick("EQUITY_FETCH_INTERVAL", "1d"),
    "EQUITY_CACHE_TTL_SECONDS": env_pick("EQUITY_CACHE_TTL_SECONDS", "300"),
    "EQUITY_MAX_CONCURRENCY": env_pick("EQUITY_MAX_CONCURRENCY", "4"),
    "EQUITY_AI_ENABLED": env_pick("EQUITY_AI_ENABLED", "true"),
    "EQUITY_AI_MODEL": env_pick("EQUITY_AI_MODEL", "claude-sonnet-5-5"),
}

optional_keys = [
    "SESSION_SLIDING_EXPIRY",
    "SESSION_CLEANUP_INTERVAL_SECONDS",
    "SECURITY_ALLOWED_ORIGINS",
    "RATE_LIMIT_ENABLED",
    "RATE_LIMIT_AUTH_WINDOW_SECONDS",
    "RATE_LIMIT_LOGIN_IP_MAX",
    "RATE_LIMIT_LOGIN_ACCOUNT_MAX",
    "RATE_LIMIT_REGISTER_IP_MAX",
    "RATE_LIMIT_PASSWORD_RESET_IP_MAX",
    "RATE_LIMIT_VERIFY_EMAIL_IP_MAX",
    "EMAIL_TIMEOUT_SECONDS",
    "FX_HISTORICAL_BACKFILL",
    "FX_MAX_BACKFILL_PER_REQUEST",
    "EQUITY_STALE_CACHE_TTL_SECONDS",
    "EQUITY_MARKET_DATA_PROVIDER",
    "EQUITY_PROVIDER_429_COOLDOWN_SECONDS",
    "EQUITY_AI_PROVIDER",
    "EQUITY_GEMINI_MODEL",
    "EQUITY_ANTIGRAVITY_AGENT",
    "EQUITY_ANTIGRAVITY_MODEL",
    "EQUITY_AI_QUOTA_HOURLY",
    "EQUITY_AI_QUOTA_DAILY",
]
for k in optional_keys:
    v = env_pick(k)
    if v is not None:
        env_vars[k] = v

fx_url = env_pick("FX_PROVIDER_URL", "")
fx_provider = env_pick("FX_PROVIDER")
if fx_url and (not fx_provider or fx_provider.lower() in ("exchangerate-api", "er-api", "auto")):
    fx_provider = "custom"
if fx_provider:
    env_vars["FX_PROVIDER"] = fx_provider

with open(env_args_path, "w", encoding="utf-8") as f:
    for k in sorted(env_vars):
        f.write(f"{k}={env_vars[k]}\n")

secrets = {}
for k, v in [
    ("DATABASE_URL", env_pick("DATABASE_URL", "")),
    ("RESEND_API_KEY", env_pick("RESEND_API_KEY") or env_pick("EMAIL_API_KEY", "")),
    ("POSTMARK_SERVER_TOKEN", env_pick("POSTMARK_SERVER_TOKEN", "")),
    ("FX_PROVIDER_URL", fx_url),
    ("ANTHROPIC_API_KEY", env_pick("ANTHROPIC_API_KEY", "")),
    ("GEMINI_API_KEY", env_pick("GEMINI_API_KEY", "")),
    ("TWELVEDATA_API_KEY", env_pick("TWELVEDATA_API_KEY", "")),
    ("EODHD_API_KEY", env_pick("EODHD_API_KEY", "")),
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
  info "${BOLD}Setting up Fly.io Phoenix app ${FLY_APP} (org: ${FLY_ORG}, region: ${FLY_REGION})${RESET}"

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
    info "Set it with your Supabase Session Pooler URL (port 5432, NOT 6543):"
    info "  fly secrets set --app ${FLY_APP} --stage 'DATABASE_URL=postgresql://<USER>:<PASSWORD>@<HOST>:5432/postgres?sslmode=require'"
    info "Then run: scripts/deploy-phoenix-fly.sh deploy"
  fi
}

cmd_deploy() {
  local ha_mode=0
  for arg in "$@"; do
    case "$arg" in
      --ha) ha_mode=1 ;;
      --skip-web) ;; # no-op kept for backward compatibility
      *) fail "Unknown option: $arg"; exit 2 ;;
    esac
  done

  require_fly

  if ! fly status --app "$FLY_APP" >/dev/null 2>&1; then
    fail "Fly app '${FLY_APP}' does not exist yet. Run 'scripts/deploy-phoenix-fly.sh setup' first."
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
    cd "$PHX_DIR"
    fly deploy "${deploy_args[@]}"
  )

  local service_url="https://${FLY_APP}.fly.dev"
  printf '\n'
  ok "${BOLD}Deployed Phoenix app to Fly.io!${RESET}"
  info "  Production URL: https://finance.wanaka.com.ar"
  info "  Fly URL:        ${service_url}"
  info "  API root:       https://finance.wanaka.com.ar/api"
  info "  OpenAPI:        https://finance.wanaka.com.ar/api/openapi.json"

  if curl -fsS -m 20 "${service_url}/api/health" >/dev/null 2>&1; then
    ok "Health check passed (${service_url}/api/health)"
  else
    warn "Health check did not answer yet — check logs with: scripts/deploy-phoenix-fly.sh logs"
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
    fail "Usage: scripts/deploy-phoenix-fly.sh cli '<Elixir expression>'"
    info "Examples:"
    info "  scripts/deploy-phoenix-fly.sh cli 'PersonalFinancial.Release.invite_list()'"
    info "  scripts/deploy-phoenix-fly.sh cli 'PersonalFinancial.Release.invite_create(uses: 1, days: 7)'"
    exit 2
  fi
  curl -fsS -m 20 "https://${FLY_APP}.fly.dev/api/health" >/dev/null 2>&1 || true
  fly ssh console --app "$FLY_APP" --pty -C "/app/bin/personal_financial eval \"$*\""
}

COMMAND="${1:-deploy}"
[ $# -gt 0 ] && shift

case "$COMMAND" in
  setup) cmd_setup "$@" ;;
  deploy) cmd_deploy "$@" ;;
  status) cmd_status "$@" ;;
  logs) cmd_logs "$@" ;;
  cli) cmd_cli "$@" ;;
  -h|--help|help) sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) fail "Unknown command: $COMMAND (expected: setup | deploy | status | logs | cli)"; exit 2 ;;
esac
