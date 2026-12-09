#!/usr/bin/env bash
# Operate the STAGING stack on the staging server. See RUNBOOK.md.
#
#   ./staging.sh preflight   checks only: env file, secrets, sandbox payments
#   ./staging.sh backup      database + uploads backup into ./backups
#   ./staging.sh deploy      preflight -> backup -> keep current images as
#                            :rollback -> build -> up -> verify
#   ./staging.sh verify      health, security headers, staging guards
#   ./staging.sh rollback    start the :rollback images again (no DB change)
#   ./staging.sh status      containers and health
#
# This script never touches production: it only drives the compose project
# "ab-learning-staging" defined next to it.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ENV_FILE="${ENV_FILE:-$HERE/.env.staging}"
COMPOSE=(docker compose --env-file "$ENV_FILE" -f "$HERE/docker-compose.yml")
API_SCRIPTS="$HERE/../../ab-learning-api/scripts"

die() { echo "ERROR: $*" >&2; exit 1; }
load_env() {
  [ -f "$ENV_FILE" ] || die "$ENV_FILE not found (copy env.staging.example and fill it in)"
  set -a; . "$ENV_FILE"; set +a
  API_IMAGE="${API_IMAGE:-ab-learning-api:staging}"
  WEB_IMAGE="${WEB_IMAGE:-ab-learning-web:staging}"
  WEB_HOST_PORT="${WEB_HOST_PORT:-8088}"
}

preflight() {
  load_env
  local fail=0
  check() { if ! eval "$2"; then echo "  FAIL  $1"; fail=1; else echo "  ok    $1"; fi; }
  echo "Preflight ($ENV_FILE)"
  check "env file is not readable by others" \
    '[ "$(stat -c %a "$ENV_FILE")" = 600 ] || [ "$(stat -c %a "$ENV_FILE")" = 400 ]'
  check "PUBLIC_ORIGIN is https (or http://localhost for a local rehearsal)" \
    '[[ "${PUBLIC_ORIGIN:-}" =~ ^https://[^/*]+$ || "${PUBLIC_ORIGIN:-}" =~ ^http://localhost(:[0-9]+)?$ ]]'
  check "MYSQL_ROOT_PASSWORD and MYSQL_PASSWORD are >= 16 chars" \
    '[ ${#MYSQL_ROOT_PASSWORD} -ge 16 ] && [ ${#MYSQL_PASSWORD} -ge 16 ]'
  check "JWT_SECRET is >= 32 chars" '[ ${#JWT_SECRET} -ge 32 ]'
  check "PAYMENT_WEBHOOK_SECRET is >= 32 chars (sandbox provider)" \
    '[ "${PAYMENT_PROVIDER:-sandbox}" = stripe ] || [ ${#PAYMENT_WEBHOOK_SECRET} -ge 32 ]'
  check "no live Stripe key" '[[ "${STRIPE_SECRET_KEY:-}" != *_live_* ]]'
  check "Stripe, if used, has TEST keys" \
    '[ "${PAYMENT_PROVIDER:-sandbox}" != stripe ] || [[ "$STRIPE_SECRET_KEY" =~ ^(sk|rk)_test_ && "$STRIPE_WEBHOOK_SECRET" == whsec_* ]]'
  check "Mailpit inbox login set (MAILPIT_UI_USER, password >= 12 chars)" \
    '[ -n "${MAILPIT_UI_USER:-}" ] && [ ${#MAILPIT_UI_PASSWORD} -ge 12 ]'
  check "compose file renders" '"${COMPOSE[@]}" config -q'
  check "at least 5 GB free for images and backups" \
    '[ "$(df -Pk "$HERE" | awk "NR==2{print \$4}")" -ge 5242880 ]'
  [ $fail = 0 ] || die "preflight failed"
  echo "Preflight passed."
}

backup() {
  load_env
  if [ -z "$("${COMPOSE[@]}" ps -q mysql 2>/dev/null)" ]; then
    echo "No running database yet: nothing to back up."; return 0
  fi
  ( cd "$API_SCRIPTS/.." && ENV_FILE="$ENV_FILE" COMPOSE_FILE="$HERE/docker-compose.yml" \
      scripts/db-backup.sh "$HERE/backups" )
}

# Writes the bcrypt htpasswd file Mailpit reads for its inbox login.
mailpit_auth() {
  load_env
  docker run --rm httpd:2.4-alpine htpasswd -nbB "$MAILPIT_UI_USER" "$MAILPIT_UI_PASSWORD" \
    | tr -d '\r' | sed '/^$/d' > "$HERE/mailpit-ui-auth.tmp"
  mv "$HERE/mailpit-ui-auth.tmp" "$HERE/mailpit-ui-auth"
  chmod 644 "$HERE/mailpit-ui-auth"   # bcrypt hash only; the container must read it
}

keep_rollback_images() {
  for img in "$API_IMAGE" "$WEB_IMAGE"; do
    if docker image inspect "$img" >/dev/null 2>&1; then
      docker image tag "$img" "${img%:*}:rollback"
      echo "Kept $img as ${img%:*}:rollback"
    fi
  done
}

verify() {
  load_env
  local base="http://127.0.0.1:$WEB_HOST_PORT" fail=0 hdrs
  check() { if ! eval "$2"; then echo "  FAIL  $1"; fail=1; else echo "  ok    $1"; fi; }
  echo "Verify ($base)"
  for _ in $(seq 1 30); do curl -fsS "$base/healthz" >/dev/null 2>&1 && break; sleep 2; done
  hdrs="$(curl -fsS -D - -o /dev/null "$base/")" || die "web not reachable"
  check "web /healthz" 'curl -fsS "$base/healthz" | grep ok >/dev/null'
  check "API health through nginx (database reachable)" \
    'curl -fsS "$base/api/v1/health" | grep "\"ok\"" >/dev/null'
  check "public settings endpoint" 'curl -fsS "$base/api/v1/settings/public" >/dev/null'
  check "app page is the AB LEARNING build" 'curl -fsS "$base/" | grep "<title>AB LEARNING</title>" >/dev/null'
  check "deep link falls back to the app" 'curl -fsS "$base/some/deep/link" | grep flutter_bootstrap.js >/dev/null'
  check "Content-Security-Policy header" 'grep -qi "^content-security-policy:" <<<"$hdrs"'
  check "X-Frame-Options DENY" 'grep -qi "^x-frame-options: deny" <<<"$hdrs"'
  check "index.html not cached" 'grep -qi "^cache-control: no-cache" <<<"$hdrs"'
  check "API runs with APP_ENV=staging" \
    '[ "$("${COMPOSE[@]}" exec -T api printenv APP_ENV | tr -d "\r")" = staging ]'
  check "demo seed accounts absent" \
    '[ "$(curl -s -o /dev/null -w "%{http_code}" -H "Content-Type: application/json" \
        -d "{\"identifier\":\"learner@ablearning.co\",\"password\":\"Password123!\"}" \
        "$base/api/v1/auth/login")" = 401 ]'
  # "port" prints ":0" (exit 0) when nothing is published.
  check "Mailpit inbox refuses anonymous access" \
    '[ "$(curl -s -o /dev/null -w "%{http_code}" "http://127.0.0.1:${MAILPIT_HOST_PORT:-8025}/api/v1/messages")" = 401 ]'
  check "Mailpit inbox opens with its login" \
    'curl -fsS -u "$MAILPIT_UI_USER:$MAILPIT_UI_PASSWORD" "http://127.0.0.1:${MAILPIT_HOST_PORT:-8025}/api/v1/messages" >/dev/null'
  check "API delivers e-mail over SMTP" \
    '"${COMPOSE[@]}" logs api 2>/dev/null | grep "e-mail delivery via SMTP mailpit:1025" >/dev/null'
  check "database port not published" \
    '! "${COMPOSE[@]}" port mysql 3306 2>/dev/null | grep -E ":[1-9][0-9]*$" >/dev/null'
  [ $fail = 0 ] || die "verification failed — consider ./staging.sh rollback"
  echo "Verification passed."
}

deploy() {
  preflight
  backup
  keep_rollback_images
  mailpit_auth
  "${COMPOSE[@]}" build --pull
  # The API applies pending migrations at start-up (forward only), so the
  # backup above is the way back for the database.
  "${COMPOSE[@]}" up -d --wait --wait-timeout 300
  verify
  echo "Deployed. Backups: $HERE/backups"
}

rollback() {
  load_env
  for img in "$API_IMAGE" "$WEB_IMAGE"; do
    docker image inspect "${img%:*}:rollback" >/dev/null 2>&1 \
      || die "no ${img%:*}:rollback image (nothing deployed before?)"
  done
  echo "Rolling back application images. The database is NOT changed; if the"
  echo "failed release ran a migration the old version cannot use, follow"
  echo "RUNBOOK.md section 'Database rollback' (needs approval)."
  for img in "$API_IMAGE" "$WEB_IMAGE"; do docker image tag "${img%:*}:rollback" "$img"; done
  [ -f "$HERE/mailpit-ui-auth" ] || mailpit_auth
  "${COMPOSE[@]}" up -d --no-build --wait --wait-timeout 300
  verify
}

case "${1:-}" in
  preflight) preflight ;;
  backup) backup ;;
  deploy) deploy ;;
  verify) verify ;;
  rollback) rollback ;;
  status) load_env; "${COMPOSE[@]}" ps ;;
  *) sed -n '2,12p' "$0"; exit 2 ;;
esac
