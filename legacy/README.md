# Existing deployment (rollback target)

The archived legacy deployment is
legacy/docker-compose.legacy.yml. It is retained as a rollback option for the
new layout under compose/.

Do not run the new stacks at the same time as the existing deployment: both try
to bind host ports 80, 53, and 6881. To roll back, stop the new stacks and run:

    docker compose --env-file .env -f legacy/docker-compose.legacy.yml --profile cloudflare up -d

The new Compose files reuse the existing application directories under
DATA_ROOT. They do not migrate, delete, or rewrite application data.
