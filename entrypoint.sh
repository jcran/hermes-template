#!/usr/bin/env bash
set -euo pipefail

# Seed HERMES_HOME from the baked-in install if the mounted volume is empty.
# A volume mount at /data hides anything the image baked into that path, so we
# install into /opt/hermes-seed at build time and rehydrate on first run.
if [[ -d "$HERMES_HOME" ]] && [[ -z "$(ls -A "$HERMES_HOME" 2>/dev/null)" ]]; then
    echo "Seeding $HERMES_HOME from $HERMES_SEED_DIR..."
    cp -a "$HERMES_SEED_DIR/." "$HERMES_HOME/"
fi

# Resolve any HERMES_SECRET_REF_<NAME>=<secret-name> entries by calling
# Secret Manager with an OAuth token from the GCE metadata server, then
# exporting the resolved value as <NAME>. No-op when the metadata server
# isn't reachable (e.g. local Docker — values are expected from .env there).
fetch_secrets() {
    local refs
    refs="$(env | grep '^HERMES_SECRET_REF_' || true)"
    [[ -z "$refs" ]] && return 0

    local md=http://metadata.google.internal/computeMetadata/v1
    if ! curl -fsS --max-time 2 -H 'Metadata-Flavor: Google' "$md/" >/dev/null 2>&1; then
        echo "HERMES_SECRET_REF_* present but GCE metadata server is unreachable — leaving unresolved." >&2
        return 0
    fi

    local token project
    token="$(curl -fsS -H 'Metadata-Flavor: Google' \
        "$md/instance/service-accounts/default/token" \
        | python3 -c 'import sys,json;print(json.load(sys.stdin)["access_token"])')"
    project="$(curl -fsS -H 'Metadata-Flavor: Google' "$md/project/project-id")"

    while IFS='=' read -r name secret_name; do
        [[ -z "$name" || -z "$secret_name" ]] && continue
        local target="${name#HERMES_SECRET_REF_}"
        echo "Fetching $target from Secret Manager secret $secret_name..."
        local resp value
        resp="$(curl -fsS -H "Authorization: Bearer $token" \
            "https://secretmanager.googleapis.com/v1/projects/${project}/secrets/${secret_name}/versions/latest:access")"
        value="$(printf '%s' "$resp" | python3 -c 'import sys,json,base64;sys.stdout.write(base64.b64decode(json.load(sys.stdin)["payload"]["data"]).decode())')"
        export "$target=$value"
        unset "$name"
    done <<< "$refs"
}

fetch_secrets

# Apply config from env vars. Any var prefixed HERMES_CONFIG_ is pushed into
# `hermes config set <KEY> <value>` so secrets stay out of the image.
# Example: HERMES_CONFIG_OPENROUTER_API_KEY=sk-... becomes
#   hermes config set OPENROUTER_API_KEY sk-...
while IFS='=' read -r name value; do
    case "$name" in
        HERMES_CONFIG_*)
            key="${name#HERMES_CONFIG_}"
            hermes config set "$key" "$value" >/dev/null
            ;;
    esac
done < <(env)

exec hermes "$@"
