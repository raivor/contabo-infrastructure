#!/usr/bin/env bash
# Generates SOPS-encrypted Kubernetes secrets in apps/pennsplus/secrets/.
# Needs: sops, age, openssl, and the age key from README step 3.
#
#   GHCR_USER=raivor GHCR_TOKEN=... S3_ACCESS_KEY=... S3_SECRET_KEY=... ./scripts/create-secrets.sh
set -euo pipefail
cd "$(dirname "$0")/.."

: "${GHCR_USER:?GitHub username}" "${GHCR_TOKEN:?GitHub PAT with read:packages}"
: "${S3_ACCESS_KEY:?Contabo Object Storage access key}" "${S3_SECRET_KEY:?Contabo Object Storage secret key}"
S3_ENDPOINT="${S3_ENDPOINT:-https://eu2.contabostorage.com}"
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

encrypt backup-s3 <<EOF
apiVersion: v1
kind: Secret
metadata:
  name: backup-s3
stringData:
  RCLONE_CONFIG_CONTABO_ENDPOINT: "$S3_ENDPOINT"
  RCLONE_CONFIG_CONTABO_ACCESS_KEY_ID: "$S3_ACCESS_KEY"
  RCLONE_CONFIG_CONTABO_SECRET_ACCESS_KEY: "$S3_SECRET_KEY"
EOF

cat > "$OUT/kustomization.yaml" <<EOF
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - mysql.enc.yaml
  - pennsplus-api.enc.yaml
  - ghcr-pull.enc.yaml
  - backup-s3.enc.yaml
EOF

echo "Created $OUT. Commit and push it."
