#!/usr/bin/env bash
# Copy the old database and uploaded product images into the new cluster from this machine; no SSH to the old server.
# Usage: OLD_DB_HOST=... OLD_DB_USER=... OLD_DB_PASSWORD=... [OLD_API_URL=https://api.pennsplus.rs] ./scripts/migrate-data.sh [db|images|all]
set -euo pipefail

STEP="${1:-all}"
CTX="${KUBE_CONTEXT:-contabo-cluster}"
NS=pennsplus
K="kubectl --context $CTX -n $NS"
GIT_IMAGES="${GIT_IMAGES:-$HOME/_PROJECTS/Personal/penns_plus_backend/src/PennsPlus.Api/wwwroot/images}"
BACKUP_DIR="${BACKUP_DIR:-$HOME/pennsplus-migration}"
DB_NAME="${OLD_DB_NAME:-pennsplus_v2}"

# Run inside the mysql pod so the root password never leaves the cluster
new_mysql() { $K exec -i mysql-0 -- sh -c 'MYSQL_PWD="$MYSQL_ROOT_PASSWORD" mysql -uroot "$@"' sh "$@"; }

migrate_db() {
  : "${OLD_DB_HOST:?}" "${OLD_DB_USER:?}" "${OLD_DB_PASSWORD:?}"
  # Accept host:port as well as a bare host
  if [[ "$OLD_DB_HOST" == *:* ]]; then OLD_DB_PORT="${OLD_DB_HOST##*:}"; OLD_DB_HOST="${OLD_DB_HOST%:*}"; fi
  mkdir -p "$BACKUP_DIR" && chmod 700 "$BACKUP_DIR"
  local dump="$BACKUP_DIR/$DB_NAME-$(date +%Y%m%d-%H%M%S).sql.gz"

  echo "Dumping $DB_NAME from $OLD_DB_HOST -> $dump"
  MYSQL_PWD="$OLD_DB_PASSWORD" mysqldump -h "$OLD_DB_HOST" -P "${OLD_DB_PORT:-3306}" -u "$OLD_DB_USER" \
    --single-transaction --routines --triggers --no-tablespaces --databases "$DB_NAME" | gzip > "$dump"
  chmod 600 "$dump"
  gunzip -c "$dump" | tail -n 1 | grep -q 'Dump completed' || { echo "Dump looks incomplete: $dump" >&2; exit 1; }

  echo "Restoring into mysql-0"
  gunzip -c "$dump" | new_mysql
  new_mysql -N -B -e "SELECT COUNT(*) AS items FROM $DB_NAME.item" </dev/null
}

migrate_images() {
  : "${OLD_API_URL:?}"
  local tmp; tmp="$(mktemp -d)"; mkdir "$tmp/img"; trap 'rm -rf "$tmp"' RETURN
  local fetched=0 changed=0 n=0 total code ctype

  # Item codes come from the restored DB; the repo already holds most images (seeded by the init container)
  echo "Reading item codes from mysql-0"
  new_mysql -N -B -e "SELECT code FROM $DB_NAME.item" </dev/null > "$tmp/codes.txt"
  total="$(wc -l < "$tmp/codes.txt" | tr -d ' ')"
  echo "Checking $total items against $OLD_API_URL"

  while IFS= read -r code; do
    n=$((n + 1)); [ $((n % 50)) -eq 0 ] && echo "  $n/$total (downloaded $fetched, changed $changed)"
    [[ "$code" =~ ^[A-Za-z0-9._-]+$ ]] || { echo "skip unsafe code: $code" >&2; continue; }
    ctype="$(curl -fsS --connect-timeout 10 --max-time 30 -o "$tmp/img/$code.jpg" -w '%{content_type}' "${OLD_API_URL%/}/images/$code.jpg" 2>/dev/null)" || { rm -f "$tmp/img/$code.jpg"; continue; }
    [[ "$ctype" == image/* ]] || { rm -f "$tmp/img/$code.jpg"; continue; }
    fetched=$((fetched + 1))
    if cmp -s "$tmp/img/$code.jpg" "$GIT_IMAGES/$code.jpg"; then rm -f "$tmp/img/$code.jpg"; else changed=$((changed + 1)); fi
  done < "$tmp/codes.txt"

  echo "Downloaded $fetched images, $changed new or different from git"
  [ "$changed" -gt 0 ] || return 0
  # List files only: archiving "." makes the pod's tar try to chmod the volume root, which it may not own
  (cd "$tmp/img" && find . -type f -print | COPYFILE_DISABLE=1 tar --no-xattrs -cf - -T -) \
    | $K exec -i deploy/pennsplus-api -c api -- tar -xf - --no-same-owner --no-same-permissions -C /app/wwwroot/images
}

case "$STEP" in
  db) migrate_db ;;
  images) migrate_images ;;
  all) migrate_db; migrate_images ;;
  *) echo "Usage: $0 [db|images|all]" >&2; exit 2 ;;
esac
