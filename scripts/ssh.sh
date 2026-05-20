#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/config.sh
exec gcloud compute ssh "$VM_NAME" --project "$PROJECT_ID" --zone "$ZONE" "$@"
