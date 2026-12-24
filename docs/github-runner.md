# Self-hosted runner — org `ares-lab-br`

Ephemeral, org-scoped GitHub Actions runner in Docker. It lives at
`compose/runner/compose.yaml` and is started/stopped by the `home-server`
Makefile with the other stacks.

## Setup

1. Create a PAT and put it in `compose/runner/.env` (mode `600`):
   - Classic: `admin:org`
   - Fine-grained: *Self-hosted runners* → Read and write (org must approve)

2. Start it:

   ```bash
   cd /home/artur/workspace/home-server
   chmod 600 compose/runner/.env
   make up-runner
   make logs
   ```

3. In the log you should see `Runner re-configured OK` / `Listening for Jobs`.
   The runner then appears at:
   <https://github.com/organizations/ares-lab-br/settings/actions/runners>

## Use it

```yaml
jobs:
  build:
    runs-on: [self-hosted, linux, x64, ares-lab]
```

## Ops

```bash
cd /home/artur/workspace/home-server
docker compose --env-file compose/runner/.env -f compose/runner/compose.yaml logs -f --tail=100   # follow
docker compose --env-file compose/runner/.env -f compose/runner/compose.yaml restart             # re-register
make down                                                                                        # stops all stacks
```

With `EPHEMERAL=true` the container exits after each job; `restart: unless-stopped`
brings up a fresh one automatically. That is expected — don't "fix" it.
Job workspaces are stored outside `config/` at `${DATA_ROOT}/runner/work` so
Restic does not back them up.

## Security notes

- Ephemeral mode limits persistence between jobs, but jobs still run as root
  **inside the container** and share the host kernel.
- Do **not** uncomment the Docker socket unless jobs genuinely need Docker; a job
  with that socket can take over the host.
- Never point an org runner at public repos that accept fork PRs without an
  approval gate on the workflow.
- The PAT in `compose/runner/.env` is powerful. Keep the file `chmod 600` and never commit it.
