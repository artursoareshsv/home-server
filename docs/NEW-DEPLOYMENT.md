# New deployment layout

The new layout separates the edge proxy, media services, and DNS while keeping
qBittorrent in the media stack. The existing root Compose deployment remains
the rollback target during this migration.

The new media project is intentionally named home-media-v2 so it cannot
accidentally operate on the old Compose project by name.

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
starts the media services, starts Caddy, and enables Cloudflare automatically
when CLOUDFLARE_TUNNEL_TOKEN is set in .env. To inspect all three projects:

    make status

To stop only the new deployment:

    make down

## Provisioning another server

1. Clone this repository.
2. Copy .env.example to .env and set SERVER_IP, secrets, and DATA_ROOT.
3. Ensure the directories under DATA_ROOT exist with the expected ownership.
4. Run ./scripts/compose-new.sh config.
5. Create the shared network with ./scripts/compose-new.sh network.
6. Start DNS, media, and edge with the corresponding up-* commands.

Application configuration is deliberately stored outside Git. A new server
requires restoring the backed-up application configuration, or completing each
application setup again.
