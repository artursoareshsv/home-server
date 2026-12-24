.DEFAULT_GOAL := up
.NOTPARALLEL: up

COMPOSE := docker compose --env-file .env
MEDIA := $(COMPOSE) -f compose/media/compose.yaml
EDGE := $(COMPOSE) -f compose/edge/compose.yaml
DNS := $(COMPOSE) -f compose/dns/compose.yaml
ASSISTANT := docker compose --env-file compose/assistant/.env -f compose/assistant/compose.yaml
RUNNER := docker compose --env-file compose/runner/.env -f compose/runner/compose.yaml

.PHONY: up validate legacy-check network up-dns up-media up-assistant up-edge up-runner status logs down

up:
	$(MAKE) validate
	$(MAKE) legacy-check
	$(MAKE) network
	$(MAKE) up-dns
	$(MAKE) up-media
	$(MAKE) up-assistant
	$(MAKE) up-edge
	$(MAKE) up-runner
	$(MAKE) status

validate:
	./scripts/compose-new.sh config

legacy-check:
	@if [ -n "$$($(COMPOSE) --profile cloudflare ps -q)" ]; then \
		echo "The existing root deployment is still running."; \
		echo "Stop it with: docker compose --profile cloudflare down"; \
		exit 1; \
	fi

network:
	./scripts/compose-new.sh network

up-dns:
	$(DNS) up -d

up-media:
	$(MEDIA) up -d

up-assistant:
	$(ASSISTANT) up -d

up-edge:
	@if grep -q '^CLOUDFLARE_TUNNEL_TOKEN=.' .env; then \
		$(EDGE) --profile cloudflare up -d; \
	else \
		$(EDGE) up -d; \
	fi

up-runner:
	$(RUNNER) up -d

status:
	$(DNS) ps
	$(MEDIA) ps
	$(ASSISTANT) ps
	$(EDGE) ps
	$(RUNNER) ps

logs:
	$(DNS) logs --tail=100
	$(MEDIA) logs --tail=100
	$(ASSISTANT) logs --tail=100
	$(EDGE) logs --tail=100
	$(RUNNER) logs --tail=100

down:
	$(EDGE) down
	$(RUNNER) down
	$(ASSISTANT) down
	$(MEDIA) down
	$(DNS) down
