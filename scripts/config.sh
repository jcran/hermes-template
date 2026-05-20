#!/usr/bin/env bash
# Shared config sourced by deploy scripts. Edit values for your project.
set -euo pipefail

: "${PROJECT_ID:=your-gcp-project}"
: "${REGION:=us-central1}"
: "${ZONE:=us-central1-a}"

: "${AR_REPO:=hermes}"
: "${IMAGE_NAME:=hermes-agent}"
: "${IMAGE_TAG:=latest}"
IMAGE_URI="${REGION}-docker.pkg.dev/${PROJECT_ID}/${AR_REPO}/${IMAGE_NAME}:${IMAGE_TAG}"

: "${VM_NAME:=hermes}"
: "${MACHINE_TYPE:=e2-small}"
: "${DATA_DISK_NAME:=${VM_NAME}-data}"
: "${DATA_DISK_SIZE_GB:=20}"
: "${SERVICE_ACCOUNT:=}"  # leave blank for default compute SA
: "${ENV_FILE:=.env}"
: "${SECRETS_MAP:=scripts/secrets.map}"

export PROJECT_ID REGION ZONE AR_REPO IMAGE_NAME IMAGE_TAG IMAGE_URI \
       VM_NAME MACHINE_TYPE DATA_DISK_NAME DATA_DISK_SIZE_GB SERVICE_ACCOUNT \
       ENV_FILE SECRETS_MAP
