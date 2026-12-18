#!/usr/bin/env bash
# End-to-end curl test script exercising every backend endpoint of
# wanaka-personal-financial-backend (auth, profile, preferences,
# investor-profile + 403 gate, assets/debts, valuations, expenses + spentTime,
# FX, net-worth, stores/products/shopping-lists, behavioral nudges, health, and OpenAPI).
#
# Modes:
#   1. Self-contained (default): creates a throwaway PostgreSQL database,
#      applies personal_financial_backend/db/schema.sql, adds test users (alice, bob, disabled), launches
#      the backend on PORT (default 4013), runs all curl checks (including
#      cross-user isolation, disabled account 403, and expired-profile 403),
#      then stops the server and drops the throwaway database.
#
#      ./scripts/test-endpoints.sh
#
#   2. Against an existing server (skips direct-DB tests):
#      BASE_URL=http://localhost:4000 TEST_USER=alice TEST_PASS=secret1234 \
#        ./scripts/test-endpoints.sh
#
# Optional env vars:
#   PORT        port for the self-contained server (default: 4013)
#   PGHOST      Postgres host (default: localhost)
#   PGPORT      Postgres port (default: 5432)
#   PGUSER      Postgres user (default: current user)
#   PGPASSWORD  Postgres password (default: "")
#   NO_BUILD    set to 1 to skip `stack build` when binary already exists
#   VERBOSE     set to 1 to print each curl response body

set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BACKEND_DIR="$PROJECT_ROOT/personal_financial_backend"
PORT="${PORT:-4013}"
PGHOST="${PGHOST:-localhost}"
PGPORT="${PGPORT:-5432}"
PGUSER="${PGUSER:-$(id -un)}"
PGPASSWORD="${PGPASSWORD:-}"
VERBOSE="${VERBOSE:-0}"

SELF_CONTAINED=1
if [ -n "${BASE_URL:-}" ]; then
  SELF_CONTAINED=0
fi

# Colors (disabled when not a tty)
if [ -t 1 ]; then
  BOLD=$'\033[1m'; DIM=$'\033[2m'; GREEN=$'\033[32m'; RED=$'\033[31m'; YELLOW=$'\033[33m'; RESET=$'\033[0m'
else
  BOLD=''; DIM=''; GREEN=''; RED=''; YELLOW=''; RESET=''
fi

PASS=0
FAIL=0
TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/wpf-curl-test.XXXXXX")"
COOKIE_JAR="$TMP_DIR/alice.cookies"
COOKIE_JAR_BOB="$TMP_DIR/bob.cookies"
HDR_FILE="$TMP_DIR/headers.txt"
BODY_FILE="$TMP_DIR/body.txt"
SERVER_PID=""
TEST_DB=""
LEGACY_DB=""

cleanup() {
  local rc=$?
  if [ -n "$SERVER_PID" ] && kill -0 "$SERVER_PID" 2>/dev/null; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
  fi
  for db_to_drop in "$TEST_DB" "$LEGACY_DB"; do
    if [ -n "$db_to_drop" ]; then
      dropdb -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" --if-exists --force "$db_to_drop" >/dev/null 2>&1 \
        || dropdb -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" --if-exists "$db_to_drop" >/dev/null 2>&1 \
        || true
    fi
  done
  rm -rf "$TMP_DIR"
  exit "$rc"
}
trap cleanup EXIT INT TERM

# ------------------------------------------------------------------ prereqs

for bin in curl jq; do
  if ! command -v "$bin" >/dev/null 2>&1; then
    echo "${RED}error:${RESET} required command not found: $bin" >&2
    exit 1
  fi
done

section() { printf '\n%s== %s ==%s\n' "$BOLD" "$*" "$RESET"; }
pass()    { PASS=$((PASS + 1)); printf '  %sPASS%s %s\n' "$GREEN" "$RESET" "$*"; }
fail()    { FAIL=$((FAIL + 1)); printf '  %sFAIL%s %s\n' "$RED" "$RESET" "$*" >&2; }

# ------------------------------------------------------------------ curl helpers

LAST_STATUS=""
LAST_BODY=""

# req <method> <path> [extra curl args...]
req() {
  local method="$1" path="$2"
  shift 2
  : >"$HDR_FILE"
  : >"$BODY_FILE"
  LAST_STATUS="$(curl --noproxy '*' -sS -X "$method" \
    -D "$HDR_FILE" \
    -o "$BODY_FILE" \
    -w '%{http_code}' \
    "$@" \
    "${BASE_URL}${path}")"
  LAST_BODY="$(cat "$BODY_FILE")"
  if [ "$VERBOSE" = "1" ]; then
    printf '    %s%s %s -> %s%s\n' "$DIM" "$method" "$path" "$LAST_STATUS" "$RESET"
    [ -n "$LAST_BODY" ] && printf '    %s%s%s\n' "$DIM" "$LAST_BODY" "$RESET"
  fi
}

# req_auth <cookie_jar> <method> <path> [json_body]
req_auth() {
  local jar="$1" method="$2" path="$3" body="${4:-}"
  if [ -n "$body" ]; then
    req "$method" "$path" -b "$jar" -H "Content-Type: application/json" --data-raw "$body"
  else
    req "$method" "$path" -b "$jar"
  fi
}

assert_status() {
  local expected="$1" label="$2"
  if [ "$LAST_STATUS" = "$expected" ]; then
    pass "$label (HTTP $LAST_STATUS)"
  else
    fail "$label: expected HTTP $expected, got HTTP $LAST_STATUS — body: $LAST_BODY"
  fi
}

# assert_jq [jq flags...] <expr> <label>
assert_jq() {
  local argc=$#
  local label="${!argc}"
  local jq_args=()
  local i=1
  while [ "$i" -lt "$argc" ]; do
    jq_args+=("${!i}")
    i=$((i + 1))
  done
  if jq -e "${jq_args[@]}" "$BODY_FILE" >/dev/null 2>&1; then
    pass "$label"
  else
    fail "$label: jq '${jq_args[*]}' failed — body: $LAST_BODY"
  fi
}

assert_error_code() {
  local expected_status="$1" expected_code="$2" label="$3"
  if [ "$LAST_STATUS" = "$expected_status" ] && jq -e --arg c "$expected_code" '.errorCode == $c and has("errorMessage") and has("errorDetails")' "$BODY_FILE" >/dev/null 2>&1; then
    pass "$label (HTTP $LAST_STATUS $expected_code)"
  else
    fail "$label: expected HTTP $expected_status $expected_code, got HTTP $LAST_STATUS — body: $LAST_BODY"
  fi
}

# ------------------------------------------------------------------ bootstrap

if [ "$SELF_CONTAINED" = "1" ]; then
  section "Bootstrap throwaway DB & backend server"
  for bin in psql createdb dropdb pg_isready stack; do
    if ! command -v "$bin" >/dev/null 2>&1; then
      echo "${RED}error:${RESET} required command not found for self-contained mode: $bin" >&2
      exit 1
    fi
  done
  if ! pg_isready -q -h "$PGHOST" -p "$PGPORT"; then
    echo "${RED}error:${RESET} PostgreSQL is not accepting connections on ${PGHOST}:${PGPORT}" >&2
    exit 1
  fi

  TEST_DB="wpf_curl_test_$$"
  BASE_URL="http://127.0.0.1:${PORT}"
  TEST_USER="alice@example.com"
  TEST_PASS="supersecret123"
  BOB_USER="bob@example.com"
  BOB_PASS="bobpassword123"
  DISABLED_USER="disabled@example.com"
  DISABLED_PASS="disabledpass123"

  if [ "${NO_BUILD:-0}" != "1" ]; then
    printf '  building backend (stack build)...\n'
    (cd "$BACKEND_DIR" && stack build --silent)
  fi
  BACKEND_BIN="$(cd "$BACKEND_DIR" && stack exec -- which wanaka-personal-financial-backend)"

  createdb -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" "$TEST_DB"

  cat >"$TMP_DIR/application.conf" <<EOF
database {
  name = "$TEST_DB"
  user = "$PGUSER"
  password = "$PGPASSWORD"
  host = "$PGHOST"
  port = $PGPORT
}
server {
  port = $PORT
}
session {
  ttl_minutes = 60
  remember_days = 30
  secure_cookie = false
}
fx {
  provider = "static"
}
EOF

  (cd "$TMP_DIR" && "$BACKEND_BIN" migrate up --dir "$BACKEND_DIR/db/migrations" >/dev/null)

  (cd "$TMP_DIR" && printf '%s\n' "$TEST_PASS"     | "$BACKEND_BIN" user add "$TEST_USER"     >/dev/null)
  (cd "$TMP_DIR" && printf '%s\n' "$BOB_PASS"      | "$BACKEND_BIN" user add "$BOB_USER"      >/dev/null)
  (cd "$TMP_DIR" && printf '%s\n' "$DISABLED_PASS" | "$BACKEND_BIN" user add "$DISABLED_USER" >/dev/null)
  psql -X -q -v ON_ERROR_STOP=1 -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$TEST_DB" \
    -c "UPDATE users SET status = 'disabled' WHERE username = '$DISABLED_USER';"

  (cd "$TMP_DIR" && PORT="$PORT" exec "$BACKEND_BIN" >"$TMP_DIR/server.log" 2>&1) &
  SERVER_PID=$!

  waited=0
  until curl --noproxy '*' -sf "${BASE_URL}/api/health" >/dev/null 2>&1; do
    if ! kill -0 "$SERVER_PID" 2>/dev/null; then
      echo "${RED}error:${RESET} backend exited during startup:" >&2
      cat "$TMP_DIR/server.log" >&2
      exit 1
    fi
    waited=$((waited + 1))
    if [ "$waited" -ge 30 ]; then
      echo "${RED}error:${RESET} backend did not become healthy within 30s" >&2
      cat "$TMP_DIR/server.log" >&2
      exit 1
    fi
    sleep 0.5
  done
  pass "throwaway DB ($TEST_DB) & backend up on $BASE_URL"
else
  TEST_USER="${TEST_USER:?Set TEST_USER when using BASE_URL}"
  TEST_PASS="${TEST_PASS:?Set TEST_PASS when using BASE_URL}"
  section "Targeting existing backend at $BASE_URL (user: $TEST_USER)"
fi

# ------------------------------------------------------------------ 1. Public & Error Envelopes

section "1. Health, OpenAPI & Error Envelopes"

req GET "/api/health"
assert_status 200 "GET /api/health"
assert_jq '.status == "ok"' "GET /api/health returns status=ok"

req GET "/api/openapi.json"
assert_status 200 "GET /api/openapi.json"
assert_jq '.openapi and .info.title == "Wanaka Personal Financial API" and (.paths | length) >= 15' "GET /api/openapi.json returns OpenAPI 3 spec"

req GET "/api/does-not-exist"
assert_error_code 404 "ROUTE_NOT_FOUND" "GET /api/does-not-exist"

req DELETE "/api/health"
assert_error_code 405 "METHOD_NOT_ALLOWED" "DELETE /api/health"

# ------------------------------------------------------------------ 2. Auth

section "2. Auth (/api/auth/login, /me, /logout)"

req GET "/api/auth/me"
assert_error_code 401 "UNAUTHORIZED" "GET /api/auth/me without cookie"

req POST "/api/auth/login" -H "Content-Type: application/json" --data-raw '{bad json'
assert_error_code 400 "INVALID_REQUEST_BODY" "POST /api/auth/login malformed JSON"

req POST "/api/auth/login" -H "Content-Type: application/json" \
  --data-raw "{\"username\":\"$TEST_USER\",\"password\":\"wrong-password\"}"
assert_error_code 401 "INVALID_CREDENTIALS" "POST /api/auth/login wrong password"

req POST "/api/auth/login" -H "Content-Type: application/json" \
  --data-raw '{"username":"nobody@example.com","password":"wrong-password"}'
assert_error_code 401 "INVALID_CREDENTIALS" "POST /api/auth/login unknown user"

if [ "$SELF_CONTAINED" = "1" ]; then
  req POST "/api/auth/login" -H "Content-Type: application/json" \
    --data-raw "{\"username\":\"$DISABLED_USER\",\"password\":\"$DISABLED_PASS\"}"
  assert_error_code 403 "ACCOUNT_DISABLED" "POST /api/auth/login disabled user"
fi

# Session cookie (rememberMe: false -> no Max-Age)
req POST "/api/auth/login" -c "$COOKIE_JAR" -H "Content-Type: application/json" \
  --data-raw "{\"username\":\"$TEST_USER\",\"password\":\"$TEST_PASS\",\"rememberMe\":false}"
assert_status 200 "POST /api/auth/login (rememberMe=false)"
assert_jq --arg u "$TEST_USER" '.user.id and .user.username == $u' "login returns user object"
if grep -iq '^set-cookie:.*wanaka_session=' "$HDR_FILE" \
  && grep -iq '^set-cookie:.*HttpOnly' "$HDR_FILE" \
  && grep -iq '^set-cookie:.*SameSite=Lax' "$HDR_FILE" \
  && ! grep -iq '^set-cookie:.*Max-Age=' "$HDR_FILE"; then
  pass "rememberMe=false sets HttpOnly SameSite=Lax browser-session cookie (no Max-Age)"
else
  fail "unexpected Set-Cookie for rememberMe=false: $(grep -i '^set-cookie:' "$HDR_FILE" || true)"
fi

req_auth "$COOKIE_JAR" GET "/api/auth/me"
assert_status 200 "GET /api/auth/me with session cookie"
assert_jq --arg u "$TEST_USER" '.user.username == $u' "GET /api/auth/me returns signed-in user"

req POST "/api/auth/logout" -b "$COOKIE_JAR" -c "$COOKIE_JAR"
assert_status 200 "POST /api/auth/logout"
assert_jq '.ok == true' "POST /api/auth/logout returns {ok:true}"
if grep -iq '^set-cookie:.*Max-Age=0' "$HDR_FILE"; then
  pass "POST /api/auth/logout clears cookie with Max-Age=0"
else
  fail "logout did not set Max-Age=0: $(grep -i '^set-cookie:' "$HDR_FILE" || true)"
fi

req_auth "$COOKIE_JAR" GET "/api/auth/me"
assert_error_code 401 "UNAUTHORIZED" "GET /api/auth/me after logout"

# Persistent cookie (rememberMe: true + email alias + case-insensitive)
UPPER_USER="$(printf '%s' "$TEST_USER" | tr '[:lower:]' '[:upper:]')"
req POST "/api/auth/login" -c "$COOKIE_JAR" -H "Content-Type: application/json" \
  --data-raw "{\"email\":\"$UPPER_USER\",\"password\":\"$TEST_PASS\",\"rememberMe\":true}"
assert_status 200 "POST /api/auth/login (rememberMe=true, uppercase email alias)"
if grep -iq '^set-cookie:.*Max-Age=[1-9]' "$HDR_FILE"; then
  pass "rememberMe=true sets persistent cookie with positive Max-Age"
else
  fail "rememberMe=true missing positive Max-Age: $(grep -i '^set-cookie:' "$HDR_FILE" || true)"
fi

# ------------------------------------------------------------------ 3. Profile

section "3. Profile (/api/profile)"

if [ "$SELF_CONTAINED" = "1" ]; then
  req_auth "$COOKIE_JAR" GET "/api/profile"
  assert_error_code 404 "PROFILE_NOT_FOUND" "GET /api/profile before creation"

  LONG_STR="$(printf 'a%.0s' $(seq 1 201))"
  req_auth "$COOKIE_JAR" POST "/api/profile" \
    "{\"firstname\":\"$LONG_STR\",\"lastname\":\"Lovelace\",\"email\":\"\",\"cellphone\":\"\",\"phone\":\"\",\"gender\":\"\",\"address\":\"\",\"city\":\"\"}"
  assert_error_code 422 "VALIDATION_FAILED" "POST /api/profile rejects >200-char field"

  req_auth "$COOKIE_JAR" POST "/api/profile" \
    '{"firstname":"Ada","lastname":"Lovelace","email":"ada@example.com","cellphone":"+1 555 0100","phone":"","gender":"female","address":"12 St James Sq","city":"London"}'
  assert_status 204 "POST /api/profile creates profile"

  req_auth "$COOKIE_JAR" POST "/api/profile" \
    '{"firstname":"Ada","lastname":"Lovelace","email":"","cellphone":"","phone":"","gender":"","address":"","city":""}'
  assert_error_code 409 "PROFILE_ALREADY_EXISTS" "POST /api/profile duplicate returns 409"
fi

req_auth "$COOKIE_JAR" GET "/api/profile"
assert_status 200 "GET /api/profile"
assert_jq '.firstname and .lastname' "GET /api/profile returns ProfileDTO"

req_auth "$COOKIE_JAR" PUT "/api/profile" \
  '{"firstname":"Augusta","lastname":"King","email":"ada@example.com","cellphone":"+1 555 0199","phone":"","gender":"female","address":"12 St James Sq","city":"London"}'
assert_status 204 "PUT /api/profile updates profile"

req_auth "$COOKIE_JAR" GET "/api/profile"
assert_status 200 "GET /api/profile after PUT"
assert_jq '.firstname == "Augusta" and .lastname == "King"' "PUT /api/profile persisted changes"

# ------------------------------------------------------------------ 4. Preferences

section "4. Preferences (/api/preferences)"

req_auth "$COOKIE_JAR" GET "/api/preferences"
assert_status 200 "GET /api/preferences (default)"
assert_jq '.baseCurrency == "USD"' "default baseCurrency is USD"

req_auth "$COOKIE_JAR" PUT "/api/preferences" '{"baseCurrency":"usd"}'
assert_error_code 422 "VALIDATION_FAILED" "PUT /api/preferences rejects lowercase currency"

req_auth "$COOKIE_JAR" PUT "/api/preferences" '{"baseCurrency":"EUR"}'
assert_status 200 "PUT /api/preferences sets EUR"
assert_jq '.baseCurrency == "EUR"' "PUT /api/preferences returns EUR"

req_auth "$COOKIE_JAR" PATCH "/api/preferences" '{}'
assert_status 200 "PATCH /api/preferences empty keeps EUR"
assert_jq '.baseCurrency == "EUR"' "PATCH /api/preferences {} preserves baseCurrency"

req_auth "$COOKIE_JAR" PATCH "/api/preferences" '{"baseCurrency":"USD"}'
assert_status 200 "PATCH /api/preferences sets USD"
assert_jq '.baseCurrency == "USD"' "PATCH /api/preferences returns USD"

# ------------------------------------------------------------------ 5. Investor Profile & Gate

section "5. Investor Profile & Required Gate (/api/investor-profile)"

if [ "$SELF_CONTAINED" = "1" ]; then
  req_auth "$COOKIE_JAR" GET "/api/investor-profile"
  assert_error_code 404 "INVESTOR_PROFILE_NOT_FOUND" "GET /api/investor-profile before assessment"

  req_auth "$COOKIE_JAR" POST "/api/assets" \
    '{"kind":"asset","name":"Blocked","category":"cash","currency":"USD","notes":null,"value":100,"valuedAt":"2026-01-10"}'
  assert_error_code 403 "INVESTOR_PROFILE_REQUIRED" "POST /api/assets blocked without investor profile"

  req_auth "$COOKIE_JAR" POST "/api/expenses" \
    '{"date":"2026-01-10","amount":10,"currency":"USD","category":"groceries","description":null}'
  assert_error_code 403 "INVESTOR_PROFILE_REQUIRED" "POST /api/expenses blocked without investor profile"
fi

req_auth "$COOKIE_JAR" PUT "/api/investor-profile" \
  '{"capacity":{"timeHorizonYears":0,"emergencyFundMonths":6,"investableAmount":0,"monthlyContribution":-1,"currency":"us"},"tolerance":{"experienceLevel":"beginner","maxAcceptableLossPct":150,"marketDropReaction":"hold","esgPreference":false}}'
assert_error_code 422 "VALIDATION_FAILED" "PUT /api/investor-profile validates capacity.* and tolerance.*"
assert_jq '.errorDetails.fields["capacity.timeHorizonYears"] and .errorDetails.fields["tolerance.maxAcceptableLossPct"]' \
  "investor profile validation reports qualified field paths"

req_auth "$COOKIE_JAR" PUT "/api/investor-profile" \
  '{"capacity":{"timeHorizonYears":10,"emergencyFundMonths":6,"investableAmount":25000,"monthlyContribution":500,"currency":"USD"},"tolerance":{"experienceLevel":"intermediate","maxAcceptableLossPct":20,"marketDropReaction":"hold","esgPreference":true}}'
assert_status 200 "PUT /api/investor-profile scores and saves assessment"
assert_jq '.capacityScore == 76 and .toleranceScore == 60 and .riskScore == 60 and .riskTier == "growth" and .reviewRequired == false and .reviewDueAt' \
  "PUT /api/investor-profile computes scores, tier, and review status"
IP_CREATED_AT="$(jq -r '.createdAt' "$BODY_FILE")"

req_auth "$COOKIE_JAR" GET "/api/investor-profile"
assert_status 200 "GET /api/investor-profile"
assert_jq '.riskTier == "growth" and (.targetAllocation.equitiesPct + .targetAllocation.fixedIncomePct + .targetAllocation.alternativesPct + .targetAllocation.cashPct == 100)' \
  "GET /api/investor-profile returns allocation summing to 100"

# Retake keeps createdAt
req_auth "$COOKIE_JAR" PUT "/api/investor-profile" \
  '{"capacity":{"timeHorizonYears":15,"emergencyFundMonths":7,"investableAmount":50000,"monthlyContribution":1000,"currency":"USD"},"tolerance":{"experienceLevel":"advanced","maxAcceptableLossPct":35,"marketDropReaction":"buy_more","esgPreference":false}}'
assert_status 200 "PUT /api/investor-profile retake updates score"
assert_jq --arg c "$IP_CREATED_AT" '.riskScore == 100 and .riskTier == "aggressive" and .createdAt == $c' \
  "retake preserves createdAt and updates riskTier to aggressive"

# ------------------------------------------------------------------ 6. Assets & Debts

section "6. Assets & Debts (/api/assets)"

req_auth "$COOKIE_JAR" POST "/api/assets" \
  '{"kind":"liability","name":"Bad","category":"cash","currency":"USD","notes":null,"value":100,"valuedAt":"2026-01-10"}'
assert_error_code 422 "VALIDATION_FAILED" "POST /api/assets rejects asset category on liability"

req_auth "$COOKIE_JAR" POST "/api/assets" \
  '{"kind":"asset","name":"Checking","category":"bank_account","currency":"USD","notes":"Primary account","value":5000.00,"valuedAt":"2026-01-10"}'
assert_status 201 "POST /api/assets creates USD asset"
assert_jq '.id and .kind == "asset" and .currentValue == 5000 and .previousValue == null' "created asset shape"
ASSET_USD_ID="$(jq -r '.id' "$BODY_FILE")"

req_auth "$COOKIE_JAR" POST "/api/assets" \
  '{"kind":"asset","name":"Euro Savings","category":"cash","currency":"EUR","notes":null,"value":920.00,"valuedAt":"2026-01-10"}'
assert_status 201 "POST /api/assets creates EUR asset"
ASSET_EUR_ID="$(jq -r '.id' "$BODY_FILE")"

req_auth "$COOKIE_JAR" POST "/api/assets" \
  '{"kind":"asset","name":"Exotic Coin","category":"crypto","currency":"ZZZ","notes":null,"value":100.00,"valuedAt":"2026-01-10"}'
assert_status 201 "POST /api/assets creates unknown-FX asset (ZZZ)"
ASSET_ZZZ_ID="$(jq -r '.id' "$BODY_FILE")"

req_auth "$COOKIE_JAR" POST "/api/assets" \
  '{"kind":"liability","name":"Home Mortgage","category":"mortgage","currency":"USD","notes":"30y fixed","value":2000.00,"valuedAt":"2026-01-10"}'
assert_status 201 "POST /api/assets creates USD liability"
DEBT_ID="$(jq -r '.id' "$BODY_FILE")"

req_auth "$COOKIE_JAR" GET "/api/assets"
assert_status 200 "GET /api/assets"
assert_jq 'length >= 4' "GET /api/assets lists all holdings"

req_auth "$COOKIE_JAR" GET "/api/assets?kind=asset"
assert_status 200 "GET /api/assets?kind=asset"
assert_jq 'all(.[]; .kind == "asset") and length >= 3' "kind=asset filters to assets only"

req_auth "$COOKIE_JAR" GET "/api/assets?kind=liability"
assert_status 200 "GET /api/assets?kind=liability"
assert_jq 'all(.[]; .kind == "liability") and length >= 1' "kind=liability filters to liabilities only"

req_auth "$COOKIE_JAR" GET "/api/assets?kind=invalid"
assert_error_code 400 "INVALID_PATH_PARAMETER" "GET /api/assets?kind=invalid returns 400"

req_auth "$COOKIE_JAR" GET "/api/assets/${ASSET_USD_ID}"
assert_status 200 "GET /api/assets/{id}"
assert_jq --arg id "$ASSET_USD_ID" '.id == $id and .name == "Checking"' "GET /api/assets/{id} returns asset"

req_auth "$COOKIE_JAR" PUT "/api/assets/${ASSET_USD_ID}" \
  '{"name":"Main Checking","category":"bank_account","notes":"Updated note"}'
assert_status 200 "PUT /api/assets/{id}"
assert_jq '.name == "Main Checking" and .notes == "Updated note"' "PUT /api/assets/{id} updates fields"

req_auth "$COOKIE_JAR" PATCH "/api/assets/${ASSET_USD_ID}" '{"name":"Patched Checking"}'
assert_status 200 "PATCH /api/assets/{id} keeps omitted notes"
assert_jq '.name == "Patched Checking" and .notes == "Updated note"' "PATCH preserves notes when key absent"

req_auth "$COOKIE_JAR" PATCH "/api/assets/${ASSET_USD_ID}" '{"notes":null}'
assert_status 200 "PATCH /api/assets/{id} clears notes with null"
assert_jq '.name == "Patched Checking" and .notes == null' "PATCH clears notes when key is null"

# ------------------------------------------------------------------ 7. Valuations

section "7. Valuations (/api/assets/{id}/valuations & /api/valuations)"

req_auth "$COOKIE_JAR" GET "/api/assets/${ASSET_USD_ID}/valuations"
assert_status 200 "GET /api/assets/{id}/valuations"
assert_jq 'length == 1' "newly created asset has 1 valuation"
VAL_FIRST_ID="$(jq -r '.[0].id' "$BODY_FILE")"

req_auth "$COOKIE_JAR" DELETE "/api/assets/${ASSET_USD_ID}/valuations/${VAL_FIRST_ID}"
assert_error_code 409 "LAST_VALUATION" "DELETE last valuation returns 409 LAST_VALUATION"

req_auth "$COOKIE_JAR" POST "/api/assets/${ASSET_USD_ID}/valuations" \
  '{"value":5100.00,"valuedAt":"2026-01-10","note":"same-day update"}'
assert_status 201 "POST multiple valuations on the same date succeeds"
assert_jq '.value == 5100 and .valuedAt == "2026-01-10" and .note == "same-day update"' "same-day valuation fields"

req_auth "$COOKIE_JAR" POST "/api/assets/${ASSET_USD_ID}/valuations" \
  '{"value":6000.00,"valuedAt":"2026-02-10","note":"Feb statement"}'
assert_status 201 "POST /api/assets/{id}/valuations"
assert_jq '.value == 6000 and .valuedAt == "2026-02-10" and .note == "Feb statement"' "created valuation fields"
VAL_SECOND_ID="$(jq -r '.id' "$BODY_FILE")"

req_auth "$COOKIE_JAR" GET "/api/assets/${ASSET_USD_ID}/valuations/${VAL_SECOND_ID}"
assert_status 200 "GET /api/assets/{id}/valuations/{valuationId}"
assert_jq --arg id "$VAL_SECOND_ID" '.id == $id and .value == 6000' "fetched single valuation"

req_auth "$COOKIE_JAR" PUT "/api/assets/${ASSET_USD_ID}/valuations/${VAL_SECOND_ID}" \
  '{"value":6200.50,"valuedAt":"2026-02-11","note":"Corrected"}'
assert_status 200 "PUT /api/assets/{id}/valuations/{valuationId}"
assert_jq '.value == 6200.5 and .valuedAt == "2026-02-11" and .note == "Corrected"' "PUT updated valuation"

req_auth "$COOKIE_JAR" PATCH "/api/assets/${ASSET_USD_ID}/valuations/${VAL_SECOND_ID}" '{"value":6500.00}'
assert_status 200 "PATCH /api/assets/{id}/valuations/{valuationId} keeps note"
assert_jq '.value == 6500 and .note == "Corrected"' "PATCH keeps omitted note"

req_auth "$COOKIE_JAR" PATCH "/api/assets/${ASSET_USD_ID}/valuations/${VAL_SECOND_ID}" '{"note":null}'
assert_status 200 "PATCH /api/assets/{id}/valuations/{valuationId} clears note"
assert_jq '.value == 6500 and .note == null' "PATCH clears note with null"

req_auth "$COOKIE_JAR" GET "/api/valuations"
assert_status 200 "GET /api/valuations (all valuations)"
assert_jq 'length >= 5' "GET /api/valuations returns valuations across holdings"

req_auth "$COOKIE_JAR" GET "/api/assets/${ASSET_USD_ID}"
assert_status 200 "GET /api/assets/{id} reflects updated valuation"
assert_jq '.currentValue == 6500 and .previousValue == 5100' "asset denormalized currentValue & previousValue"

# ------------------------------------------------------------------ 8. Expenses

section "8. Expenses (/api/expenses)"

req_auth "$COOKIE_JAR" POST "/api/expenses" \
  '{"date":"2026-02-01","amount":0,"currency":"USD","category":"groceries","description":null}'
assert_error_code 422 "VALIDATION_FAILED" "POST /api/expenses rejects amount=0"

req_auth "$COOKIE_JAR" POST "/api/expenses" \
  '{"date":"2026-02-01","spentTime":"25:99","amount":10,"currency":"USD","category":"dining","description":null}'
assert_error_code 422 "VALIDATION_FAILED" "POST /api/expenses rejects invalid spentTime"

req_auth "$COOKIE_JAR" POST "/api/expenses" \
  '{"date":"2026-02-01","spentTime":"19:45","amount":45.50,"currency":"USD","category":"groceries","description":"Weekly market"}'
assert_status 201 "POST /api/expenses creates expense #1 with spentTime"
assert_jq '.spentTime == "19:45"' "POST /api/expenses stores spentTime"
EXP1_ID="$(jq -r '.id' "$BODY_FILE")"

req_auth "$COOKIE_JAR" POST "/api/expenses" \
  '{"date":"2026-02-15","amount":12.00,"currency":"USD","category":"dining","description":"Coffee"}'
assert_status 201 "POST /api/expenses creates expense #2"
EXP2_ID="$(jq -r '.id' "$BODY_FILE")"

req_auth "$COOKIE_JAR" GET "/api/expenses"
assert_status 200 "GET /api/expenses"
assert_jq 'length >= 2' "GET /api/expenses lists expenses"

req_auth "$COOKIE_JAR" GET "/api/expenses?from=2026-02-10&to=2026-02-20"
assert_status 200 "GET /api/expenses?from=&to="
assert_jq --arg id "$EXP2_ID" 'length == 1 and .[0].id == $id' "date range filters inclusively"

req_auth "$COOKIE_JAR" GET "/api/expenses/${EXP1_ID}"
assert_status 200 "GET /api/expenses/{id}"
assert_jq '.amount == 45.5 and .category == "groceries"' "GET /api/expenses/{id} returns expense"

req_auth "$COOKIE_JAR" PUT "/api/expenses/${EXP1_ID}" \
  '{"date":"2026-02-02","spentTime":"18:30","amount":50.00,"currency":"USD","category":"groceries","description":"Supermarket"}'
assert_status 200 "PUT /api/expenses/{id}"
assert_jq '.date == "2026-02-02" and .spentTime == "18:30" and .amount == 50 and .description == "Supermarket"' "PUT replaces expense including spentTime"

req_auth "$COOKIE_JAR" PATCH "/api/expenses/${EXP1_ID}" '{"amount":55.25}'
assert_status 200 "PATCH /api/expenses/{id} keeps description and spentTime"
assert_jq '.amount == 55.25 and .description == "Supermarket" and .spentTime == "18:30"' "PATCH preserves description and spentTime"

req_auth "$COOKIE_JAR" PATCH "/api/expenses/${EXP1_ID}" '{"description":null,"spentTime":null}'
assert_status 200 "PATCH /api/expenses/{id} clears description and spentTime"
assert_jq '.amount == 55.25 and .description == null and .spentTime == null' "PATCH clears description and spentTime with null"

# ------------------------------------------------------------------ 9. FX & Net Worth

section "9. FX & Net Worth (/api/fx/rates, /api/net-worth)"

req_auth "$COOKIE_JAR" GET "/api/fx/rates"
assert_status 200 "GET /api/fx/rates (default USD)"
assert_jq '.base == "USD" and .rates.USD == 1 and (.rates | length) >= 10' "FX default USD rates"

req_auth "$COOKIE_JAR" GET "/api/fx/rates?base=EUR"
assert_status 200 "GET /api/fx/rates?base=EUR"
assert_jq '.base == "EUR" and .rates.EUR == 1' "FX re-based to EUR"

req_auth "$COOKIE_JAR" GET "/api/fx/rates?base=ZZZ"
assert_status 200 "GET /api/fx/rates?base=ZZZ"
assert_jq '.base == "ZZZ" and (.rates | length) == 0' "unknown FX base returns empty rates"

req_auth "$COOKIE_JAR" GET "/api/net-worth"
assert_status 200 "GET /api/net-worth (default USD)"
# 6500 USD + (920 EUR / 0.92 = 1000 USD) = 7500 assets; 2000 liabilities; 55.25 + 12.00 = 67.25 expenses; netWorth = 5432.75; ZZZ missing
assert_jq '.currency == "USD" and .totalAssets == 7500 and .totalLiabilities == 2000 and .totalExpenses == 67.25 and .netWorth == 5432.75 and .assetCount == 2 and .liabilityCount == 1 and .expenseCount == 2 and .missingRates == ["ZZZ"] and (.history | length) == 4' \
  "GET /api/net-worth aggregates assets, liabilities, expenses, FX, history, and missingRates"

req_auth "$COOKIE_JAR" GET "/api/net-worth?currency=EUR"
assert_status 200 "GET /api/net-worth?currency=EUR"
assert_jq '.currency == "EUR" and .netWorth > 0 and .missingRates == ["ZZZ"]' "GET /api/net-worth converts to EUR"

# ------------------------------------------------------------------ 9b. Stores, Products, Shopping Lists & Price Compare

section "9b. Stores, Products, Shopping Lists & Price Compare"

req_auth "$COOKIE_JAR" POST "/api/stores" \
  '{"name":"Walmart","address":"100 Main St","latitude":40.7128,"longitude":-74.006}'
assert_status 201 "POST /api/stores creates Walmart with address & coords"
STORE_WAL_ID="$(jq -r '.id' "$BODY_FILE")"

req_auth "$COOKIE_JAR" POST "/api/stores" \
  '{"name":"Costco","address":"200 Oak Rd","latitude":null,"longitude":null}'
assert_status 201 "POST /api/stores creates Costco (manual address only)"
STORE_COS_ID="$(jq -r '.id' "$BODY_FILE")"

req_auth "$COOKIE_JAR" GET "/api/stores"
assert_status 200 "GET /api/stores"
assert_jq 'length >= 2' "GET /api/stores returns saved stores"

req_auth "$COOKIE_JAR" PATCH "/api/stores/${STORE_COS_ID}" '{"address":"205 Oak Rd"}'
assert_status 200 "PATCH /api/stores/{id} updates address"
assert_jq '.address == "205 Oak Rd"' "updated store address persisted"

req_auth "$COOKIE_JAR" POST "/api/products" \
  '{"name":"Honeycrisp Apples","brand":"Local Farm","presentation":"Bulk","defaultUnit":"kg"}'
assert_status 201 "POST /api/products creates weight-based product"
PROD_APPLE_ID="$(jq -r '.id' "$BODY_FILE")"

req_auth "$COOKIE_JAR" POST "/api/products" \
  '{"name":"Honeycrisp Apples","brand":"Local Farm","presentation":"Bulk","defaultUnit":"kg"}'
assert_error_code 409 "PRODUCT_ALREADY_EXISTS" "POST duplicate product returns 409"

req_auth "$COOKIE_JAR" POST "/api/products" \
  '{"name":"Whole Milk","brand":"Kirkland","presentation":"1L carton","defaultUnit":"unit"}'
assert_status 201 "POST /api/products creates unit-based product"
PROD_MILK_ID="$(jq -r '.id' "$BODY_FILE")"

req_auth "$COOKIE_JAR" GET "/api/products?q=apple"
assert_status 200 "GET /api/products?q=apple"
assert_jq --arg id "$PROD_APPLE_ID" 'length == 1 and .[0].id == $id' "product search matches substring"

# Create shopping list at Walmart with initial items
req_auth "$COOKIE_JAR" POST "/api/shopping-lists" \
  "{\"storeId\":\"$STORE_WAL_ID\",\"title\":\"Weekly run\",\"shoppingDate\":\"2026-02-10\",\"currency\":\"USD\",\"category\":\"groceries\",\"notes\":null,\"items\":[{\"productId\":\"$PROD_APPLE_ID\",\"unit\":\"kg\",\"quantity\":2.0,\"unitPrice\":5.00,\"totalPrice\":null,\"purchased\":true,\"notes\":null}]}"
assert_status 201 "POST /api/shopping-lists creates list with initial item"
assert_jq '.status == "open" and .itemCount == 1 and .totalAmount == 10 and .items[0].totalPrice == 10' "list computes initial item totalPrice"
LIST_WAL_ID="$(jq -r '.id' "$BODY_FILE")"
ITEM_APPLE_ID="$(jq -r '.items[0].id' "$BODY_FILE")"

# Add second item (Milk) and PATCH it with unitPrice
req_auth "$COOKIE_JAR" POST "/api/shopping-lists/${LIST_WAL_ID}/items" \
  "{\"productId\":\"$PROD_MILK_ID\",\"unit\":\"unit\",\"quantity\":2,\"unitPrice\":null,\"totalPrice\":null,\"purchased\":false,\"notes\":null}"
assert_status 201 "POST /api/shopping-lists/{id}/items adds milk"
ITEM_MILK_ID="$(jq -r '.id' "$BODY_FILE")"

req_auth "$COOKIE_JAR" PATCH "/api/shopping-lists/${LIST_WAL_ID}/items/${ITEM_MILK_ID}" \
  '{"unitPrice":3.50,"purchased":true}'
assert_status 200 "PATCH shopping item sets unitPrice & purchased"
assert_jq '.unitPrice == 3.5 and .totalPrice == 7 and .purchased == true' "PATCH recomputes totalPrice = 7.00"

# Complete Walmart list -> auto-creates Expense of 17.00
req_auth "$COOKIE_JAR" POST "/api/shopping-lists/${LIST_WAL_ID}/complete"
assert_status 200 "POST /api/shopping-lists/{id}/complete"
assert_jq '.status == "completed" and .totalAmount == 17 and .expenseId != null' 'completing list creates linked Expense ($17)'
LINKED_EXP_ID="$(jq -r '.expenseId' "$BODY_FILE")"

req_auth "$COOKIE_JAR" GET "/api/expenses/${LINKED_EXP_ID}"
assert_status 200 "GET linked Expense"
assert_jq --arg lid "$LIST_WAL_ID" '.amount == 17 and .category == "groceries" and .shoppingListId == $lid' \
  "linked Expense matches shopping list total and back-references shoppingListId"

# Second completed list at Costco (cheaper apples in grams: $0.004/g = $4.00/kg)
req_auth "$COOKIE_JAR" POST "/api/shopping-lists" \
  "{\"storeId\":\"$STORE_COS_ID\",\"title\":null,\"shoppingDate\":\"2026-02-12\",\"currency\":\"USD\",\"category\":\"groceries\",\"notes\":null,\"items\":[{\"productId\":\"$PROD_APPLE_ID\",\"unit\":\"g\",\"quantity\":500,\"unitPrice\":0.004,\"totalPrice\":2.00,\"purchased\":true,\"notes\":null}]}"
assert_status 201 "POST /api/shopping-lists at Costco"
LIST_COS_ID="$(jq -r '.id' "$BODY_FILE")"

req_auth "$COOKIE_JAR" POST "/api/shopping-lists/${LIST_COS_ID}/complete"
assert_status 200 "POST /api/shopping-lists/{id}/complete (Costco)"

# Price comparison across stores (Costco $4/kg beats Walmart $5/kg)
req_auth "$COOKIE_JAR" GET "/api/products/${PROD_APPLE_ID}/prices?currency=USD"
assert_status 200 "GET /api/products/{id}/prices"
assert_jq --arg cos "$STORE_COS_ID" '.normalizedUnit == "kg" and .cheapestStoreId == $cos and (.stores | length) == 2 and .stores[0].latestNormalizedPrice == 4 and .stores[1].latestNormalizedPrice == 5' \
  'price comparison ranks Costco ($4/kg) cheaper than Walmart ($5/kg)'

# Referenced store/product cannot be deleted (409 IN_USE)
req_auth "$COOKIE_JAR" DELETE "/api/stores/${STORE_WAL_ID}"
assert_error_code 409 "STORE_IN_USE" "DELETE referenced store returns 409 STORE_IN_USE"

req_auth "$COOKIE_JAR" DELETE "/api/products/${PROD_APPLE_ID}"
assert_error_code 409 "PRODUCT_IN_USE" "DELETE referenced product returns 409 PRODUCT_IN_USE"

# Reopen & re-complete preserves same linked Expense
req_auth "$COOKIE_JAR" POST "/api/shopping-lists/${LIST_WAL_ID}/reopen"
assert_status 200 "POST /api/shopping-lists/{id}/reopen"
assert_jq '.status == "open"' "reopened list has status=open"

req_auth "$COOKIE_JAR" POST "/api/shopping-lists/${LIST_WAL_ID}/complete"
assert_status 200 "POST /api/shopping-lists/{id}/complete (re-complete)"
assert_jq --arg eid "$LINKED_EXP_ID" '.expenseId == $eid' "re-completing updates the same linked Expense"

# Cleanup shopping lists (with deleteExpense=true) + stores + products
req_auth "$COOKIE_JAR" DELETE "/api/shopping-lists/${LIST_WAL_ID}?deleteExpense=true"
assert_status 204 "DELETE Walmart shopping list + linked expense"

req_auth "$COOKIE_JAR" GET "/api/expenses/${LINKED_EXP_ID}"
assert_error_code 404 "EXPENSE_NOT_FOUND" "linked expense deleted with deleteExpense=true"

req_auth "$COOKIE_JAR" DELETE "/api/shopping-lists/${LIST_COS_ID}?deleteExpense=true"
assert_status 204 "DELETE Costco shopping list + linked expense"

req_auth "$COOKIE_JAR" DELETE "/api/products/${PROD_APPLE_ID}"
assert_status 204 "DELETE unreferenced product (apples)"

req_auth "$COOKIE_JAR" DELETE "/api/products/${PROD_MILK_ID}"
assert_status 204 "DELETE unreferenced product (milk)"

req_auth "$COOKIE_JAR" DELETE "/api/stores/${STORE_WAL_ID}"
assert_status 204 "DELETE unreferenced store (Walmart)"

req_auth "$COOKIE_JAR" DELETE "/api/stores/${STORE_COS_ID}"
assert_status 204 "DELETE unreferenced store (Costco)"

# ------------------------------------------------------------------ 9c. Behavioral Nudges & North Star Savings Goal

section "9c. Behavioral Nudges & Savings Goal (/api/nudges)"

days_ago() {
  date -u -v-"$1"d '+%Y-%m-%d' 2>/dev/null || date -u -d "$1 days ago" '+%Y-%m-%d'
}
dow_days_ago() {
  date -u -v-"$1"d '+%u' 2>/dev/null || date -u -d "$1 days ago" '+%u'
}

req_auth "$COOKIE_JAR" GET "/api/nudges"
assert_status 200 "GET /api/nudges (initial empty dashboard)"
assert_jq '.goal == null and .stats.totalNudges == 0 and (.recentNudges | length) == 0' \
  "initial nudges dashboard has no goal and 0 nudges"

req_auth "$COOKIE_JAR" POST "/api/nudges/analyze?tzOffsetMinutes=0&lookbackDays=90"
assert_error_code 422 "INSUFFICIENT_EXPENSE_DATA" "POST /api/nudges/analyze rejects <5 recent expenses"

req_auth "$COOKIE_JAR" PUT "/api/nudges/goal" \
  '{"goalName":"   ","targetAmount":0,"currency":"us","targetCategories":["bogus"]}'
assert_error_code 422 "VALIDATION_FAILED" "PUT /api/nudges/goal validates fields"

req_auth "$COOKIE_JAR" PUT "/api/nudges/goal" \
  '{"goalName":"Trip to Japan","targetAmount":3000.00,"currentAmount":450.00,"currency":"USD","targetCategories":["dining","shopping","entertainment"],"notificationsEnabled":true}'
assert_status 200 "PUT /api/nudges/goal creates North Star savings goal"
assert_jq '.goalName == "Trip to Japan" and .targetAmount == 3000 and .currentAmount == 450 and .progressPct == 15 and .rescuedCashTotal == 0' \
  "created savings goal computes progressPct=15"

# Find the most recent Friday (1..7 days ago) so all 5 expenses stay inside the last 90 days
FRI_OFFSET=1
while [ "$(dow_days_ago "$FRI_OFFSET")" != "5" ]; do
  FRI_OFFSET=$((FRI_OFFSET + 1))
done
N_FRI1="$(days_ago "$FRI_OFFSET")"
N_FRI2="$(days_ago $((FRI_OFFSET + 7)))"
N_FRI3="$(days_ago $((FRI_OFFSET + 14)))"
N_TUE="$(days_ago $((FRI_OFFSET + 3)))"
N_MON="$(days_ago $((FRI_OFFSET + 4)))"

NUDGE_EXP_IDS=()
for payload in \
  "{\"date\":\"$N_FRI1\",\"spentTime\":\"20:15\",\"amount\":40.00,\"currency\":\"USD\",\"category\":\"dining\",\"description\":\"Friday dinner 1\"}" \
  "{\"date\":\"$N_FRI2\",\"spentTime\":\"20:45\",\"amount\":50.00,\"currency\":\"USD\",\"category\":\"dining\",\"description\":\"Friday dinner 2\"}" \
  "{\"date\":\"$N_FRI3\",\"spentTime\":\"20:10\",\"amount\":30.00,\"currency\":\"USD\",\"category\":\"dining\",\"description\":\"Friday dinner 3\"}" \
  "{\"date\":\"$N_TUE\",\"spentTime\":\"15:00\",\"amount\":150.00,\"currency\":\"USD\",\"category\":\"shopping\",\"description\":\"Jacket\"}" \
  "{\"date\":\"$N_MON\",\"spentTime\":\"09:00\",\"amount\":200.00,\"currency\":\"USD\",\"category\":\"utilities\",\"description\":\"Electric bill\"}"
do
  req_auth "$COOKIE_JAR" POST "/api/expenses" "$payload"
  assert_status 201 "POST /api/expenses (seed for nudge analysis)"
  NUDGE_EXP_IDS+=("$(jq -r '.id' "$BODY_FILE")")
done

req_auth "$COOKIE_JAR" POST "/api/nudges/analyze?tzOffsetMinutes=0&lookbackDays=90"
assert_status 200 "POST /api/nudges/analyze detects recurring Friday 20:00 dining window"
assert_jq '.criticalDay == "Friday" and .criticalCategory == "dining" and .averageCriticalHour == 20 and .triggerTime.day == "Friday" and .triggerTime.hour == 19 and .triggerTime.minute == 30 and .estimatedSavings == 40 and (.suggestedMessage | contains("Trip to Japan")) and (.topClusters | length) == 2' \
  'prediction returns Friday 19:30 trigger, $40 estimate, goal message, and topClusters'
NUDGE_ID="$(jq -r '.loggedNudgeId' "$BODY_FILE")"

req_auth "$COOKIE_JAR" GET "/api/nudges/history?limit=10"
assert_status 200 "GET /api/nudges/history"
assert_jq --arg id "$NUDGE_ID" 'length >= 1 and .[0].id == $id and .[0].outcome == "pending"' \
  "history contains newly logged pending nudge"

req_auth "$COOKIE_JAR" POST "/api/nudges/${NUDGE_ID}/resolve" '{"outcome":"avoided","actualSaved":45.00}'
assert_status 200 'POST /api/nudges/{id}/resolve (avoided +$45)'
assert_jq '.outcome == "avoided" and .actualSaved == 45 and .resolvedAt != null' \
  "resolved nudge records outcome=avoided and actualSaved=45"

req_auth "$COOKIE_JAR" POST "/api/nudges/${NUDGE_ID}/resolve" '{"outcome":"dismissed"}'
assert_error_code 409 "NUDGE_ALREADY_RESOLVED" "re-resolving nudge returns 409 NUDGE_ALREADY_RESOLVED"

req_auth "$COOKIE_JAR" GET "/api/nudges"
assert_status 200 "GET /api/nudges after resolving nudge"
assert_jq '.goal.currentAmount == 495 and .goal.rescuedCashTotal == 45 and .stats.avoidedCount == 1 and .stats.avoidanceRatePct == 100 and .stats.rescuedCashTotal == 45' \
  "avoided nudge atomically credits rescuedCashTotal and goal currentAmount"

for neid in "${NUDGE_EXP_IDS[@]}"; do
  req_auth "$COOKIE_JAR" DELETE "/api/expenses/${neid}"
  assert_status 204 "DELETE temporary nudge seed expense"
done

# ------------------------------------------------------------------ 10. Owner Isolation & Expired Profile Gate

if [ "$SELF_CONTAINED" = "1" ]; then
  section "10. Owner Isolation (bob cannot read alice's data)"

  req POST "/api/auth/login" -c "$COOKIE_JAR_BOB" -H "Content-Type: application/json" \
    --data-raw "{\"username\":\"$BOB_USER\",\"password\":\"$BOB_PASS\"}"
  assert_status 200 "POST /api/auth/login as bob"

  req_auth "$COOKIE_JAR_BOB" GET "/api/assets/${ASSET_USD_ID}"
  assert_error_code 404 "ASSET_NOT_FOUND" "bob GET alice's asset -> 404"

  req_auth "$COOKIE_JAR_BOB" GET "/api/assets/${ASSET_USD_ID}/valuations"
  assert_error_code 404 "ASSET_NOT_FOUND" "bob GET alice's valuations -> 404"

  req_auth "$COOKIE_JAR_BOB" GET "/api/expenses/${EXP1_ID}"
  assert_error_code 404 "EXPENSE_NOT_FOUND" "bob GET alice's expense -> 404"

  req_auth "$COOKIE_JAR_BOB" GET "/api/profile"
  assert_error_code 404 "PROFILE_NOT_FOUND" "bob GET profile -> 404 (not alice's)"

  req_auth "$COOKIE_JAR_BOB" GET "/api/investor-profile"
  assert_error_code 404 "INVESTOR_PROFILE_NOT_FOUND" "bob GET investor-profile -> 404 (not alice's)"

  req_auth "$COOKIE_JAR_BOB" GET "/api/nudges"
  assert_status 200 "bob GET /api/nudges"
  assert_jq '.goal == null and (.recentNudges | length) == 0' "bob does not see alice's nudge goal or history"

  req_auth "$COOKIE_JAR_BOB" POST "/api/nudges/${NUDGE_ID}/resolve" '{"outcome":"dismissed"}'
  assert_error_code 404 "NUDGE_NOT_FOUND" "bob resolve alice's nudge -> 404"

  section "11. Expired Investor Profile Gate (403 INVESTOR_PROFILE_EXPIRED)"

  psql -X -q -v ON_ERROR_STOP=1 -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$TEST_DB" \
    -c "UPDATE investor_profiles SET updated_at = now() - interval '400 days';"

  req_auth "$COOKIE_JAR" GET "/api/investor-profile"
  assert_status 200 "GET /api/investor-profile when expired"
  assert_jq '.reviewRequired == true' "expired investor profile sets reviewRequired=true"

  req_auth "$COOKIE_JAR" POST "/api/assets" \
    '{"kind":"asset","name":"New","category":"cash","currency":"USD","notes":null,"value":10,"valuedAt":"2026-02-01"}'
  assert_error_code 403 "INVESTOR_PROFILE_EXPIRED" "POST /api/assets blocked when expired"
  assert_jq '.errorDetails.reviewDueAt != null' "403 INVESTOR_PROFILE_EXPIRED includes reviewDueAt"

  req_auth "$COOKIE_JAR" PUT "/api/assets/${ASSET_USD_ID}" '{"name":"X","category":"bank_account","notes":null}'
  assert_error_code 403 "INVESTOR_PROFILE_EXPIRED" "PUT /api/assets/{id} blocked when expired"

  req_auth "$COOKIE_JAR" PATCH "/api/assets/${ASSET_USD_ID}" '{"name":"X"}'
  assert_error_code 403 "INVESTOR_PROFILE_EXPIRED" "PATCH /api/assets/{id} blocked when expired"

  req_auth "$COOKIE_JAR" POST "/api/assets/${ASSET_USD_ID}/valuations" '{"value":1,"valuedAt":"2026-03-01","note":null}'
  assert_error_code 403 "INVESTOR_PROFILE_EXPIRED" "POST valuation blocked when expired"

  req_auth "$COOKIE_JAR" PUT "/api/assets/${ASSET_USD_ID}/valuations/${VAL_SECOND_ID}" '{"value":1,"valuedAt":"2026-02-11","note":null}'
  assert_error_code 403 "INVESTOR_PROFILE_EXPIRED" "PUT valuation blocked when expired"

  req_auth "$COOKIE_JAR" PATCH "/api/assets/${ASSET_USD_ID}/valuations/${VAL_SECOND_ID}" '{"value":1}'
  assert_error_code 403 "INVESTOR_PROFILE_EXPIRED" "PATCH valuation blocked when expired"

  req_auth "$COOKIE_JAR" POST "/api/expenses" '{"date":"2026-02-01","amount":5,"currency":"USD","category":"other","description":null}'
  assert_error_code 403 "INVESTOR_PROFILE_EXPIRED" "POST /api/expenses blocked when expired"

  req_auth "$COOKIE_JAR" PUT "/api/expenses/${EXP1_ID}" '{"date":"2026-02-01","amount":5,"currency":"USD","category":"other","description":null}'
  assert_error_code 403 "INVESTOR_PROFILE_EXPIRED" "PUT /api/expenses/{id} blocked when expired"

  req_auth "$COOKIE_JAR" PATCH "/api/expenses/${EXP1_ID}" '{"amount":5}'
  assert_error_code 403 "INVESTOR_PROFILE_EXPIRED" "PATCH /api/expenses/{id} blocked when expired"

  # Behavioral nudges stay ungated even when investor profile is expired
  req_auth "$COOKIE_JAR" GET "/api/nudges"
  assert_status 200 "GET /api/nudges stays ungated when investor profile is expired"

  req_auth "$COOKIE_JAR" PUT "/api/nudges/goal" \
    '{"goalName":"Trip to Japan","targetAmount":3000.00,"currentAmount":495.00,"currency":"USD","targetCategories":["dining","shopping","entertainment"],"notificationsEnabled":true}'
  assert_status 200 "PUT /api/nudges/goal stays ungated when investor profile is expired"

  section "11b. GDPR Self-Service Account Export (GET /api/account/export)"

  req GET "/api/account/export"
  assert_error_code 401 "UNAUTHORIZED" "GET /api/account/export without cookie -> 401"

  req_auth "$COOKIE_JAR" GET "/api/account/export"
  assert_status 200 "GET /api/account/export stays ungated when investor profile is expired"
  if grep -qi '^content-disposition: attachment; filename="wanaka-account-export-' "$HDR_FILE" &&
     grep -qi '^cache-control: no-store' "$HDR_FILE"; then
    pass "GET /api/account/export sets Content-Disposition attachment and Cache-Control: no-store"
  else
    fail "GET /api/account/export missing attachment or no-store headers"
  fi
  assert_jq '.schemaVersion == 1 and (.exportedAt | type == "string") and .account.username == "'"$TEST_USER"'" and (.account | has("passwordHash") | not) and .profile != null and .preferences.baseCurrency == "USD" and .investorProfile != null and (.assets | length) >= 4 and (.valuations | length) >= 4 and (.expenses | length) >= 2 and (.nudges.goal != null) and (.nudges.logs | length) >= 1' \
    "alice export includes all user-owned domains and excludes passwordHash"

  req_auth "$COOKIE_JAR_BOB" GET "/api/account/export"
  assert_status 200 "bob GET /api/account/export succeeds without investor profile"
  assert_jq '.account.username == "'"$BOB_USER"'" and .profile == null and .investorProfile == null and (.assets | length) == 0 and (.valuations | length) == 0 and (.expenses | length) == 0 and (.shopping.stores | length) == 0 and (.shopping.products | length) == 0 and (.shopping.lists | length) == 0 and .nudges.goal == null and (.nudges.logs | length) == 0' \
    "bob export is strictly isolated from alice data"
fi

# ------------------------------------------------------------------ 12. Deletes (allowed even when expired)

section "12. Deletes & Final Cleanup"

req_auth "$COOKIE_JAR" DELETE "/api/assets/${ASSET_USD_ID}/valuations/${VAL_SECOND_ID}"
assert_status 204 "DELETE /api/assets/{id}/valuations/{valuationId}"

req_auth "$COOKIE_JAR" GET "/api/assets/${ASSET_USD_ID}/valuations/${VAL_SECOND_ID}"
assert_error_code 404 "VALUATION_NOT_FOUND" "GET deleted valuation -> 404"

req_auth "$COOKIE_JAR" DELETE "/api/assets/${ASSET_USD_ID}"
assert_status 204 "DELETE /api/assets/{id} (USD asset)"

req_auth "$COOKIE_JAR" GET "/api/assets/${ASSET_USD_ID}"
assert_error_code 404 "ASSET_NOT_FOUND" "GET deleted asset -> 404"

req_auth "$COOKIE_JAR" DELETE "/api/assets/${ASSET_EUR_ID}"
assert_status 204 "DELETE /api/assets/{id} (EUR asset)"

req_auth "$COOKIE_JAR" DELETE "/api/assets/${ASSET_ZZZ_ID}"
assert_status 204 "DELETE /api/assets/{id} (ZZZ asset)"

req_auth "$COOKIE_JAR" DELETE "/api/assets/${DEBT_ID}"
assert_status 204 "DELETE /api/assets/{id} (liability)"

req_auth "$COOKIE_JAR" DELETE "/api/expenses/${EXP1_ID}"
assert_status 204 "DELETE /api/expenses/{id} (expense #1)"

req_auth "$COOKIE_JAR" GET "/api/expenses/${EXP1_ID}"
assert_error_code 404 "EXPENSE_NOT_FOUND" "GET deleted expense -> 404"

req_auth "$COOKIE_JAR" DELETE "/api/expenses/${EXP2_ID}"
assert_status 204 "DELETE /api/expenses/{id} (expense #2)"

req POST "/api/auth/logout" -b "$COOKIE_JAR" -c "$COOKIE_JAR"
assert_status 200 "POST /api/auth/logout final sign-out"

# ------------------------------------------------------------------ 13. Self-Service Account Lifecycle

section "13. Self-Service Account Lifecycle (register, verify, reset, change-password, logout-all, delete)"

req GET "/api/auth/config"
assert_status 200 "GET /api/auth/config (public)"
assert_jq '(.registrationMode | IN("invite","open","closed")) and (.emailVerificationRequired | type == "boolean")' \
  "GET /api/auth/config returns registrationMode and emailVerificationRequired"

if [ "$SELF_CONTAINED" = "1" ]; then
  COOKIE_JAR_NEW="$TMP_DIR/carol.cookies"
  COOKIE_JAR_NEW_2="$TMP_DIR/carol2.cookies"
  CAROL_EMAIL="carol@example.com"
  CAROL_PASS="carolpass123"
  CAROL_PASS_2="carolnewpass456"
  CAROL_PASS_3="carolreset789"

  # CLI invite management: create, list, revoke
  INVITE_CODE="$(cd "$TMP_DIR" && "$BACKEND_BIN" invite create --uses 1 --days 7 --note "e2e-beta")"
  if [ -n "$INVITE_CODE" ]; then
    pass "CLI invite create generated $INVITE_CODE"
  else
    fail "CLI invite create returned empty code"
  fi
  REVOKED_CODE="$(cd "$TMP_DIR" && "$BACKEND_BIN" invite create --uses 1 --code "WNK-REVOKE-TEST")"
  (cd "$TMP_DIR" && "$BACKEND_BIN" invite list | grep -q "$INVITE_CODE") && pass "CLI invite list shows created code" || fail "CLI invite list missing code"
  (cd "$TMP_DIR" && "$BACKEND_BIN" invite revoke "$REVOKED_CODE" >/dev/null) && pass "CLI invite revoke succeeded" || fail "CLI invite revoke failed"

  # Invalid / revoked invite rejected with 422
  req POST "/api/auth/register" -H "Content-Type: application/json" \
    --data-raw "{\"email\":\"$CAROL_EMAIL\",\"password\":\"$CAROL_PASS\",\"inviteCode\":\"$REVOKED_CODE\"}"
  assert_error_code 422 "VALIDATION_FAILED" "POST /api/auth/register rejects revoked invite code"

  # Valid invite registers user & signs them in (beta default: require_email_verification=false)
  req POST "/api/auth/register" -c "$COOKIE_JAR_NEW" -H "Content-Type: application/json" \
    --data-raw "{\"email\":\"$CAROL_EMAIL\",\"password\":\"$CAROL_PASS\",\"inviteCode\":\"$INVITE_CODE\",\"rememberMe\":true}"
  assert_status 201 "POST /api/auth/register creates new account with invite code"
  assert_jq --arg e "$CAROL_EMAIL" '.user.username == $e and .user.emailVerified == false and .signedIn == true' \
    "POST /api/auth/register returns unverified user and signs in"

  # Exhausted single-use invite rejected
  req POST "/api/auth/register" -H "Content-Type: application/json" \
    --data-raw "{\"email\":\"other@example.com\",\"password\":\"otherpass123\",\"inviteCode\":\"$INVITE_CODE\"}"
  assert_error_code 422 "VALIDATION_FAILED" "POST /api/auth/register rejects exhausted invite code"

  # Duplicate email rejected with 409
  INVITE_CODE_2="$(cd "$TMP_DIR" && "$BACKEND_BIN" invite create --uses 1)"
  req POST "/api/auth/register" -H "Content-Type: application/json" \
    --data-raw "{\"email\":\"$CAROL_EMAIL\",\"password\":\"$CAROL_PASS\",\"inviteCode\":\"$INVITE_CODE_2\"}"
  assert_error_code 409 "EMAIL_ALREADY_REGISTERED" "POST /api/auth/register rejects duplicate email"

  # Email verification via token logged to stderr
  VERIFY_TOK="$(grep -oE '/verify-email\?token=[^[:space:]"]+' "$TMP_DIR/server.log" | tail -n 1 | sed 's|.*token=||')"
  req POST "/api/auth/verify-email" -H "Content-Type: application/json" \
    --data-raw "{\"token\":\"$VERIFY_TOK\"}"
  assert_status 200 "POST /api/auth/verify-email consumes token"

  req_auth "$COOKIE_JAR_NEW" GET "/api/auth/me"
  assert_status 200 "GET /api/auth/me after verification"
  assert_jq '.user.emailVerified == true' "GET /api/auth/me now reports emailVerified=true"

  # Replaying verification token fails with 400
  req POST "/api/auth/verify-email" -H "Content-Type: application/json" \
    --data-raw "{\"token\":\"$VERIFY_TOK\"}"
  assert_error_code 400 "INVALID_OR_EXPIRED_TOKEN" "POST /api/auth/verify-email rejects replayed token"

  # Open a second session for Carol to test session revocation across devices
  req POST "/api/auth/login" -c "$COOKIE_JAR_NEW_2" -H "Content-Type: application/json" \
    --data-raw "{\"username\":\"$CAROL_EMAIL\",\"password\":\"$CAROL_PASS\"}"
  assert_status 200 "POST /api/auth/login opens second session for Carol"

  # Change password: wrong current password returns 422 (NOT 401!) and keeps session alive
  req_auth "$COOKIE_JAR_NEW" POST "/api/auth/change-password" \
    "{\"currentPassword\":\"wrongpass123\",\"newPassword\":\"$CAROL_PASS_2\"}"
  assert_error_code 422 "VALIDATION_FAILED" "POST /api/auth/change-password rejects wrong current password with 422"

  req_auth "$COOKIE_JAR_NEW" GET "/api/auth/me"
  assert_status 200 "session remains valid after 422 wrong current password"

  # Valid change password revokes BOTH sessions
  req_auth "$COOKIE_JAR_NEW" POST "/api/auth/change-password" \
    "{\"currentPassword\":\"$CAROL_PASS\",\"newPassword\":\"$CAROL_PASS_2\"}"
  assert_status 200 "POST /api/auth/change-password succeeds"

  req_auth "$COOKIE_JAR_NEW_2" GET "/api/auth/me"
  assert_error_code 401 "UNAUTHORIZED" "change-password revoked second session"

  # Sign back in with new password on two sessions and test Sign out everywhere
  req POST "/api/auth/login" -c "$COOKIE_JAR_NEW" -H "Content-Type: application/json" \
    --data-raw "{\"username\":\"$CAROL_EMAIL\",\"password\":\"$CAROL_PASS_2\"}"
  assert_status 200 "POST /api/auth/login succeeds with new password (session 1)"
  req POST "/api/auth/login" -c "$COOKIE_JAR_NEW_2" -H "Content-Type: application/json" \
    --data-raw "{\"username\":\"$CAROL_EMAIL\",\"password\":\"$CAROL_PASS_2\"}"
  assert_status 200 "POST /api/auth/login succeeds with new password (session 2)"

  req_auth "$COOKIE_JAR_NEW" POST "/api/auth/logout-all"
  assert_status 200 "POST /api/auth/logout-all (Sign out everywhere)"
  req_auth "$COOKIE_JAR_NEW_2" GET "/api/auth/me"
  assert_error_code 401 "UNAUTHORIZED" "logout-all revoked second session"

  # Forgot password + reset password revokes active sessions
  req POST "/api/auth/login" -c "$COOKIE_JAR_NEW" -H "Content-Type: application/json" \
    --data-raw "{\"username\":\"$CAROL_EMAIL\",\"password\":\"$CAROL_PASS_2\"}"
  assert_status 200 "POST /api/auth/login before password reset"

  req POST "/api/auth/forgot-password" -H "Content-Type: application/json" \
    --data-raw "{\"email\":\"nobody@example.com\"}"
  assert_status 200 "POST /api/auth/forgot-password returns 200 for unknown email (no enumeration)"

  req POST "/api/auth/forgot-password" -H "Content-Type: application/json" \
    --data-raw "{\"email\":\"$CAROL_EMAIL\"}"
  assert_status 200 "POST /api/auth/forgot-password sends reset email for Carol"

  RESET_TOK="$(grep -oE '/reset-password\?token=[^[:space:]"]+' "$TMP_DIR/server.log" | tail -n 1 | sed 's|.*token=||')"
  req POST "/api/auth/reset-password" -H "Content-Type: application/json" \
    --data-raw "{\"token\":\"$RESET_TOK\",\"newPassword\":\"$CAROL_PASS_3\"}"
  assert_status 200 "POST /api/auth/reset-password updates password"

  req_auth "$COOKIE_JAR_NEW" GET "/api/auth/me"
  assert_error_code 401 "UNAUTHORIZED" "reset-password revoked existing session"

  # Sign in with reset password, seed data across tables (incl. store + product + shopping list), then DELETE /api/account
  req POST "/api/auth/login" -c "$COOKIE_JAR_NEW" -H "Content-Type: application/json" \
    --data-raw "{\"username\":\"$CAROL_EMAIL\",\"password\":\"$CAROL_PASS_3\"}"
  assert_status 200 "POST /api/auth/login works with reset password"

  req_auth "$COOKIE_JAR_NEW" PUT "/api/investor-profile" \
    '{"capacity":{"timeHorizonYears":10,"emergencyFundMonths":6,"investableAmount":5000,"monthlyContribution":200,"currency":"USD"},"tolerance":{"experienceLevel":"intermediate","maxAcceptableLossPct":20,"marketDropReaction":"hold","esgPreference":false}}'
  assert_status 200 "seed investor profile for Carol before account deletion"

  req_auth "$COOKIE_JAR_NEW" POST "/api/stores" '{"name":"Carol Market","address":"1 Way","latitude":null,"longitude":null}'
  assert_status 201 "seed store for Carol"
  CAROL_STORE_ID="$(jq -r '.id' "$BODY_FILE")"

  req_auth "$COOKIE_JAR_NEW" POST "/api/products" '{"name":"Coffee Beans","brand":null,"presentation":"1kg","defaultUnit":"kg"}'
  assert_status 201 "seed product for Carol"
  CAROL_PROD_ID="$(jq -r '.id' "$BODY_FILE")"

  req_auth "$COOKIE_JAR_NEW" POST "/api/shopping-lists" \
    "{\"storeId\":\"$CAROL_STORE_ID\",\"title\":\"Run\",\"shoppingDate\":\"2026-02-01\",\"currency\":\"USD\",\"category\":\"groceries\",\"items\":[{\"productId\":\"$CAROL_PROD_ID\",\"quantity\":1,\"unitPrice\":15.00,\"purchased\":true}]}"
  assert_status 201 "seed shopping list + item (tests ON DELETE RESTRICT cascade order)"

  req_auth "$COOKIE_JAR_NEW" POST "/api/assets" \
    '{"kind":"asset","name":"Cash","category":"cash","currency":"USD","value":100,"valuedAt":"2026-02-01"}'
  assert_status 201 "seed asset for Carol"

  # DELETE without confirmation header rejected
  req_auth "$COOKIE_JAR_NEW" DELETE "/api/account"
  assert_error_code 403 "DELETE_CONFIRMATION_REQUIRED" "DELETE /api/account requires X-Delete-Confirmation header"

  # Wrong password on delete-confirmation returns 422 (NOT 401)
  req_auth "$COOKIE_JAR_NEW" POST "/api/account/delete-confirmation" '{"password":"wrongpassword"}'
  assert_error_code 422 "VALIDATION_FAILED" "POST /api/account/delete-confirmation rejects wrong password with 422"

  # Valid password mints confirmation token and DELETE /api/account cascades everything cleanly
  req_auth "$COOKIE_JAR_NEW" POST "/api/account/delete-confirmation" "{\"password\":\"$CAROL_PASS_3\"}"
  assert_status 200 "POST /api/account/delete-confirmation issues confirmation token"
  DEL_TOK="$(jq -r '.confirmationToken' "$BODY_FILE")"

  req DELETE "/api/account" -b "$COOKIE_JAR_NEW" -H "X-Delete-Confirmation: $DEL_TOK"
  assert_status 200 "DELETE /api/account cascades all user data cleanly"

  req_auth "$COOKIE_JAR_NEW" GET "/api/auth/me"
  assert_error_code 401 "UNAUTHORIZED" "session invalidated after DELETE /api/account"

  req POST "/api/auth/login" -H "Content-Type: application/json" \
    --data-raw "{\"username\":\"$CAROL_EMAIL\",\"password\":\"$CAROL_PASS_3\"}"
  assert_error_code 401 "INVALID_CREDENTIALS" "deleted account can no longer sign in"

  # ------------------------------------------------------------------ 14. Persisted Historical FX Snapshots

  section "14. Persisted Historical FX Snapshots (fx_rate_snapshots + historical net-worth)"

  HIST_PORT=$((PORT + 1))
  HIST_BASE="http://127.0.0.1:${HIST_PORT}"
  HIST_DIR="$TMP_DIR/hist_fx"
  HIST_JAR="$TMP_DIR/hist.cookies"
  mkdir -p "$HIST_DIR"

  # Seed dated FX snapshots directly in PostgreSQL (including today's snapshot so server warms from DB offline)
  psql -X -q -v ON_ERROR_STOP=1 -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$TEST_DB" <<'SQL'
INSERT INTO fx_rate_snapshots (as_of, source, rates, fetched_at) VALUES
  ('2026-01-01', 'Seeded Historical FX', '{"USD": 1.0, "EUR": 0.80}'::jsonb, now() - interval '60 days'),
  ('2026-02-01', 'Seeded Historical FX', '{"USD": 1.0, "EUR": 1.00}'::jsonb, now() - interval '30 days'),
  (CURRENT_DATE, 'Seeded Live FX', '{"USD": 1.0, "EUR": 0.50}'::jsonb, now())
ON CONFLICT (as_of) DO UPDATE SET source = EXCLUDED.source, rates = EXCLUDED.rates, fetched_at = EXCLUDED.fetched_at;
SQL

  cat >"$HIST_DIR/application.conf" <<EOF
database {
  name = "$TEST_DB"
  user = "$PGUSER"
  password = "$PGPASSWORD"
  host = "$PGHOST"
  port = $PGPORT
}
server {
  port = $HIST_PORT
}
fx {
  provider = "auto"
  cache_ttl_seconds = 3600
  historical_backfill = false
}
EOF

  (cd "$HIST_DIR" && PORT="$HIST_PORT" exec "$BACKEND_BIN" >"$HIST_DIR/server.log" 2>&1) &
  HIST_PID=$!
  waited=0
  until curl --noproxy '*' -sf "${HIST_BASE}/api/health" >/dev/null 2>&1; do
    waited=$((waited + 1))
    [ "$waited" -ge 30 ] && break
    sleep 0.3
  done

  ORIG_BASE_URL="$BASE_URL"
  BASE_URL="$HIST_BASE"

  req POST "/api/auth/login" -c "$HIST_JAR" -H "Content-Type: application/json" \
    --data-raw "{\"username\":\"$BOB_USER\",\"password\":\"$BOB_PASS\"}"
  assert_status 200 "sign in as bob on DB-backed FX server"

  req_auth "$HIST_JAR" GET "/api/fx/rates"
  assert_status 200 "GET /api/fx/rates warms from persisted DB snapshot"
  assert_jq '.source == "Seeded Live FX" and .rates.EUR == 0.5' "DB-warmed FX snapshot returns persisted live rates"

  req_auth "$HIST_JAR" PUT "/api/investor-profile" \
    '{"capacity":{"timeHorizonYears":10,"emergencyFundMonths":6,"investableAmount":5000,"monthlyContribution":200,"currency":"USD"},"tolerance":{"experienceLevel":"intermediate","maxAcceptableLossPct":20,"marketDropReaction":"hold","esgPreference":false}}'
  assert_status 200 "seed investor profile for bob"

  req_auth "$HIST_JAR" POST "/api/assets" \
    '{"kind":"asset","name":"Euro Savings","category":"bank_account","currency":"EUR","value":100,"valuedAt":"2026-01-15"}'
  assert_status 201 "create EUR asset valued on 2026-01-15"
  BOB_EUR_ID="$(jq -r '.id' "$BODY_FILE")"

  req_auth "$HIST_JAR" POST "/api/assets/${BOB_EUR_ID}/valuations" \
    '{"value":100,"valuedAt":"2026-02-15","note":"Feb check"}'
  assert_status 201 "add valuation on 2026-02-15"

  req_auth "$HIST_JAR" GET "/api/net-worth?currency=USD"
  assert_status 200 "GET /api/net-worth with persisted historical FX snapshots"
  assert_jq '.totalAssets == 200 and .fx.source == "Seeded Live FX" and (.history | length) == 2 and .history[0].date == "2026-01-15" and .history[0].assets == 125 and .history[1].date == "2026-02-15" and .history[1].assets == 100' \
    "historical net-worth points convert using closest historical FX rate on or before each date"

  kill "$HIST_PID" 2>/dev/null || true
  wait "$HIST_PID" 2>/dev/null || true
  BASE_URL="$ORIG_BASE_URL"

  # ------------------------------------------------------------------ 15. Tracked Database Migrations

  section "15. Tracked Database Migrations (migrate up / status / legacy upgrade / drift / rollback)"

  MIG_STATUS_OUT="$(cd "$TMP_DIR" && "$BACKEND_BIN" migrate status --dir "$BACKEND_DIR/db/migrations")"
  if printf '%s\n' "$MIG_STATUS_OUT" | grep -q '\[applied\].*0001_initial_schema\.sql' \
     && printf '%s\n' "$MIG_STATUS_OUT" | grep -q '\[applied\].*0006_fx_rate_snapshots\.sql' \
     && ! printf '%s\n' "$MIG_STATUS_OUT" | grep -q '\[pending\]'; then
    pass "migrate status reports all 6 versioned migrations applied on fresh DB"
  else
    fail "migrate status unexpected output: $MIG_STATUS_OUT"
  fi

  MIG_IDEM_OUT="$(cd "$TMP_DIR" && "$BACKEND_BIN" migrate up --dir "$BACKEND_DIR/db/migrations")"
  if printf '%s\n' "$MIG_IDEM_OUT" | grep -q 'already up to date (6 migrations applied)'; then
    pass "migrate up is idempotent (no-op when already up to date)"
  else
    fail "migrate up idempotency check failed: $MIG_IDEM_OUT"
  fi

  # Legacy DB compatibility: start from cumulative db/schema.sql + an unverified user, then run migrate up
  LEGACY_DB="wpf_legacy_mig_$$"
  LEGACY_DIR="$TMP_DIR/legacy_mig"
  mkdir -p "$LEGACY_DIR"
  createdb -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" "$LEGACY_DB"
  psql -X -q -v ON_ERROR_STOP=1 -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$LEGACY_DB" -f "$BACKEND_DIR/db/schema.sql"
  psql -X -q -v ON_ERROR_STOP=1 -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$LEGACY_DB" \
    -c "INSERT INTO users (id, username, password_hash, status, email_verified_at, created_at) VALUES ('u-unverified', 'unverified@example.com', '\$2b\$12\$placeholder', 'enabled', NULL, now());"

  cat >"$LEGACY_DIR/application.conf" <<EOF
database {
  name = "$LEGACY_DB"
  user = "$PGUSER"
  password = "$PGPASSWORD"
  host = "$PGHOST"
  port = $PGPORT
}
EOF

  LEGACY_STATUS_BEFORE="$(cd "$LEGACY_DIR" && "$BACKEND_BIN" migrate status --dir "$BACKEND_DIR/db/migrations")"
  if printf '%s\n' "$LEGACY_STATUS_BEFORE" | grep -q '\[pending\].*0001_initial_schema\.sql'; then
    pass "migrate status works read-only before schema_migrations table exists"
  else
    fail "migrate status before table creation failed: $LEGACY_STATUS_BEFORE"
  fi

  if (cd "$LEGACY_DIR" && "$BACKEND_BIN" migrate up --dir "$BACKEND_DIR/db/migrations" >/dev/null); then
    pass "migrate up upgrades existing schema.sql database cleanly"
  else
    fail "migrate up failed against existing schema.sql database"
  fi

  UNVERIFIED_COUNT="$(psql -X -t -A -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$LEGACY_DB" \
    -c "SELECT count(*) FROM users WHERE id = 'u-unverified' AND email_verified_at IS NULL;")"
  if [ "$UNVERIFIED_COUNT" = "1" ]; then
    pass "0005_account_lifecycle preserves email_verified_at IS NULL on existing databases"
  else
    fail "0005_account_lifecycle unexpectedly modified unverified user (count=$UNVERIFIED_COUNT)"
  fi

  # Checksum drift detection: tamper with an already-applied migration in a temporary copy
  DRIFT_DIR="$TMP_DIR/drift_migrations"
  cp -R "$BACKEND_DIR/db/migrations" "$DRIFT_DIR"
  printf '\n-- tampered\n' >>"$DRIFT_DIR/0006_fx_rate_snapshots.sql"
  if DRIFT_ERR="$(cd "$LEGACY_DIR" && "$BACKEND_BIN" migrate up --dir "$DRIFT_DIR" 2>&1)"; then
    fail "migrate up should have rejected tampered applied migration"
  elif printf '%s\n' "$DRIFT_ERR" | grep -qi 'checksum mismatch'; then
    pass "migrate up rejects tampered applied migration with checksum mismatch"
  else
    fail "migrate up failed with unexpected error on checksum drift: $DRIFT_ERR"
  fi

  # Transactional rollback: a failing migration must leave zero partial DDL or tracking rows
  ROLLBACK_DIR="$TMP_DIR/rollback_migrations"
  cp -R "$BACKEND_DIR/db/migrations" "$ROLLBACK_DIR"
  cat >"$ROLLBACK_DIR/0007_broken_tx.sql" <<'SQL'
CREATE TABLE migration_rollback_probe (id int PRIMARY KEY);
SELECT * FROM definitely_nonexistent_table_for_rollback_test;
SQL
  if (cd "$LEGACY_DIR" && "$BACKEND_BIN" migrate up --dir "$ROLLBACK_DIR" >/dev/null 2>&1); then
    fail "migrate up should have failed on broken 0007_broken_tx.sql"
  else
    PROBE_EXISTS="$(psql -X -t -A -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$LEGACY_DB" \
      -c "SELECT to_regclass('public.migration_rollback_probe') IS NOT NULL;")"
    TRACKED_0007="$(psql -X -t -A -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$LEGACY_DB" \
      -c "SELECT count(*) FROM schema_migrations WHERE version = '0007';")"
    if [ "$PROBE_EXISTS" = "f" ] && [ "$TRACKED_0007" = "0" ]; then
      pass "failed migration rolls back DDL and schema_migrations atomically"
    else
      fail "rollback incomplete: probe_exists=$PROBE_EXISTS tracked_0007=$TRACKED_0007"
    fi
  fi

  # ------------------------------------------------------------------ 16. Security Headers, CSRF & Sliding Sessions

  section "16. Security Headers, CSRF Origin/Referer Protection & Sliding Sessions"

  req GET "/api/health"
  assert_status 200 "GET /api/health returns security headers"
  if grep -qi '^X-Content-Type-Options: nosniff' "$HDR_FILE" \
     && grep -qi '^X-Frame-Options: DENY' "$HDR_FILE" \
     && grep -qi '^Referrer-Policy: strict-origin-when-cross-origin' "$HDR_FILE" \
     && grep -qi '^Content-Security-Policy:' "$HDR_FILE"; then
    pass "response includes XCTO, XFO, Referrer-Policy, and Content-Security-Policy headers"
  else
    fail "missing expected security headers in: $(cat "$HDR_FILE")"
  fi
  if grep -qi '^Strict-Transport-Security:' "$HDR_FILE"; then
    fail "Strict-Transport-Security should not be sent when secure_cookie=false"
  else
    pass "Strict-Transport-Security omitted on plain HTTP (secure_cookie=false)"
  fi

  req POST "/api/auth/logout" -H "Origin: https://evil.example"
  assert_error_code 403 "CSRF_ORIGIN_MISMATCH" "cross-origin POST rejected with 403 CSRF_ORIGIN_MISMATCH"

  req POST "/api/auth/logout" -H "Origin: null"
  assert_error_code 403 "CSRF_ORIGIN_MISMATCH" "Origin: null POST rejected with 403 CSRF_ORIGIN_MISMATCH"

  req POST "/api/auth/logout" -H "Referer: https://evil.example/phish"
  assert_error_code 403 "CSRF_ORIGIN_MISMATCH" "cross-origin Referer POST rejected with 403 CSRF_ORIGIN_MISMATCH"

  req POST "/api/auth/logout" -H "Sec-Fetch-Site: cross-site"
  assert_error_code 403 "CSRF_ORIGIN_MISMATCH" "Sec-Fetch-Site: cross-site POST rejected with 403 CSRF_ORIGIN_MISMATCH"

  req POST "/api/auth/logout" -H "Origin: http://127.0.0.1:${PORT}"
  assert_status 200 "same-origin POST allowed"

  # Sliding session expiry: sign in bob (60m TTL), move expires_at to +10m (< half TTL),
  # call GET /api/auth/me, and confirm expires_at slid forward past +50m.
  SLIDE_JAR="$TMP_DIR/slide.cookies"
  req POST "/api/auth/login" -c "$SLIDE_JAR" -H "Content-Type: application/json" \
    --data-raw "{\"username\":\"$BOB_USER\",\"password\":\"$BOB_PASS\",\"rememberMe\":false}"
  assert_status 200 "sign in bob to test sliding session expiry"

  psql -X -q -v ON_ERROR_STOP=1 -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$TEST_DB" \
    -c "UPDATE sessions SET expires_at = now() + interval '10 minutes' WHERE user_id = (SELECT id FROM users WHERE username = '$BOB_USER');"

  req_auth "$SLIDE_JAR" GET "/api/auth/me"
  assert_status 200 "GET /api/auth/me succeeds and triggers sliding expiry extension"

  SLID_OK="$(psql -X -t -A -h "$PGHOST" -p "$PGPORT" -U "$PGUSER" -d "$TEST_DB" \
    -c "SELECT count(*) FROM sessions WHERE user_id = (SELECT id FROM users WHERE username = '$BOB_USER') AND expires_at > now() + interval '50 minutes';")"
  if [ "$SLID_OK" -ge 1 ]; then
    pass "sliding expiry extended session expires_at past 50 minutes"
  else
    fail "expected sliding expiry to extend session expires_at (count=$SLID_OK)"
  fi

  # ------------------------------------------------------------------ 17. Auth Rate Limiting & Brute-Force Protection

  section "17. Auth Rate Limiting & Brute-Force Protection (429 RATE_LIMITED + Retry-After)"

  RL_PORT=$((PORT + 2))
  RL_BASE="http://127.0.0.1:${RL_PORT}"
  RL_DIR="$TMP_DIR/rate_limit"
  mkdir -p "$RL_DIR"

  cat >"$RL_DIR/application.conf" <<EOF
database {
  name = "$TEST_DB"
  user = "$PGUSER"
  password = "$PGPASSWORD"
  host = "$PGHOST"
  port = $PGPORT
}
server {
  port = $RL_PORT
}
fx {
  provider = "static"
}
rate_limit {
  enabled = true
  auth_window_seconds = 60
  login_ip_max = 5
  login_account_max = 2
}
EOF

  (cd "$RL_DIR" && PORT="$RL_PORT" exec "$BACKEND_BIN" >"$RL_DIR/server.log" 2>&1) &
  RL_PID=$!
  waited=0
  until curl --noproxy '*' -sf "${RL_BASE}/api/health" >/dev/null 2>&1; do
    waited=$((waited + 1))
    [ "$waited" -ge 30 ] && break
    sleep 0.3
  done

  ORIG_BASE_URL="$BASE_URL"
  BASE_URL="$RL_BASE"

  # 2 bad passwords for alice lock out alice's account on attempt 3 (before bcrypt)
  req POST "/api/auth/login" -H "Content-Type: application/json" \
    --data-raw "{\"username\":\"$TEST_USER\",\"password\":\"wrong1\"}"
  assert_error_code 401 "INVALID_CREDENTIALS" "failed login #1 for alice returns 401"

  req POST "/api/auth/login" -H "Content-Type: application/json" \
    --data-raw "{\"username\":\"$TEST_USER\",\"password\":\"wrong2\"}"
  assert_error_code 401 "INVALID_CREDENTIALS" "failed login #2 for alice returns 401"

  req POST "/api/auth/login" -H "Content-Type: application/json" \
    --data-raw "{\"username\":\"$TEST_USER\",\"password\":\"$TEST_PASS\"}"
  assert_error_code 429 "RATE_LIMITED" "attempt #3 for locked-out alice returns 429 RATE_LIMITED"
  if grep -qi '^Retry-After:' "$HDR_FILE"; then
    pass "429 RATE_LIMITED includes Retry-After header"
  else
    fail "missing Retry-After header on 429 response"
  fi

  # Bob can still sign in from the same IP (within login_ip_max=5)
  req POST "/api/auth/login" -H "Content-Type: application/json" \
    --data-raw "{\"username\":\"$BOB_USER\",\"password\":\"$BOB_PASS\"}"
  assert_status 200 "bob can still sign in while alice's account is locked out"

  # Attempts 5 (allowed) and 6 (exceeds login_ip_max=5) trigger IP-level 429
  req POST "/api/auth/login" -H "Content-Type: application/json" \
    --data-raw "{\"username\":\"$BOB_USER\",\"password\":\"$BOB_PASS\"}"
  assert_status 200 "attempt #5 from IP still allowed"

  req POST "/api/auth/login" -H "Content-Type: application/json" \
    --data-raw "{\"username\":\"$BOB_USER\",\"password\":\"$BOB_PASS\"}"
  assert_error_code 429 "RATE_LIMITED" "attempt #6 from IP rejected with 429 RATE_LIMITED"

  kill "$RL_PID" 2>/dev/null || true
  wait "$RL_PID" 2>/dev/null || true
  BASE_URL="$ORIG_BASE_URL"
fi

# ------------------------------------------------------------------ Summary

printf '\n%sSummary:%s %s%d passed%s, %s%d failed%s\n' \
  "$BOLD" "$RESET" \
  "$GREEN" "$PASS" "$RESET" \
  "$([ "$FAIL" -eq 0 ] && printf '%s' "$GREEN" || printf '%s' "$RED")" "$FAIL" "$RESET"

[ "$FAIL" -eq 0 ]
