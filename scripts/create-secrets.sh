#!/usr/bin/env bash
# Generates SOPS-encrypted Kubernetes secrets in apps/pennsplus/secrets/.
# Needs: sops, age, openssl, and the age key from README step 3.
#
#   GHCR_USER=raivor GHCR_TOKEN=... ./scripts/create-secrets.sh
# Optional off-site backup to Backblaze B2: also set B2_BUCKET, B2_KEY_ID, B2_APP_KEY
set -euo pipefail
cd "$(dirname "$0")/.."

: "${GHCR_USER:?GitHub username}" "${GHCR_TOKEN:?GitHub PAT with read:packages}"
AGE_KEY_FILE="${AGE_KEY_FILE:-age.agekey}"
OUT=apps/pennsplus/secrets

if ls "$OUT"/*.enc.yaml >/dev/null 2>&1; then
  echo "$OUT already has secrets; delete them first (regenerating changes the DB passwords)" >&2
  exit 1
fi

RECIPIENT="$(age-keygen -y "$AGE_KEY_FILE")"
# Lets `sops edit` work on the generated files later
sed -i.bak "s|age: .*|age: $RECIPIENT|" .sops.yaml && rm .sops.yaml.bak
rand() { openssl rand -base64 96 | tr -dc 'A-Za-z0-9' | cut -c1-"$1"; }
MYSQL_ROOT_PASSWORD="$(rand 32)"
MYSQL_APP_PASSWORD="$(rand 32)"
JWT_SECRET="$(rand 64)"
DOCKERCONFIG="$(printf '{"auths":{"ghcr.io":{"username":"%s","password":"%s"}}}' "$GHCR_USER" "$GHCR_TOKEN")"

mkdir -p "$OUT"
TMP="$(mktemp)"
trap 'rm -f "$TMP"' EXIT

encrypt() { # name, then the secret body from stdin
  cat > "$TMP"
  sops --encrypt --age "$RECIPIENT" --encrypted-regex '^(data|stringData)$' \
    --filename-override "$OUT/$1.enc.yaml" \
    --input-type yaml --output-type yaml "$TMP" > "$OUT/$1.enc.yaml"
}

encrypt mysql <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: mysql
stringData:
  MYSQL_ROOT_PASSWORD: "$MYSQL_ROOT_PASSWORD"
  MYSQL_DATABASE: pennsplus_v2
  MYSQL_USER: pennsplus
  MYSQL_PASSWORD: "$MYSQL_APP_PASSWORD"
EOF

encrypt pennsplus-api <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: pennsplus-api
stringData:
  ConnectionStrings__Default: "server=mysql;port=3306;user=pennsplus;password=$MYSQL_APP_PASSWORD;database=pennsplus_v2"
  TokenConfiguration__Secret: "$JWT_SECRET"
EOF

encrypt ghcr-pull <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: ghcr-pull
type: kubernetes.io/dockerconfigjson
stringData:
  .dockerconfigjson: '$DOCKERCONFIG'
EOF

RESOURCES="  - mysql.enc.yaml
  - pennsplus-api.enc.yaml
  - ghcr-pull.enc.yaml"

if [ -n "${B2_BUCKET:-}" ]; then
  : "${B2_KEY_ID:?Backblaze application key id}" "${B2_APP_KEY:?Backblaze application key}"
  encrypt backup-b2 <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: backup-b2
stringData:
  B2_BUCKET: "$B2_BUCKET"
  RCLONE_CONFIG_B2_ACCOUNT: "$B2_KEY_ID"
  RCLONE_CONFIG_B2_KEY: "$B2_APP_KEY"
EOF
  RESOURCES="$RESOURCES
  - backup-b2.enc.yaml"
fi

cat > "$OUT/kustomization.yaml" <<EOF
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
$RESOURCES
EOF

echo "Created $OUT. Commit and push it."
