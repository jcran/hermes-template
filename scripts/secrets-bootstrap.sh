#!/usr/bin/env bash
# One-time helper: for every env var listed in $SECRETS_MAP, read its value
# from $ENV_FILE and push it as a new version of the corresponding Secret
# Manager secret. Creates the secret if it doesn't exist.
#
# Run this once per environment after you've populated .env locally and want
# to migrate those values into Secret Manager.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/config.sh

if [[ ! -f "$SECRETS_MAP" ]]; then
    echo "Missing $SECRETS_MAP — copy scripts/secrets.map.example and edit." >&2
    exit 1
fi
if [[ ! -f "$ENV_FILE" ]]; then
    echo "Missing $ENV_FILE — nothing to bootstrap from." >&2
    exit 1
fi

gcloud services enable secretmanager.googleapis.com --project "$PROJECT_ID"

while IFS= read -r line; do
    line="${line%%#*}"
    line="$(echo "$line" | tr -d '[:space:]')"
    [[ -z "$line" ]] && continue
    env_name="${line%%=*}"
    secret_name="${line#*=}"
    [[ -z "$env_name" || -z "$secret_name" ]] && continue

    value="$(grep -E "^${env_name}=" "$ENV_FILE" | head -n1 | cut -d= -f2-)"
    if [[ -z "$value" ]]; then
        echo "Skip $env_name (not set in $ENV_FILE)"
        continue
    fi

    if ! gcloud secrets describe "$secret_name" --project "$PROJECT_ID" >/dev/null 2>&1; then
        echo "Creating secret $secret_name..."
        gcloud secrets create "$secret_name" --project "$PROJECT_ID" --replication-policy=automatic
    fi
    echo "Adding new version to $secret_name (from $env_name)..."
    printf '%s' "$value" | gcloud secrets versions add "$secret_name" \
        --project "$PROJECT_ID" --data-file=-
done < "$SECRETS_MAP"

target_sa="${SERVICE_ACCOUNT:-}"
if [[ -z "$target_sa" ]]; then
    project_number="$(gcloud projects describe "$PROJECT_ID" --format='value(projectNumber)')"
    target_sa="${project_number}-compute@developer.gserviceaccount.com"
fi
echo "Granting roles/secretmanager.secretAccessor to $target_sa on listed secrets..."
while IFS= read -r line; do
    line="${line%%#*}"
    line="$(echo "$line" | tr -d '[:space:]')"
    [[ -z "$line" ]] && continue
    secret_name="${line#*=}"
    [[ -z "$secret_name" ]] && continue
    gcloud secrets add-iam-policy-binding "$secret_name" \
        --project "$PROJECT_ID" \
        --member "serviceAccount:${target_sa}" \
        --role roles/secretmanager.secretAccessor >/dev/null
done < "$SECRETS_MAP"

echo "Done."
