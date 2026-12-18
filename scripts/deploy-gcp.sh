#!/usr/bin/env bash
# Deploy the single-container Personal Financial stack (Haskell backend + React SPA)
# to Google Cloud Run (default region: europe-west1), backed by Supabase PostgreSQL.
#
# Usage:
#   scripts/deploy-gcp.sh setup              # one-time GCP APIs, Artifact Registry repo & IAM
#   scripts/deploy-gcp.sh [deploy]           # build SPA + Cloud Build image + run DB migrations + deploy Cloud Run
#   scripts/deploy-gcp.sh deploy --skip-build    # redeploy existing :latest image (still runs migrations)
#   scripts/deploy-gcp.sh deploy --skip-migrate  # skip pre-deploy Cloud Run migration job
#   scripts/deploy-gcp.sh migrate [TAG]      # run the DB migration Cloud Run Job standalone (default tag: latest)
#
# Environment overrides:
#   GCP_PROJECT     GCP project ID (defaults to active gcloud project)
#   GCP_REGION      Cloud Run & Artifact Registry region (default: europe-west1)
#   GCP_REPO        Artifact Registry Docker repo name (default: wanaka)
#   GCP_SERVICE     Cloud Run service & image name (default: personal-financial)
#   GCP_MIGRATE_JOB Cloud Run Job name for DB migrations (default: <GCP_SERVICE>-migrate)
#   GCP_SECRET      Secret Manager secret holding DATABASE_URL (default: wanaka-database-url)
#   BACKEND_DIR     Path to the Haskell backend directory (default: <repo>/personal_financial_backend)
#   WEB_DIR         Path to the React SPA directory (default: <repo>/personal_financial_react)

set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BACKEND_DIR="${BACKEND_DIR:-$PROJECT_ROOT/personal_financial_backend}"
WEB_DIR="${WEB_DIR:-$PROJECT_ROOT/personal_financial_react}"

GCP_REGION="${GCP_REGION:-europe-west1}"
GCP_REPO="${GCP_REPO:-wanaka}"
GCP_SERVICE="${GCP_SERVICE:-personal-financial}"
GCP_MIGRATE_JOB="${GCP_MIGRATE_JOB:-${GCP_SERVICE}-migrate}"
GCP_SECRET="${GCP_SECRET:-wanaka-database-url}"

if [ -t 1 ]; then
  BOLD=$'\033[1m'; DIM=$'\033[2m'; GREEN=$'\033[32m'; RED=$'\033[31m'; YELLOW=$'\033[33m'; RESET=$'\033[0m'
else
  BOLD=''; DIM=''; GREEN=''; RED=''; YELLOW=''; RESET=''
fi

info() { printf '%s\n' "$*"; }
ok()   { printf '%s✓%s %s\n' "$GREEN" "$RESET" "$*"; }
warn() { printf '%s!%s %s\n' "$YELLOW" "$RESET" "$*"; }
fail() { printf '%s✗%s %s\n' "$RED" "$RESET" "$*" >&2; }

require_gcloud() {
  if ! command -v gcloud >/dev/null 2>&1; then
    fail "gcloud CLI not found. Install it with: brew install --cask google-cloud-sdk"
    exit 1
  fi
  GCP_PROJECT="${GCP_PROJECT:-$(gcloud config get-value project 2>/dev/null || true)}"
  if [ -z "$GCP_PROJECT" ] || [ "$GCP_PROJECT" = "(unset)" ]; then
    fail "No GCP project configured. Run: gcloud config set project <YOUR_PROJECT_ID>"
    exit 1
  fi
}

grant_secret_access() {
  local project_number sa
  project_number="$(gcloud projects describe "$GCP_PROJECT" --format='value(projectNumber)')"
  sa="${project_number}-compute@developer.gserviceaccount.com"
  info "${DIM}Granting Secret Manager access to Cloud Run service account ($sa)...${RESET}"
  gcloud secrets add-iam-policy-binding "$GCP_SECRET" \
    --project "$GCP_PROJECT" \
    --member="serviceAccount:${sa}" \
    --role="roles/secretmanager.secretAccessor" \
    --quiet >/dev/null
  ok "Secret access granted on $GCP_SECRET"
}

cmd_setup() {
  require_gcloud
  info "${BOLD}Setting up GCP project ${GCP_PROJECT} in ${GCP_REGION}${RESET}"

  info "${DIM}Enabling Cloud Run, Cloud Build, Artifact Registry, and Secret Manager APIs...${RESET}"
  gcloud services enable \
    run.googleapis.com \
    cloudbuild.googleapis.com \
    artifactregistry.googleapis.com \
    secretmanager.googleapis.com \
    --project "$GCP_PROJECT"
  ok "APIs enabled"

  if gcloud artifacts repositories describe "$GCP_REPO" \
      --location="$GCP_REGION" --project="$GCP_PROJECT" >/dev/null 2>&1; then
    ok "Artifact Registry repo ${GCP_REGION}/${GCP_REPO} already exists"
  else
    info "${DIM}Creating Artifact Registry repo ${GCP_REPO} in ${GCP_REGION}...${RESET}"
    gcloud artifacts repositories create "$GCP_REPO" \
      --repository-format=docker \
      --location="$GCP_REGION" \
      --description="Wanaka Personal Financial container images" \
      --project="$GCP_PROJECT"
    ok "Artifact Registry repo created"
  fi

  if gcloud secrets describe "$GCP_SECRET" --project="$GCP_PROJECT" >/dev/null 2>&1; then
    ok "Secret ${GCP_SECRET} already exists"
    grant_secret_access
  else
    warn "Secret ${GCP_SECRET} does not exist yet."
    info "Create it with your Supabase Session Pooler URL (port 5432, NOT 6543):"
    info "  printf 'postgresql://postgres.<REF>:<PASSWORD>@aws-0-<REGION>.pooler.supabase.com:5432/postgres?sslmode=require' \\"
    info "    | gcloud secrets create ${GCP_SECRET} --project=${GCP_PROJECT} --data-file=-"
    info "Then re-run: scripts/deploy-gcp.sh deploy"
  fi
}

run_migrations_job() {
  local image_ref="$1"
  info "${DIM}Updating Cloud Run Job ${GCP_MIGRATE_JOB} (${image_ref})...${RESET}"
  gcloud run jobs deploy "$GCP_MIGRATE_JOB" \
    --project "$GCP_PROJECT" \
    --region "$GCP_REGION" \
    --image "$image_ref" \
    --args="migrate,up" \
    --memory 512Mi \
    --cpu 1 \
    --max-retries 0 \
    --task-timeout 300s \
    --set-env-vars "MIGRATIONS_DIR=/app/db/migrations,DB_POOL_SIZE=1,PGSSLMODE=require" \
    --set-secrets "DATABASE_URL=${GCP_SECRET}:latest" \
    --quiet

  info "${DIM}Executing ${GCP_MIGRATE_JOB} (waiting for completion)...${RESET}"
  if ! gcloud run jobs execute "$GCP_MIGRATE_JOB" \
      --project "$GCP_PROJECT" \
      --region "$GCP_REGION" \
      --wait; then
    fail "Database migrations failed! Aborting deployment before shifting Cloud Run traffic."
    info "Inspect logs with:"
    info "  gcloud logging read 'resource.type=\"cloud_run_job\" AND resource.labels.job_name=\"${GCP_MIGRATE_JOB}\"' --project=${GCP_PROJECT} --limit=50 --format='value(textPayload)'"
    exit 1
  fi
  ok "Database migrations applied cleanly (${GCP_MIGRATE_JOB})"
}

cmd_migrate() {
  local image_tag="${1:-latest}"
  require_gcloud
  if ! gcloud secrets describe "$GCP_SECRET" --project="$GCP_PROJECT" >/dev/null 2>&1; then
    fail "Secret ${GCP_SECRET} not found in project ${GCP_PROJECT}."
    exit 1
  fi
  grant_secret_access
  local image_ref="${GCP_REGION}-docker.pkg.dev/${GCP_PROJECT}/${GCP_REPO}/${GCP_SERVICE}:${image_tag}"
  info "${BOLD}Running database migrations via Cloud Run Job (${GCP_MIGRATE_JOB})...${RESET}"
  run_migrations_job "$image_ref"
}

cmd_deploy() {
  local skip_build=0
  local skip_migrate=0
  for arg in "$@"; do
    case "$arg" in
      --skip-build) skip_build=1 ;;
      --skip-migrate) skip_migrate=1 ;;
      *) fail "Unknown option: $arg"; exit 2 ;;
    esac
  done

  require_gcloud

  if [ ! -d "$BACKEND_DIR" ]; then
    fail "Backend directory not found: $BACKEND_DIR (set BACKEND_DIR if located elsewhere)"
    exit 1
  fi
  if [ ! -d "$WEB_DIR" ]; then
    fail "Web directory not found: $WEB_DIR (set WEB_DIR if located elsewhere)"
    exit 1
  fi

  if ! gcloud secrets describe "$GCP_SECRET" --project="$GCP_PROJECT" >/dev/null 2>&1; then
    fail "Secret ${GCP_SECRET} not found in project ${GCP_PROJECT}."
    fail "Run 'scripts/deploy-gcp.sh setup' and create the secret first."
    exit 1
  fi

  local image_base="${GCP_REGION}-docker.pkg.dev/${GCP_PROJECT}/${GCP_REPO}/${GCP_SERVICE}"
  local image_tag="latest"

  if [ "$skip_build" = 0 ]; then
    info "${BOLD}1/4 Building React SPA (production)...${RESET}"
    (
      cd "$WEB_DIR"
      VITE_API_BASE_URL=/api \
      VITE_USE_MOCK_API=false \
      VITE_USE_MOCK_AUTH=false \
      npm run build
    )
    ok "React SPA built in $WEB_DIR/dist"

    # Stage dist/ into backend/public/ for the Docker build, always clean up afterwards
    rm -rf "$BACKEND_DIR/public"
    cp -R "$WEB_DIR/dist" "$BACKEND_DIR/public"
    trap 'rm -rf "$BACKEND_DIR/public"' EXIT

    local git_sha
    git_sha="$(git -C "$PROJECT_ROOT" rev-parse --short HEAD 2>/dev/null || echo 'local')"
    image_tag="$(date '+%Y%m%d-%H%M%S')-${git_sha}"

    info "${BOLD}2/4 Building & pushing container image via Cloud Build...${RESET}"
    info "${DIM}(First build compiles Haskell deps ~8-12 min; subsequent deploys use layer cache ~1-2 min)${RESET}"
    (
      cd "$BACKEND_DIR"
      gcloud builds submit . \
        --project "$GCP_PROJECT" \
        --config cloudbuild.yaml \
        --substitutions "_REGION=${GCP_REGION},_REPO=${GCP_REPO},_IMAGE_NAME=${GCP_SERVICE},_TAG=${image_tag}"
    )
    ok "Image pushed: ${image_base}:${image_tag}"
  else
    info "${DIM}Skipping build; deploying ${image_base}:latest${RESET}"
  fi

  grant_secret_access

  if [ "$skip_migrate" = 0 ]; then
    info "${BOLD}3/4 Running pre-deploy database migrations (${GCP_MIGRATE_JOB})...${RESET}"
    run_migrations_job "${image_base}:${image_tag}"
  else
    warn "Skipping database migrations (--skip-migrate)"
  fi

  info "${BOLD}4/4 Deploying to Cloud Run (${GCP_REGION})...${RESET}"
  gcloud run deploy "$GCP_SERVICE" \
    --project "$GCP_PROJECT" \
    --region "$GCP_REGION" \
    --image "${image_base}:${image_tag}" \
    --platform managed \
    --allow-unauthenticated \
    --port 8080 \
    --memory 512Mi \
    --cpu 1 \
    --min-instances 0 \
    --max-instances 2 \
    --set-env-vars "STATIC_DIR=/app/public,SESSION_SECURE_COOKIE=true,DB_POOL_SIZE=5,PGSSLMODE=require" \
    --set-secrets "DATABASE_URL=${GCP_SECRET}:latest"

  local service_url
  service_url="$(gcloud run services describe "$GCP_SERVICE" \
    --project "$GCP_PROJECT" \
    --region "$GCP_REGION" \
    --format='value(status.url)')"

  printf '\n'
  ok "${BOLD}Deployed!${RESET}"
  info "  Web app:   ${service_url}"
  info "  API root:  ${service_url}/api   ${DIM}(use this as Server in the iOS app)${RESET}"

  if curl -fsS -m 15 "${service_url}/api/health" >/dev/null 2>&1; then
    ok "Health check passed (${service_url}/api/health)"
  else
    warn "Health check did not answer yet — check logs with:"
    info "  gcloud run services logs read ${GCP_SERVICE} --project=${GCP_PROJECT} --region=${GCP_REGION}"
  fi
}

COMMAND="${1:-deploy}"
[ $# -gt 0 ] && shift

case "$COMMAND" in
  setup) cmd_setup "$@" ;;
  deploy) cmd_deploy "$@" ;;
  migrate) cmd_migrate "$@" ;;
  -h|--help|help) sed -n '2,21p' "$0" | sed 's/^# \{0,1\}//' ;;
  *) fail "Unknown command: $COMMAND (expected: setup | deploy | migrate)"; exit 2 ;;
esac
