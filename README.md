# hermes-template

Template repo for running the [Hermes agent](https://hermes-agent.nousresearch.com)
as a long-lived service. The same Docker image runs locally and on a Compute
Engine VM (Container-Optimized OS). The container's default command is
`hermes gateway run` — the messaging gateway that connects Hermes to Telegram,
Discord, Slack, etc.

This README walks you through both setups end to end:

- **[Part 1 — Run locally in Docker](#part-1--run-locally-in-docker)**
- **[Part 2 — Deploy to GCP (Compute Engine)](#part-2--deploy-to-gcp-compute-engine)**

If you just want a file-by-file reference, jump to [Repo layout](#repo-layout)
at the bottom.

---

## Prerequisites

| What | Used for |
|---|---|
| Docker Desktop (or any Docker w/ Compose v2) | Building and running the image locally |
| An LLM provider API key (OpenRouter, Anthropic, or OpenAI) | Hermes talks to your chosen model |
| `gcloud` CLI ([install](https://cloud.google.com/sdk/docs/install)) | Only for the GCP deploy in Part 2 |
| A GCP project with billing enabled | Only for Part 2 |

Optional, only if you wire up messaging platforms: bot tokens for Telegram /
Discord / Slack. The agent works fine without them — you can just `hermes chat`
into the running container.

---

## Part 1 — Run locally in Docker

### 1. Create your `.env`

```bash
cp .env.example .env
```

Open `.env` and at minimum set one LLM provider key. The common pick is
OpenRouter, since it fronts most models with one key:

```bash
HERMES_CONFIG_OPENROUTER_API_KEY=sk-or-...
```

Any variable named `HERMES_CONFIG_FOO=bar` gets translated by `entrypoint.sh`
into `hermes config set FOO bar` when the container starts — so this is how
you configure Hermes without ever baking secrets into the image.

### 2. Build and start the container

```bash
docker compose up --build
```

First build takes a few minutes — the Hermes installer pulls Python 3.11,
Node 22, ripgrep, and ffmpeg into the image. Subsequent builds are cached.

You'll see logs from `hermes gateway run`. Leave it running.

### 3. Talk to the agent

In another terminal:

```bash
docker compose exec hermes hermes chat
```

That drops you into an interactive Hermes session against the container's
configured model. Type `/exit` to leave the chat; the gateway keeps running.

### 4. Where state lives

Everything Hermes writes lives in `./data` (bind-mounted to `/data` in the
container) — config, sessions, cron jobs, skills, logs. Stop and restart the
container and your state is preserved.

```
./data/
├── config.yaml      # non-secret config
├── .env             # secrets that hermes config set wrote
├── sessions/        # conversation history
├── cron/            # scheduled jobs
├── logs/
└── skills/          # bundled + installed skills
```

To start fresh, stop the container and `rm -rf ./data`. Next `up` will re-seed
it from the image's baked-in defaults.

### 5. Useful local commands

```bash
docker compose logs -f hermes               # tail logs
docker compose exec hermes hermes status    # auth + platform status
docker compose exec hermes hermes setup     # interactive config wizard
docker compose down                         # stop (state preserved in ./data)
```

---

## Part 2 — Deploy to GCP (Compute Engine)

This deploys the exact same image to a single COS (Container-Optimized OS) VM,
with a persistent disk mounted at `/data`. The VM restarts the container
automatically on failure or reboot. State on the persistent disk survives
image upgrades.

### 1. One-time GCP setup

```bash
# Pick or create a project
gcloud config set project YOUR_PROJECT_ID

# Authenticate locally (interactive)
gcloud auth login
gcloud auth application-default login

# Enable the APIs we need
gcloud services enable \
    artifactregistry.googleapis.com \
    compute.googleapis.com \
    secretmanager.googleapis.com
```

### 2. Edit `scripts/config.sh`

Open it and set at least:

```bash
PROJECT_ID=your-gcp-project
REGION=us-central1          # or your preferred region
ZONE=us-central1-a          # any zone inside REGION
```

Everything else has sensible defaults. If you have a custom service account
you want the VM to run as, set `SERVICE_ACCOUNT` too — the bootstrap script
will grant it `secretAccessor` on the secrets it creates.

### 3. Decide where secrets come from

You have two options. Pick one:

**Option A — Plaintext `.env` (simplest, fine for personal use)**

Your existing local `.env` will be forwarded to the VM as `--container-env`.
Nothing else to do. Skip to step 4.

**Option B — Secret Manager (recommended for anything shared)**

```bash
cp scripts/secrets.map.example scripts/secrets.map
```

Edit `scripts/secrets.map` so it lists each env var you want stored in Secret
Manager. Then push your local `.env` values into Secret Manager in one shot:

```bash
./scripts/secrets-bootstrap.sh
```

This creates each secret if needed and adds a new version. At deploy time,
`deploy-gce.sh` resolves each entry by calling
`gcloud secrets versions access latest` and forwards the value as
`--container-env`.

**Caveat:** values resolved this way end up in the VM's instance metadata,
which is readable by anyone with `compute.instances.get` on the project
(typically project admins). If that's too loose for you, see
[Tighter secret handling](#tighter-secret-handling) below.

### 4. Build and push the image

```bash
./scripts/build-and-push.sh
```

This creates the Artifact Registry repo if it doesn't exist, then builds for
`linux/amd64` (matters on Apple Silicon) and pushes to
`<REGION>-docker.pkg.dev/<PROJECT>/hermes/hermes-agent:latest`.

### 5. Create the VM

```bash
./scripts/deploy-gce.sh
```

First run creates:

- A persistent disk `hermes-data` (20 GB, pd-balanced).
- A COS VM `hermes` (e2-small) that auto-runs the container with the disk
  mounted at `/data` and `--restart=always`.
- The container is launched with all the env vars resolved from `.env`
  + `scripts/secrets.map`.

When it finishes, it prints the VM name, status, and external IP.

### 6. Watch it run

```bash
./scripts/logs.sh   # tails docker logs of the running container via SSH
./scripts/ssh.sh    # opens a shell on the VM (run `docker ps` to inspect)
```

### 7. Update it later

To roll out a new image or change env vars, just edit and re-run:

```bash
./scripts/build-and-push.sh
./scripts/deploy-gce.sh
```

`deploy-gce.sh` notices the VM exists and uses `update-container` to swap the
image and env in place. The persistent disk (and everything on it) is reused,
so config, sessions, and cron survive the swap.

### Tighter secret handling

If putting resolved secrets in instance metadata isn't acceptable for your
threat model, the canonical fix is:

1. Remove the `SECRETS_MAP` block from `scripts/deploy-gce.sh` so resolved
   values never touch metadata.
2. Grant the VM's service account `roles/secretmanager.secretAccessor` on
   each secret (`secrets-bootstrap.sh` already does this if you set
   `SERVICE_ACCOUNT` in `config.sh`).
3. Modify `entrypoint.sh` to fetch each secret at container start by hitting
   the VM's metadata server for an OAuth token, then calling the Secret
   Manager API.

That's a real change — leaving it as a documented option rather than baked in.

---

## Repo layout

```
Dockerfile              # Python 3.11 + Hermes installer + tini entrypoint
entrypoint.sh           # Seeds /data, translates HERMES_CONFIG_* env, execs hermes
docker-compose.yml      # Local dev — mounts ./data at /data
.env.example            # Copy to .env and fill in API keys
cloudbuild.yaml         # Optional: build + push via Cloud Build (no deploy)
scripts/
  config.sh             # Shared GCP config — edit me first
  build-and-push.sh     # Build image and push to Artifact Registry
  deploy-gce.sh         # Create or update the GCE VM
  secrets.map.example   # Template: env var -> Secret Manager secret name
  secrets-bootstrap.sh  # One-shot: push .env values into Secret Manager
  ssh.sh                # SSH into the VM
  logs.sh               # Tail container logs on the VM
```

## How the image is structured

- The Hermes installer puts both its code and its default state under one
  directory. The image installs to `/opt/hermes-seed` at build time, then
  `entrypoint.sh` copies that into `/data` on first start if the mounted
  volume is empty. Subsequent starts use whatever is already on the volume.
- The `hermes` binary on `$PATH` always points at `/opt/hermes-seed/bin/hermes`,
  which means `hermes update` inside the container is a no-op — upgrade Hermes
  by rebuilding and redeploying the image.
- `e2-small` is the default machine type. The agent is mostly I/O-bound against
  the LLM provider, but bump it (in `scripts/config.sh`) if you enable skills
  that do heavy local work (Whisper, image generation, etc.).
