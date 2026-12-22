#!/usr/bin/env bash
# Template for local backend secrets & email configuration.
# Copy to scripts/env.local.sh (git-ignored) and fill in your keys:
#   cp scripts/env.local.example.sh scripts/env.local.sh
#   source scripts/env.local.sh
#
# scripts/dev-stack.sh also sources scripts/env.local.sh automatically when present.

# ------------------------------------------------------------------ Equity AI Narratives (Anthropic / Gemini / Antigravity)
export ANTHROPIC_API_KEY=""
export GEMINI_API_KEY=""
# export EQUITY_AI_ENABLED="true"
# export EQUITY_AI_PROVIDER="anthropic"              # anthropic | gemini | antigravity (default when user hasn't picked)
# export EQUITY_AI_MODEL="claude-sonnet-5-5"
# export EQUITY_GEMINI_MODEL="gemini-4-hydrogen"
# export EQUITY_ANTIGRAVITY_AGENT="antigravity-preview-09-2026"
# export EQUITY_ANTIGRAVITY_MODEL="gemini-4-hydrogen"

# ------------------------------------------------------------------ Transactional Email
# Provider: "log" (prints links to backend.log) | "resend" | "postmark"
export EMAIL_PROVIDER="resend"
export EMAIL_FROM="Wanaka Personal Financial <no-reply@yourdomain.com>"
export APP_BASE_URL="http://localhost:5173"

# Resend API key (used when EMAIL_PROVIDER=resend)
export RESEND_API_KEY=""

# Postmark server token (used when EMAIL_PROVIDER=postmark)
# export POSTMARK_SERVER_TOKEN=""

# ------------------------------------------------------------------ Auth lifecycle (optional overrides)
# export AUTH_REGISTRATION_MODE="invite"          # invite | open | closed
# export AUTH_REQUIRE_EMAIL_VERIFICATION="false"  # true | false
