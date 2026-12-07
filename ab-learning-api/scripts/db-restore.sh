#!/usr/bin/env bash
# Restore a backup made by db-backup.sh.
#
#   scripts/db-restore.sh <dump.sql.gz> [--into <database>] [--verify-against <database>]
#
# SAFE BY DEFAULT: restores into a NEW database named
# <MYSQL_DATABASE>_restore_<UTC time> and leaves the live one untouched.
# --into <database> restores into that database only if it does not exist
# yet, or, for the live/existing database, only with --overwrite and typing
# its name to confirm. --verify-against compares row counts per table.
set -euo pipefail

cd "$(dirname "$0")/.."
# ENV_FILE / COMPOSE_FILE let the staging stack reuse these scripts
# (deployments/staging/staging.sh sets both); defaults: local stack.
ENV_FILE="${ENV_FILE:-.env}"
if [ -f "$ENV_FILE" ]; then set -a; . "$ENV_FILE"; set +a; fi
LIVE="${MYSQL_DATABASE:-ab_learning}"
ROOT_PW="${MYSQL_ROOT_PASSWORD:-root_dev_pw}"

DUMP="${1:-}"
[ -n "$DUMP" ] && [ -f "$DUMP" ] || { echo "usage: $0 <dump.sql.gz> [--into db] [--overwrite] [--verify-against db]" >&2; exit 2; }
shift
TARGET="${LIVE}_restore_$(date -u +%Y%m%d%H%M%S)"
OVERWRITE=0
VERIFY=""
while [ $# -gt 0 ]; do
  case "$1" in
    --into) TARGET="$2"; shift 2 ;;
    --overwrite) OVERWRITE=1; shift ;;
    --verify-against) VERIFY="$2"; shift 2 ;;
    *) echo "unknown option $1" >&2; exit 2 ;;
  esac
done
case "$TARGET" in *[!A-Za-z0-9_]*) echo "invalid database name: $TARGET" >&2; exit 2 ;; esac

sql() { docker compose exec -T -e MYSQL_PWD="$ROOT_PW" mysql mysql -uroot -N -B "$@"; }

EXISTS="$(sql -e "SELECT COUNT(*) FROM information_schema.schemata WHERE schema_name = '$TARGET'")"
if [ "$EXISTS" != "0" ]; then
  if [ "$OVERWRITE" != "1" ]; then
    echo "Database $TARGET already exists. Refusing to overwrite it (use --overwrite)." >&2
    exit 1
  fi
  read -r -p "This REPLACES all data in '$TARGET'. Type the database name to continue: " ANSWER
  [ "$ANSWER" = "$TARGET" ] || { echo "Cancelled."; exit 1; }
  sql -e "DROP DATABASE \`$TARGET\`"
fi

echo "Restoring $DUMP -> $TARGET"
sql -e "CREATE DATABASE \`$TARGET\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci"
gunzip -c "$DUMP" | sql "$TARGET"
echo "Restored into $TARGET."

if [ -n "$VERIFY" ]; then
  echo "Comparing exact row counts: $VERIFY vs $TARGET"
  TABLES="$(sql -e "SELECT table_name FROM information_schema.tables WHERE table_schema = '$VERIFY' AND table_type = 'BASE TABLE' ORDER BY table_name")"
  DIFF=0
  for t in $TABLES; do
    a="$(sql -e "SELECT COUNT(*) FROM \`$VERIFY\`.\`$t\`")"
    b="$(sql -e "SELECT COUNT(*) FROM \`$TARGET\`.\`$t\`" 2>/dev/null || echo missing)"
    if [ "$a" != "$b" ]; then echo "  MISMATCH $t: $a vs $b"; DIFF=1; fi
  done
  [ "$DIFF" = "0" ] && echo "All $(echo "$TABLES" | wc -w) tables match." || { echo "Verification FAILED" >&2; exit 1; }
fi
