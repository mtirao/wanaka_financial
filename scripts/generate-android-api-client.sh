#!/usr/bin/env bash
# Regenerates the Kotlin OpenAPI client (personal_financial_android/core/src/generated/kotlin)
# from the backend's OpenAPI spec.
#
#   scripts/generate-android-api-client.sh [path/to/openapi.json]   # default: personal_financial_backend/openapi.json
#   scripts/generate-android-api-client.sh --check [spec]           # exit 1 if the committed client is out of date
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ANDROID_DIR="$ROOT/personal_financial_android"
BACKEND_DIR="$ROOT/personal_financial_backend"
CORE="$ANDROID_DIR/core"
SPEC_OUT="$CORE/openapi/openapi.json"
GENERATED="$CORE/src/generated/kotlin"

CHECK=0
if [ "${1:-}" = "--check" ]; then CHECK=1; shift; fi
SOURCE="${1:-$BACKEND_DIR/openapi.json}"
[ -f "$SOURCE" ] || { echo "spec not found: $SOURCE" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

jq --indent 2 '
  .servers = [{ "url": "http://10.0.2.2:4000/api", "description": "Local backend (the app uses its configured API root)" }]
  | .paths |= with_entries(.key |= sub("^/api(?=/)"; ""))
  | walk(if type == "object" and has("application/json;charset=utf-8")
         then with_entries(if .key == "application/json;charset=utf-8" then .key = "application/json" else . end)
         else . end)
' "$SOURCE" > "$WORK/openapi.json"

if [ "$CHECK" = 1 ]; then
  if ! diff -q "$WORK/openapi.json" "$SPEC_OUT" >/dev/null 2>&1; then
    echo "Android OpenAPI spec is out of date: run scripts/generate-android-api-client.sh" >&2
    exit 1
  fi
  (cd "$ANDROID_DIR" && ./gradlew :core:openApiGenerate --quiet)
  if ! diff -rq "$CORE/build/openapi-tmp/src/main/kotlin" "$GENERATED" >/dev/null 2>&1; then
    echo "Android API client is out of date: run scripts/generate-android-api-client.sh" >&2
    exit 1
  fi
  echo "Android API client is up to date."
  exit 0
fi

mkdir -p "$(dirname "$SPEC_OUT")"
cp "$WORK/openapi.json" "$SPEC_OUT"
(cd "$ANDROID_DIR" && ./gradlew :core:syncGeneratedApi --quiet)
echo "Generated Android API client into $GENERATED from $SOURCE"
