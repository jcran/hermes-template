#!/usr/bin/env bash
# Tail container stdout/stderr from the VM's serial port + docker logs.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/config.sh
exec gcloud compute ssh "$VM_NAME" --project "$PROJECT_ID" --zone "$ZONE" \
    --command "docker logs -f \$(docker ps -q --filter ancestor=$IMAGE_URI | head -n1)"
