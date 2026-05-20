#!/usr/bin/env bash
set -euo pipefail

# Seed HERMES_HOME from the baked-in install if the mounted volume is empty.
# A volume mount at /data hides anything the image baked into that path, so we
# install into /opt/hermes-seed at build time and rehydrate on first run.
if [[ -d "$HERMES_HOME" ]] && [[ -z "$(ls -A "$HERMES_HOME" 2>/dev/null)" ]]; then
    echo "Seeding $HERMES_HOME from $HERMES_SEED_DIR..."
    cp -a "$HERMES_SEED_DIR/." "$HERMES_HOME/"
fi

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
