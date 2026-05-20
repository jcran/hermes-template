#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/config.sh

gcloud artifacts repositories describe "$AR_REPO" \
    --project "$PROJECT_ID" --location "$REGION" >/dev/null 2>&1 \
    || gcloud artifacts repositories create "$AR_REPO" \
        --project "$PROJECT_ID" --location "$REGION" \
        --repository-format=docker

gcloud auth configure-docker "${REGION}-docker.pkg.dev" --quiet

docker build --platform linux/amd64 -t "$IMAGE_URI" .
docker push "$IMAGE_URI"

echo "Pushed $IMAGE_URI"
