# New deployment layout

The layout separates edge proxy, media services, DNS, Home Assistant, and the
GitHub runner into independent Compose projects while keeping qBittorrent in
the media stack. The archived legacy deployment remains the rollback target
during this migration.

The media project is intentionally named `home-media-v2` so it cannot
accidentally operate on the old Compose project by name. Services set explicit
`container_name` values (for example `jellyfin`, `caddy`, `pihole`) so the
containers keep readable names independent of the project name. Existing
containers pick up these names only when recreated with `make up`.

All projects are managed from this directory:

- `compose/dns/compose.yaml` — project `home-dns`
- `compose/media/compose.yaml` — project `home-media-v2`
- `compose/edge/compose.yaml` — project `home-edge`
- `compose/assistant/compose.yaml` — project `home-assistant`
- `compose/runner/compose.yaml` — project `home-runner`

Home Assistant and runner environment files live beside their Compose files at
`compose/assistant/.env` and `compose/runner/.env` (mode `600`, gitignored).

## First validation

From the repository root, run:

    ./scripts/compose-new.sh config

This only renders and validates the files. It does not stop or recreate any
containers. The network command creates only the shared Docker network:

    ./scripts/compose-new.sh network

Do not start the new stacks until the existing root deployment has been
stopped; both deployments use the same host ports.

Because Cloudflare Tunnel is a Compose profile, stop the old deployment with:

    docker compose --profile cloudflare down

After the migration, the complete new deployment can be started in order with:

    make up

This validates the configuration, creates the shared network, starts Pi-hole,
starts the media services, starts Home Assistant, starts Caddy, starts the
GitHub runner, and enables Cloudflare automatically when
CLOUDFLARE_TUNNEL_TOKEN is set in .env. To inspect all projects:

    make status

To stop the whole deployment:

    make down

## Provisioning another server

1. Clone this repository.
2. Copy .env.example to .env and set SERVER_IP, secrets, and DATA_ROOT.
3. Copy `compose/assistant/.env.example` to `compose/assistant/.env` (mode `600`) and set MQTT credentials, or run `scripts/setup-home-assistant.sh` once.
4. Copy the runner `.env` (mode `600`) with `ACCESS_TOKEN` and set up `compose/runner/.env`.
5. Ensure the directories under DATA_ROOT exist with the expected ownership.
6. Run `make validate`.
7. Create the shared network with `./scripts/compose-new.sh network`.
8. Start all stacks with `make up` (or use the individual `up-*` targets).

Application configuration is deliberately stored outside Git. A new server
requires restoring the backed-up application configuration, or completing each
application setup again.
