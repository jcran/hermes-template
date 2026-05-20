FROM python:3.11-slim

ENV DEBIAN_FRONTEND=noninteractive \
    PIP_NO_CACHE_DIR=1 \
    PYTHONUNBUFFERED=1 \
    HERMES_DISABLE_TELEMETRY=1 \
    HERMES_SEED_DIR=/opt/hermes-seed \
    HERMES_HOME=/data

RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        git \
        ripgrep \
        ffmpeg \
        xz-utils \
        tini \
    && rm -rf /var/lib/apt/lists/*

RUN useradd --create-home --shell /bin/bash hermes \
    && mkdir -p /data /opt/hermes-seed \
    && chown -R hermes:hermes /data /opt/hermes-seed

USER hermes
WORKDIR /home/hermes

# Install Hermes into the seed dir at build time. At container start the
# entrypoint copies this into the user's HERMES_HOME (a mounted volume) only
# if that volume is empty, so subsequent restarts use the persisted state.
RUN HERMES_HOME=/opt/hermes-seed \
    curl -fsSL https://raw.githubusercontent.com/NousResearch/hermes-agent/main/scripts/install.sh -o /tmp/install.sh \
    && HERMES_HOME=/opt/hermes-seed bash /tmp/install.sh </dev/null \
    && rm /tmp/install.sh

ENV PATH="/home/hermes/.local/bin:/opt/hermes-seed/bin:${PATH}"

COPY --chown=hermes:hermes entrypoint.sh /usr/local/bin/entrypoint.sh

ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/entrypoint.sh"]
CMD ["gateway", "run"]
