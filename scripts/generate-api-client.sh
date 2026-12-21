#!/usr/bin/env bash
# Regenerates the Swift API client (PersonalFinancialKit's WanakaAPI target) from the
# backend's OpenAPI spec.
#
#   scripts/generate-api-client.sh [path/to/openapi.json]   # default: personal_financial_phoenix/openapi.json
#   scripts/generate-api-client.sh --check [spec]           # exit 1 if the committed client is out of date
#
# The Phoenix backend writes its spec with
#   (cd personal_financial_phoenix && mix run -e 'PersonalFinancial.Release.openapi_json()' > openapi.json)
# Before generating, the spec is normalized (the result is committed as personal_financial_ios/Packages/PersonalFinancialKit/openapi/openapi.json):
#   - paths lose their "/api" prefix and the server URL becomes ".../api", because the app
#     configures the API root (http://host:4000/api) as its server URL;
#   - "application/json;charset=utf-8" becomes "application/json", so request and response
#     bodies get the plain `.json` case in Swift.
# The generator CLI is pinned in personal_financial_ios/Tools/OpenAPIGenerator (built on first run).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IOS_DIR="$ROOT/personal_financial_ios"
BACKEND_DIR="$ROOT/personal_financial_phoenix"
KIT="$IOS_DIR/Packages/PersonalFinancialKit"
CONFIG="$KIT/openapi/openapi-generator-config.yaml"
SPEC_OUT="$KIT/openapi/openapi.json"
GENERATED="$KIT/Sources/WanakaAPI/Generated"

CHECK=0
if [ "${1:-}" = "--check" ]; then CHECK=1; shift; fi
SOURCE="${1:-$BACKEND_DIR/openapi.json}"
[ -f "$SOURCE" ] || { echo "spec not found: $SOURCE" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

jq --indent 2 '
  .servers = [{ "url": "http://localhost:4000/api", "description": "Local backend (the app uses its configured API root)" }]
  | .paths |= with_entries(.key |= sub("^/api(?=/)"; ""))
  | walk(if type == "object" and has("application/json;charset=utf-8")
         then with_entries(if .key == "application/json;charset=utf-8" then .key = "application/json" else . end)
         else . end)
' "$SOURCE" > "$WORK/openapi.json"

swift run --quiet --package-path "$IOS_DIR/Tools/OpenAPIGenerator" swift-openapi-generator generate \
  --config "$CONFIG" --output-directory "$WORK/Generated" "$WORK/openapi.json"

if [ "$CHECK" = 1 ]; then
  if diff -q "$WORK/openapi.json" "$SPEC_OUT" >/dev/null && diff -rq "$WORK/Generated" "$GENERATED" >/dev/null; then
    echo "API client is up to date."
  else
    echo "API client is out of date: run scripts/generate-api-client.sh" >&2
    exit 1
  fi
  exit 0
fi

cp "$WORK/openapi.json" "$SPEC_OUT"
rm -rf "$GENERATED"
mkdir -p "$GENERATED"
cp "$WORK"/Generated/*.swift "$GENERATED"/
echo "Generated $(ls "$GENERATED" | tr '\n' ' ')from $SOURCE"
