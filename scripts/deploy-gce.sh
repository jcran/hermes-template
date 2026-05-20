#!/usr/bin/env bash
# Create or update a Container-Optimized OS VM that runs the Hermes image with
# a persistent disk mounted at /data. Re-running this script updates the image
# and env vars in place.
#
# Env vars in the container come from two places:
#   - $ENV_FILE (default: .env)  — plaintext, non-secret values
#   - $SECRETS_MAP (default: scripts/secrets.map) — env-var=secret-name pairs
#     resolved at deploy time via `gcloud secrets versions access latest`
#
# Both are forwarded via `--container-env`. The resolved secrets end up in the
# VM's instance metadata, which is readable by any IAM principal with
# `compute.instances.get` on this project — typically only project admins.
# For a stricter posture, fetch from inside the container using the VM's
# service account + Secret Manager IAM instead.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/config.sh

CONTAINER_ENV_ARGS=()

if [[ -f "$ENV_FILE" ]]; then
    while IFS= read -r line; do
        [[ -z "$line" || "$line" == \#* ]] && continue
        CONTAINER_ENV_ARGS+=(--container-env "$line")
    done < "$ENV_FILE"
fi

if [[ -f "$SECRETS_MAP" ]]; then
    while IFS= read -r line; do
        line="${line%%#*}"
        line="$(echo "$line" | tr -d '[:space:]')"
        [[ -z "$line" ]] && continue
        env_name="${line%%=*}"
        secret_name="${line#*=}"
        if [[ -z "$env_name" || -z "$secret_name" || "$env_name" == "$secret_name" ]]; then
            echo "Skipping malformed line in $SECRETS_MAP: $line" >&2
            continue
        fi
        echo "Resolving $env_name from secret $secret_name..."
        value="$(gcloud secrets versions access latest \
            --project "$PROJECT_ID" --secret "$secret_name")"
        CONTAINER_ENV_ARGS+=(--container-env "${env_name}=${value}")
    done < "$SECRETS_MAP"
fi

if [[ ${#CONTAINER_ENV_ARGS[@]} -eq 0 ]]; then
    echo "Warning: no env vars supplied (no $ENV_FILE and no $SECRETS_MAP)." >&2
fi

gcloud compute disks describe "$DATA_DISK_NAME" \
    --project "$PROJECT_ID" --zone "$ZONE" >/dev/null 2>&1 \
    || gcloud compute disks create "$DATA_DISK_NAME" \
        --project "$PROJECT_ID" --zone "$ZONE" \
        --size "${DATA_DISK_SIZE_GB}GB" --type pd-balanced

SA_ARGS=()
[[ -n "$SERVICE_ACCOUNT" ]] && SA_ARGS=(--service-account "$SERVICE_ACCOUNT")

if gcloud compute instances describe "$VM_NAME" \
        --project "$PROJECT_ID" --zone "$ZONE" >/dev/null 2>&1; then
    echo "Updating existing VM $VM_NAME..."
    gcloud compute instances update-container "$VM_NAME" \
        --project "$PROJECT_ID" --zone "$ZONE" \
        --container-image "$IMAGE_URI" \
        --container-restart-policy always \
        --container-mount-disk mount-path=/data,name="$DATA_DISK_NAME" \
        "${CONTAINER_ENV_ARGS[@]}"
else
    echo "Creating VM $VM_NAME..."
    gcloud compute instances create-with-container "$VM_NAME" \
        --project "$PROJECT_ID" --zone "$ZONE" \
        --machine-type "$MACHINE_TYPE" \
        --disk "name=${DATA_DISK_NAME},device-name=${DATA_DISK_NAME},mode=rw,boot=no" \
        --container-image "$IMAGE_URI" \
        --container-restart-policy always \
        --container-mount-disk mount-path=/data,name="$DATA_DISK_NAME" \
        --container-stdin --container-tty \
        "${CONTAINER_ENV_ARGS[@]}" \
        "${SA_ARGS[@]}"
fi

echo
gcloud compute instances describe "$VM_NAME" \
    --project "$PROJECT_ID" --zone "$ZONE" \
    --format='value(name,status,networkInterfaces[0].accessConfigs[0].natIP)'
