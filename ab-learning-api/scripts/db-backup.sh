#!/usr/bin/env bash
# Back up the MySQL database and uploaded files of the docker compose stack.
#
#   scripts/db-backup.sh [backup-dir]        (default: ./backups)
#
# Produces <dir>/ab_learning-<UTC time>.sql.gz (consistent snapshot via
# --single-transaction, no table locks) and <dir>/uploads-<UTC time>.tar.gz.
# Run from ab-learning-api/. Reads MYSQL_ROOT_PASSWORD / MYSQL_DATABASE from
# the environment or .env, like docker compose. Backups contain personal
# data: keep them out of Git (backups/ is ignored) and store them encrypted.
set -euo pipefail

cd "$(dirname "$0")/.."
# ENV_FILE / COMPOSE_FILE let the staging stack reuse these scripts
# (deployments/staging/staging.sh sets both); defaults: local stack.
ENV_FILE="${ENV_FILE:-.env}"
if [ -f "$ENV_FILE" ]; then set -a; . "$ENV_FILE"; set +a; fi
DB="${MYSQL_DATABASE:-ab_learning}"
ROOT_PW="${MYSQL_ROOT_PASSWORD:-root_dev_pw}"
DIR="${1:-backups}"
STAMP="$(date -u +%Y%m%d-%H%M%S)"
mkdir -p "$DIR"
chmod 700 "$DIR"

DUMP="$DIR/$DB-$STAMP.sql.gz"
echo "Dumping database $DB -> $DUMP"
docker compose exec -T -e MYSQL_PWD="$ROOT_PW" mysql \
  mysqldump -uroot --single-transaction --quick --routines --triggers \
  --no-tablespaces --set-gtid-purged=OFF --default-character-set=utf8mb4 "$DB" \
  | gzip -9 > "$DUMP.partial"
# A dump that ended early has no completion marker: never keep it.
if ! gunzip -c "$DUMP.partial" | tail -n 1 | grep -q "Dump completed"; then
  rm -f "$DUMP.partial"
  echo "ERROR: dump incomplete" >&2
  exit 1
fi
mv "$DUMP.partial" "$DUMP"
chmod 600 "$DUMP"

UPLOADS="$DIR/uploads-$STAMP.tar.gz"
echo "Archiving uploads -> $UPLOADS"
docker compose exec -T api tar -czf - -C /app uploads > "$UPLOADS"
chmod 600 "$UPLOADS"

( cd "$DIR" && sha256sum "$(basename "$DUMP")" "$(basename "$UPLOADS")" > "SHA256SUMS-$STAMP" )
echo "Done: $DUMP, $UPLOADS (checksums in $DIR/SHA256SUMS-$STAMP)"
